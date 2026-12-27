import SwiftUI
import ReplayKit
import UserNotifications
import UIKit

struct RadarDetailsView: View {
    @AppStorage("fuelCostPerKm", store: RadarEnvironment.sharedDefaults)
    private var fuelCostPerKm = 0.28
    @AppStorage("targetNetPerHour", store: RadarEnvironment.sharedDefaults)
    private var targetNetPerHour = 40.0
    @AppStorage("observedOfferCount", store: RadarEnvironment.sharedDefaults)
    private var observedOfferCount = 0
    @AppStorage("adaptiveTarget", store: RadarEnvironment.sharedDefaults)
    private var adaptiveTarget = 0.0
    @AppStorage("fuelPricePerLiter", store: RadarEnvironment.sharedDefaults)
    private var fuelPricePerLiter = 0.0
    @AppStorage("fuelKilometersPerLiter", store: RadarEnvironment.sharedDefaults)
    private var fuelKilometersPerLiter = 9.0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var reading: RadarReadingSnapshot?
    @State private var clock = Date()
    @State private var testStatus = ""
    @State private var carPlayStatus = "Verificando disponibilidade do CarPlay…"
    @State private var notificationStatus = "Verificando autorização…"

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 46))
                    .foregroundStyle(.green)
                Text("Radar Uber Inteligente")
                    .font(.largeTitle.bold())
                Text("Leitura local das ofertas durante transmissão de tela autorizada.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Configuração inicial")
                        .font(.headline)
                    HStack {
                        Text("Preço atual por litro (R$)")
                        Spacer()
                        TextField("Informe", value: $fuelPricePerLiter, format: .number.precision(.fractionLength(2)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                    HStack {
                        Text("Consumo real (km/l)")
                        Spacer()
                        TextField("9", value: $fuelKilometersPerLiter, format: .number.precision(.fractionLength(1)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                    if let cost = RadarFuelCost.perKilometer(pricePerLiter: fuelPricePerLiter, kilometersPerLiter: fuelKilometersPerLiter) {
                        Text(String(format: "Combustível estimado: R$ %.3f/km", cost))
                    } else {
                        Text("Informe o preço do combustível e o consumo real. Sem isso, o Radar não recomenda PEGAR.")
                            .foregroundStyle(.red).font(.caption)
                    }
                    Text("Se o consumo varia de 9 a 11 km/l, use 9 para uma estimativa conservadora. Ao trocar de combustível, atualize preço e consumo.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("Meta por hora após combustível (R$)")
                        Spacer()
                        TextField("Defina sua meta", value: $targetNetPerHour, format: .number.precision(.fractionLength(0)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 125)
                    }
                    Text("Não existe valor mínimo fixo por corrida. A mesma meta líquida por hora após combustível vale para corridas curtas e longas, contando busca + viagem e espera estimada quando houver histórico.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

                if !RadarEnvironment.sharedContainerAvailable {
                    Text("Permissão de compartilhamento ausente. A leitura não pode operar nesta instalação.")
                        .foregroundStyle(.red).font(.footnote)
                }
                NavigationLink {
                    RadarWeeklyPlanView()
                } label: {
                    Label("Minha semana: aluguel, Passe e 80 corridas", systemImage: "chart.bar")
                }.buttonStyle(.borderedProminent)
                Text("Teste real: análise após combustível")
                    .font(.headline)
                Text("Aluguel e Passe entram no alvo por hora quando configurados no planejamento semanal. O saldo da carteira permanece separado e não é tratado automaticamente como lucro ou aluguel.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Transmissão de tela").font(.headline)
                BroadcastPicker()
                    .frame(width: 60, height: 60)
                    .disabled(!RadarEnvironment.sharedContainerAvailable)

                Text("Inicie a transmissão, selecione Radar Leitura e volte para a Uber. O iPhone mantém o indicador de transmissão visível.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Label(notificationStatus, systemImage: "bell")
                    .font(.footnote)
                VStack(alignment: .leading, spacing: 8) {
                    Label("CarPlay — preparação", systemImage: "car")
                        .font(.headline)
                    Text(carPlayStatus).font(.footnote)
                    Text("Mantenha a Uber aberta no iPhone e Radar Leitura ativo. O Radar não captura a tela da central do carro.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Para conferir o aviso, conecte o CarPlay e use o teste de banner com o carro parado. A preparação não garante exibição na central.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

                Label("O processamento OCR é local. A tela não é enviada para um servidor.", systemImage: "lock.shield")
                    .font(.footnote)
                    .padding()
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

                if let record = reading?.decisionRecord {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(record.isRecent(at: clock) ? record.title : "Última decisão • histórico")
                            .font(.title2.bold())
                        if !record.isRecent(at: clock) { Text(record.title).font(.headline) }
                        Text(record.summary)
                        Text(record.detail).font(.subheadline)
                        Text(record.noticeMessage ?? "Preparando aviso desta oferta").font(.caption)
                        Text("Confirmada há \(Int(max(0, clock.timeIntervalSince(record.firstConfirmedAt)))) s; não confirma disponibilidade nem corrida realizada.")
                            .font(.caption)
                    }
                    .padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background((record.accepted ? Color.green : Color.red).opacity(0.22),
                                in: RoundedRectangle(cornerRadius: 12))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Atividade da leitura").font(.headline)
                    if let reading {
                        Text(reading.activity(at: clock)).font(.subheadline.bold())
                        Text("Quadros recebidos para análise: \(reading.frames)").font(.caption)
                        Text(reading.readStatus).font(.caption)
                        if let runtime = reading.runtime {
                            Text("Estado térmico do iPhone: " + runtime.thermal).font(.subheadline.bold())
                            Text("Estado informado pelo iOS; não é uma medição em graus.").font(.caption2)
                            Text("OCR rápido: \(runtime.fastReads) • preciso: \(runtime.accurateReads) • quadros iguais poupados: \(runtime.skippedFrames)")
                                .font(.caption)
                            DisclosureGroup("Diagnóstico recente dos avisos") {
                                ForEach(Array(runtime.events.suffix(12).reversed().enumerated()), id: \.offset) { _, event in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(event.date.formatted(date: .omitted, time: .standard) + " • " + event.stage)
                                            .font(.caption.bold())
                                        Text(event.message).font(.caption)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                                }
                            }
                        }
                        if let financeStatus = reading.financeReadStatus {
                            Text(financeStatus).font(.caption)
                        }
                        if reading.lastProcessedAt != nil {
                            Text(String(format: "Último OCR e decisão: %.2f s", reading.processingSeconds)).font(.caption)
                        }
                        if reading.decisionRecord == nil {
                            Text("Nenhum aviso vinculado a uma oferta nesta sessão").font(.caption)
                        }
                        if let attempt = reading.attemptStatus {
                            Divider()
                            Text("Última tentativa de leitura de oferta").font(.subheadline.bold())
                            Text(attempt).font(.caption)
                            if let date = reading.attemptAt {
                                Text("Tentativa há \(Int(max(0, clock.timeIntervalSince(date)))) s").font(.caption)
                            }
                            if let summary = reading.fullReadSummary { Text("Tela: " + summary).font(.caption) }
                            if let summary = reading.cardReadSummary { Text("Cartão: " + summary).font(.caption) }
                        }
                        if !reading.offerSummary.isEmpty {
                            Text("Última oferta confirmada").font(.caption)
                            Text(reading.offerSummary).font(.headline)
                            if let date = reading.offerAt {
                                Text("Confirmada há \(Int(max(0, clock.timeIntervalSince(date)))) s; não é saldo nem oferta ativa.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text("Inicie Radar Leitura pela Central de Controle.").font(.caption)
                    }
                    Text("Versão de teste: " + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")).font(.caption)
                }.padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                Button("Abrir ajustes de notificações") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }.buttonStyle(.bordered)
                Button("Testar banner em 3 segundos") {
                    Task { await testBanner() }
                }.buttonStyle(.borderedProminent)
                Text("Teste apenas do aviso; não representa uma corrida. Após tocar, abra Fotos para observar o banner fora do Radar.")
                    .font(.caption).foregroundStyle(.secondary)
                if !testStatus.isEmpty { Text(testStatus).font(.caption) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Aprendizado de ofertas").font(.headline)
                    Text("\(observedOfferCount) ofertas legíveis no histórico local")
                    if targetNetPerHour > 0 {
                        Text(String(format: "Filtro: R$ %.2f/min após combustível", targetNetPerHour / 60))
                    }
                    Text("A meta configurada não sobe pelo histórico de ofertas. Corridas curtas e longas usam o mesmo retorno por minuto após combustível. O histórico não confirma corridas realizadas nem ganhos.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                Text("Tempo total de entrega do aviso ainda precisa ser medido. A leitura financeira automática inicial depende das telas reconhecidas e visíveis; não há conexão direta com a conta Uber.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            }
            .navigationTitle("Configurações e diagnóstico")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await refreshNotificationStatus()
                while !Task.isCancelled {
                    clock = Date()
                    reading = RadarEnvironment.readingStore?.load()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
    }

    @MainActor
    private func testBanner() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized else {
            testStatus = "Autorize notificações nos Ajustes para testar o banner."
            return
        }
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = RadarNotifications.testCategory
        content.title = "RADAR • TESTE DE AVISO"
        content.body = "Teste de apresentação. Não é recomendação de corrida."
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: "radar-banner-test", content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)))
            testStatus = "Teste agendado. Abra Fotos e observe por alguns segundos."
        } catch {
            testStatus = "Não consegui agendar o teste: " + error.localizedDescription
        }
    }

    @MainActor
    private func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.carPlaySetting {
        case .enabled: carPlayStatus = RadarCarPlayAvailability.enabled.message
        case .disabled: carPlayStatus = RadarCarPlayAvailability.disabled.message
        case .notSupported: carPlayStatus = RadarCarPlayAvailability.unsupported.message
        @unknown default: carPlayStatus = RadarCarPlayAvailability.unsupported.message
        }
        if settings.authorizationStatus == .authorized {
            notificationStatus = settings.alertSetting == .enabled
                ? "Notificações autorizadas; alertas permitidos"
                : "Notificações autorizadas, mas alertas desativados nos Ajustes"
        } else {
            notificationStatus = "Notificações ainda não autorizadas para alertas"
        }
    }
}

struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        // Discover the actual signed extension ID instead of assuming the original ID.
        if let plugins = Bundle.main.builtInPlugInsURL,
           let urls = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) {
            picker.preferredExtension = urls.compactMap { Bundle(url: $0) }.first {
                ($0.infoDictionary?["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String == "com.apple.broadcast-services-upload"
            }?.bundleIdentifier
        }
        picker.showsMicrophoneButton = false
        picker.tintColor = .systemGreen
        picker.overrideUserInterfaceStyle = .dark
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
