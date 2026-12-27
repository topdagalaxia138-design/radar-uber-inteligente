import Foundation

struct RadarRealizedStrategy {
    struct CityResult {
        let city: String
        let count: Int
        let confirmedEarnings: Double
        let estimatedFuel: Double
        let observedMinutes: Double
        var estimatedNetPerHour: Double { (confirmedEarnings - estimatedFuel) * 60 / observedMinutes }
    }

    static func cityResults(receipts: [RadarReceipt], fuelPerKm: Double, now: Date) -> [CityResult] {
        guard fuelPerKm.isFinite, fuelPerKm >= 0 else { return [] }
        var seen = Set<String>()
        var groups: [String: [(Double, Double, Double)]] = [:]
        for receipt in receipts {
            guard let end = receipt.completedAt, let start = receipt.acceptedAt,
                  end <= now, now.timeIntervalSince(end) <= 28 * 86400,
                  receipt.cancelledAt == nil, let offer = receipt.offer, let city = offer.destinationCity,
                  let earnings = receipt.driverEarnings, earnings.isFinite, earnings >= 0,
                  offer.kilometers.isFinite, offer.kilometers >= 0,
                  end > start, seen.insert(receipt.id).inserted else { continue }
            groups[city, default: []].append((earnings, offer.kilometers * fuelPerKm, end.timeIntervalSince(start) / 60))
        }
        return groups.map { city, rows in
            CityResult(city: city, count: rows.count, confirmedEarnings: rows.reduce(0) { $0 + $1.0 },
                       estimatedFuel: rows.reduce(0) { $0 + $1.1 }, observedMinutes: rows.reduce(0) { $0 + $1.2 })
        }.sorted { $0.estimatedNetPerHour > $1.estimatedNetPerHour }
    }

    // Compare predicted and realized contribution rates within the same
    // destination and time band. Independent days prevent one unusual shift
    // from dominating. Never reduce the financial floor from this evidence.
    static func regionalTarget(base: Double, destination: String?, receipts: [RadarReceipt],
                               fuelPerKm: Double, now: Date) -> Double {
        guard base.isFinite, base > 0, fuelPerKm.isFinite, fuelPerKm >= 0,
              let city = RadarAdaptiveHistory.city(in: destination) else { return base }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let band = calendar.component(.hour, from: now) / 3
        var seen = Set<String>()
        var days: [Date: [Double]] = [:]
        for receipt in receipts {
            guard let start = receipt.acceptedAt, let end = receipt.completedAt,
                  start < end, end <= now, now.timeIntervalSince(end) <= 28 * 86400,
                  receipt.cancelledAt == nil, let offer = receipt.offer, offer.destinationCity == city,
                  calendar.component(.hour, from: start) / 3 == band,
                  let earned = receipt.driverEarnings, earned.isFinite, earned >= 0,
                  offer.fare.isFinite, offer.minutes.isFinite, offer.minutes > 0,
                  offer.kilometers.isFinite, offer.kilometers >= 0,
                  seen.insert(receipt.id).inserted else { continue }
            let predicted = (offer.fare - offer.kilometers * fuelPerKm) * 60 / offer.minutes
            let actual = (earned - offer.kilometers * fuelPerKm) * 3600 / end.timeIntervalSince(start)
            guard predicted.isFinite, predicted > 0, actual.isFinite else { continue }
            days[calendar.startOfDay(for: start), default: []].append(max(0, min(2, actual / predicted)))
        }
        guard days.count >= 3, days.values.reduce(0, { $0 + $1.count }) >= 5 else { return base }
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        }
        let ratio = median(days.values.map(median))
        return base * min(1.20, max(1, 1 / max(0.5, ratio)))
    }

    struct TurnoverEstimate {
        let minutes: Double
        let samples: Int
        let days: Int
    }

    // Estimate the time from arrival in a destination city until the next
    // completed trip is accepted. This is learned only from observed trip
    // boundaries, grouped by projected arrival time and independent days.
    // Sparse history returns nil instead of inventing local demand.
    static func expectedTurnover(destination: String?, afterTripMinutes: Double,
                                 receipts: [RadarReceipt], now: Date) -> TurnoverEstimate? {
        guard let city = RadarAdaptiveHistory.city(in: destination),
              afterTripMinutes.isFinite, afterTripMinutes >= 0 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        let projectedArrival = now.addingTimeInterval(afterTripMinutes * 60)
        let projectedBand = calendar.component(.hour, from: projectedArrival) / 3

        var seen = Set<String>()
        let eligible = receipts.filter { receipt in
            guard let accepted = receipt.acceptedAt, let completed = receipt.completedAt,
                  accepted < completed, completed <= now,
                  now.timeIntervalSince(completed) <= 28 * 86400,
                  receipt.cancelledAt == nil, seen.insert(receipt.id).inserted else { return false }
            return true
        }.sorted { ($0.acceptedAt ?? .distantPast) < ($1.acceptedAt ?? .distantPast) }

        let destinationTrips = eligible.filter { receipt in
            guard let completed = receipt.completedAt,
                  receipt.offer?.destinationCity == city else { return false }
            return calendar.component(.hour, from: completed) / 3 == projectedBand
        }

        var samplesByDay: [Date: [Double]] = [:]
        for trip in destinationTrips {
            guard let completed = trip.completedAt,
                  let next = eligible.first(where: {
                      $0.id != trip.id && ($0.acceptedAt ?? .distantPast) > completed
                  }),
                  let nextAccepted = next.acceptedAt else { continue }
            let minutes = nextAccepted.timeIntervalSince(completed) / 60
            guard minutes > 0, minutes <= 45 else { continue }
            samplesByDay[calendar.startOfDay(for: completed), default: []].append(minutes)
        }

        let sampleCount = samplesByDay.values.reduce(0) { $0 + $1.count }
        guard samplesByDay.count >= 3, sampleCount >= 5 else { return nil }
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
        }
        let dailyMedians = samplesByDay.values.map(median)
        let minutes = median(dailyMedians)
        guard minutes.isFinite else { return nil }
        return .init(minutes: max(0, min(45, minutes)), samples: sampleCount, days: samplesByDay.count)
    }

    // A scenario, not a learned probability: maximum empty minutes affordable
    // at a specified empty distance while maintaining the driver's target.
    static func affordableEmptyMinutes(fare: Double, tripMinutes: Double, tripKm: Double,
                                       emptyKm: Double, fuelPerKm: Double, targetPerHour: Double) -> Double? {
        guard [fare, tripMinutes, tripKm, emptyKm, fuelPerKm, targetPerHour].allSatisfy({ $0.isFinite && $0 >= 0 }),
              tripMinutes > 0, targetPerHour > 0 else { return nil }
        return (fare - (tripKm + emptyKm) * fuelPerKm) * 60 / targetPerHour - tripMinutes
    }
}

    
// Duration calibration learned from real completed trips, not synthetic training data.
// Fit on older days; require improvement on a separate recent day.
struct RadarDurationCalibration: Codable, Equatable {
    let slope: Double
    let intercept: Double
    let samples: Int
    let newest: Date

