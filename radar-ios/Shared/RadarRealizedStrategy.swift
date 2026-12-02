import Foundation

struct RadarRealizedStrategy {
    struct CityResult {
        let city: String
        let count: Int
        let confirmedEarnings: Double
        let estimatedFuel: Double
        let observedMinutes: Double
        var estimatedNetPerHour: Double { (confirmedEarnings - estimatedFuel) * 60 / observedMinutes }
    }

    static func cityResults(receipts: [RadarReceipt], fuelPerKm: Double, now: Date) -> [CityResult] {
        guard fuelPerKm.isFinite, fuelPerKm >= 0 else { return [] }
        var seen = Set<String>()
        var groups: [String: [(Double, Double, Double)]] = [:]
        for receipt in receipts {
            guard let end = receipt.completedAt, let start = receipt.acceptedAt,
                  end <= now, now.timeIntervalSince(end) <= 28 * 86400,
                  receipt.cancelledAt == nil, let offer = receipt.offer, let city = offer.destinationCity,
                  let earnings = receipt.driverEarnings, earnings.isFinite, earnings >= 0,
                  offer.kilometers.isFinite, offer.kilometers >= 0,
                  end > start, seen.insert(receipt.id).inserted else { continue }
            groups[city, default: []].append((earnings, offer.kilometers * fuelPerKm, end.timeIntervalSince(start) / 60))
        }
        return groups.map { city, rows in
            CityResult(city: city, count: rows.count, confirmedEarnings: rows.reduce(0) { $0 + $1.0 },
                       estimatedFuel: rows.reduce(0) { $0 + $1.1 }, observedMinutes: rows.reduce(0) { $0 + $1.2 })
        }.sorted { $0.estimatedNetPerHour > $1.estimatedNetPerHour }
    }

    // Compare predicted and realized contribution rates within the same
    // destination and time band. Independent days prevent one unusual shift
    // from dominating. Never reduce the financial floor from this evidence.
    static func regionalTarget(base: Double, destination: String?, receipts: [RadarReceipt],
                               fuelPerKm: Double, now: Date) -> Double {
        guard base.isFinite, base > 0, fuelPerKm.isFinite, fuelPerKm >= 0,
              let city = RadarAdaptiveHistory.city(in: destination) else { return base }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let band = calendar.component(.hour, from: now) / 3
        var seen = Set<String>()
        var days: [Date: [Double]] = [:]
        for receipt in receipts {
            guard let start = receipt.acceptedAt, let end = receipt.completedAt,
                  start < end, end <= now, now.timeIntervalSince(end) <= 28 * 86400,
                  receipt.cancelledAt == nil, let offer = receipt.offer, offer.destinationCity == city,
                  calendar.component(.hour, from: start) / 3 == band,
                  let earned = receipt.driverEarnings, earned.isFinite, earned >= 0,
                  offer.fare.isFinite, offer.minutes.isFinite, offer.minutes > 0,
                  offer.kilometers.isFinite, offer.kilometers >= 0,
                  seen.insert(receipt.id).inserted else { continue }
            let predicted = (offer.fare - offer.kilometers * fuelPerKm) * 60 / offer.minutes
            let actual = (earned - offer.kilometers * fuelPerKm) * 3600 / end.timeIntervalSince(start)
            guard predicted.isFinite, predicted > 0, actual.isFinite else { continue }
            days[calendar.startOfDay(for: start), default: []].append(max(0, min(2, actual / predicted)))
        }
        guard days.count >= 3, days.values.reduce(0, { $0 + $1.count }) >= 5 else { return base }
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        }
        let ratio = median(days.values.map(median))
        return base * min(1.20, max(1, 1 / max(0.5, ratio)))
    }

    // A scenario, not a learned probability: maximum empty minutes affordable
    // at a specified empty distance while maintaining the driver's target.
    static func affordableEmptyMinutes(fare: Double, tripMinutes: Double, tripKm: Double,
                                       emptyKm: Double, fuelPerKm: Double, targetPerHour: Double) -> Double? {
        guard [fare, tripMinutes, tripKm, emptyKm, fuelPerKm, targetPerHour].allSatisfy({ $0.isFinite && $0 >= 0 }),
              tripMinutes > 0, targetPerHour > 0 else { return nil }
        return (fare - (tripKm + emptyKm) * fuelPerKm) * 60 / targetPerHour - tripMinutes
    }
}
