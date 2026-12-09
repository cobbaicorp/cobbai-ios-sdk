import Foundation
import Security

struct PushRegistration: Codable, Equatable, Sendable {
    var baseURL: String
    var chatId: String
    var token: String
    var provider: String
    var secret: String

    var key: String { [baseURL, chatId, provider, token].joined(separator: "|") }
}

struct PushLogoutState: Codable, Equatable, Sendable {
    var registrations: [PushRegistration] = []
    var pending: [PushRegistration] = []
}

protocol PushLogoutStore: Sendable {
    func load() -> PushLogoutState?
    func save(_ state: PushLogoutState)
}

protocol PushLogoutSender: Sendable {
    func send(_ registration: PushRegistration) async -> Bool
}

@MainActor
final class PushLogout {
    static let shared = PushLogout(store: KeychainPushLogoutStore(), sender: HTTPPushLogoutSender())

    private let store: PushLogoutStore
    private let sender: PushLogoutSender
    private var state: PushLogoutState
    private var loaded = false
    private var loggedOutBeforeLoad = false
    private var loggedOut = false
    private var flushing: Task<Void, Never>?

    init(store: PushLogoutStore, sender: PushLogoutSender) {
        self.store = store
        self.sender = sender
        self.state = PushLogoutState()
        ensureLoaded()
    }

    var snapshot: PushLogoutState { state }

    func remember(_ registration: PushRegistration) {
        ensureLoaded()
        if loggedOut {
            state.pending = Self.uniqueLatest(state.pending + [registration])
        } else {
            state.registrations = Self.uniqueLatest(state.registrations + [registration])
        }
        persist()
        flush()
    }

    func logout() async {
        ensureLoaded()
        loggedOut = true
        if !loaded { loggedOutBeforeLoad = true }
        if !state.registrations.isEmpty {
            state.pending = Self.uniqueLatest(state.pending + state.registrations)
            state.registrations = []
            persist()
        }
        await flush().value
    }

    func resume() {
        loggedOut = false
    }

    private func ensureLoaded() {
        guard !loaded, let stored = store.load() else { return }
        loaded = true
        let storedRegistrations = loggedOutBeforeLoad ? [] : stored.registrations
        let storedPending = loggedOutBeforeLoad ? stored.pending + stored.registrations : stored.pending
        state = PushLogoutState(
            registrations: Self.uniqueLatest(storedRegistrations + state.registrations),
            pending: Self.uniqueLatest(storedPending + state.pending)
        )
        if state != stored { store.save(state) }
    }

    private func persist() {
        ensureLoaded()
        guard loaded else { return }
        store.save(state)
    }

    @discardableResult
    func flush() -> Task<Void, Never> {
        let previous = flushing
        let run = Task { @MainActor [weak self] in
            await previous?.value
            await self?.sendPending()
        }
        flushing = run
        return run
    }

    private func sendPending() async {
        ensureLoaded()
        let batch = state.pending
        guard !batch.isEmpty else { return }

        let sender = sender
        let answered = await withTaskGroup(of: String?.self) { group in
            for registration in batch {
                group.addTask { await sender.send(registration) ? registration.key : nil }
            }
            var keys: Set<String> = []
            for await key in group {
                if let key { keys.insert(key) }
            }
            return keys
        }

        guard !answered.isEmpty else { return }
        state.pending.removeAll { answered.contains($0.key) }
        persist()
    }

    static func uniqueLatest(_ registrations: [PushRegistration]) -> [PushRegistration] {
        var result: [PushRegistration] = []
        for registration in registrations {
            result.removeAll { $0.key == registration.key }
            result.append(registration)
        }
        return result
    }
}

struct HTTPPushLogoutSender: PushLogoutSender {
    static let timeout: TimeInterval = 15
    static let path = "/connectors/chats/push_tokens"

    private let configuration: URLSessionConfiguration
    private let timeout: TimeInterval

    init(configuration: URLSessionConfiguration = .ephemeral, timeout: TimeInterval = HTTPPushLogoutSender.timeout) {
        let configuration = configuration.copy() as! URLSessionConfiguration
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        self.configuration = configuration
        self.timeout = timeout
    }

    func send(_ registration: PushRegistration) async -> Bool {
        guard var request = Self.request(for: registration) else { return true }
        request.timeoutInterval = timeout

        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            #if DEBUG
            if (400..<500).contains(http.statusCode), Self.isFinalAnswer(http.statusCode) {
                print("[cobbai][push] logout refused by the server (\(http.statusCode)): dropped. A proxy that strips the body of DELETE requests answers 400.")
            }
            #endif
            return Self.isFinalAnswer(http.statusCode)
        } catch {
            return false
        }
    }

    static func request(for registration: PushRegistration) -> URLRequest? {
        guard let url = URL(string: registration.baseURL + path) else { return nil }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpShouldHandleCookies = false
        request.httpBody = Data(NativeToWebScript.json([
            "chat_id": registration.chatId,
            "token": registration.token,
            "provider": registration.provider,
            "unregister_secret": registration.secret,
            "sdk_version": SDKVersion.current,
            "sdk_name": SDKVersion.name,
        ]).utf8)
        return request
    }

    static func isFinalAnswer(_ status: Int) -> Bool {
        status != 408 && status != 429 && status < 500
    }
}

struct KeychainPushLogoutStore: PushLogoutStore {
    static let service = "com.cobbai.chat.push"

    private let account: String

    init(account: String = "logout.v1") {
        self.account = account
    }

    func load() -> PushLogoutState? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let state = try? JSONDecoder().decode(PushLogoutState.self, from: data) else {
                return PushLogoutState()
            }
            return state
        case errSecItemNotFound:
            return PushLogoutState()
        default:
            return nil
        }
    }

    func save(_ state: PushLogoutState) {
        write(state)
    }

    @discardableResult
    func write(_ state: PushLogoutState) -> OSStatus {
        guard let data = try? JSONEncoder().encode(state) else { return errSecParam }

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(baseQuery.merging(attributes) { $1 } as CFDictionary, nil)
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
        ]
    }
}
