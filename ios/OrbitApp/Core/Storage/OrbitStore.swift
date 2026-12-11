import Foundation
import Combine

/// 本地持久化：token、账户、会话、规则、光子账本（对齐 Android Room + DataStore）
final class OrbitStore: ObservableObject {
    static let shared = OrbitStore()

    @Published var token: String? {
        didSet { UserDefaults.standard.set(token, forKey: "orbit_token") }
    }
    @Published var hasConsented: Bool {
        didSet { UserDefaults.standard.set(hasConsented, forKey: "orbit_consented") }
    }
    @Published var sessions: [OrbitSession] = [] {
        didSet { save(sessions, forKey: "orbit_sessions") }
    }
    @Published var appRules: [AppRule] = [] {
        didSet { save(appRules, forKey: "orbit_app_rules") }
    }

    private init() {
        self.token = UserDefaults.standard.string(forKey: "orbit_token")
        self.hasConsented = UserDefaults.standard.bool(forKey: "orbit_consented")
        self.sessions = Self.load([OrbitSession].self, forKey: "orbit_sessions") ?? []
        self.appRules = Self.load([AppRule].self, forKey: "orbit_app_rules") ?? []
    }

    var activeSession: OrbitSession? {
        sessions.first { $0.isActive }
    }

    func saveSession(_ s: OrbitSession) {
        if let idx = sessions.firstIndex(where: { $0.sessionId == s.sessionId }) {
            sessions[idx] = s
        } else {
            sessions.insert(s, at: 0)
        }
    }

    func clearAll() {
        token = nil
        hasConsented = false
        sessions = []
        appRules = []
        UserDefaults.standard.removeObject(forKey: "orbit_device_id")
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
