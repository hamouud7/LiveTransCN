import Foundation
import Security

/// Thread-safe persistence & cross-process IPC helper shared between the main app
/// and the ReplayKit Broadcast Upload Extension.
final class SharedStore {
    static let shared = SharedStore()

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let lock = NSLock()

    private init() {
        defaults = UserDefaults(suiteName: AppConstants.appGroupID) ?? .standard
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    // MARK: - Settings

    func loadSettings() -> AppSettings {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: AppConstants.DefaultsKey.settings),
              let value = try? decoder.decode(AppSettings.self, from: data) else {
            return .default
        }
        return value
    }

    func saveSettings(_ settings: AppSettings) {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? encoder.encode(settings) {
            defaults.set(data, forKey: AppConstants.DefaultsKey.settings)
        }
    }

    // MARK: - API Keys (Keychain with safe App Group fallback for unsigned sideloaded builds)

    func apiKey(forGemini: Bool) -> String {
        let account = forGemini ? "gemini_api_key" : "openai_api_key"
        if let key = readKeychain(account: account), !key.isEmpty {
            return key
        }
        lock.lock()
        defer { lock.unlock() }
        let fallbackKey = forGemini
            ? AppConstants.DefaultsKey.fallbackGeminiKey
            : AppConstants.DefaultsKey.fallbackOpenAIKey
        return defaults.string(forKey: fallbackKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    func saveAPIKey(_ value: String, forGemini: Bool) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = forGemini ? "gemini_api_key" : "openai_api_key"
        let savedInKeychain = writeKeychain(account: account, value: trimmed)

        // Keep an App Group fallback so Broadcast Extension still receives the key
        // when signed without matching keychain-access-groups (e.g. free sideloading).
        lock.lock()
        defer { lock.unlock() }
        let fallbackKey = forGemini
            ? AppConstants.DefaultsKey.fallbackGeminiKey
            : AppConstants.DefaultsKey.fallbackOpenAIKey
        if !savedInKeychain || !trimmed.isEmpty {
            defaults.set(trimmed, forKey: fallbackKey)
        }
        if trimmed.isEmpty {
            defaults.removeObject(forKey: fallbackKey)
        }
    }

    // MARK: - Live Broadcast State

    func broadcastState() -> BroadcastState {
        lock.lock()
        defer { lock.unlock() }
        guard let raw = defaults.string(forKey: AppConstants.DefaultsKey.broadcastState),
              let state = BroadcastState(rawValue: raw) else {
            return .idle
        }
        return state
    }

    func setBroadcastState(_ state: BroadcastState) {
        lock.lock()
        defaults.set(state.rawValue, forKey: AppConstants.DefaultsKey.broadcastState)
        lock.unlock()
        postDarwinNotification(AppConstants.DarwinNotification.stateChanged)
    }

    func setLastError(_ message: String?) {
        lock.lock()
        if let message, !message.isEmpty {
            defaults.set(message, forKey: AppConstants.DefaultsKey.lastError)
        } else {
            defaults.removeObject(forKey: AppConstants.DefaultsKey.lastError)
        }
        lock.unlock()
        if message != nil {
            postDarwinNotification(AppConstants.DarwinNotification.errorOccurred)
        }
    }

    func lastError() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return defaults.string(forKey: AppConstants.DefaultsKey.lastError)
    }

    // MARK: - Live Interim & Finalized Segments

    func setInterim(_ payload: InterimPayload?) {
        lock.lock()
        if let payload, let data = try? encoder.encode(payload) {
            defaults.set(data, forKey: AppConstants.DefaultsKey.latestInterim)
        } else {
            defaults.removeObject(forKey: AppConstants.DefaultsKey.latestInterim)
        }
        lock.unlock()
        postDarwinNotification(AppConstants.DarwinNotification.interimUpdated)
    }

    func loadInterim() -> InterimPayload? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: AppConstants.DefaultsKey.latestInterim) else {
            return nil
        }
        return try? decoder.decode(InterimPayload.self, from: data)
    }

    func loadLiveSegments() -> [TranscriptSegment] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: AppConstants.DefaultsKey.latestSegments),
              let list = try? decoder.decode([TranscriptSegment].self, from: data) else {
            return []
        }
        return list
    }

    func appendLiveSegment(_ segment: TranscriptSegment) {
        lock.lock()
        var current: [TranscriptSegment] = []
        if let data = defaults.data(forKey: AppConstants.DefaultsKey.latestSegments),
           let decoded = try? decoder.decode([TranscriptSegment].self, from: data) {
            current = decoded
        }
        current.append(segment)
        if current.count > AppConstants.maxLiveFeedSegments {
            current = Array(current.suffix(AppConstants.maxLiveFeedSegments))
        }
        if let encoded = try? encoder.encode(current) {
            defaults.set(encoded, forKey: AppConstants.DefaultsKey.latestSegments)
        }
        lock.unlock()
        postDarwinNotification(AppConstants.DarwinNotification.segmentAdded)
    }

    func clearLiveSegments() {
        lock.lock()
        defaults.removeObject(forKey: AppConstants.DefaultsKey.latestSegments)
        defaults.removeObject(forKey: AppConstants.DefaultsKey.latestInterim)
        lock.unlock()
        postDarwinNotification(AppConstants.DarwinNotification.segmentAdded)
    }

    // MARK: - Saved History Sessions

    func loadSavedSessions() -> [SavedSession] {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: AppConstants.DefaultsKey.savedSessions),
              let list = try? decoder.decode([SavedSession].self, from: data) else {
            return []
        }
        return list
    }

    func saveSessions(_ sessions: [SavedSession]) {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = Array(sessions.prefix(AppConstants.maxSavedSessions))
        if let encoded = try? encoder.encode(trimmed) {
            defaults.set(encoded, forKey: AppConstants.DefaultsKey.savedSessions)
        }
    }

    // MARK: - Darwin Notifications

    func postDarwinNotification(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    // MARK: - Keychain Helpers

    private func readKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    private func writeKeychain(account: String, value: String) -> Bool {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(baseQuery as CFDictionary)
        guard !value.isEmpty, let data = value.data(using: .utf8) else {
            return true
        }
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        return status == errSecSuccess
    }
}
