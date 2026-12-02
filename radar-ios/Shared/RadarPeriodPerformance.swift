import Foundation

// Period metrics use captured journeys only. Never equate capture time with online time.
struct RadarPeriodPerformance {
    let trackedHours: Double
    let completedTrips: Int
    let confirmedEarnings: Double?
    let kilometers: Double?
    let fuelConsumedCost: Double?
    let purchases: RadarFuelPurchaseSummary
    let completeCoverage: Bool
    var fuelPaidPerHour: Double? { trackedHours > 0 ? purchases.amount / trackedHours : nil }
    var fuelPaidPerTrip: Double? { completedTrips > 0 ? purchases.amount / Double(completedTrips) : nil }
    var contribution: Double? {
        guard completeCoverage, let earnings = confirmedEarnings, let fuel = fuelConsumedCost else { return nil }
        return earnings - fuel
    }
    var hourlyContribution: Double? {
        guard trackedHours > 0, let contribution else { return nil }
        return contribution / trackedHours
    }

    static func calculate(from start: Date, until end: Date, journeys: RadarJourneyState,
                          distances: RadarDistanceState, payments: RadarPaymentState,
                          purchases: [RadarFuelPurchase]) -> Self {
        // Do not allocate whole cross-boundary journeys to two periods.
        let overlapping = journeys.journeys.filter {
            $0.startedAt < end && ($0.endedAt ?? $0.lastHeartbeat) > start
        }
        let inside = overlapping.filter { $0.startedAt >= start && ($0.endedAt ?? $0.lastHeartbeat) <= end }
        let reports = inside.map { RadarJourneyReport(journey: $0, payments: payments, distances: distances) }
        var seen = Set<String>()
        let trips = payments.receipts.filter {
            guard let date = $0.completedAt else { return false }
            return date >= start && date < end && $0.cancelledAt == nil && seen.insert($0.id).inserted
        }
        let coverage = !reports.isEmpty && inside.count == overlapping.count &&
            reports.allSatisfy { $0.journey.endedAt != nil && !$0.journey.interrupted && $0.gpsComplete && $0.fuelCost != nil && $0.pending == 0 } &&
            Set(reports.flatMap { $0.completed.map { $0.id } }) == Set(trips.map { $0.id })
        let earnings: Double? = !trips.isEmpty && trips.allSatisfy { $0.driverEarnings != nil } ?
            trips.reduce(0) { $0 + ($1.driverEarnings ?? 0) } : nil
        let km: Double? = reports.isEmpty || reports.contains { $0.distance == nil } ? nil : reports.reduce(0) { $0 + ($1.distance?.kilometers ?? 0) }
        let fuel: Double? = reports.isEmpty || reports.contains { $0.fuelCost == nil } ? nil : reports.reduce(0) { $0 + ($1.fuelCost ?? 0) }
        return .init(trackedHours: inside.reduce(0) { $0 + $1.trackedSeconds } / 3600,
                     completedTrips: trips.count, confirmedEarnings: earnings, kilometers: km,
                     fuelConsumedCost: fuel, purchases: RadarFuelLedger.summary(purchases, from: start, until: end),
                     completeCoverage: coverage)
    }
}
