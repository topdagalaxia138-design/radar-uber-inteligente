import SwiftUI
import UIKit

private enum RadarPalette {
    static let ink = Color(red: 0.08, green: 0.14, blue: 0.20)
    static let green = Color(red: 0.03, green: 0.47, blue: 0.30)
    static let canvas = Color(red: 0.95, green: 0.96, blue: 0.97)
    static let gold = Color(red: 0.67, green: 0.39, blue: 0.03)
}

private enum RadarPanel: String, Identifiable {
    case wallet, cash, digital, earnings, fuel, goal, reading, notifications
    var id: String { rawValue }
    var title: String {
        switch self {
        case .wallet: return "Carteira Uber"
        case .cash: return "Dinheiro recebido"
        case .digital: return "Pagamentos pela Uber"
        case .earnings: return "Resultado semanal"
        case .fuel: return "Combustível"
        case .goal: return "Meta de 80 viagens"
        case .reading: return "Radar Leitura"
        case .notifications: return "Avisos no iPhone"
        }
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("fuelPricePerLiter", store: RadarEnvironment.sharedDefaults) private var price = 0.0
    @AppStorage("fuelKilometersPerLiter", store: RadarEnvironment.sharedDefaults) private var consumption = 9.0
    @AppStorage("targetNetPerHour", store: RadarEnvironment.sharedDefaults) private var target = 40.0
    @AppStorage("vehicleOwnership", store: RadarEnvironment.sharedDefaults) private var ownership = RadarVehicleOwnership.rented.rawValue
    @AppStorage("weeklyRentalPlan", store: RadarEnvironment.sharedDefaults) private var rental = 832.22
    @AppStorage("monthlyVehicleBudget", store: RadarEnvironment.sharedDefaults) private var vehicleBudget = 0.0
    @State private var selectedTab = 0
    @State private var panel: RadarPanel?
    @State private var finance = RadarFinanceState()
    @State private var payments = RadarPaymentState()
    @State private var reading: RadarReadingSnapshot?
    @State private var clock = Date()
    @State private var strategySnapshot: RadarStrategySnapshot?
    @State private var strategyUpdatedAt = Date.distantPast

    private var active: Bool { reading?.activity(at: clock) == "Recebendo imagens da tela" }
    private var cost: Double? { RadarFuelCost.perKilometer(pricePerLiter: price, kilometersPerLiter: consumption) }
    private var trips: RadarFinanceObservation? { finance.latest(.weeklyTrips, now: clock) }
    private var tripProgress: RadarTripProgress { RadarTripProgress(finance: finance, payments: payments, now: clock) }
    private var wallet: RadarFinanceObservation? { finance.latest(.walletBalance, now: clock) }
    private var automaticPayout: RadarFinanceObservation? {
        guard let observation = finance.latest(.walletRepaysAutomatically, now: clock),
              observation.value == 1,
              observation.observedAt > (wallet?.observedAt ?? .distantPast) else { return nil }
        return observation
    }
    private var version: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                home
                    .toolbar(.hidden, for: .navigationBar)
            }.tabItem { Label("Início", systemImage: "house.fill") }.tag(0)
            NavigationStack { RadarWeeklyPlanView() }
                .tabItem { Label("Semana", systemImage: "chart.bar.fill") }.tag(1)
            NavigationStack { offerSettings }
                .tabItem { Label("Ofertas", systemImage: "slider.horizontal.3") }.tag(2)
            RadarDetailsView()
                .tabItem { Label("Ajustes", systemImage: "gearshape.fill") }.tag(3)
        }
        .tint(RadarPalette.green)
        .preferredColorScheme(.light)
        .sheet(item: $panel) { destination in
            NavigationStack {
                panelContents(destination)
                    .navigationTitle(destination.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { panel = nil } } }
            }.tint(RadarPalette.green).preferredColorScheme(.light)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            // Initial values confirmed for this installation; existing saved settings win.
            RadarLocationTracker.shared.start()
            if price <= 0 { price = 4.20 }
            if consumption <= 0 { consumption = 9 }
            if !target.isFinite || target <= 0 { target = 40 }
            while !Task.isCancelled {
                clock = Date()
                finance = RadarEnvironment.financeStore?.load() ?? RadarFinanceState()
                payments = RadarEnvironment.paymentStore?.load() ?? RadarPaymentState()
                reading = RadarEnvironment.readingStore?.load()
                if clock.timeIntervalSince(strategyUpdatedAt) >= 5 {
                    strategySnapshot = RadarStrategySnapshot.load(now: clock, baseHourly: target)
                    strategyUpdatedAt = clock
                    RadarCoreMLDuration.refreshInHost()
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Seu próximo passo,").font(.subheadline).foregroundStyle(.secondary)
                        Text("mais rentável.").font(.system(size: 30, weight: .bold, design: .rounded))
                    }
                    Spacer()
                    Button { panel = .notifications } label: {
                        Image(systemName: "bell.badge").font(.title3).frame(width: 46, height: 46)
                            .background(.white, in: Circle())
                    }.accessibilityLabel("Abrir avisos e notificações")
                }.foregroundStyle(RadarPalette.ink)
                HStack {
                    Label("RADAR", systemImage: "dot.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .black)).tracking(2)
                    Spacer()
                    Text("VERSÃO " + version).font(.system(size: 10, weight: .semibold, design: .monospaced))
                }.foregroundStyle(RadarPalette.green)

                weekHero
                vehicleCard
                monitorCard
                if reading?.decisionRecord != nil { lastDecision }
                HStack {
                    Text("Seu dinheiro").font(.title3.bold())
                    Spacer()
                    Button("Ver semana →") { selectedTab = 1 }.font(.subheadline.bold())
                }
                financeGrid
                strategyCard
                NavigationLink { RadarOperationsView() } label: {
                    Label("Jornada, combustível e conciliação →", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18).cardSurface()
                }
                NavigationLink { RadarExpansionView() } label: {
                    Label("99, inDrive, mapas e manutenção", systemImage: "map").font(.subheadline.bold())
                        .frame(maxWidth: .infinity, alignment: .leading).padding(18).cardSurface()
                }
                criteriaCard
                Text("Valores lidos na Uber. Não há conexão direta com sua conta.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }.padding(20)
        }.background(RadarPalette.canvas.ignoresSafeArea())
    }

    private var vehicleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Seu veículo", systemImage: "car.side.fill").font(.headline)
                Spacer()
                Picker("Seu veículo", selection: $ownership) {
                    ForEach(RadarVehicleOwnership.allCases, id: \.rawValue) { item in
                        Text(item.label).tag(item.rawValue)
                    }
                }.labelsHidden().pickerStyle(.menu)
            }
            HStack {
                Text(ownership == RadarVehicleOwnership.rented.rawValue ? "Aluguel semanal previsto" : "Custos fixos mensais")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text((ownership == RadarVehicleOwnership.rented.rawValue ? rental : vehicleBudget).formatted(.currency(code: "BRL"))).font(.subheadline.bold())
            }
            Button("Ajustar custos e planejamento") { selectedTab = 1 }
                .font(.caption.bold()).foregroundStyle(RadarPalette.green)
        }.padding(18).cardSurface()
    }

    private var strategyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("ESTRATÉGIA RADAR", systemImage: "chart.line.uptrend.xyaxis")
                .font(.headline).foregroundStyle(RadarPalette.green)
            if let snapshot = strategySnapshot {
                Text(snapshot.advice.action.rawValue).font(.headline)
                Text(snapshot.advice.detail).font(.caption)
                if let pace = snapshot.pace {
                    Text("Referência por hora após combustível: " + pace.recommendedHourly.formatted(.currency(code: "BRL"))).font(.caption)
                    if let remaining = pace.remainingBudget {
                        Text("Falta para o orçamento semanal: " + remaining.formatted(.currency(code: "BRL"))).font(.caption)
                    }
                }
                Divider()
            }
            if let cycle = RadarPassStrategy.activeCycle(movements: finance.movements ?? [], receipts: payments.receipts, now: clock) {
                Text("Passe • ciclo de 24 horas").font(.headline)
                Text("Vence: " + cycle.expiresAt.formatted(date: .abbreviated, time: .shortened))
                Text("Custo: " + cycle.cost.formatted(.currency(code: "BRL")))
                ProgressView(value: min(cycle.confirmedEarnings, cycle.cost), total: cycle.cost)
                Text("Ganhos identificados: " + cycle.confirmedEarnings.formatted(.currency(code: "BRL")))
                Text("Falta recuperar pelos ganhos identificados: " + cycle.remainingToRecover.formatted(.currency(code: "BRL")))
                    .font(.caption)
                Text("Registro parcial; não representa saldo da carteira.").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Passe ativo não confirmado pela leitura da carteira.").font(.caption)
            }
            Divider()
            Text("Rentabilidade por cidade de destino").font(.headline)
            if let data = RadarEnvironment.sharedDefaults?.data(forKey: "observedRateHistory"),
               let history = try? JSONDecoder().decode(RadarAdaptiveHistory.self, from: data) {
                let windows = history.regionalWindows(now: clock)
                if windows.isEmpty {
                    Text("Aprendendo com as ofertas; aguardando amostras suficientes.").font(.caption)
                }
                ForEach(Array(windows.prefix(5).enumerated()), id: \.offset) { item in
                    let window = item.element
                    VStack(alignment: .leading, spacing: 3) {
                        Text(window.city + " • " + String(format: "%02d:00", window.hour)).font(.subheadline.bold())
                        Text("Dia: " + Calendar.current.weekdaySymbols[window.weekday - 1] + " • " + String(window.count) + " ofertas").font(.caption)
                        Text(window.medianEstimatedNetPerHour.formatted(.currency(code: "BRL")) + "/h estimados após combustível").font(.caption)
                    }
                }
            } else {
                Text("Aguardando histórico de ofertas.").font(.caption)
            }
            Text("Ofertas observadas não comprovam demanda, lucro real ou retorno com passageiro.").font(.caption2).foregroundStyle(.secondary)
            if let cost {
                let results = RadarRealizedStrategy.cityResults(receipts: payments.receipts, fuelPerKm: cost, now: clock).filter { $0.count >= 3 }
                if !results.isEmpty {
                    Divider()
                    Text("Resultados de corridas por destino").font(.headline)
                    ForEach(Array(results.prefix(5)), id: \.city) { result in
                        Text(result.city + " • " + String(result.count) + " corridas • " + result.estimatedNetPerHour.formatted(.currency(code: "BRL")) + "/h").font(.caption)
                    }
                    Text("Ganhos exibidos menos combustível estimado; não inclui espera entre corridas nem custos fixos.").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).cardSurface()
    }

    @ViewBuilder private var tripTrackingCard: some View {
        if let receipt = payments.receipts.first(where: { $0.id == payments.currentID }) {
            NavigationLink { RadarOperationsView() } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label("ACOMPANHAMENTO DA CORRIDA", systemImage: "car.side.fill")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(RadarPalette.green)
                    Text(receipt.phase?.label ?? "Etapa capturada").font(.headline)
                    Text(receipt.status == .received ? "Recebimento confirmado e separado no painel" : receipt.missingEvidence ?? "Aguardando as próximas etapas na Uber")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Última etapa: " + receipt.updatedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(18).cardSurface()
            }.buttonStyle(.plain).foregroundStyle(RadarPalette.ink)
        }
    }

    private var weekHero: some View {
        Button { panel = .wallet } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("SUA CARTEIRA UBER", systemImage: "wallet.pass.fill")
                        .font(.system(size: 11, weight: .bold)).tracking(1)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }.foregroundStyle(.white.opacity(0.8))
                if let payout = automaticPayout {
                    Text("Repasse automático ativo").font(.subheadline)
                    Text("Sem dívida indicada").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Saldo exato e aluguel: não exibidos pela Uber.").font(.caption)
                    if stale(payout) {
                        Label("DESATUALIZADO • última leitura", systemImage: "clock.badge.exclamationmark")
                            .font(.caption.bold()).foregroundStyle(Color.yellow)
                    }
                    Text(payout.observedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                } else if let wallet {
                    Text(stale(wallet) ? "Saldo atual não confirmado" : (wallet.value < 0 ? "Saldo negativo da carteira" : "Saldo exibido"))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    Text(wallet.value, format: .currency(code: "BRL"))
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                    if stale(wallet) {
                        Label("VALOR HISTÓRICO • não confirma dívida atual", systemImage: "clock.badge.exclamationmark")
                            .font(.caption.bold()).foregroundStyle(Color.yellow)
                    }
                    Text(wallet.observedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.white.opacity(0.8))
                } else {
                    Text("Abra o saldo na Uber").font(.title2.bold())
                    Text("Aguardando a primeira leitura confirmada.").font(.caption).foregroundStyle(.white.opacity(0.8))
                }
                Divider().overlay(.white.opacity(0.3))
                HStack {
                    Image(systemName: "flag.checkered")
                    Text(tripProgress.label)
                        .font(.subheadline.bold())
                    Spacer()
                    Text("Detalhes ›").font(.caption.bold())
                }
                HStack {
                    Text("Meta semanal • 80 corridas").font(.caption.bold())
                    Spacer()
                    if let total = tripProgress.total {
                        Text("\(Int(Double(min(max(total, 0), 80)) / 80 * 100))%").font(.caption.bold())
                    }
                }
                if let total = tripProgress.total {
                    ProgressView(value: Double(min(max(total, 0), 80)), total: 80).tint(.white)
                    Text("Faltam \(tripProgress.remaining ?? 80) corridas").font(.caption.bold())
                } else {
                    Capsule().fill(Color.white.opacity(0.25)).frame(height: 6)
                    Text("Abra Ganhos da semana na Uber com Radar Leitura ativo.")
                        .font(.caption).foregroundStyle(.white.opacity(0.85))
                }
                Text("Inclui lançamentos da carteira. Não some o aluguel novamente.")
                    .font(.caption2).foregroundStyle(.white.opacity(0.8))
            }.padding(22).foregroundStyle(.white)
                .background(LinearGradient(colors: [RadarPalette.green, Color(red: 0.025, green: 0.27, blue: 0.23)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 24))
        }.buttonStyle(.plain)
    }

    private var monitorCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "trafficlight.fill").font(.title2)
                    .foregroundStyle(active ? RadarPalette.green : RadarPalette.gold)
                    .frame(width: 48, height: 48)
                    .background((active ? RadarPalette.green : RadarPalette.gold).opacity(0.09),
                                in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Radar de ofertas").font(.headline)
                    Text(active ? "Avaliando a tela do iPhone" : (reading?.activity(at: clock) ?? "Monitoramento parado"))
                        .font(.caption).foregroundStyle(active ? RadarPalette.green : RadarPalette.gold)
                }
                Spacer(minLength: 8)
                BroadcastPicker().frame(width: 60, height: 60)
                    .background(RadarPalette.green.opacity(0.06), in: Circle())
                    .disabled(!RadarEnvironment.sharedContainerAvailable)
                    .accessibilityLabel("Iniciar ou encerrar transmissão Radar Leitura")
            }
            Text(active ? "Mantenha a oferta visível na Uber. O aviso chega pelo iPhone."
                 : "Use o botão ao lado para iniciar a transmissão Radar Leitura.")
                .font(.subheadline).foregroundStyle(.secondary)
            if let thermal = reading?.runtime?.thermal, thermal != "Normal" {
                Label(thermal, systemImage: "thermometer.medium")
                    .font(.caption.bold()).foregroundStyle(RadarPalette.gold)
            }
            HStack {
                Label("UBER", systemImage: "car.fill").font(.caption.bold())
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RadarPalette.canvas, in: Capsule())
                Spacer()
                Button("Como ativar ›") { panel = .reading }.font(.caption.bold())
                Button { selectedTab = 2 } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Ajustar critério das ofertas")
            }
        }.padding(18).cardSurface()
    }

    private var financeGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            moneyTile(.cash, title: "Dinheiro hoje", icon: "banknote.fill", metric: .cashReceived, empty: "Não confirmado")
            moneyTile(.digital, title: "Pela Uber hoje", icon: "creditcard.fill", metric: .digitalEarnings, empty: "Ainda não lido")
            moneyTile(.earnings, title: "Resultado semanal", icon: "chart.bar.fill", metric: .weeklyEarnings, empty: "Ainda não lido")
            Button { panel = .fuel } label: {
                VStack(alignment: .leading, spacing: 10) {
                    tileHeader("Combustível", icon: "fuelpump.fill")
                    Text(cost.map { String(format: "R$ %.3f/km", $0) } ?? "Configurar")
                        .font(.headline).monospacedDigit()
                    if let today = strategySnapshot?.today {
                        if let fuel = today.fuelConsumedCost {
                            Text("Hoje: " + fuel.formatted(.currency(code: "BRL")))
                                .font(.caption.bold())
                        }
                        if let km = today.kilometers {
                            Text(String(format: "GPS: %.1f km", km)).font(.caption2)
                        }
                        Text("Semana: " + (strategySnapshot?.week.fuelConsumedCost.map { $0.formatted(.currency(code: "BRL")) } ?? "Sem dados"))
                            .font(.caption2).foregroundStyle(.secondary)
                        if !today.completeCoverage {
                            Text("Consumo estimado • cobertura parcial").font(.caption2).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Aguardando dados da jornada").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text("AJUSTAR ›").font(.system(size: 10, weight: .bold)).foregroundStyle(RadarPalette.green)
                }.frame(maxWidth: .infinity, minHeight: 142, alignment: .leading).padding(16).cardSurface()
            }.buttonStyle(.plain)
        }
    }

    private func moneyTile(_ route: RadarPanel, title: String, icon: String,
                           metric: RadarFinanceMetric, empty: String) -> some View {
        let observation = finance.latest(metric, now: clock)
        let paymentValue = route == .cash ? payments.receivedToday(.cash, now: clock) : digitalToday
        let paymentCard = route == .cash || route == .digital
        let amount = paymentCard ? paymentValue : observation?.value
        return Button { panel = route } label: {
            VStack(alignment: .leading, spacing: 10) {
                tileHeader(title, icon: icon)
                if let amount {
                    Text(amount, format: .currency(code: "BRL"))
                        .font(.headline).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                        .foregroundStyle(route == .earnings ? (amount < 0 ? Color.red : RadarPalette.green) : RadarPalette.ink)
                    Text(paymentCard ? "Confirmações capturadas • parcial" : (observation.map { stale($0) } == true ? "Última leitura • desatualizado" : "Valor lido na tela"))
                        .font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text(empty).font(.subheadline.bold())
                    Text("Abra para entender").font(.caption2).foregroundStyle(.secondary)
                }
                Text("VER DETALHES ›").font(.system(size: 10, weight: .bold)).foregroundStyle(RadarPalette.green)
            }.frame(maxWidth: .infinity, minHeight: 142, alignment: .leading).padding(16).cardSurface()
        }.buttonStyle(.plain).foregroundStyle(RadarPalette.ink)
    }

    private func tileHeader(_ title: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Image(systemName: icon).foregroundStyle(RadarPalette.green)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var criteriaCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Suas faixas", systemImage: "slider.horizontal.3").font(.headline)
                Spacer()
                Button("Ajustar ›") { selectedTab = 2 }.font(.caption.bold())
            }
            HStack(spacing: 12) {
                rateBlock("APROVAR", value: target > 0 ? String(format: "≥ R$ %.2f/min", target / 60) : "Definir meta", color: RadarPalette.green)
                rateBlock("ATENÇÃO", value: target > 0 ? String(format: "≥ R$ %.2f/min", target * 0.9 / 60) : "Definir meta", color: RadarPalette.gold)
                rateBlock("RETORNO BAIXO", value: target > 0 ? String(format: "< R$ %.2f/min", target * 0.9 / 60) : "Sem avaliação", color: .red)
            }
            Divider()
            HStack {
                Text("Combustível por km").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(cost.map { String(format: "R$ %.3f  ✎", $0) } ?? "Configurar  ✎") { panel = .fuel }
                    .font(.subheadline.bold())
            }
            Text("Busca + viagem, após combustível. O critério é igual para corridas curtas e longas.")
                .font(.caption).foregroundStyle(.secondary)
            Button { panel = .goal } label: {
                HStack {
                    Label("Objetivo de 80 viagens", systemImage: "flag.checkered")
                    Spacer()
                    Text(tripProgress.label + " ›")
                }.font(.subheadline.bold())
            }
        }.padding(18).cardSurface()
    }

    private func rateBlock(_ label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.system(size: 9, weight: .bold)).foregroundStyle(color)
            Text(value).font(.caption.bold()).minimumScaleFactor(0.7).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var lastDecision: some View {
        if let record = reading?.decisionRecord {
            Button { selectedTab = 3 } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("ÚLTIMA ANÁLISE • HISTÓRICO").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    Text(record.title).font(.headline)
                    Text(record.summary).font(.subheadline).monospacedDigit()
                    Text(record.detail).font(.caption).foregroundStyle(.secondary)
                    Text("Não confirma disponibilidade, aceite nem corrida realizada.").font(.caption2).foregroundStyle(.secondary)
                }.padding(18).cardSurface()
            }.buttonStyle(.plain).foregroundStyle(RadarPalette.ink)
        }
    }

    private var offerSettings: some View {
        Form {
            Section("Decisão rápida") {
                LabeledContent("Meta após combustível") {
                    TextField("R$/h", value: $target, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                }
                Text(target > 0 ? String(format: "Equivale a R$ %.2f/min após combustível.", target / 60)
                     : "Defina uma meta positiva para liberar avaliação.")
                Text("Verde: atinge a meta. Amarelo: até 10% abaixo. Vermelho: abaixo dessa faixa ou combustível maior que a oferta.")
                Text("Não há piso de R$ 25. Corridas curtas e longas usam a mesma meta.")
            }
            Section("Combustível usado na análise") {
                fuelFields
            }
            Section("Limites atuais") {
                Text("A análise inclui busca e viagem. Ainda não inclui integralmente espera, aluguel, Passe, deslocamentos sem passageiro ou conciliação do caixa.")
                Text("Não é garantia de lucro nem de disponibilidade da oferta. Sem aviso não significa aprovação.")
            }
            Section {
                Button("Como iniciar a leitura") { panel = .reading }
                Button("Avisos e notificações") { panel = .notifications }
            }
        }.navigationTitle("Ofertas").navigationBarTitleDisplayMode(.large)
    }

    @ViewBuilder private var fuelFields: some View {
        LabeledContent("Preço por litro") {
            TextField("R$/l", value: $price, format: .number.precision(.fractionLength(2)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
        }
        LabeledContent("Consumo real") {
            TextField("km/l", value: $consumption, format: .number.precision(.fractionLength(1)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
        }
        if let cost {
            LabeledContent("Custo estimado por km", value: String(format: "R$ %.3f", cost))
        } else {
            Text("Valores inválidos: recomendações ficam indisponíveis.").foregroundStyle(.red)
        }
        Text("Dados guardados no aparelho. Atualize apenas quando preço ou consumo mudarem. Abastecimentos atualizam o preço de referência; o GPS estima o consumo. O valor abastecido não é descontado novamente do resultado por consumo.")
            .font(.caption)
    }

    @ViewBuilder private func panelContents(_ route: RadarPanel) -> some View {
        Form {
            switch route {
            case .fuel:
                RadarFuelPurchaseSection()
                Section("Cálculo automático") { fuelFields }
            case .reading:
                Section("Iniciar a transmissão") {
                    Text("1. Toque no botão abaixo e selecione Radar Leitura.")
                    BroadcastPicker().frame(width: 60, height: 60)
                    Text("2. Inicie a transmissão e abra a Uber no iPhone.")
                    Text("3. Aguarde o estado de leitura ativa. A transmissão não captura a tela do CarPlay.")
                    Text("Se o seletor não abrir: na Central de Controle, mantenha pressionado o botão de gravação e escolha Radar Leitura.")
                }
                Section("Estado atual") {
                    Text(reading?.activity(at: clock) ?? "Nenhuma transmissão iniciada")
                }
            case .notifications:
                Section("Apresentação dos avisos") {
                    Text("Confira permissão de alertas, banners e entrega imediata nos ajustes do iPhone.")
                    Button("Abrir ajustes de notificações") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    Button("Abrir teste de aviso e diagnóstico") { panel = nil; selectedTab = 3 }
                    Text("CarPlay continua indisponível nesta instalação.")
                }
            case .goal:
                Section("Viagens lidas nesta semana") {
                    Text(tripProgress.label)
                    if let total = tripProgress.total {
                        ProgressView(value: Double(min(max(total, 0), 80)), total: 80)
                        Text("Faltam \(tripProgress.remaining ?? 80)")
                    }
                    if let trips { observationDate(trips) }
                    Text("Conclusões após a última leitura complementam o número da Uber provisoriamente. Sem uma base oficial, mostramos somente a captura parcial; uma nova leitura oficial substitui a estimativa anterior.").font(.caption)
                    Text("Ofertas analisadas não contam como viagens concluídas. A contagem não comprova elegibilidade ao benefício da locadora.")
                }
            case .cash, .digital:
                Section("Recebimentos confirmados hoje • parcial") {
                    let total = route == .cash ? payments.receivedToday(.cash, now: clock) : digitalToday
                    if let total {
                        Text(total, format: .currency(code: "BRL")).font(.largeTitle.bold())
                    } else {
                        Text("Nenhum recebimento confirmado capturado. Isso não significa que você recebeu zero.")
                    }
                    Text("Somente sequências legíveis de cobrança, confirmação e encerramento. Etapas perdidas ou ambíguas ficam pendentes; o histórico anterior não é reconstruído.")
                    Text(route == .cash ? "Dinheiro informado como recebido por você. Abastecimentos ainda não são descontados deste total."
                         : "Pix da Uber e pagamento no app confirmados na tela. Este total não é o abatimento exato da carteira.")
                }
                Section("Recebimentos") {
                    let items = payments.receipts.filter { $0.status == .received && (route == .cash ? $0.method == .cash : $0.method == .uberPix || $0.method == .uberApp) }.sorted { $0.startedAt > $1.startedAt }
                    if items.isEmpty { Text("Aguardando uma sequência de pagamento.") }
                    ForEach(items.prefix(20)) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.status == .received ? "Recebimento confirmado" : item.status == .unpaid ? "Não pagamento identificado" : "Recebimento pendente")
                                .font(.headline)
                            Text(item.method == .cash ? "Dinheiro em espécie" : item.method == .uberPix ? "Pix QR Code da Uber" : item.method == .uberApp ? "Cartão pelo aplicativo Uber" : "Forma não confirmada")
                            if let amount = item.amount { Text(amount, format: .currency(code: "BRL")) }
                            Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                        }
                    }
                }
            case .wallet, .earnings:
                let metric: RadarFinanceMetric = route == .wallet ? .walletBalance : route == .cash ? .cashReceived
                    : route == .digital ? .digitalEarnings : .weeklyEarnings
                Section("Último valor observado") {
                    if let observation = finance.latest(metric, now: clock) {
                        Text(observation.value, format: .currency(code: "BRL")).font(.largeTitle.bold())
                        observationDate(observation)
                        if stale(observation) { Label("Desatualizado: abra a tela correspondente na Uber.", systemImage: "clock") }
                    } else { Text("Nenhum valor confirmado para este campo.") }
                }
                Section("Como interpretar") {
                    if route == .wallet {
                        Text("É o saldo da carteira, incluindo seus lançamentos. Não some o aluguel novamente. O Radar precisa ver uma nova tela de saldo para atualizar.")
                    } else if route == .cash {
                        Text("O acompanhamento de Recolher pagamento → Dinheiro → Pagamento recolhido ainda não foi implementado. Viagem marcada como dinheiro ou diferença entre saldos não comprova quanto recebeu.")
                    } else if route == .digital {
                        Text("Pagamento no app e Pix pelo QR Code da Uber entram na carteira dela. Não representam dinheiro disponível nas suas mãos.")
                    } else {
                        Text("Resultado exibido em Ganhos, que pode incluir aluguel e ajustes. Não é lucro após combustível. Confira o período e os lançamentos em Minha semana.")
                    }
                }
                Section {
                    Button("Abrir Minha semana") { panel = nil; selectedTab = 1 }
                    Button("Como atualizar pela leitura") { panel = .reading }
                }
            }
        }
    }

    private var digitalToday: Double? {
        let pix = payments.receivedToday(.uberPix, now: clock)
        let app = payments.receivedToday(.uberApp, now: clock)
        return pix == nil && app == nil ? nil : (pix ?? 0) + (app ?? 0)
    }

    private func stale(_ observation: RadarFinanceObservation) -> Bool {
        clock.timeIntervalSince(observation.observedAt) > 15 * 60
    }

    private func observationDate(_ observation: RadarFinanceObservation) -> some View {
        Text("Lido em " + observation.observedAt.formatted(date: .abbreviated, time: .shortened)
             + " • " + observation.screen).font(.caption).foregroundStyle(.secondary)
    }
}

private struct RadarCardSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.black.opacity(0.045), lineWidth: 1))
            .shadow(color: .black.opacity(0.025), radius: 12, y: 5)
    }
}
private extension View {
    func cardSurface() -> some View { modifier(RadarCardSurface()) }
}



