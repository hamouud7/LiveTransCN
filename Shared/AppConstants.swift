import Foundation

enum AppConstants {
    /// Must match `com.apple.security.application-groups` in both entitlements files.
    static let appGroupID = "group.com.livetranscn.shared"

    /// Must match the ReplayKit Broadcast Upload Extension bundle identifier.
    static let broadcastExtensionBundleID = "com.livetranscn.app.BroadcastExtension"

    /// Keychain service identifier (shared between main app and extension when signed with same team).
    static let keychainService = "com.livetranscn.shared.apikeys"

    enum DefaultsKey {
        static let settings = "ltcn.settings.v1"
        static let broadcastState = "ltcn.broadcast.state.v1"
        static let latestInterim = "ltcn.broadcast.interim.v1"
        static let latestSegments = "ltcn.broadcast.segments.v1"
        static let savedSessions = "ltcn.history.sessions.v1"
        static let lastError = "ltcn.broadcast.error.v1"
        static let fallbackGeminiKey = "ltcn.apikey.gemini.fallback"
        static let fallbackOpenAIKey = "ltcn.apikey.openai.fallback"
    }

    enum DarwinNotification {
        static let stateChanged = "com.livetranscn.notify.stateChanged"
        static let interimUpdated = "com.livetranscn.notify.interimUpdated"
        static let segmentAdded = "com.livetranscn.notify.segmentAdded"
        static let errorOccurred = "com.livetranscn.notify.errorOccurred"
    }

    enum Defaults {
        static let geminiLiveTranscribeModel = "gemini-transcribe-live-1"
        static let geminiLiveAudioModel = "gemini-live-1"
        static let geminiTextModel = "gemini-3.5-flash-lite"
        static let openAIRealtimeModel = "gpt-realtime-2.1-mini"
        static let openAITextModel = "gpt-4.1-mini"
    }

    static let maxLiveFeedSegments = 120
    static let maxSavedSessions = 50
}
