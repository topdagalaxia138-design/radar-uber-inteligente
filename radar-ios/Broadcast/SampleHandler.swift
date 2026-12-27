import ReplayKit
import Vision
import UserNotifications
import CoreVideo

final class SampleHandler: RPBroadcastSampleHandler {
    private let durationModel = RadarCoreMLDuration()
    private var strategyCache: RadarStrategySnapshot?
    private var strategyCacheAt = Date.distantPast
    private var regionalReceipts: [RadarReceipt] = []
    private var gate = RadarOfferGate()
    private var history = RadarAdaptiveHistory()
    private var professionalStandby = true
    private var lastFastText: String?
    private var lastFastTextAt = -Double.infinity
    private var lastFrameAt = -Double.infinity
    private var lastFingerprint: UInt64?
    private var lastOCRAt = -Double.infinity
    private var lastFallbackAt = -Double.infinity
    private var lastConfirmedFastText: String?
    private var lastConfirmedReadAt = -Double.infinity
    private var lastConfirmedPayment: RadarPaymentEvidence?
    private var lastConfirmedPaymentPlatform: RadarPlatform?
    private var lastStoredOfferKey: String?
    private var lastStoredOfferAt = Date.distantPast
    private var heartbeatAt = -Double.infinity
    private var journeyHeartbeatAt = -Double.infinity
    private var skippedFrames = 0
    private var fastReads = 0
    private var accurateReads = 0
    private var lastThermalLevel: Int?
    private var stoppedForHeat = false
    private var retriedOffers: Set<String> = []
    private let processingLock = NSLock()
    private var lastWatchdogAt = -Double.infinity
    private let watchdogID = "radar-capture-watchdog"
    // Single pending alert, renewed only when frames arrive. It reports missing
    // recent frames, not a diagnosis of why ReplayKit stopped.
    private func renewWatchdog(at uptime: Double) {
        guard uptime - lastWatchdogAt >= 10 else { return }
        lastWatchdogAt = uptime
        let content = UNMutableNotificationContent()
        content.title = "Radar • confira o monitoramento"
        content.body = "Sem confirmação recente de captura. Quando estiver estacionado, confira se Radar Leitura continua ativo."
        content.sound = .default
        content.threadIdentifier = "radar-monitor"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 35, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: watchdogID, content: content, trigger: trigger))
    }
    private func clearWatchdog() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [watchdogID])
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard RadarEnvironment.sharedContainerAvailable else {
            finishBroadcastWithError(NSError(domain: "Radar", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Sem acesso ao grupo compartilhado; revise a assinatura."
            ]))
            return
        }
        RadarEnvironment.journeyStore?.update { $0.start(at: Date()) }
        journeyHeartbeatAt = -Double.infinity
        strategyCache = nil
        regionalReceipts = []
        strategyCacheAt = .distantPast
        gate = RadarOfferGate()
        professionalStandby = true
        lastFastText = nil
        lastFastTextAt = -Double.infinity
        lastFrameAt = -Double.infinity
        lastFingerprint = nil
        lastOCRAt = -Double.infinity
        lastFallbackAt = -Double.infinity
        lastConfirmedFastText = nil
        lastConfirmedReadAt = -Double.infinity
        lastConfirmedPayment = nil
        lastConfirmedPaymentPlatform = nil
        lastStoredOfferKey = nil
        lastStoredOfferAt = .distantPast
        heartbeatAt = -Double.infinity
        skippedFrames = 0; fastReads = 0; accurateReads = 0
        lastThermalLevel = nil
        stoppedForHeat = false
        retriedOffers = []
        lastWatchdogAt = -Double.infinity
        renewWatchdog(at: ProcessInfo.processInfo.systemUptime)
        let defaults = RadarEnvironment.sharedDefaults
        if let data = defaults?.data(forKey: "observedRateHistory"),
           let saved = try? JSONDecoder().decode(RadarAdaptiveHistory.self, from: data) {
            history = saved
        }
        history.prune(now: Date())
        RadarEnvironment.readingStore?.update {
            $0 = RadarReadingSnapshot()
            $0.phase = "running"
            $0.startedAt = Date()
            $0.readStatus = "Aguardando imagem da tela"
        }
        defaults?.set(true, forKey: "broadcastActive")
    }
    override func broadcastPaused() {
        RadarEnvironment.journeyStore?.update { $0.finish(at: Date(), interrupted: true) }
        RadarEnvironment.sharedDefaults?.set(false, forKey: "broadcastActive")
        RadarEnvironment.readingStore?.update {
            $0.phase = "paused"
            $0.runtimeEvent("broadcast_paused", "ReplayKit informou pausa; motivo não fornecido")
        }
    }
    override func broadcastResumed() {
        RadarEnvironment.journeyStore?.update { $0.start(at: Date()) }
        journeyHeartbeatAt = -Double.infinity
        RadarEnvironment.sharedDefaults?.set(true, forKey: "broadcastActive")
        lastWatchdogAt = -Double.infinity
        lastFingerprint = nil
        professionalStandby = true
        lastFastText = nil
        lastConfirmedFastText = nil
        lastFrameAt = -Double.infinity
        renewWatchdog(at: ProcessInfo.processInfo.systemUptime)
        RadarEnvironment.readingStore?.update { $0.phase = "running"; $0.runtimeEvent("broadcast_resumed", "ReplayKit informou retomada") }
    }
    override func broadcastFinished() {
        clearWatchdog()
        RadarEnvironment.journeyStore?.update { $0.finish(at: Date(), interrupted: stoppedForHeat) }
        RadarEnvironment.sharedDefaults?.set(false, forKey: "broadcastActive")
        RadarEnvironment.readingStore?.update { $0.phase = "stopped"; $0.runtimeEvent("broadcast_finished", "ReplayKit encerrou a transmissão; causa não informada") }
        // ReplayKit does not distinguish an unexpected stop from a manual stop.
        // Report the actual state without inventing a cause.
        let content = UNMutableNotificationContent()
        content.title = "Radar • leitura encerrada"
        content.body = "A transmissão terminou. Se não encerrou intencionalmente, reative o Radar quando estiver estacionado."
        content.sound = .default
        content.threadIdentifier = "radar-monitor"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "radar-capture-ended", content: content, trigger: nil))
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, processingLock.try() else { return }
        defer { processingLock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        renewWatchdog(at: now)
        // Update frame liveness independently of the expensive OCR path.
        if now - heartbeatAt >= 3 {
            heartbeatAt = now
            RadarEnvironment.readingStore?.update { $0.lastFrameAt = Date() }
        }
        let thermal = ProcessInfo.processInfo.thermalState
        let level = thermal.rawValue
        let thermalLabel = level == 0 ? "Normal" : level == 1 ? "Elevado — modo econômico"
            : level == 2 ? "Sério — leitura ativa" : "Crítico — OCR suspenso"
        if lastThermalLevel != level {
            lastThermalLevel = level
            RadarEnvironment.readingStore?.update {
                $0.runtimeEvent("thermal_state", "Estado informado pelo iOS: \(level). " + thermalLabel)
            }
        }
        if now - journeyHeartbeatAt >= 10 {
            journeyHeartbeatAt = now
            let heartbeatDate = Date()
            RadarEnvironment.journeyStore?.update {
                $0.rolloverIfNeeded(at: heartbeatDate)
                $0.heartbeat(at: heartbeatDate)
            }
        }
        if RadarRuntimePolicy.shouldStopForHeat(thermalLevel: level) {
            if now - heartbeatAt >= 2 {
                heartbeatAt = now
                RadarEnvironment.readingStore?.update { $0.lastFrameAt = Date() }
            }
            if !stoppedForHeat {
                stoppedForHeat = true
                RadarEnvironment.readingStore?.update {
                    $0.phase = "thermalPaused"
                    $0.readStatus = "Proteção térmica: OCR suspenso; retomada automática quando o iOS permitir"
                    $0.runtimeEvent("thermal_pause", thermalLabel)
                    if $0.runtime == nil { $0.runtime = RadarRuntimeDiagnostics() }
                    $0.runtime?.thermal = thermalLabel
                }
            }
            return
        }
        if stoppedForHeat {
            stoppedForHeat = false
            lastFingerprint = nil
            lastOCRAt = -Double.infinity
            lastConfirmedFastText = ""
            lastFastText = nil
            lastFastTextAt = -Double.infinity
            lastFrameAt = -Double.infinity
            RadarEnvironment.readingStore?.update {
                $0.phase = "running"
                $0.readStatus = "Leitura retomada após proteção térmica"
                $0.runtimeEvent("thermal_resume", thermalLabel)
                $0.runtime?.thermal = thermalLabel
            }
        }
        let interval = professionalStandby ? RadarRuntimePolicy.standbyInterval(thermalLevel: level)
            : RadarRuntimePolicy.frameInterval(thermalLevel: level)
        guard now - lastFrameAt >= interval,
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrameAt = now
        let fingerprint = frameFingerprint(pixels)
        if fingerprint != nil && fingerprint == lastFingerprint && now - lastOCRAt < RadarRuntimePolicy.unchangedFrameInterval(thermalLevel: level) {
            skippedFrames += 1
            if now - heartbeatAt >= 1 {
                heartbeatAt = now
                RadarEnvironment.readingStore?.update {
                    $0.lastFrameAt = Date()
                    if $0.runtime == nil { $0.runtime = RadarRuntimeDiagnostics() }
                    $0.runtime?.thermal = thermalLabel
                    $0.runtime?.skippedFrames = skippedFrames
                }
            }
            return
        }
        lastFrameAt = now
        lastFingerprint = fingerprint
        lastOCRAt = now
        // Rest is measured after OCR finishes, preventing back-to-back expensive reads.
        defer { lastFrameAt = ProcessInfo.processInfo.systemUptime }
        autoreleasepool { process(pixels) }
    }

    // Sample a small grid in memory. No screenshot or fingerprint is persisted.
    private func frameFingerprint(_ pixels: CVPixelBuffer) -> UInt64? {
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        let planar = CVPixelBufferIsPlanar(pixels)
        let format = CVPixelBufferGetPixelFormatType(pixels)
        let stride: Int
        let width: Int
        let height: Int
        let bytes: UnsafeMutableRawPointer?
        let channels: Int
        if planar {
            guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange else { return nil }
            stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
            width = CVPixelBufferGetWidthOfPlane(pixels, 0)
            height = CVPixelBufferGetHeightOfPlane(pixels, 0)
            bytes = CVPixelBufferGetBaseAddressOfPlane(pixels, 0)
            channels = 1
        } else {
            guard format == kCVPixelFormatType_32BGRA else { return nil }
            stride = CVPixelBufferGetBytesPerRow(pixels)
            width = CVPixelBufferGetWidth(pixels); height = CVPixelBufferGetHeight(pixels)
            bytes = CVPixelBufferGetBaseAddress(pixels)
            channels = 4
        }
        guard width > 0, height > 0, let data = bytes?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var hash: UInt64 = 1469598103934665603
        for row in 0..<48 {
            let y = min(height - 1, row * height / 48)
            for column in 0..<32 {
                let x = min(width - 1, column * width / 32)
                let value = data[y * stride + x * channels + (channels == 4 ? 1 : 0)] >> 2
                hash = (hash ^ UInt64(value)) &* 1099511628211
            }
        }
        return hash
    }

    private func text(in pixels: CVPixelBuffer, level: VNRequestTextRecognitionLevel, region: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) throws -> String {
        if level == .fast { fastReads += 1 } else { accurateReads += 1 }
        return try autoreleasepool {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.regionOfInterest = region
        request.recognitionLanguages = ["pt-BR", "en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = RadarRuntimePolicy.minimumTextHeight(thermalLevel: ProcessInfo.processInfo.thermalState.rawValue, fast: level == .fast)
        try VNImageRequestHandler(cvPixelBuffer: pixels).perform([request])
        return RadarScreenText.render((request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let box = observation.boundingBox
            return RadarTextRegion(text: text, x: Double(box.minX), y: Double(box.minY),
                width: Double(box.width), height: Double(box.height))
        })
        }
    }

    private func status(_ message: String, forOfferAttempt: Bool = false) {
        RadarEnvironment.sharedDefaults?.set(message, forKey: "lastReadStatus")
        RadarEnvironment.readingStore?.update {
            $0.readStatus = message
            if forOfferAttempt { $0.attemptStatus = message }
        }
    }

    private func process(_ pixels: CVPixelBuffer) {
        let started = ProcessInfo.processInfo.systemUptime
        let now = Date()
        RadarEnvironment.readingStore?.update {
            $0.phase = "running"
            $0.lastFrameAt = now
            $0.processingStartedAt = now
            $0.frames += 1
            if $0.runtime == nil { $0.runtime = RadarRuntimeDiagnostics() }
            let level = ProcessInfo.processInfo.thermalState.rawValue
            $0.runtime?.thermal = level == 0 ? "Normal" : level == 1 ? "Elevado — modo econômico" : "Sério — leitura ativa"
            $0.runtime?.skippedFrames = skippedFrames
        }
        defer {
            let elapsed = ProcessInfo.processInfo.systemUptime - started
            RadarEnvironment.sharedDefaults?.set(elapsed, forKey: "lastProcessingSeconds")
            RadarEnvironment.readingStore?.update {
                $0.lastProcessedAt = Date()
                $0.processingSeconds = elapsed
                $0.runtime?.fastReads = fastReads
                $0.runtime?.accurateReads = accurateReads
            }
        }
        do {
            let fast = try text(in: pixels, level: .fast)
            let readTime = ProcessInfo.processInfo.systemUptime
            // Do not let a previously confirmed fast-text string suppress a new payment screen.
            // Changed frames can contain small details missed by the fast OCR pass.
            // Payment/trip screens can contain a product and a price too.
            // An offer candidate must not crop away lifecycle evidence.
            // No accurate OCR, decision, ledger or raw-text cache for unknown screens.
            guard let source = RadarRuntimePolicy.professionalSource(fast) else {
                if !professionalStandby {
                    RadarEnvironment.readingStore?.update {
                        $0.readStatus = "Espera econômica: tela profissional não confirmada"
                        $0.runtimeEvent("source_blocked", "Tela desconhecida descartada antes da leitura precisa")
                    }
                }
                professionalStandby = true
                lastFastText = nil
                lastConfirmedFastText = nil
                lastConfirmedPayment = nil
                lastConfirmedPaymentPlatform = nil
                return
            }
            if professionalStandby {
                RadarEnvironment.readingStore?.update {
                    $0.runtimeEvent("source_resumed", "Conteúdo profissional compatível: " + source.rawValue)
                }
            }
            professionalStandby = false
            let sources = RadarPlatform.candidates(fast)
            let external = sources.contains { $0 != .uber }
            let fastPayment = RadarPaymentParser.parse(fast)
            let hasPayment = fastPayment != nil
            let hasOffer = RadarOfferParser.mightContainOffer(fast)
            let hasFinance = RadarFinanceParser.mightContainFinancialScreen(fast)
            // A confirmed, unchanged lifecycle screen does not need another expensive OCR pass.
            // Different evidence must always reach the ledger, even inside this interval.
            if let fastPayment, fastPayment == lastConfirmedPayment,
               sources.count <= 1, (sources.first ?? .uber) == lastConfirmedPaymentPlatform,
               fast == lastConfirmedFastText, readTime - lastConfirmedReadAt < 4 { return }
            if !hasPayment && !hasOffer && fast == lastConfirmedFastText && readTime - lastConfirmedReadAt < 4 { return }
            let thermalLevel = ProcessInfo.processInfo.thermalState.rawValue
            let periodicRecovery = readTime - lastFallbackAt >= RadarRuntimePolicy.recoveryInterval(thermalLevel: thermalLevel)
            // Allow retry of an offer or payment whose precise confirmation failed.
            // A changed frame can contain a new payment even if fast OCR missed its label.
            if !hasOffer && !hasPayment && !hasFinance && fast == lastFastText && !periodicRecovery && readTime - lastFastTextAt < RadarRuntimePolicy.unchangedFrameInterval(thermalLevel: thermalLevel) { return }
            lastFastText = fast
            lastFastTextAt = readTime
            guard !RadarRuntimePolicy.shouldStopForHeat(thermalLevel: thermalLevel) else { return }
            guard periodicRecovery || RadarRuntimePolicy.needsAccurateRead(offer: hasOffer, payment: hasPayment, finance: hasFinance,
                secondsSinceFallback: ProcessInfo.processInfo.systemUptime - lastFallbackAt,
                thermalLevel: ProcessInfo.processInfo.thermalState.rawValue) else { return }
            lastFallbackAt = ProcessInfo.processInfo.systemUptime
            // On an offer, leave the top banner outside the first accurate pass.
            // The second cropped pass must still agree on every measurement.
            let initial = try text(in: pixels, level: .accurate,
                region: hasOffer && !hasPayment && !external && !hasFinance ? CGRect(x: 0, y: 0, width: 1, height: 0.82)
                                 : CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !RadarRuntimePolicy.shouldStopForHeat(thermalLevel: ProcessInfo.processInfo.thermalState.rawValue) else { return }
            let initialSources = RadarPlatform.candidates(initial)
            // The cropped accurate read may omit the brand; never accept a conflicting brand.
            guard initialSources.isEmpty ? source == .uber : initialSources == [source] else {
                status("Origem conflitante; leitura descartada")
                return
            }
            let otherPlatform = external || initialSources.contains { $0 != .uber }
            if otherPlatform && (initialSources.count != 1 || (!sources.isEmpty && initialSources != sources)) {
                status("Plataforma não confirmada; nenhum dado financeiro importado")
                return
            }
            if otherPlatform, let platform = initialSources.first,
               let evidence = RadarPaymentParser.parse(initial),
               !initial.components(separatedBy: .newlines).contains(where: { ["aceitar", "aceitar corrida", "aceitar viagem", "aceitar oferta", "tenho interesse"].contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }) {
                let second = fastPayment == evidence && sources == initialSources ? fast : try text(in: pixels, level: .accurate)
                if RadarPlatform.identify(second) == platform,
                   RadarPaymentParser.parse(second) == evidence {
                    let saved = RadarEnvironment.externalPaymentStore(platform)?.observe(evidence, at: now) == true
                    if saved { lastConfirmedFastText = fast; lastConfirmedReadAt = readTime; lastConfirmedPayment = evidence; lastConfirmedPaymentPlatform = platform; strategyCache = nil; lastStoredOfferKey = nil }
                    status(saved ? platform.rawValue + ": etapa de pagamento registrada separadamente" : "Registro externo indisponível")
                }
                return
            }
            let explicitOfferAction = initial.components(separatedBy: .newlines).contains { ["aceitar", "aceitar corrida", "aceitar viagem", "aceitar oferta", "tenho interesse"].contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
            if !otherPlatform, let firstPayment = RadarPaymentParser.parse(initial), !explicitOfferAction {
                let verifiedPayment = firstPayment == fastPayment ? firstPayment : RadarPaymentParser.parse(try text(in: pixels, level: .accurate))
                if firstPayment == verifiedPayment {
                    let saved = RadarEnvironment.paymentStore?.observe(firstPayment, at: now) == true
                    if saved { lastConfirmedFastText = fast; lastConfirmedReadAt = readTime; lastConfirmedPayment = firstPayment; lastConfirmedPaymentPlatform = .uber; strategyCache = nil; lastStoredOfferKey = nil }
                    let paymentStatus = saved ? RadarEnvironment.paymentStore?.load().message
                                              : "Não foi possível salvar a etapa de pagamento"
                    RadarEnvironment.readingStore?.update {
                        $0.financeReadStatus = paymentStatus
                        $0.readStatus = paymentStatus ?? "Pagamento em observação"
                    }
                }
                else {
                    RadarEnvironment.readingStore?.update {
                        $0.financeReadStatus = "Etapa de viagem/pagamento sem confirmação nas duas leituras; registro pendente"
                    }
                }
                return
            }
            if !otherPlatform && RadarFinanceParser.mightContainFinancialScreen(initial) {
                let first = RadarFinanceParser.parse(initial, now: now)
                let fastFinance = RadarFinanceParser.parse(fast, now: now)
                let second = RadarFinanceState.confirmedReading(first, fastFinance) != nil ? fastFinance : RadarFinanceParser.parse(try text(in: pixels, level: .accurate), now: now)
                let message: String
                // Financial observations remain valid after the offer notification deadline.
                if let reading = RadarFinanceState.confirmedReading(first, second) {
                    let saved = RadarEnvironment.financeStore?.observe(reading, at: Date()) == true
                    if saved { lastConfirmedFastText = fast; lastConfirmedReadAt = readTime; strategyCache = nil }
                    message = saved ? "Leitura financeira atualizada automaticamente: " + reading.screen
                                    : "Não foi possível salvar a leitura financeira"
                } else {
                    message = "Tela financeira não reconhecida com segurança; nenhum valor importado"
                }
                RadarEnvironment.readingStore?.update {
                    $0.financeReadStatus = message
                    $0.readStatus = message
                }
                return
            }
            let outcome = try RadarOfferReader.read(initialText: initial,
                accurateFull: { initial },
                accurateCard: {
                    guard !RadarRuntimePolicy.shouldStopForHeat(thermalLevel: ProcessInfo.processInfo.thermalState.rawValue) else { return "" }
                    // Use the independent fast pass if every parsed measurement agrees.
                    // Otherwise retain the existing precise card confirmation.
                    if case .complete(let candidate) = RadarOfferParser.parse(initial),
                       case .complete(let quick) = RadarOfferParser.parse(fast),
                       candidate.hasSameMeasurements(as: quick) {
                        return fast
                    }
                    return try text(in: pixels, level: .accurate,
                        region: otherPlatform ? CGRect(x: 0, y: 0, width: 1, height: 1) : CGRect(x: 0, y: 0, width: 1, height: 0.75))
                })
            if outcome.attempted {
                RadarEnvironment.readingStore?.update {
                    $0.attemptAt = Date()
                    $0.attemptStatus = outcome.reason
                    $0.fullReadSummary = outcome.fullSummary
                    $0.cardReadSummary = outcome.cardSummary
                    $0.runtimeEvent(outcome.offer == nil ? "read_incomplete" : "offer_confirmed", outcome.reason)
                }
            }
            guard let offer = outcome.offer, offer.platform == source else {
                status(outcome.reason)
                return
            }
            // Submit the time-critical decision before writing the financial ledger.
            // Both branches use the same confirmed offer; a late offer is still tracked.
            let elapsed = ProcessInfo.processInfo.systemUptime - started
            if elapsed < 7.0 {
                evaluate(offer, deadline: now.addingTimeInterval(7))
            } else {
                status("Leitura ultrapassou a janela de 7 segundos; aviso descartado", forOfferAttempt: true)
                RadarEnvironment.readingStore?.update { $0.runtimeEvent("late_read", "Aviso não enviado: janela de 7 segundos esgotada") }
            }
            // Never rewrite the full receipts ledger on every frame of the same card.
            // Refresh periodically so the candidate remains valid until acceptance.
            if lastStoredOfferKey != offer.identityKey || now.timeIntervalSince(lastStoredOfferAt) >= 30 {
                let storedOffer = offer.platform == .uber
                    ? RadarEnvironment.paymentStore?.observeOffer(offer, at: now)
                    : RadarEnvironment.externalPaymentStore(offer.platform)?.observeOffer(offer, at: now)
                if storedOffer == true {
                    lastStoredOfferKey = offer.identityKey; lastStoredOfferAt = now
                } else {
                    RadarEnvironment.readingStore?.update { $0.runtimeEvent("offer_store_failed", "Oferta confirmada, mas registro indisponível") }
                }
            }
            lastConfirmedPayment = nil; lastConfirmedPaymentPlatform = nil
            lastConfirmedFastText = fast; lastConfirmedReadAt = readTime
        } catch {
            status("Falha do OCR; tentando novamente no próximo quadro")
            RadarEnvironment.readingStore?.update { $0.runtimeEvent("ocr_error", (error as NSError).domain + " / " + String((error as NSError).code)) }
        }
    }

    private func evaluate(_ offer: RadarOffer, deadline: Date) {
        let defaults = RadarEnvironment.sharedDefaults
        guard let price = defaults?.double(forKey: "fuelPricePerLiter"), price > 0,
              let consumption = defaults?.double(forKey: "fuelKilometersPerLiter"),
              let fuel = RadarFuelCost.perKilometer(pricePerLiter: price, kilometersPerLiter: consumption) else {
            status("Confirme preço por litro e consumo real no Radar antes de recomendar corridas", forOfferAttempt: true)
            return
        }
        let configuredTarget = defaults?.double(forKey: "targetNetPerHour") ?? 0
        let target = configuredTarget.isFinite && configuredTarget > 0 ? configuredTarget : 40
        let now = Date()
        if strategyCache == nil || now.timeIntervalSince(strategyCacheAt) >= 30 {
            strategyCache = RadarStrategySnapshot.load(now: now, baseHourly: target)
            regionalReceipts = RadarEnvironment.paymentStore?.load().receipts ?? []
            strategyCacheAt = now
        }
        let pace = strategyCache?.pace
        let financialTarget = pace?.recommendedHourly ?? history.target(base: target, now: now)
        let regionalTarget = offer.platform != .uber ? financialTarget : RadarRealizedStrategy.regionalTarget(base: financialTarget, destination: offer.destination, receipts: regionalReceipts, fuelPerKm: fuel, now: now)
        var adaptiveTarget = regionalTarget
        var mlPrediction: Double?
        if offer.platform == .uber, let minutes = offer.totalMinutes,
           ProcessInfo.processInfo.thermalState.rawValue < 2,
           deadline.timeIntervalSinceNow > 2,
           let prediction = durationModel.predict(minutes: minutes, now: now) {
            mlPrediction = prediction
            adaptiveTarget = RadarDurationCalibration.adjustedTarget(base: financialTarget, regional: regionalTarget, minutes: minutes, predicted: prediction)
        }
        var settings = RadarDecisionSettings(fuelCostPerKilometer: fuel,
            targetNetPerHour: adaptiveTarget, preferredMinimumFare: 25)
        let configuredIdle = max(0, defaults?.double(forKey: "confirmedIdleMinutes") ?? 0)
        let turnover = offer.platform == .uber
            ? RadarRealizedStrategy.expectedTurnover(destination: offer.destination,
                afterTripMinutes: offer.totalMinutes ?? 0, receipts: regionalReceipts, now: now)
            : nil
        settings.idleMinutes = max(configuredIdle, turnover?.minutes ?? 0)
        let decision = RadarDecisionEngine.evaluate(offer, settings: settings)
        var strategy: String?
        if let turnover {
            strategy = String(format: "Histórico após este destino: cerca de %.0f min até a próxima aceitação (%d observações em %d dias).",
                turnover.minutes, turnover.samples, turnover.days)
        }
        if let minutes = offer.totalMinutes, let km = offer.totalKilometers,
           let tripKm = offer.tripKilometers,
           let allowance = RadarRealizedStrategy.affordableEmptyMinutes(fare: offer.fare, tripMinutes: minutes,
                tripKm: km, emptyKm: tripKm, fuelPerKm: fuel, targetPerHour: adaptiveTarget) {
            let allowanceNote = allowance < 0
                ? "Retorno vazio de mesma distância compromete a meta."
                : String(format: "Retorno vazio de mesma distância: até %.0f min para manter a meta.", allowance)
            strategy = [strategy, allowanceNote].compactMap { $0 }.joined(separator: " ")
        }
        if let pace {
            let budgetNote = String(format: "Meta financeira por hora após combustível: R$ %.2f.", pace.recommendedHourly)
            strategy = [strategy, budgetNote].compactMap { $0 }.joined(separator: " ")
        }
        if let prediction = mlPrediction {
            strategy = [strategy, String(format: "Core ML: duração prevista %.0f min com histórico real.", prediction)].compactMap { $0 }.joined(separator: " ")
        }
        if regionalTarget > financialTarget {
            strategy = [strategy, String(format: "Histórico do destino ajustou a referência para R$ %.2f/h.", regionalTarget)].compactMap { $0 }.joined(separator: " ")
        }
        guard let notice = RadarDecisionNotice(decision, destination: offer.destination, strategy: strategy) else {
            if case .insufficient(let reason) = decision {
                status("Oferta confirmada, sem recomendação: " + reason, forOfferAttempt: true)
            }
            return
        }
        if let previous = RadarEnvironment.readingStore?.load()?.decisionRecord,
           previous.offerKey == offer.measurementKey, previous.noticeState == .failed,
           RadarRuntimePolicy.canRetryFailedNotice(age: now.timeIntervalSince(previous.firstConfirmedAt),
               secondsSinceFailure: now.timeIntervalSince(previous.lastAttemptAt ?? previous.firstConfirmedAt),
               alreadyRetried: retriedOffers.contains(offer.measurementKey)) {
            retriedOffers.insert(offer.measurementKey)
            gate.allowRetry(offer)
            RadarEnvironment.readingStore?.update { $0.runtimeEvent("retry", "Uma nova tentativa após falha de envio") }
        }
        guard gate.shouldDeliver(offer, now: now) else {
            RadarEnvironment.readingStore?.update {
                if $0.decisionRecord?.offerKey == offer.measurementKey {
                    if $0.decisionRecord?.noticeState != .failed { $0.decisionRecord?.lastSeenAt = now }
                }
            }
            return
        }
        if offer.platform == .uber { history.observe(offer, fuelPerKm: fuel, now: now) }
        defaults?.set(try? JSONEncoder().encode(history), forKey: "observedRateHistory")
        defaults?.set(history.samples.count, forKey: "observedOfferCount")
        defaults?.set(adaptiveTarget, forKey: "adaptiveTarget")
        let offerLabel = offer.platform.rawValue + " • " + String(format: "Oferta R$ %.2f • %.0f min • %.1f km", offer.fare,
                                offer.totalMinutes ?? 0, offer.totalKilometers ?? 0)
        let summary = offer.platform.rawValue + " • " + String(format: "R$ %.2f • %.0f min • %.1f km",
                             offer.fare, offer.totalMinutes ?? 0, offer.totalKilometers ?? 0)
        let record = RadarDecisionRecord(id: UUID().uuidString, offerKey: offer.measurementKey,
            summary: summary, title: notice.title, detail: notice.subtitle,
            accepted: notice.accepted, firstConfirmedAt: now, lastSeenAt: now)
        defaults?.set(summary, forKey: "lastOfferSummary")
        defaults?.set(now.timeIntervalSince1970, forKey: "lastOfferAt")
        RadarEnvironment.readingStore?.update { $0.beginDecision(record); $0.runtimeEvent("decision", notice.title) }
        status(notice.title, forOfferAttempt: true)
        // Every confirmed traffic-light decision must reach the existing iOS banner path.
        // Incomplete reads return before this point; acceptance remains a separate flag.
        deliver(notice, recordID: record.id, offerLabel: offerLabel, deadline: deadline)
    }

    private func deliver(_ notice: RadarDecisionNotice, recordID: String, offerLabel: String, deadline: Date) {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = RadarNotifications.offerCategory
        content.sound = .default
        content.title = notice.title
        content.subtitle = notice.subtitle
        content.body = offerLabel + "\n" + notice.body
        content.threadIdentifier = "radar-offers"
        content.interruptionLevel = .timeSensitive
        content.userInfo = ["radarDecisionID": recordID]
        if let icon = Bundle.main.url(forResource: "RadarNotificationIcon", withExtension: "png") {
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            do {
                try FileManager.default.copyItem(at: icon, to: temporary)
                defer { try? FileManager.default.removeItem(at: temporary) }
                content.attachments = [try UNNotificationAttachment(identifier: "radar-approved-icon", url: temporary, options: nil)]
            } catch {
                RadarEnvironment.readingStore?.update { $0.runtimeEvent("icon_attachment_failed", "Não foi possível anexar a identidade visual aprovada") }
            }
        }
        // A distinct request per decision avoids replacing an earlier banner in place.
        let request = UNNotificationRequest(identifier: "radar-offer-" + recordID, content: content, trigger: nil)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            // Let iOS adjudicate presentation, as in the working capture-ended notice.
            // A disabled alert setting is diagnostic, not a reason to suppress the request.
            guard settings.authorizationStatus != .denied, settings.authorizationStatus != .notDetermined else {
                RadarEnvironment.readingStore?.update {
                    $0.markNotice(recordID: recordID, error: "Avisos bloqueados ou silenciosos nos ajustes do iPhone", at: Date())
                    $0.runtimeEvent("permission_blocked", "Autorização ou alertas não permitem banner")
                }
                return
            }
            if settings.alertSetting != .enabled {
                RadarEnvironment.readingStore?.update { $0.runtimeEvent("alert_setting", "iOS informa alertas não habilitados; apresentação depende dos ajustes") }
            }
            guard Date() < deadline,
                  RadarEnvironment.readingStore?.load()?.phase == "running" else {
                RadarEnvironment.readingStore?.update {
                    $0.markNotice(recordID: recordID, error: "Envio atrasado ou transmissão encerrada", at: Date())
                    $0.runtimeEvent("late_send", "Aviso descartado após espera ou encerramento")
                }
                return
            }
            center.add(request) { error in
                RadarEnvironment.readingStore?.update {
                    $0.markNotice(recordID: recordID, error: error?.localizedDescription, at: Date())
                    $0.runtimeEvent(error == nil ? "ios_submitted" : "send_failed",
                        error == nil ? "Solicitação aceita pelo iOS; banner não confirmado"
                                     : (error! as NSError).domain + " / " + String((error! as NSError).code))
                }
            }
        }
    }
}



