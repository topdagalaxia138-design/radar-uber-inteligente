import Foundation

// Shared strategy used by the dashboard and capture extension. No wallet
// balance is interpreted as revenue. Official counts cross-check local coverage.
struct RadarStrategySnapshot {
    let pace: RadarFinancialPace?
    let advice: RadarJourneyAdvice
    let week: RadarPeriodPerformance
    let today: RadarPeriodPerformance
    let contribution: Double?
    static func calculate(plan: RadarWeeklyPlan, baseHourly: Double, finance: RadarFinanceState,
                          payments: RadarPaymentState, journeys: RadarJourneyState,
                          distances: RadarDistanceState, purchases: [RadarFuelPurchase], now: Date) -> Self {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        calendar.firstWeekday = 2
        let start = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        let week = RadarPeriodPerformance.calculate(from: start, until: now, journeys: journeys,
            distances: distances, payments: payments, purchases: purchases)
        let today = RadarPeriodPerformance.calculate(from: calendar.startOfDay(for: now), until: now,
            journeys: journeys, distances: distances, payments: payments, purchases: purchases)
        let official = finance.latest(.weeklyTrips, now: now)
        // Count agreement is a necessary cross-check, not proof of full financial coverage.
        let recent = official.map { now.timeIntervalSince($0.observedAt) >= 0 && now.timeIntervalSince($0.observedAt) <= 300 } ?? false
        let matches = recent && official.map { $0.value == Double(week.completedTrips) } == true
        let contribution = matches ? week.contribution : nil
        let pace = RadarFinancialPace.calculate(plan: plan, baseHourly: baseHourly,
            observedContribution: contribution, trackedHours: contribution == nil ? nil : week.trackedHours)
        let advice = RadarJourneyAdvice.evaluate(plan: plan, pace: pace,
            officialTrips: matches ? week.completedTrips : nil, reconciledContribution: contribution,
            todayHours: today.trackedHours)
        return .init(pace: pace, advice: advice, week: week, today: today, contribution: contribution)
    }
    static func load(now: Date, baseHourly: Double) -> Self {
        let defaults = RadarEnvironment.sharedDefaults
        let purchases = defaults?.data(forKey: "fuelPurchaseLedger").flatMap {
            try? JSONDecoder().decode([RadarFuelPurchase].self, from: $0)
        } ?? []
        return calculate(plan: .configured(in: defaults), baseHourly: baseHourly,
            finance: RadarEnvironment.financeStore?.load() ?? .init(),
            payments: RadarEnvironment.paymentStore?.load() ?? .init(),
            journeys: RadarEnvironment.journeyStore?.load() ?? .init(),
            distances: RadarEnvironment.distanceStore?.load() ?? .init(),
            purchases: purchases, now: now)
    }
}
