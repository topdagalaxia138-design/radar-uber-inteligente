import Foundation
import XCTest
@testable import RadarCore

final class RadarAutomaticCompletionTests: XCTestCase {
    func testCompletionWithExplicitEarningsSurvivesMissingStartAndRepeatedFrames() {
        var state = RadarPaymentState()
        let now = Date()
        var evidence = RadarPaymentEvidence()
        evidence.completionConfirmed = true
        evidence.finished = true
        evidence.driverEarnings = 30
        state.observe(evidence, at: now)
        state.observe(evidence, at: now.addingTimeInterval(2))
        XCTAssertEqual(state.receipts.count, 1)
        XCTAssertEqual(state.receipts.first?.driverEarnings, 30)
        XCTAssertNotNil(state.receipts.first?.completedAt)
        XCTAssertEqual(state.receipts.first?.status, .pending)
        XCTAssertNil(state.receivedToday(.cash, now: now))
    }

    func testCompletionWithoutEarningsDoesNotInventReceipt() {
        var state = RadarPaymentState()
        var evidence = RadarPaymentEvidence()
        evidence.completionConfirmed = true
        evidence.finished = true
        state.observe(evidence, at: Date())
        XCTAssertTrue(state.receipts.isEmpty)
    }

    func testCompletedTripCanBePersistedWithoutOpeningWallet() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("receipts.json")
        let now = Date()
        let store = RadarPaymentStore(url: url)
        var start = RadarPaymentEvidence()
        start.accepted = true
        start.newTrip = true
        XCTAssertTrue(store.observe(start, at: now))
        var end = RadarPaymentEvidence()
        end.completionConfirmed = true
        end.finished = true
        end.driverEarnings = 25
        XCTAssertTrue(store.observe(end, at: now.addingTimeInterval(600)))
        let restored = RadarPaymentStore(url: url).load()
        XCTAssertEqual(restored.receipts.count, 1)
        XCTAssertEqual(restored.receipts.first?.driverEarnings, 25)
        XCTAssertNotNil(restored.receipts.first?.completedAt)
    }
}
