import SwiftUI

struct RadarFuelPurchaseSection: View {
    @AppStorage("fuelPurchaseLedger", store: RadarEnvironment.sharedDefaults) private var stored = Data()
    @AppStorage("fuelPricePerLiter", store: RadarEnvironment.sharedDefaults) private var decisionPrice = 0.0
    @State private var amount = ""
    @State private var price = ""
    @State private var kind = RadarFuelKind.premium
    @State private var app = RadarFuelWorkApp.uber
    @State private var error = ""
    @FocusState private var editing: Bool
    private var entries: [RadarFuelPurchase] { (try? JSONDecoder().decode([RadarFuelPurchase].self, from: stored)) ?? [] }
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        c.firstWeekday = 2
        return c
    }
    private func number(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }
    private var draft: RadarFuelPurchase? {
        guard let a = number(amount), let p = number(price) else { return nil }
        let item = RadarFuelPurchase(kind: kind, app: app, amount: a, pricePerLiter: p)
        return item.isValid ? item : nil
    }
    private func save(_ items: [RadarFuelPurchase]) {
        guard RadarEnvironment.sharedContainerAvailable, let data = try? JSONEncoder().encode(items) else {
            error = "Não foi possível guardar o abastecimento."; return
        }
        stored = data
        error = ""
    }
    var body: some View {
        Section("Abastecimento • somente aplicativos") {
            Picker("Combustível", selection: $kind) {
                ForEach(RadarFuelKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Aplicativo", selection: $app) {
                ForEach(RadarFuelWorkApp.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            LabeledContent("Valor pago (R$)") {
                TextField("0,00", text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($editing)
            }
            LabeledContent("Preço por litro (R$)") {
                TextField("0,00", text: $price).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($editing)
            }
            LabeledContent("Litros calculados", value: draft.map { $0.liters.formatted(.number.precision(.fractionLength(2))) + " L" } ?? "—")
            Button("Registrar abastecimento") {
                guard let item = draft else { return }
                save(entries + [item])
                if error.isEmpty { decisionPrice = item.pricePerLiter; amount = ""; editing = false }
            }.disabled(draft == nil)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            Button("Concluir digitação") { editing = false }
            Text("O último preço registrado atualiza a estimativa por km; o consumo médio configurado permanece. Misturas de combustíveis podem alterar o consumo real. Registre apenas abastecimentos destinados aos aplicativos. O gasto pago é diferente do consumo estimado por GPS; não descontamos ambos no mesmo resultado.").font(.caption)
        }
        Section("Total abastecido") {
            ForEach([Calendar.Component.day, .weekOfYear, .month], id: \.self) { period in
                let reference = Date()
                let interval = period == .weekOfYear
                    ? RadarFinanceParser.weekInterval(at: reference)
                    : calendar.dateInterval(of: period, for: reference)
                if let interval {
                    let s = RadarFuelLedger.summary(entries, from: interval.start, until: interval.end)
                    LabeledContent(period == .day ? "Hoje" : period == .weekOfYear ? "Semana" : "Mês") {
                        VStack(alignment: .trailing) {
                            Text(s.amount, format: .currency(code: "BRL"))
                            Text(s.liters.formatted(.number.precision(.fractionLength(2))) + " L").font(.caption)
                        }
                    }
                }
            }
        }
        Section("Histórico de abastecimentos") {
            ForEach(entries.sorted { $0.date > $1.date }) { item in
                VStack(alignment: .leading) {
                    LabeledContent(item.kind.rawValue) { Text(item.amount, format: .currency(code: "BRL")) }
                    Text(item.app.rawValue + " • " + item.date.formatted(date: .abbreviated, time: .shortened))
                    Text(item.liters.formatted(.number.precision(.fractionLength(2))) + " L")
                    Button("Excluir lançamento", role: .destructive) { save(entries.filter { $0.id != item.id }) }
                }.font(.caption)
            }
        }
    }
}
