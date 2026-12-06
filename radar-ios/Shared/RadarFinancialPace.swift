import Foundation

// Financial planning is a budget, not a claim that a wallet balance is paid.
struct RadarFinancialPace {
    let weeklyBudget: Double
    let minimumHourly: Double
    let remainingBudget: Double?
    let remainingHours: Double?
    let recommendedHourly: Double

    static func calculate(plan: RadarWeeklyPlan, baseHourly: Double,
                          observedContribution: Double? = nil,
                          trackedHours: Double? = nil) -> RadarFinancialPace? {
        guard plan.isValid, baseHourly.isFinite, baseHourly > 0,
              let vehicle = plan.weeklyVehicleBudget, let pass = plan.passBudget,
              let goal = plan.weeklyPersonalGoal, let hours = plan.plannedHours, hours > 0 else { return nil }
        let budget = vehicle + pass + goal
        guard budget.isFinite else { return nil }
        let floor = max(baseHourly, budget / hours)
        // Partial coverage is not sufficient to estimate remaining work.
        guard let contribution = observedContribution, contribution.isFinite,
              let elapsed = trackedHours, elapsed.isFinite, elapsed >= 0, elapsed < hours else {
            return .init(weeklyBudget: budget, minimumHourly: floor, remainingBudget: nil,
                         remainingHours: nil, recommendedHourly: floor)
        }
        let remaining = max(0, budget - contribution)
        let time = hours - elapsed
        // A short remaining window must not create impossible automatic filters.
        let recommended = max(floor, min(floor * 1.25, remaining / time))
        return .init(weeklyBudget: budget, minimumHourly: floor, remainingBudget: remaining,
                     remainingHours: time, recommendedHourly: recommended)
    }
}

extension RadarWeeklyPlan {
    static func configured(in defaults: UserDefaults?) -> RadarWeeklyPlan {
        let ownership = defaults?.string(forKey: "vehicleOwnership").flatMap(RadarVehicleOwnership.init(rawValue:)) ?? .rented
        return RadarWeeklyPlan(
            rental: defaults?.object(forKey: "weeklyRentalPlan") as? Double ?? 832.22,
            monthlyPersonalGoal: defaults?.object(forKey: "monthlyPersonalGoal") as? Double ?? RadarWeeklyPlan.defaultMonthlyGoal,
            workDays: defaults?.object(forKey: "plannedWorkDays") as? Int ?? 6,
            hoursPerDay: defaults?.object(forKey: "plannedHoursPerDay") as? Double ?? 6,
            passBudget: (defaults?.object(forKey: "plannedWeeklyPassBudget") as? Double).flatMap { $0 >= 0 ? $0 : nil },
            ownership: ownership,
            monthlyVehicleBudget: defaults?.object(forKey: "monthlyVehicleBudget") as? Double)
    }
}
