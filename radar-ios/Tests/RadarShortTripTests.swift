import XCTest
@testable import RadarCore

final class RadarShortTripTests: XCTestCase {
    let settings = RadarDecisionSettings(fuelCostPerKilometer: 0.28, targetNetPerHour: 40)

    func offer(_ fare: Double, minutes: Double, km: Double) -> RadarOffer {
        RadarOffer(fare: fare, pickupMinutes: 2, tripMinutes: minutes - 2,
                   pickupKilometers: 1, tripKilometers: km - 1, rawText: "")
    }

    func testEightReaisSevenMinutesApprovesAfterFuel() {
        let decision = RadarDecisionEngine.evaluate(offer(8, minutes: 7, km: 3), settings: settings)
        guard case .accept(_, let net, let hourly) = decision else { return XCTFail() }
        XCTAssertEqual(net, 7.16, accuracy: 0.001)
        XCTAssertEqual(hourly / 60, 1.022857, accuracy: 0.001)
        XCTAssertTrue(RadarDecisionNotice(decision, destination: nil)!.subtitle.contains("1.02/min"))
    }

    func testSevenReaisCanPassWhenNetHourlyTargetIsMet() {
        guard case .accept(_, let net, let hourly) =
                RadarDecisionEngine.evaluate(offer(7, minutes: 8, km: 4), settings: settings) else {
            return XCTFail("R$7 pode ser aceita se superar R$40 líquidos/hora.")
        }
        XCTAssertEqual(net, 5.88, accuracy: 0.001)
        XCTAssertEqual(hourly, 44.1, accuracy: 0.001)
    }

    func testLongPickupStillRejectsSmallFare() {
        guard case .reject = RadarDecisionEngine.evaluate(offer(8, minutes: 20, km: 8), settings: settings) else { return XCTFail() }
    }

    func testGrossOneRealPerMinuteDoesNotHideFuelCost() {
        guard case .reject = RadarDecisionEngine.evaluate(offer(8, minutes: 8, km: 12), settings: settings) else { return XCTFail() }
    }

    func testFareBelowTwentyFiveUsesSameHourlyTarget() {
        guard case .accept = RadarDecisionEngine.evaluate(offer(24.99, minutes: 30, km: 10), settings: settings) else {
            return XCTFail("R$24,99 deve passar quando superar a meta líquida por hora.")
        }
        guard case .accept = RadarDecisionEngine.evaluate(offer(25.0, minutes: 30, km: 10), settings: settings) else {
            return XCTFail("R$25 deve usar exatamente o mesmo critério.")
        }
    }

    func testLowFareBelowTargetIsStillRejected() {
        guard case .reject = RadarDecisionEngine.evaluate(offer(20, minutes: 30, km: 10), settings: settings) else {
            return XCTFail("Valor baixo sem rentabilidade suficiente deve ser recusado pelo retorno, não por um piso fixo.")
        }
    }
}
