import XCTest
@testable import RadarCore

final class RadarRegionalCalibrationTests: XCTestCase {
    func testCalibrationRequiresIndependentDaysAndIsBounded() throws {
        let now = Date(timeIntervalSince1970: 1795737600)
        let offer = RadarOffer(fare: 40, pickupMinutes: 5, tripMinutes: 15,
            pickupKilometers: 2, tripKilometers: 8, rawText: "", destination: "Rua A, Criciúma - SC")
        var receipts: [RadarReceipt] = []
        for i in 0..<6 {
            let start = now.addingTimeInterval(-Double(1 + i / 2) * 86400)
            var receipt = RadarReceipt(id: String(i), startedAt: start, updatedAt: start)
            receipt.acceptedAt = start
            receipt.completedAt = start.addingTimeInterval(2400)
            receipt.offer = RadarTripOfferSnapshot(offer, at: start)
            receipt.driverEarnings = 40
            receipts.append(receipt)
        }
        XCTAssertEqual(RadarRealizedStrategy.regionalTarget(base: 40, destination: offer.destination,
            receipts: Array(receipts.prefix(4)), fuelPerKm: 0.4, now: now), 40)
        XCTAssertEqual(RadarRealizedStrategy.regionalTarget(base: 40, destination: offer.destination,
            receipts: receipts, fuelPerKm: 0.4, now: now), 48, accuracy: 0.001)
        XCTAssertEqual(RadarRealizedStrategy.regionalTarget(base: 40, destination: "Içara - SC",
            receipts: receipts, fuelPerKm: 0.4, now: now), 40)
    }
}
