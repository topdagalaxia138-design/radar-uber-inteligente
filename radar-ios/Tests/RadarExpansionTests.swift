import XCTest
@testable import RadarCore
final class RadarExpansionTests: XCTestCase {
    func testPanoramaURL() throws {
        let url = try XCTUnwrap(RadarDestinationMaps.streetView(latitude: -28.67, longitude: -49.37))
        XCTAssertTrue(url.absoluteString.contains("map_action=pano"))
        XCTAssertNil(RadarDestinationMaps.streetView(latitude: 100, longitude: 0))
    }
    func testMaintenance() {
        XCTAssertEqual(RadarMaintenance.remaining(current: 12000, next: 15000), 3000)
        XCTAssertEqual(RadarMaintenance.remaining(current: 16000, next: 15000), -1000)
        XCTAssertNil(RadarMaintenance.remaining(current: 0, next: 15000))
    }
    func testEarningsRequireCompletionAndExplicitDriverAmount() {
        let now = Date()
        var state = RadarPaymentState()
        var receipt = RadarReceipt(id: "one", startedAt: now, updatedAt: now)
        receipt.amount = 40
        receipt.driverEarnings = 30
        state.receipts = [receipt]
        XCTAssertNil(RadarExternalSummary.earnings(state, now: now))
        receipt.completedAt = now
        state.receipts = [receipt, receipt]
        XCTAssertEqual(RadarExternalSummary.earnings(state, now: now), 30)
    }
}
