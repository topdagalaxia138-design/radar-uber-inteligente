import XCTest
@testable import RadarCore

final class RadarJourneyAdviceTests: XCTestCase {
    func testMissingDataDoesNotRecommendFinancialStop() {
        let plan = RadarWeeklyPlan()
        let advice = RadarJourneyAdvice.evaluate(plan: plan, pace: nil, officialTrips: nil, reconciledContribution: nil, todayHours: 2)
        XCTAssertEqual(advice.action, .verify)
    }
    func testDailyLimitOverridesFinancialPressure() {
        let advice = RadarJourneyAdvice.evaluate(plan: .init(), pace: nil, officialTrips: nil, reconciledContribution: nil, todayHours: 6)
        XCTAssertEqual(advice.action, .rest)
    }
    func testRentalGoalRequiresOfficialTrips() throws {
        let plan = RadarWeeklyPlan(rental: 832.22, monthlyPersonalGoal: 900, workDays: 6, hoursPerDay: 6, passBudget: 210, ownership: .rented)
        let pace = try XCTUnwrap(RadarFinancialPace.calculate(plan: plan, baseHourly: 40))
        XCTAssertEqual(RadarJourneyAdvice.evaluate(plan: plan, pace: pace, officialTrips: 79, reconciledContribution: 2000, todayHours: 3).action, .continueWork)
        XCTAssertEqual(RadarJourneyAdvice.evaluate(plan: plan, pace: pace, officialTrips: 80, reconciledContribution: 2000, todayHours: 3).action, .finish)
    }
    func testNoCoverageDoesNotSupplyAdaptiveContribution() {
        let snapshot = RadarStrategySnapshot.calculate(plan: .init(), baseHourly: 40,
            finance: .init(), payments: .init(), journeys: .init(), distances: .init(),
            purchases: [], now: Date(timeIntervalSince1970: 1795000000))
        XCTAssertNil(snapshot.contribution)
        XCTAssertEqual(snapshot.advice.action, .verify)
    }
}
