import Foundation

enum RadarExternalSummary {
    static func earnings(_ state: RadarPaymentState, now: Date) -> Double? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        var ids = Set<String>()
        let amounts = state.receipts.compactMap { receipt -> Double? in
            guard let end = receipt.completedAt, end <= now,
                  calendar.isDate(end, inSameDayAs: now), receipt.cancelledAt == nil,
                  let value = receipt.driverEarnings, value.isFinite, value >= 0,
                  ids.insert(receipt.id).inserted else { return nil }
            return value
        }
        return amounts.isEmpty ? nil : amounts.reduce(0,+)
    }
}
enum RadarMaintenance {
    static func remaining(current: Double, next: Double) -> Double? {
        guard current.isFinite, next.isFinite, current > 0, next > 0 else { return nil }
        return next - current
    }
}
