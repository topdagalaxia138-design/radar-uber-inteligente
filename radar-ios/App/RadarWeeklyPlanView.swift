import SwiftUI

struct RadarWeeklyPlanView: View {
    @AppStorage("weeklyRentalPlan", store: RadarEnvironment.sharedDefaults) private var rental = 832.22
    @AppStorage("monthlyPersonalGoal", store: RadarEnvironment.sharedDefaults) private var monthlyGoal = RadarWeeklyPlan.defaultMonthlyGoal
    @AppStorage("plannedWorkDays", store: RadarEnvironment.sharedDefaults) private var days = 6
    @AppStorage("plannedHoursPerDay", store: RadarEnvironment.sharedDefaults) private var hours = 6.0

    @AppStorage("vehicleOwnership", store: RadarEnvironment.sharedDefaults) private var ownership = RadarVehicleOwnership.rented.rawValue
    @AppStorage("monthlyVehicleBudget", store: RadarEnvironment.sharedDefaults) private var vehicleBudget = 0.0
    @AppStorage("plannedWeeklyPassBudget", store: RadarEnvironment.sharedDefaults) private var passBudget = -1.0
    @AppStorage("minimumBenefitKilometers", store: RadarEnvironment.sharedDefaults) private var minimumBenefitKilometers = 1200.0
    private enum NumberField: Hashable { case rental, vehicle, goal, pass, kilometers }
    @FocusState private var editingNumber: NumberField?
    @State private var finance = RadarFinanceState()
    @State private var payments = RadarPaymentState()
    @State private var journeys = RadarJourneyState()
    @State private var distances = RadarDistanceState()
    @State private var clock = Date()
    @State private var financeStatus = "Abra uma tela de ganhos ou saldo na Uber com Radar Leitura ativo."

