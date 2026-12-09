import Foundation

enum HostDocument {
    static func normalizedBaseURL(_ url: URL) -> String {
        var string = url.absoluteString
        while string.hasSuffix("/") { string.removeLast() }
        return string
    }

    static func loadBaseURL(for configuration: CobbaiConfiguration) -> URL {
        URL(string: normalizedBaseURL(configuration.baseURL)) ?? configuration.baseURL
    }

    static func initScriptURL(for configuration: CobbaiConfiguration) -> String {
        let query = [
            ("chat_id", configuration.chatId),
            ("embed_version", "v2"),
            ("mode", "mobile_sdk"),
            ("sdk_version", SDKVersion.current),
            ("sdk_name", SDKVersion.name),
        ]
        .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
        .joined(separator: "&")

        return "\(normalizedBaseURL(configuration.baseURL))/connectors/chats/conversations/init?\(query)"
    }

    static func html(for configuration: CobbaiConfiguration, safeArea: WebSafeArea) -> String {
        let serializedConfig = escapeForInlineScript(configJSON(configuration, safeArea: safeArea))
        let scriptSource = escapeForInlineScript(initScriptURL(for: configuration))
        let chatId = escapeForInlineScript(configuration.chatId)

        return """
        <!doctype html>
        <html>
          <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover" />
            <style>
              html, body {
                margin: 0;
                padding: 0;
                width: 100%;
                height: 100%;
                background: transparent;
                -webkit-text-size-adjust: 100%;
              }
              #cobbai-chat-root {
                width: 100%;
                height: 100%;
              }
            </style>
          </head>
          <body>
            <div id="cobbai-chat-root"></div>
            <script>
              (function () {
                var chatId = '\(chatId)';
                var payload = JSON.parse('\(serializedConfig)');
                window.COBBAI_CHAT_CONFIG = window.COBBAI_CHAT_CONFIG || {};
                window.COBBAI_CHAT_CONFIG[chatId] = payload;

                var script = document.createElement('script');
                script.src = '\(scriptSource)';
                script.async = true;
                script.addEventListener('error', function () {
                  if (
                    window.ReactNativeWebView &&
                    typeof window.ReactNativeWebView.postMessage === 'function'
                  ) {
                    window.ReactNativeWebView.postMessage('{"type":"cobbai:error","payload":{"code":"init_script_load_error","message":"Chat script failed to load"}}');
                  }
                });
                document.body.appendChild(script);
              })();
            </script>
          </body>
        </html>
        """
    }

    static func configJSON(_ configuration: CobbaiConfiguration, safeArea: WebSafeArea) -> String {
        var fields: [(String, String)] = []
        if let authToken = configuration.authToken { fields.append(("auth_token", NativeToWebScript.json(authToken))) }
        if let userId = configuration.userId { fields.append(("user_id", NativeToWebScript.json(userId))) }
        if !configuration.metadata.isEmpty {
            fields.append(("metadata", NativeToWebScript.json(configuration.metadata.mapValues(\.jsonValue))))
        }
        if let locale = configuration.locale { fields.append(("locale", NativeToWebScript.json(locale))) }
        fields.append(("safe_area", safeArea.orderedJSON))

        let members = fields.map { "\(NativeToWebScript.json($0.0)):\($0.1)" }
        return "{\(members.joined(separator: ","))}"
    }

    static func escapeForInlineScript(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "${", with: "\\${")
            .replacingOccurrences(of: "</", with: "<\\/")
    }

    static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "*-._ ")
        let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return encoded.replacingOccurrences(of: " ", with: "+")
    }
}

extension CobbaiMetadataValue {
    var jsonValue: Any {
        switch self {
        case .string(let value): return value
        case .number(let value) where !value.isFinite: return NSNull()
        case .number(let value): return value.rounded() == value && abs(value) < 1e15 ? Int(value) as Any : value
        case .bool(let value): return value
        case .null: return NSNull()
        }
    }
}
