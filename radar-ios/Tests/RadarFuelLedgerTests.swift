import XCTest
@testable import RadarCore

final class RadarFuelLedgerTests: XCTestCase {
    func testMultiplePurchasesAndDuplicateIdentity() {
        let day = Date(timeIntervalSince1970: 1_795_000_000)
        let a = RadarFuelPurchase(date: day, kind: .premium, app: .uber, amount: 100, pricePerLiter: 5.88)
        let b = RadarFuelPurchase(date: day.addingTimeInterval(3600), kind: .premium, app: .uber, amount: 70, pricePerLiter: 5.88)
        let c = RadarFuelPurchase(date: day, kind: .ethanol, app: .other, amount: 42, pricePerLiter: 4.20)
        let s = RadarFuelLedger.summary([a,b,a,c], from: day, until: day.addingTimeInterval(86400), app: .uber)
        XCTAssertEqual(s.amount, 170)
        XCTAssertEqual(s.liters, 170 / 5.88, accuracy: 0.000001)
        XCTAssertEqual(s.averagePrice ?? 0, 5.88, accuracy: 0.000001)
    }
    func testInvalidAndOutsidePeriodExcluded() {
        let day = Date(timeIntervalSince1970: 1_795_000_000)
        let a = RadarFuelPurchase(date: day, kind: .premium, app: .uber, amount: 100, pricePerLiter: 0)
        let b = RadarFuelPurchase(date: day.addingTimeInterval(86400), kind: .premium, app: .uber, amount: 70, pricePerLiter: 5.88)
        let s = RadarFuelLedger.summary([a,b], from: day, until: day.addingTimeInterval(86400))
        XCTAssertEqual(s.amount, 0)
        XCTAssertNil(s.averagePrice)
    }
}
