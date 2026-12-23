import Foundation
import Combine
import SwiftUI
import UIKit

@MainActor
final class LiveSessionViewModel: ObservableObject {
    @Published var settings: AppSettings
    @Published var geminiAPIKey: String
    @Published var openAIAPIKey: String
    @Published var broadcastState: BroadcastState = .idle
    @Published var interim: InterimPayload?
    @Published var segments: [TranscriptSegment] = []
    @Published var savedSessions: [SavedSession] = []
    @Published var lastError: String?
    @Published var isDemoRunning = false

    let pipController = PiPSubtitleController()

    private let store = SharedStore.shared
    private var demoTask: Task<Void, Never>?
    private var activeSessionStart: Date?
    private var observerRegistered = false

    init() {
        self.settings = store.loadSettings()
        self.geminiAPIKey = store.apiKey(forGemini: true)
        self.openAIAPIKey = store.apiKey(forGemini: false)
        self.savedSessions = store.loadSavedSessions()
        syncFromSharedStore()
        registerDarwinObservers()
        updateIdleTimer()
    }

    deinit {
        demoTask?.cancel()
        if observerRegistered {
            CFNotificationCenterRemoveEveryObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                Unmanaged.passUnretained(self).toOpaque()
            )
        }
    }

    // MARK: - Computed Properties

    var hasActiveAPIKey: Bool {
        if settings.providerMode.requiresOpenAIKey {
            return !openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                   !geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var latestSubtitleArabic: String {
        if let preview = interim?.arabicPreview, !preview.isEmpty {
            return preview
        }
        return segments.last?.arabicTranslation ?? ""
    }

    var latestSubtitleChinese: String? {
        if let cn = interim?.chineseText, !cn.isEmpty {
            return cn
        }
        return segments.last?.chineseText
    }

    // MARK: - Settings & Keys

    func saveSettings() {
        store.saveSettings(settings)
        updateIdleTimer()
        pushToPiP()
    }

    func saveAPIKeys() {
        store.saveAPIKey(geminiAPIKey, forGemini: true)
        store.saveAPIKey(openAIAPIKey, forGemini: false)
    }

    func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake && (broadcastState == .listening || isDemoRunning)
    }

    // MARK: - Session Management

    func syncFromSharedStore() {
        let newState = store.broadcastState()
        let wasListening = (broadcastState == .listening)
        broadcastState = newState
        interim = store.loadInterim()
        segments = store.loadLiveSegments()
        lastError = store.lastError()

        if newState == .listening && activeSessionStart == nil {
            activeSessionStart = Date()
        } else if wasListening && newState == .idle {
            autoSaveCurrentSessionIfNeeded()
        }

        updateIdleTimer()
        pushToPiP()
    }

    func clearCurrentFeed() {
        autoSaveCurrentSessionIfNeeded()
        store.clearLiveSegments()
        segments = []
        interim = nil
        lastError = nil
        store.setLastError(nil)
        pushToPiP()
    }

    func saveCurrentSessionManually(title: String? = nil) {
        guard !segments.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ar_EG")
        formatter.dateFormat = "d MMM • h:mm a"
        let session = SavedSession(
            startedAt: activeSessionStart ?? segments.first?.timestamp ?? Date(),
            endedAt: Date(),
            title: title ?? "لايف صيني - \(formatter.string(from: Date()))",
            segments: segments
        )
        savedSessions.insert(session, at: 0)
        store.saveSessions(savedSessions)
        activeSessionStart = nil
    }

    func deleteSession(at offsets: IndexSet) {
        savedSessions.remove(atOffsets: offsets)
        store.saveSessions(savedSessions)
    }

    func exportText(for session: SavedSession) -> String {
        var lines: [String] = ["# \(session.title)", ""]
        for seg in session.segments {
            lines.append("المصري: \(seg.arabicTranslation)")
            if !seg.chineseText.isEmpty {
                lines.append("الصيني: \(seg.chineseText)")
            }
            if let pinyin = seg.pinyin, !pinyin.isEmpty {
                lines.append("النطق: \(pinyin)")
            }
            if let note = seg.slangNote, !note.isEmpty {
                lines.append("معلومة: \(note)")
            }
            lines.append("---")
        }
        return lines.joined(separator: "\n")
    }

    private func autoSaveCurrentSessionIfNeeded() {
        guard segments.count >= 2 else { return }
        saveCurrentSessionManually()
    }

    // MARK: - PiP Sync

    func pushToPiP() {
        pipController.update(
            arabic: latestSubtitleArabic,
            chinese: latestSubtitleChinese,
            statusText: isDemoRunning ? "تجربة • Gen Z مصري" : broadcastState.labelAR,
            isListening: broadcastState == .listening || isDemoRunning,
            settings: settings
        )
    }

    // MARK: - Interactive Demo Mode (test subtitles + PiP immediately without an API key!)

    func toggleDemoMode() {
        if isDemoRunning {
            demoTask?.cancel()
            demoTask = nil
            isDemoRunning = false
            interim = nil
            pushToPiP()
            updateIdleTimer()
            return
        }

        isDemoRunning = true
        broadcastState = .listening
        segments = []
        lastError = nil
        updateIdleTimer()

        let sampleLines: [(cn: String, pinyin: String, ar: String, literal: String, tone: String, note: String?)] = [
            (
                "家人们谁懂啊，今天这波福利简直yyds！",
                "jiā rén men shéi dǒng a, jīn tiān zhè bō fú lì jiǎn zhí yyds!",
                "يا جماعة حد يستوعب؟ عرض النهاردة مالوش حل بجد!",
                "يا أفراد العائلة من يفهم؟ عرض اليوم هو الإله الأبدي!",
                "بيع لايف / حماس",
                "yyds = أسطورة / حاجة فوق الوصف"
            ),
            (
                "尊嘟假嘟？这个价格直接给我看破防了！",
                "zūn dū jiǎ dū? zhè ge jià gé zhí jiē gěi wǒ kàn pò fáng le!",
                "بجد ولا بتشتغلني؟ السعر ده فجر دماغي حرفياً!",
                "أهذا حقيقي أم مزيف؟ هذا السعر اخترق دفاعاتي!",
                "صدمة",
                "尊嘟假嘟 = نطق كيوت لـ 真的假的 (بجد ولا هزار؟)"
            ),
            (
                "准备好手速，321上链接，手慢无啊老铁！",
                "zhǔn bèi hǎo shǒu sù, 3 2 1 shàng liàn jiē, shǒu màn wú a lǎo tiě!",
                "جهّز إيدك.. ٣ ٢ ١ نزل اللينك، اللي هينام مش هيلحق يا رجالة!",
                "استعد بسرعة اليد، 3 2 1 ارفع الرابط، من يبطئ لن يجد!",
                "بيع لايف",
                "老铁 = يا صاحبي / يا رجالة (مشهورة في لايفات الصين)"
            ),
            (
                "哈哈哈哈笑死我了，主播今天真是个显眼包！",
                "hā hā hā hā xiào sǐ wǒ le, zhǔ bō jīn tiān zhēn shì gè xiǎn yǎn bāo!",
                "هههه هموت من الضحك، المذيع النهاردة عامل جو ومجنن اللايف!",
                "أضحكني حتى الموت، المذيع اليوم شخص بارز مضحك!",
                "هزار",
                "显眼包 = شخص عامل شو وخاطف الأنظار"
            ),
            (
                "别太内卷了，今晚咱们就躺平放松一下吧。",
                "bié tài nèi juǎn le, jīn wǎn zán men jiù tǎng píng fàng sōng yī xià ba.",
                "كفاية طحن بقى، الليلة دي نفصل دماغنا ونقضيها على الرايق.",
                "لا تنخرط في تنافس مفرط، الليلة لنسترح ونسترخِ.",
                "روقان",
                "内卷 = طحن ومنافسة مميتة • 躺平 = ريّح دماغك وكبّر"
            )
        ]

        demoTask = Task { [weak self] in
            guard let self else { return }
            for line in sampleLines {
                guard !Task.isCancelled else { break }
                self.interim = InterimPayload(chineseText: line.cn, arabicPreview: "جاري الترجمة...", updatedAt: Date())
                self.pushToPiP()
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { break }

                let seg = TranscriptSegment(
                    chineseText: line.cn,
                    arabicTranslation: line.ar,
                    literalArabic: line.literal,
                    pinyin: line.pinyin,
                    slangNote: line.note,
                    detectedTone: line.tone,
                    isFinal: true
                )
                self.interim = nil
                self.segments.append(seg)
                self.pushToPiP()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
            if !Task.isCancelled {
                self.isDemoRunning = false
                self.broadcastState = .idle
                self.pushToPiP()
                self.updateIdleTimer()
            }
        }
    }

    // MARK: - Darwin Notification Listener

    private func registerDarwinObservers() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        let names = [
            AppConstants.DarwinNotification.stateChanged,
            AppConstants.DarwinNotification.interimUpdated,
            AppConstants.DarwinNotification.segmentAdded,
            AppConstants.DarwinNotification.errorOccurred
        ]

        for name in names {
            CFNotificationCenterAddObserver(
                center,
                observer,
                { _, observerPtr, _, _, _ in
                    guard let observerPtr else { return }
                    let vm = Unmanaged<LiveSessionViewModel>.fromOpaque(observerPtr).takeUnretainedValue()
                    Task { @MainActor in
                        vm.syncFromSharedStore()
                    }
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        observerRegistered = true
    }
}
