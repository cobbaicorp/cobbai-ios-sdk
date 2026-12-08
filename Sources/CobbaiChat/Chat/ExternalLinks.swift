import Foundation

enum ExternalLinks {
    enum Decision: Equatable {
        case allow
        case openExternally(URL)
        case cancel
    }

    static let openableSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    static func isExternallyOpenable(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased() else { return false }
        return openableSchemes.contains(scheme)
    }

    static func decision(for url: URL?, isMainFrame: Bool, baseURL: URL, linkActivated: Bool = false) -> Decision {
        guard isMainFrame else {
            guard linkActivated, let url, isExternallyOpenable(url), Origin(url) != Origin(baseURL) else { return .allow }
            return .openExternally(url)
        }
        guard let url else { return .cancel }

        if isHostDocument(url, baseURL: baseURL) {
            return .allow
        }

        return isExternallyOpenable(url) ? .openExternally(url) : .cancel
    }

    static func newWindowDecision(for url: URL?) -> Decision {
        guard let url, isExternallyOpenable(url) else { return .cancel }
        return .openExternally(url)
    }

    static func isHostDocument(_ url: URL, baseURL: URL) -> Bool {
        if url.absoluteString == "about:blank" { return true }

        return Origin(url) == Origin(baseURL) && normalizedPath(url.path) == normalizedPath(baseURL.path)
    }

    static func acceptsMessage(isMainFrame: Bool, origin: Origin?, baseURL: URL) -> Bool {
        guard isMainFrame, let origin else { return false }
        return origin == Origin(baseURL)
    }

    private static func normalizedPath(_ path: String) -> String {
        var trimmed = path
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed.isEmpty ? "/" : trimmed
    }

    struct Origin: Equatable {
        let scheme: String
        let host: String
        let port: Int

        init?(scheme: String?, host: String?, port: Int?) {
            guard let scheme = scheme?.lowercased(), let host = host?.lowercased(), !host.isEmpty else {
                return nil
            }

            self.scheme = scheme
            self.host = host
            self.port = (port ?? 0) > 0 ? port! : Self.defaultPort(scheme)
        }

        init?(_ url: URL) {
            self.init(scheme: url.scheme, host: url.host, port: url.port)
        }

        private static func defaultPort(_ scheme: String) -> Int {
            switch scheme {
            case "https": return 443
            case "http": return 80
            default: return 0
            }
        }
    }
}
