import XCTest
@testable import RadarCore

final class RadarNationwideRegionTests: XCTestCase {
    func testNationwideDestinations() {
        XCTAssertEqual(RadarAdaptiveHistory.city(in: "Rua Augusta, São Paulo - SP"), "Sao Paulo - SP")
        XCTAssertEqual(RadarAdaptiveHistory.city(in: "Centro, Porto Alegre - RS"), "Porto Alegre - RS")
        XCTAssertEqual(RadarAdaptiveHistory.city(in: "Centro, Manaus - AM"), "Manaus - AM")
        XCTAssertEqual(RadarAdaptiveHistory.city(in: "Centro, Criciúma - SC"), "Criciúma")
    }
    func testUnknownAndAmbiguousDestinations() {
        XCTAssertNil(RadarAdaptiveHistory.city(in: nil))
        XCTAssertNil(RadarAdaptiveHistory.city(in: "Rua Augusta"))
        XCTAssertNil(RadarAdaptiveHistory.city(in: "Rua Augusta - SP"))
    }
    func testSameNameDifferentStates() {
        XCTAssertNotEqual(RadarAdaptiveHistory.city(in: "São José - SC"),
                          RadarAdaptiveHistory.city(in: "São José - RS"))
    }
}