    static func fit(receipts: [RadarReceipt], now: Date) -> Self? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        var seen = Set<String>()
        let rows = receipts.compactMap { r -> (Date, Double, Double)? in
            guard let start = r.acceptedAt, let end = r.completedAt, let offer = r.offer,
                  r.cancelledAt == nil, r.status == .received, end <= now,
                  now.timeIntervalSince(end) <= 28 * 86400, end > start,
                  offer.minutes.isFinite, offer.minutes >= 2, offer.minutes <= 180,
                  seen.insert(r.id).inserted else { return nil }
            let actual = end.timeIntervalSince(start) / 60
            guard actual >= 2, actual <= 240, actual / offer.minutes >= 0.5,
                  actual / offer.minutes <= 3 else { return nil }
            return (end, offer.minutes, actual)
        }.sorted { $0.0 < $1.0 }
        guard rows.count >= 20, let newest = rows.last?.0 else { return nil }
        let days = Set(rows.map { calendar.startOfDay(for: $0.0) })
        guard days.count >= 4 else { return nil }
        let split = calendar.startOfDay(for: newest)
        let train = rows.filter { $0.0 < split }, holdout = rows.filter { $0.0 >= split }
        guard train.count >= 15, holdout.count >= 5 else { return nil }
        let n = Double(train.count)
        let x = train.reduce(0.0) { $0 + $1.1 } / n
        let y = train.reduce(0.0) { $0 + $1.2 } / n
        let variance = train.reduce(0.0) { $0 + pow($1.1 - x, 2) }
        guard variance > 1 else { return nil }
        let covariance = train.reduce(0.0) { $0 + ($1.1 - x) * ($1.2 - y) }
        let slope = min(2, max(0.5, covariance / variance))
        let intercept = min(15, max(-10, y - slope * x))
        let baseline = holdout.reduce(0.0) { $0 + abs($1.1 - $1.2) }
        let error = holdout.reduce(0.0) { $0 + abs(intercept + slope * $1.1 - $1.2) }
        guard baseline > 0, error < baseline * 0.95 else { return nil }
        return .init(slope: slope, intercept: intercept, samples: rows.count, newest: newest)
    }

    // Do not relax the driver's financial floor or double-count the regional correction.
    static func adjustedTarget(base: Double, regional: Double, minutes: Double, predicted: Double) -> Double {
        guard base.isFinite, regional.isFinite, minutes.isFinite, minutes > 0,
              predicted.isFinite, predicted > 0 else { return regional }
        return max(regional, base * min(1.20, max(1, predicted / minutes)))
    }

    // Minimal Core ML GLM model encoded according to Apple's public protobuf format.
    func modelData() -> Data {
        func v(_ value: UInt64) -> Data {
            var n = value, bytes = Data()
            while n >= 128 { bytes.append(UInt8(n & 127) | 128); n >>= 7 }
            bytes.append(UInt8(n)); return bytes
        }
        func field(_ number: UInt64, _ bytes: Data) -> Data {
            v(number * 8 + 2) + v(UInt64(bytes.count)) + bytes
        }
        func scalar(_ number: UInt64, _ value: UInt64) -> Data { v(number * 8) + v(value) }
        func double(_ value: Double) -> Data {
            var bits = value.bitPattern.littleEndian
            return withUnsafeBytes(of: &bits) { Data($0) }
        }
        func feature(_ name: String) -> Data {
            field(1, Data(name.utf8)) + field(3, field(2, Data()))
        }
        let description = field(1, feature("minutes")) + field(10, feature("actualMinutes"))
            + field(11, Data("actualMinutes".utf8))
        let glm = field(1, field(1, double(slope))) + field(2, double(intercept))
        return scalar(1, 1) + field(2, description) + field(300, glm)
    }
}