    private var plan: RadarWeeklyPlan {
        RadarWeeklyPlan(rental: rental, monthlyPersonalGoal: monthlyGoal,
                        workDays: days, hoursPerDay: hours, passBudget: passBudget >= 0 ? passBudget : nil,
                        ownership: RadarVehicleOwnership(rawValue: ownership), monthlyVehicleBudget: vehicleBudget)
    }
    var body: some View {
        Form {
            Section {
                NavigationLink("Jornada, combustível, histórico e conciliação") { RadarOperationsView() }
            }
            Section("Planejamento — configure uma vez") {
                Picker("Seu veículo", selection: $ownership) {
                    ForEach(RadarVehicleOwnership.allCases, id: \.rawValue) { item in
                        Text(item.label).tag(item.rawValue)
                    }
                }
                if ownership == RadarVehicleOwnership.rented.rawValue {
                HStack {
                    Text("Aluguel previsto por semana")
                    Spacer()
                    TextField("Aluguel", value: $rental, format: .number)
                        .focused($editingNumber, equals: .rental).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                }
                } else {
                    LabeledContent("Custos fixos do carro por mês") {
                        TextField("R$", value: $vehicleBudget, format: .number)
                            .focused($editingNumber, equals: .vehicle).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                    Text("Inclua os custos que você paga, como seguro e parcela. É planejamento, não uma cobrança nem lucro confirmado.").font(.caption)
                }
                if let vehicle = plan.weeklyVehicleBudget { valueRow("Custo fixo planejado por semana", vehicle) }
                HStack {
                    Text("Meta pessoal por mês")
                    Spacer()
                    TextField("900", value: $monthlyGoal, format: .number)
                        .focused($editingNumber, equals: .goal).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                }
                Text("Referência pessoal: R$ 600 a R$ 1.200 por mês. Sua meta configurada é preservada.").font(.caption)
                Stepper("Dias planejados por semana: \(days)", value: $days, in: 1...7)
                Stepper("Horas planejadas por dia: \(Int(hours))", value: $hours, in: 1...6, step: 1)
                LabeledContent("Orçamento semanal do Passe") {
                    TextField("−1 = desconhecido", value: $passBudget, format: .number).focused($editingNumber, equals: .pass).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).frame(width: 125)
                }
                Text("Use −1 se ainda não souber, 0 se não utiliza Passe. Orçamento não é cobrança efetiva.")
                    .font(.caption)
                if let goal = plan.weeklyPersonalGoal, let totalHours = plan.plannedHours {
                    valueRow("Meta pessoal equivalente por semana", goal)
                    Text(String(format: "Jornada planejada: %.0f h por semana", totalHours))
                } else {
                    Text("Revise os valores. O planejamento aceita até 6 horas por dia.").foregroundStyle(.red)
                }
                if let hourly = plan.plannedHourlyRequirement {
                    valueRow("Referência por hora após combustível", hourly)
                    Text("Distribui aluguel previsto, Passe previsto e meta pessoal pelas horas planejadas. Não prevê demanda, espera ou retorno. A referência compõe o alvo financeiro das ofertas quando o orçamento está completo.")
                        .font(.caption)
                }
            }
            Section("Recebimentos de hoje • captura parcial") {
                valueRow("Dinheiro confirmado", payments.receivedToday(.cash, now: clock))
                valueRow("Pix da Uber confirmado", payments.receivedToday(.uberPix, now: clock))
                valueRow("Pagamento no app confirmado", payments.receivedToday(.uberApp, now: clock))
                Text(payments.message).font(.caption)
                Text("Não é o total oficial do dia. Etapas não capturadas, ambíguas ou sem confirmação não entram como recebidas. Não some estes valores ao total de ganhos novamente.")
                    .font(.caption)
            }
            Section("Leitura financeira automática") {
                Text(financeStatus).font(.footnote)
                Text("Com Radar Leitura ligado, os valores são atualizados quando você abre as telas reconhecidas da Uber. Não é preciso enviar extratos ou cadastrar viagens.")
                    .font(.caption)
                ForEach(RadarFinanceMetric.allCases, id: \.rawValue) { metric in
                    VStack(alignment: .leading, spacing: 3) {
                        let observation = finance.latest(metric, now: clock)
                        if metric == .weeklyTrips || metric == .visibleTrips {
                            HStack {
                                Text(metric.label)
                                Spacer()
                                Text(observation.map { String(Int($0.value)) } ?? "Ainda não lido")
                                    .foregroundStyle(observation == nil ? Color.secondary : Color.primary)
                            }
                        } else {
                            valueRow(metric.label, observation?.value)
                        }
                        if let observation {
                            Text("Lido em " + observation.observedAt.formatted(date: .abbreviated, time: .shortened)
                                 + " • tela " + observation.screen)
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("São valores observados na tela, não acesso direto à conta. Um saldo negativo não é classificado como aluguel sem um rótulo explícito. Ler um preço do Passe não confirma compra.")
                    .font(.caption)
            }
            Section("Lançamentos capturados — parcial") {
                let captured = finance.capturedThisWeek(now: clock)
                let passDebits = captured.filter { $0.kind == .passDebit }.reduce(0) { $0 - $1.amount }
                let rentalDebits = captured.filter { $0.kind == .rentalDebit }.reduce(0) { $0 - $1.amount }
                let rentalCredits = captured.filter { $0.kind == .rentalCredit }.reduce(0) { $0 + $1.amount }
                valueRow("Cobranças do Passe capturadas", captured.contains(where: { $0.kind == .passDebit }) ? passDebits : nil)
                valueRow("Débitos Localiza capturados", captured.contains(where: { $0.kind == .rentalDebit }) ? rentalDebits : nil)
                valueRow("Créditos Localiza capturados", captured.contains(where: { $0.kind == .rentalCredit }) ? rentalCredits : nil)
                Text("Somente linhas com data, hora e valor reconhecidos. A lista pode estar incompleta; não é o total oficial da semana nem o saldo restante do aluguel.")
                    .font(.caption)
                ForEach(captured.prefix(12)) { movement in
                    VStack(alignment: .leading, spacing: 3) {
                        valueRow(movement.kind.label, movement.amount)
                        Text(movement.occurredAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("Um lançamento de viagem em dinheiro não informa quanto você recebeu em mãos. Nenhuma linha deste extrato é somada como nova corrida concluída.")
                    .font(.caption)
            }
            if ownership == RadarVehicleOwnership.rented.rawValue {
            Section("Objetivos semanais do veículo") {
                let progress = RadarTripProgress(finance: finance, payments: payments, now: clock)
                let interval = RadarFinanceParser.weekInterval(at: clock)
                let weekly = RadarPeriodPerformance.calculate(from: interval.start, until: min(interval.end, clock),
                    journeys: journeys, distances: distances, payments: payments, purchases: [])
                let kilometerTarget = minimumBenefitKilometers.isFinite && minimumBenefitKilometers > 0
                    ? minimumBenefitKilometers : 1200
                Text(progress.label)
                if let remaining = progress.remaining { Text("Faltam \\(remaining) para a meta de 80 corridas") }
                HStack {
                    Text("Meta semanal de quilômetros")
                    Spacer()
                    TextField("1200", value: $minimumBenefitKilometers, format: .number)
                        .focused($editingNumber, equals: .kilometers)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 100)
                }
                if let kilometers = weekly.kilometers {
                    ProgressView(value: min(kilometers, kilometerTarget), total: kilometerTarget)
                    Text(String(format: "Quilometragem GPS acompanhada: %.0f / %.0f km", kilometers, kilometerTarget))
                    Text(String(format: "Faltam %.0f km para a referência semanal.", max(0, kilometerTarget - kilometers)))
                } else {
                    Text("Quilometragem GPS ainda não disponível. Ative o acompanhamento de GPS em Jornada e resultado.")
                        .foregroundStyle(.secondary)
                }
                if !weekly.completeCoverage {
                    Text("A quilometragem é parcial e depende de o GPS e o Radar estarem ativos. Não comprova sozinha a elegibilidade oficial da locadora.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("A referência de 80 corridas e a meta de quilômetros devem ser cumpridas juntas quando exigidas pela locadora. Ofertas analisadas não contam como viagens concluídas; a semana anterior não é somada à atual.")
                    .font(.caption)
            }
            Section("Como interpretar o saldo") {
                Text("Dinheiro recebido diretamente e pagamentos na sua maquininha entram no seu caixa; não abatem automaticamente o aluguel na Uber.")
                Text("Pagamentos digitais pela Uber podem compor a retenção. O saldo oficial também pode conter taxas e ajustes: confira os lançamentos antes de atribuir tudo ao aluguel.")
                Text("A previsão do aluguel não é o saldo oficial da Uber. O Radar não cobra aluguel novamente nem confirma que ele foi quitado.")
                    .font(.caption)
            }
        }
        .task {
            while !Task.isCancelled {
                clock = Date()
                finance = RadarEnvironment.financeStore?.load() ?? RadarFinanceState()
                payments = RadarEnvironment.paymentStore?.load() ?? RadarPaymentState()
                journeys = RadarEnvironment.journeyStore?.load() ?? RadarJourneyState()
                distances = RadarEnvironment.distanceStore?.load() ?? RadarDistanceState()
                financeStatus = RadarEnvironment.readingStore?.load()?.financeReadStatus
                    ?? "Abra uma tela de ganhos ou saldo na Uber com Radar Leitura ativo."
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .simultaneousGesture(TapGesture().onEnded {
            if editingNumber != nil { editingNumber = nil }
        }, including: .gesture)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if editingNumber != nil { Button("Concluir") { editingNumber = nil } }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Concluir") { editingNumber = nil }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(red: 0.95, green: 0.96, blue: 0.97))
        .preferredColorScheme(.light)
        .tint(Color(red: 0.03, green: 0.47, blue: 0.30))
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("Minha semana")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func valueRow(_ label: String, _ value: Double?) -> some View {
        HStack {
            Text(label)
            Spacer()
            if let value {
                Text(value, format: .currency(code: "BRL"))
                    .multilineTextAlignment(.trailing)
            } else {
                Text("Ainda não lido").foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}



