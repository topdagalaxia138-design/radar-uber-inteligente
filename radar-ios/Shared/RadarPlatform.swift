import Foundation

enum RadarPlatform: String, Codable, CaseIterable {
    case uber = "Uber", ninetyNine = "99", inDrive = "inDrive"

    // Exact product/header evidence only. A fare, address or phone number
    // containing 99 is not platform evidence.
    static func candidates(_ text: String) -> [Self] {
        let lines = text.components(separatedBy: .newlines).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let matches = allCases.filter { platform in
            lines.contains { line in
                switch platform {
                case .uber: return ["uber", "uberx", "uber x", "uber driver", "uber comfort", "uberx exclusivo", "uber x exclusivo"].contains(line)
                case .ninetyNine: return ["99", "99pop", "99 pop", "99 motorista", "99plus", "99 plus", "99negocia"].contains(line)
                case .inDrive: return ["indrive", "in drive", "indrive motorista"].contains(line)
                }
            }
        }
        return matches
    }
    static func identify(_ text: String) -> Self? {
        let matches = candidates(text)
        return matches.count == 1 ? matches.first : nil
    }
}

enum RadarDestinationMaps {
    // No API key, background network calls or paid map requests.
    // Open only on explicit user action; the external provider resolves address.
    static func streetView(latitude: Double, longitude: Double) -> URL? {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        var components = URLComponents()
        components.scheme = "https"; components.host = "www.google.com"; components.path = "/maps/@/"
        components.queryItems = [.init(name: "api", value: "1"), .init(name: "map_action", value: "pano"), .init(name: "viewpoint", value: "\(latitude),\(longitude)")]
        return components.url
    }
    static func streetViewSearch(address: String) -> URL? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, address.count <= 300 else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.google.com"
        components.path = "/maps/search/"
        components.queryItems = [.init(name: "api", value: "1"), .init(name: "query", value: address)]
        return components.url
    }
}
