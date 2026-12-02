import Foundation

enum RadarFuelKind: String, Codable, CaseIterable {
    case regular = "Gasolina comum"
    case premium = "Gasolina aditivada"
    case ethanol = "Etanol"
    case diesel = "Diesel"
}
enum RadarFuelWorkApp: String, Codable, CaseIterable {
    case uber = "Uber"
    case other = "Outros aplicativos"
}
struct RadarFuelPurchase: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var kind: RadarFuelKind
    var app: RadarFuelWorkApp
    var amount: Double
    var pricePerLiter: Double
    var isValid: Bool {
        amount.isFinite && pricePerLiter.isFinite && amount > 0 && pricePerLiter > 0 &&
        (amount / pricePerLiter).isFinite
    }
    var liters: Double { isValid ? amount / pricePerLiter : 0 }
}
struct RadarFuelPurchaseSummary {
    let amount: Double
    let liters: Double
    var averagePrice: Double? { liters > 0 ? amount / liters : nil }
}
enum RadarFuelLedger {
    static func summary(_ entries: [RadarFuelPurchase], from start: Date, until end: Date, app: RadarFuelWorkApp? = nil) -> RadarFuelPurchaseSummary {
        var seen = Set<UUID>()
        let valid = entries.filter { $0.isValid && $0.date >= start && $0.date < end && (app == nil || $0.app == app) && seen.insert($0.id).inserted }
        return .init(amount: valid.reduce(0) { $0 + $1.amount }, liters: valid.reduce(0) { $0 + $1.liters })
    }
}
