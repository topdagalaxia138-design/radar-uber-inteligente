import Foundation

enum RadarRuntimePolicy {
    static func frameInterval(thermalLevel: Int) -> Double {
        switch thermalLevel {
        case 1: return 0.9
        case 2: return 1.2
        case 3: return .infinity
        default: return 0.6
        }
    }
    // Bound expensive OCR on unchanged frames and on screens without offer/payment evidence.
    static func unchangedFrameInterval(thermalLevel: Int) -> Double {
        thermalLevel >= 2 ? 8 : thermalLevel == 1 ? 6 : 5
    }
    static func recoveryInterval(thermalLevel: Int) -> Double {
        thermalLevel >= 2 ? 12 : thermalLevel == 1 ? 10 : 8
    }
    static func minimumTextHeight(thermalLevel: Int, fast: Bool) -> Float {
        fast ? 0.008 : 0.005
    }
    static func shouldStopForHeat(thermalLevel: Int) -> Bool { thermalLevel >= 3 }

    static func needsAccurateRead(offer: Bool, payment: Bool, finance: Bool,
                                  secondsSinceFallback: Double, thermalLevel: Int = 0) -> Bool {
        offer || payment || finance || (thermalLevel < 2 && secondsSinceFallback >= recoveryInterval(thermalLevel: thermalLevel))
    }
    static func canRetryFailedNotice(age: Double, secondsSinceFailure: Double, alreadyRetried: Bool) -> Bool {
        !alreadyRetried && age >= 0 && age < 6 && secondsSinceFailure >= 1
    }
}

struct RadarRuntimeEvent: Codable {
    let date: Date
    let stage: String
    let message: String
}

struct RadarRuntimeDiagnostics: Codable {
    var thermal = "Não informado"
    var skippedFrames = 0
    var fastReads = 0
    var accurateReads = 0
    var events: [RadarRuntimeEvent] = []
}

extension RadarReadingSnapshot {
    mutating func runtimeEvent(_ stage: String, _ message: String, at date: Date = Date()) {
        if runtime == nil { runtime = RadarRuntimeDiagnostics() }
        runtime?.events.append(.init(date: date, stage: stage, message: message))
        if let count = runtime?.events.count, count > 24 { runtime?.events.removeFirst(count - 24) }
    }
}