#if canImport(CoreML)
import CoreML

// Training/compilation occurs in the host app, never in the ReplayKit frame loop.
// The extension loads the immutable compiled model and performs only inference.
final class RadarCoreMLDuration {
    private var model: MLModel?
    private var loadedKey: String?
    private var checkedAt = Date.distantPast
    private static let queue = DispatchQueue(label: "radar.coreml.training", qos: .utility)
    private static var lastTraining = Date.distantPast
    private static let metadataName = "duration-calibration.json"

    static func refreshInHost() {
        queue.async {
            let now = Date()
            guard now.timeIntervalSince(lastTraining) >= 300 else { return }
            lastTraining = now
            guard let root = RadarEnvironment.sharedContainerURL else { return }
            let receipts = RadarEnvironment.paymentStore?.load().receipts ?? []
            let metadata = root.appendingPathComponent(metadataName)
            guard let fit = RadarDurationCalibration.fit(receipts: receipts, now: now) else {
                try? FileManager.default.removeItem(at: metadata)
                return
            }
            let key = modelKey(fit)
            let destination = root.appendingPathComponent(key + ".mlmodelc")
            if let data = try? Data(contentsOf: metadata),
               let saved = try? JSONDecoder().decode(RadarDurationCalibration.self, from: data),
               saved == fit, FileManager.default.fileExists(atPath: destination.path) { return }
            do {
                let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mlmodel")
                defer { try? FileManager.default.removeItem(at: source) }
                try fit.modelData().write(to: source, options: .atomic)
                let compiled = try MLModel.compileModel(at: source)
                defer { try? FileManager.default.removeItem(at: compiled) }
                if !FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.copyItem(at: compiled, to: destination)
                }
                // Publish metadata only after Core ML has accepted the compiled model.
                let config = MLModelConfiguration()
                config.computeUnits = .cpuOnly
                _ = try MLModel(contentsOf: destination, configuration: config)
                try JSONEncoder().encode(fit).write(to: metadata, options: .atomic)
            } catch {
                // Keep financial rules as fallback; never fabricate a prediction.
                try? FileManager.default.removeItem(at: metadata)
            }
        }
    }

    private static func modelKey(_ fit: RadarDurationCalibration) -> String {
        "duration-v1-" + String(fit.newest.timeIntervalSince1970.bitPattern, radix: 16)
            + "-" + String(fit.slope.bitPattern, radix: 16)
            + "-" + String(fit.intercept.bitPattern, radix: 16)
    }

    func predict(minutes: Double, now: Date) -> Double? {
        guard minutes.isFinite, minutes >= 2, minutes <= 180 else { return nil }
        if now.timeIntervalSince(checkedAt) >= 60 {
            checkedAt = now
            let root = RadarEnvironment.sharedContainerURL
            if let root, let data = try? Data(contentsOf: root.appendingPathComponent(Self.metadataName)),
               let fit = try? JSONDecoder().decode(RadarDurationCalibration.self, from: data),
               now.timeIntervalSince(fit.newest) >= 0, now.timeIntervalSince(fit.newest) <= 7 * 86400 {
                let key = Self.modelKey(fit)
                if loadedKey != key || model == nil {
                    let config = MLModelConfiguration()
                    config.computeUnits = .cpuOnly
                    model = try? MLModel(contentsOf: root.appendingPathComponent(key + ".mlmodelc"), configuration: config)
                    loadedKey = model == nil ? nil : key
                }
            } else { model = nil; loadedKey = nil }
        }
        guard let model,
              let input = try? MLDictionaryFeatureProvider(dictionary: ["minutes": MLFeatureValue(double: minutes)]),
              let output = try? model.prediction(from: input),
              let result = output.featureValue(for: "actualMinutes")?.doubleValue,
              result.isFinite, result > 0 else { return nil }
        return result
    }
}
#endif
