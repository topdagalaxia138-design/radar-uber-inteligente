import XCTest
@testable import RadarCore

final class RadarFinancialPaceTests: XCTestCase {
    func testRentedAndOwnedHaveDifferentRequirements() throws {
        var plan = RadarWeeklyPlan(rental: 832.22, monthlyPersonalGoal: 900, workDays: 6,
                                   hoursPerDay: 6, passBudget: 210, ownership: .rented, monthlyVehicleBudget: 300)
        let rented = try XCTUnwrap(RadarFinancialPace.calculate(plan: plan, baseHourly: 20))
        XCTAssertEqual(rented.weeklyBudget, 832.22 + 210 + 900 * 12 / 52, accuracy: 0.0001)
        plan.ownership = .owned
        let owned = try XCTUnwrap(RadarFinancialPace.calculate(plan: plan, baseHourly: 20))
        XCTAssertLessThan(owned.weeklyBudget, rented.weeklyBudget)
        XCTAssertLessThan(owned.recommendedHourly, rented.recommendedHourly)
    }
    func testUnknownBudgetAndPartialCoverage() throws {
        var plan = RadarWeeklyPlan()
        XCTAssertNil(RadarFinancialPace.calculate(plan: plan, baseHourly: 40))
        plan.passBudget = 0
        let pace = try XCTUnwrap(RadarFinancialPace.calculate(plan: plan, baseHourly: 40, observedContribution: 100))
        XCTAssertNil(pace.remainingBudget)
        XCTAssertEqual(pace.recommendedHourly, 40)
    }
    func testAdaptationIsBounded() throws {
        let plan = RadarWeeklyPlan(rental: 832.22, monthlyPersonalGoal: 900, workDays: 6, hoursPerDay: 6, passBudget: 210)
        let pace = try XCTUnwrap(RadarFinancialPace.calculate(plan: plan, baseHourly: 40, observedContribution: 0, trackedHours: 35))
        XCTAssertEqual(pace.remainingHours, 1)
        XCTAssertEqual(pace.recommendedHourly, pace.minimumHourly * 1.25, accuracy: 0.0001)
    }
}
