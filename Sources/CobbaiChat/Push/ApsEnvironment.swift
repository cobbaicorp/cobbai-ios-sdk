import Foundation

enum ApsEnvironment: String, Sendable {
    case sandbox
    case production

    struct Reading: Equatable, Sendable {
        let environment: ApsEnvironment
        let pushEntitled: Bool
    }

    static let current: Reading = {
        #if targetEnvironment(simulator)
        return Reading(environment: .sandbox, pushEntitled: true)
        #else
        let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
        return read(profile: url.flatMap { try? Data(contentsOf: $0) })
        #endif
    }()

    static func read(profile: Data?) -> Reading {
        guard let profile else {
            return Reading(environment: .production, pushEntitled: true)
        }
        guard let plist = embeddedPlist(profile) else {
            return Reading(environment: .production, pushEntitled: true)
        }

        let entitlements = plist["Entitlements"] as? [String: Any]
        switch entitlements?["aps-environment"] as? String {
        case "development": return Reading(environment: .sandbox, pushEntitled: true)
        case "production": return Reading(environment: .production, pushEntitled: true)
        default: return Reading(environment: .production, pushEntitled: false)
        }
    }

    private static func embeddedPlist(_ profile: Data) -> [String: Any]? {
        guard
            let content = String(data: profile, encoding: .isoLatin1),
            let start = content.range(of: "<?xml"),
            let end = content.range(of: "</plist>"),
            start.lowerBound < end.upperBound,
            let data = String(content[start.lowerBound..<end.upperBound]).data(using: .isoLatin1),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else {
            return nil
        }

        return plist as? [String: Any]
    }
}
