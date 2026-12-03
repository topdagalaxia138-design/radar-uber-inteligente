import SwiftUI
import CoreLocation

struct RadarExpansionView: View {
    @State private var address = ""
    @State private var panorama: URL?
    @State private var mapMessage = ""
    @State private var loading = false
    @Environment(\.openURL) private var openURL
    @State private var now = Date()
    @State private var uber = RadarPaymentState()
    @State private var external: [RadarPlatform: RadarPaymentState] = [:]
    @AppStorage("maintenanceOdometer", store: RadarEnvironment.sharedDefaults) private var odometer = 0.0
    @AppStorage("maintenanceNextKm", store: RadarEnvironment.sharedDefaults) private var nextKm = 0.0

    var body: some View {
        Form {
            Section("Ganhos identificados por aplicativo • hoje") {
                ForEach(RadarPlatform.allCases, id: \.rawValue) { platform in
                    let state = platform == .uber ? uber : external[platform] ?? .init()
                    let amount = RadarExternalSummary.earnings(state, now: now)
                    LabeledContent(platform.rawValue, value: amount.map { $0.formatted(.currency(code: "BRL")) } ?? "Sem confirmação")
                }
                let totals = RadarPlatform.allCases.compactMap { RadarExternalSummary.earnings($0 == .uber ? uber : external[$0] ?? .init(), now: now) }
                LabeledContent("Total parcial", value: totals.isEmpty ? "Sem confirmação" : totals.reduce(0,+).formatted(.currency(code: "BRL")))
                Text("Não representa lucro líquido ou cobertura completa. 99 e inDrive não contam para aluguel ou meta de 80 da Uber.").font(.caption)
            }
            Section("Destino • Street View") {
                TextField("Endereço completo", text: $address)
                Button("Localizar panorama") {
                    let query = address.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !query.isEmpty, !loading else { return }
                    loading = true; panorama = nil; mapMessage = ""
                    Task { @MainActor in
                        defer { loading = false }
                        do {
                            let marks = try await CLGeocoder().geocodeAddressString(query)
                            guard marks.count == 1, let location = marks.first?.location else {
                                mapMessage = "Endereço ambíguo ou não localizado."; return
                            }
                            panorama = RadarDestinationMaps.streetView(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
                            mapMessage = "Localização aproximada; disponibilidade do panorama depende do Google."
                        } catch { mapMessage = "Não foi possível localizar o endereço." }
                    }
                }.disabled(loading || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let panorama { Button("Abrir Street View") { openURL(panorama) } }
                if let url = RadarDestinationMaps.streetViewSearch(address: address) {
                    Link("Pesquisar no Google Maps", destination: url)
                }
                Text(mapMessage).font(.caption)
                Text("Use somente com o veículo parado. O endereço é enviado ao serviço de mapas apenas por sua ação. Imagens podem ser antigas.").font(.caption)
            }
            Section("Manutenção preventiva") {
                TextField("Odômetro atual (km)", value: $odometer, format: .number).keyboardType(.decimalPad)
                TextField("Próxima revisão (km)", value: $nextKm, format: .number).keyboardType(.decimalPad)
                if let remaining = RadarMaintenance.remaining(current: odometer, next: nextKm) {
                    Text(remaining <= 0 ? "Revisão vencida" : String(format: "Faltam %.0f km para revisão", remaining))
                        .foregroundStyle(remaining <= 500 ? Color.orange : Color.primary)
                }
                Text("Informe os limites do fabricante ou da locadora. Não substitui inspeção do veículo.").font(.caption)
            }
        }.navigationTitle("Outros apps e mapas")
        .task {
            while !Task.isCancelled {
                now = Date()
                uber = RadarEnvironment.paymentStore?.load() ?? .init()
                for platform in RadarPlatform.allCases where platform != .uber {
                    external[platform] = RadarEnvironment.externalPaymentStore(platform)?.load()
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }
}
