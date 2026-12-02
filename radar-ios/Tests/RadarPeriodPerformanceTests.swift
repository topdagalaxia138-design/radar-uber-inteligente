import XCTest
@testable import RadarCore

final class RadarPeriodPerformanceTests: XCTestCase {
    func testFuelPurchasesDoNotBecomeConsumedFuel() {
        let start = Date(timeIntervalSince1970: 1_795_000_000)
        let a = RadarFuelPurchase(date: start, kind: .premium, app: .uber, amount: 100, pricePerLiter: 5.88)
        let b = RadarFuelPurchase(date: start.addingTimeInterval(60), kind: .premium, app: .uber, amount: 70, pricePerLiter: 5.88)
        let result = RadarPeriodPerformance.calculate(from: start, until: start.addingTimeInterval(3600),
            journeys: .init(), distances: .init(), payments: .init(), purchases: [a,b])
        XCTAssertEqual(result.purchases.amount, 170)
        XCTAssertNil(result.fuelConsumedCost)
        XCTAssertNil(result.contribution)
        XCTAssertFalse(result.completeCoverage)
    }
    func testLateEarningsDoNotDuplicateReceipt() {
        let start = Date(timeIntervalSince1970: 1_795_000_000)
        var state = RadarPaymentState()
        var receipt = RadarReceipt(id: "one", startedAt: start, updatedAt: start)
        receipt.status = .received
        receipt.method = .cash
        receipt.amount = 20
        receipt.completedAt = start
        state.receipts = [receipt]
        state.currentID = receipt.id
        var evidence = RadarPaymentEvidence()
        evidence.completionConfirmed = true
        evidence.finished = true
        evidence.driverEarnings = 16
        state.observe(evidence, at: start.addingTimeInterval(10))
        XCTAssertEqual(state.receipts.count, 1)
        XCTAssertEqual(state.receipts.first?.amount, 20)
        XCTAssertEqual(state.receipts.first?.driverEarnings, 16)
    }
}
