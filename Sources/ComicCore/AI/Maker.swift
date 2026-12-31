import Foundation
import Security

/// Keys live in the login keychain and go nowhere but the service they belong to.
public enum Keychain {
    public static func read(_ account: String) -> String {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "Suddenly", kSecAttrAccount: account, kSecReturnData: true,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    public static func write(_ account: String, _ value: String) -> Bool {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "Suddenly", kSecAttrAccount: account]
        guard !value.isEmpty else {
            let s = SecItemDelete(query as CFDictionary)
            return s == errSecSuccess || s == errSecItemNotFound
        }
        let data = [kSecValueData: Data(value.utf8)] as CFDictionary
        let s = SecItemUpdate(query as CFDictionary, data)
        return s == errSecItemNotFound
            ? SecItemAdd(query.merging([kSecValueData: Data(value.utf8)]) { a, _ in a } as CFDictionary, nil) == errSecSuccess
            : s == errSecSuccess
    }
}

/// Who writes and draws: Suddenly's own AI, through the person's account, or a service they have a key for.
public enum Maker: String, CaseIterable, Sendable {
    case account, key

    /// The app's settings, also when this is the helper inside it.
    static var settings: UserDefaults {
        Bundled.app?.bundleIdentifier.flatMap { $0 == Bundle.main.bundleIdentifier ? nil : UserDefaults(suiteName: $0) } ?? .standard
    }

    /// What was picked in Settings. Before anybody has, whatever is set up.
    public static func chosen() -> Maker {
        settings.string(forKey: "maker").flatMap(Maker.init) ?? (Connection.load() == nil ? .key : .account)
    }

    /// For the helper. The app keeps its own copy of all this, so it can show it.
    func ai() -> OpenRouter? {
        #if DEBUG
        // Rehearsals never touch the keychain.
        if let s = ProcessInfo.processInfo.environment["SUDDENLY_FAKE_AI"] {
            return s.isEmpty ? nil : OpenRouter(key: "test", base: URL(string: s)!.appendingPathComponent("api/v1"))
        }
        #endif
        switch self {
        case .account: return Connection.load()?.cloud.ai
        case .key:
            let base = Self.settings.string(forKey: "server").flatMap(URL.init) ?? OpenRouter.standard
            let key = Keychain.read("openrouter")
            guard !key.isEmpty || base.host != "openrouter.ai" else { return nil }
            return OpenRouter(key: key, base: base, imageModel: Self.settings.string(forKey: "imageModel") ?? OpenRouter.imageModels[0])
        }
    }
}
