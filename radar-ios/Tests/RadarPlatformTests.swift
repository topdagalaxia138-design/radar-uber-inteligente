import XCTest
@testable import RadarCore

final class RadarPlatformTests: XCTestCase {
    func testExplicitExternalOffer() throws {
        for (label, platform) in [("99Pop", RadarPlatform.ninetyNine), ("inDrive", .inDrive)] {
            let text = "\(label)\nR$ 32,00\nBuscar 5 min (2 km)\nDestino 20 min (10 km)\nAceitar"
            guard case .complete(let offer) = RadarOfferParser.parse(text) else { return XCTFail("Expected complete offer") }
            XCTAssertEqual(offer.platform, platform)
            XCTAssertEqual(offer.totalKilometers, 12)
            XCTAssertEqual(offer.totalMinutes, 25)
        }
    }
    func testAmbiguousPlatformAndNegotiationStaySilent() {
        for text in ["99Pop\nUberX\nR$ 32,00\nBuscar 5 min (2 km)\nDestino 20 min (10 km)\nAceitar", "inDrive\nR$ 32,00\nBuscar 5 min (2 km)\nDestino 20 min (10 km)\nFazer oferta"] {
            if case .complete = RadarOfferParser.parse(text) { XCTFail("Ambiguous or negotiated offer") }
        }
    }
    func testPlatformKeysSeparateIdenticalOffers() {
        var offer = RadarOffer(fare: 32, pickupMinutes: 5, tripMinutes: 20, pickupKilometers: 2, tripKilometers: 10, rawText: "")
        let uber = offer
        offer.platform = .ninetyNine
        XCTAssertFalse(offer.hasSameMeasurements(as: uber))
        XCTAssertNotEqual(offer.measurementKey, uber.measurementKey)
        XCTAssertNotEqual(offer.identityKey, uber.identityKey)
    }
    func testAddressSearchEncodesQuery() throws {
        let url = try XCTUnwrap(RadarDestinationMaps.streetViewSearch(address: "Rua João, Criciúma"))
        XCTAssertEqual(url.host, "www.google.com")
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "query" }?.value, "Rua João, Criciúma")
        XCTAssertNil(RadarDestinationMaps.streetViewSearch(address: " "))
    }
}
