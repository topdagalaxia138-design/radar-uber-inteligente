import Foundation

enum RadarRuntimePolicy {
    static func frameInterval(thermalLevel: Int) -> Double {
        switch thermalLevel {
        case 1: return 0.9
        case 2: return 1.2
        case 3: return .infinity
        default: return 0.6
        }
    }
    // Bound expensive OCR on unchanged frames and on screens without offer/payment evidence.
    static func unchangedFrameInterval(thermalLevel: Int) -> Double {
        thermalLevel >= 2 ? 8 : thermalLevel == 1 ? 6 : 5
    }
    static func recoveryInterval(thermalLevel: Int) -> Double {
        thermalLevel >= 2 ? 12 : thermalLevel == 1 ? 10 : 8
    }
    static func minimumTextHeight(thermalLevel: Int, fast: Bool) -> Float {
        fast ? 0.008 : 0.005
    }
    static func shouldStopForHeat(thermalLevel: Int) -> Bool { thermalLevel >= 3 }

    static func needsAccurateRead(offer: Bool, payment: Bool, finance: Bool,
                                  secondsSinceFallback: Double, thermalLevel: Int = 0) -> Bool {
        offer || payment || finance || (thermalLevel < 2 && secondsSinceFallback >= recoveryInterval(thermalLevel: thermalLevel))
    }
    // This is a content heuristic, NOT a foreground-app identity supplied by iOS.
    // Unknown or conflicting content fails closed before the expensive OCR pass.
    static func professionalSource(_ text: String) -> RadarPlatform? {
        let lines = text.components(separatedBy: .newlines).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        }
        let excluded = ["whatsapp", "instagram", "telegram", "mensagens", "conversas",
                        "digite uma mensagem", "chamada de voz", "radar inteligente", "radar uber",
                        "minha semana", "safari", "chrome"]
        guard !lines.contains(where: { excluded.contains($0) }) else { return nil }
        guard let source = RadarPlatform.identify(text), source == .uber || source == .ninetyNine else { return nil }
        let offer = RadarOfferParser.mightContainOffer(text)
        let payment = RadarPaymentParser.parse(text) != nil
        let finance = source == .uber && RadarFinanceParser.mightContainFinancialScreen(text)
        return offer || payment || finance ? source : nil
    }
    // Keep probing while in standby; don't stop the transmission or wait for a manual restart.
    static func standbyInterval(thermalLevel: Int) -> Double {
        switch thermalLevel {
        case 1: return 1.5
        case 2: return 2.0
        case 3: return .infinity
        default: return 1.0
        }
    }
    static func canRetryFailedNotice(age: Double, secondsSinceFailure: Double, alreadyRetried: Bool) -> Bool {
        !alreadyRetried && age >= 0 && age < 6 && secondsSinceFailure >= 1
    }
}

struct RadarRuntimeEvent: Codable {
    let date: Date
    let stage: String
    let message: String
}

struct RadarRuntimeDiagnostics: Codable {
    var thermal = "Não informado"
    var skippedFrames = 0
    var fastReads = 0
    var accurateReads = 0
    var events: [RadarRuntimeEvent] = []
}

extension RadarReadingSnapshot {
    mutating func runtimeEvent(_ stage: String, _ message: String, at date: Date = Date()) {
        if runtime == nil { runtime = RadarRuntimeDiagnostics() }
        runtime?.events.append(.init(date: date, stage: stage, message: message))
        if let count = runtime?.events.count, count > 24 { runtime?.events.removeFirst(count - 24) }
    }
}
