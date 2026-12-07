#if os(macOS)
import AppKit
import Vision
import XCTest
@testable import RadarCore

// Exercises native OCR with rendered screen fixtures on the build Mac.
// These fixtures validate the pipeline, not iPhone thermal or banner delivery.
final class RadarVisionFlowTests: XCTestCase {
    let now = ISO8601DateFormatter().date(from: "2026-11-24T15:00:00Z")!
    func recognize(_ rows: [(String, CGFloat, CGFloat)]) throws -> String {
        // Render an explicit pixel buffer, not a lazy NSImage representation
        // that may depend on the WindowServer or the VM's graphics device.
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil,
            pixelsWide: 1000, pixelsHigh: 1000, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            "Could not allocate OCR fixture bitmap")
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap),
            "Could not create OCR fixture graphics context")
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1000, height: 1000)).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 32), .foregroundColor: NSColor.black
        ]
        for (text, x, y) in rows {
            text.draw(at: NSPoint(x: x, y: y), withAttributes: attributes)
        }
        NSGraphicsContext.restoreGraphicsState()
        let pixels = try XCTUnwrap(bitmap.cgImage, "Could not create OCR fixture CGImage")
        // Try the default compute path before forcing CPU. Both must use real OCR.
        var failures: [String] = []
        var recognized: [VNRecognizedTextObservation]?
        for cpuOnly in [false, true] {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["pt-BR", "en-US"]
            request.usesCPUOnly = cpuOnly
            do {
                try VNImageRequestHandler(cgImage: pixels, orientation: .up, options: [:]).perform([request])
                if let results = request.results, !results.isEmpty {
                    recognized = results
                    print("Vision OCR succeeded (CPU only: \(cpuOnly))")
                    break
                }
                failures.append("CPU only=\(cpuOnly): no recognized text")
            } catch {
                let failure = error as NSError
                failures.append("CPU only=\(cpuOnly): \(failure.domain) / \(failure.code): \(failure.localizedDescription)")
            }
        }
        let results = try XCTUnwrap(recognized, "Native Vision failed on both compute paths: " + failures.joined(separator: " | "))
        return RadarScreenText.render(results.compactMap { result in
            guard let text = result.topCandidates(1).first?.string else { return nil }
            return RadarTextRegion(text: text, x: Double(result.boundingBox.minX), y: Double(result.boundingBox.minY),
                                   width: Double(result.boundingBox.width), height: Double(result.boundingBox.height))
        })
    }
    func screen(_ lines: [String]) throws -> String {
        try recognize(lines.enumerated().map { ($0.element, CGFloat(40), CGFloat(900 - $0.offset * 65)) })
    }
    func testNativeOCRCashLifecyclePersistsOnlyConfirmedReceipt() throws {
        var state = RadarPaymentState()
        let screens = [["Iniciar Comfort"], ["Concluir Comfort"], ["Recolher pagamento", "Dinheiro", "Valor a receber: R$ 15,00"],
                       ["Pagamento recolhido"], ["Viagem concluída"]]
        for (index, lines) in screens.enumerated() {
            let text = try screen(lines)
            let evidence = try XCTUnwrap(RadarPaymentParser.parse(text), text)
            state.observe(evidence, at: now.addingTimeInterval(Double(index) * 10))
            if index < 4 { XCTAssertNil(state.receivedToday(.cash, now: now)) }
        }
        XCTAssertEqual(state.receivedToday(.cash, now: now), 15)
        XCTAssertEqual(state.receipts.count, 1)
    }
    func testNativeOCRTwoColumnStatisticsKeepsUncertainScope() throws {
        let text = try recognize([("Uber Conta", 40, 900), ("23 de nov. - 30 de nov.", 40, 830),
            ("Estatísticas", 40, 740), ("Online", 40, 660), ("Viagens", 520, 660),
            ("2 h 37 m", 40, 600), ("8", 520, 600), ("Pontos", 40, 500), ("13", 40, 440)])
        let reading = try XCTUnwrap(RadarFinanceParser.parse(text, now: now), text)
        XCTAssertEqual(reading.values[.visibleTrips], 8, text)
        XCTAssertNil(reading.values[.weeklyTrips], text)
    }
}
#endif
