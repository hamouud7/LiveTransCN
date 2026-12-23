import Foundation

enum LiveProviderMode: String, Codable, CaseIterable, Identifiable {
    case geminiTranscribeAndTranslate
    case geminiLiveDirect
    case openAIRealtime

    var id: String { rawValue }

    var titleAR: String {
        switch self {
        case .geminiTranscribeAndTranslate:
            return "Gemini Live ASR + ترجمة فائقة (موصى به)"
        case .geminiLiveDirect:
            return "Gemini Live Direct (ترجمة لحظية متصلة)"
        case .openAIRealtime:
            return "OpenAI Realtime (بديل)"
        }
    }

    var shortTitleAR: String {
        switch self {
        case .geminiTranscribeAndTranslate:
            return "Gemini هجين"
        case .geminiLiveDirect:
            return "Gemini مباشر"
        case .openAIRealtime:
            return "OpenAI مباشر"
        }
    }

    var subtitleAR: String {
        switch self {
        case .geminiTranscribeAndTranslate:
            return "أرخص وأدق: يسمع الصيني بـ gemini-transcribe-live-1 ويترجم فوراً لمصري Gen Z."
        case .geminiLiveDirect:
            return "استجابة لحظية من نموذج صوتي مباشر (gemini-live-1) مع تفريغ نصي."
        case .openAIRealtime:
            return "يستخدم OpenAI Realtime WebSocket لو عندك مفتاح OpenAI."
        }
    }

    var requiresOpenAIKey: Bool {
        self == .openAIRealtime
    }
}

enum TranslationVibe: String, Codable, CaseIterable, Identifiable {
    case egyptianGenZ
    case egyptianNatural
    case egyptianGenZUnfiltered
    case modernStandardWithSlang

    var id: String { rawValue }

    var titleAR: String {
        switch self {
        case .egyptianGenZ:
            return "مصري Gen Z (أقرب معنى وڤايب)"
        case .egyptianNatural:
            return "مصري عامي رايق وبسيط"
        case .egyptianGenZUnfiltered:
            return "مصري Gen Z حر (زي نبرة اللايف)"
        case .modernStandardWithSlang:
            return "فصحى سهلة + شرح السلانج"
        }
    }

    var badgeAR: String {
        switch self {
        case .egyptianGenZ: return "Gen Z مصري"
        case .egyptianNatural: return "مصري رايق"
        case .egyptianGenZUnfiltered: return "Gen Z 🔥"
        case .modernStandardWithSlang: return "فصحى + شرح"
        }
    }
}

enum ChineseDialectMode: String, Codable, CaseIterable, Identifiable {
    case mandarinAndSlang
    case autoAllDialects

    var id: String { rawValue }

    var titleAR: String {
        switch self {
        case .mandarinAndSlang:
            return "ماندرين + سلانج الإنترنت واللايفات"
        case .autoAllDialects:
            return "تلقائي (ماندرين + كانتونيز + لهجات + إنجليزي)"
        }
    }

    var languageCodes: [String] {
        switch self {
        case .mandarinAndSlang:
            return ["zh-CN"]
        case .autoAllDialects:
            return []
        }
    }
}

struct AppSettings: Codable, Equatable {
    var providerMode: LiveProviderMode = .geminiTranscribeAndTranslate
    var vibe: TranslationVibe = .egyptianGenZ
    var dialectMode: ChineseDialectMode = .mandarinAndSlang

    var geminiLiveTranscribeModel: String = AppConstants.Defaults.geminiLiveTranscribeModel
    var geminiLiveAudioModel: String = AppConstants.Defaults.geminiLiveAudioModel
    var geminiTextModel: String = AppConstants.Defaults.geminiTextModel
    var openAIRealtimeModel: String = AppConstants.Defaults.openAIRealtimeModel
    var openAITextModel: String = AppConstants.Defaults.openAITextModel

    var showChineseSource: Bool = true
    var showPinyin: Bool = true
    var showSlangNotes: Bool = true
    var showLiteralBackup: Bool = false

    var pipFontSize: Double = 28
    var pipBackgroundOpacity: Double = 0.88
    var pipShowChineseLine: Bool = true
    var keepScreenAwake: Bool = true

    static let `default` = AppSettings()
}

enum BroadcastState: String, Codable {
    case idle
    case connecting
    case listening
    case reconnecting
    case error

    var labelAR: String {
        switch self {
        case .idle: return "متوقف"
        case .connecting: return "بيتوصل..."
        case .listening: return "سامع اللايف وبيترجم"
        case .reconnecting: return "بيعيد الاتصال..."
        case .error: return "حصلت مشكلة"
        }
    }
}

struct TranscriptSegment: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    var chineseText: String
    var arabicTranslation: String
    var literalArabic: String?
    var pinyin: String?
    var slangNote: String?
    var detectedTone: String?
    var isFinal: Bool

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        chineseText: String,
        arabicTranslation: String,
        literalArabic: String? = nil,
        pinyin: String? = nil,
        slangNote: String? = nil,
        detectedTone: String? = nil,
        isFinal: Bool = true
    ) {
        self.id = id
        self.timestamp = timestamp
        self.chineseText = chineseText
        self.arabicTranslation = arabicTranslation
        self.literalArabic = literalArabic
        self.pinyin = pinyin
        self.slangNote = slangNote
        self.detectedTone = detectedTone
        self.isFinal = isFinal
    }
}

struct InterimPayload: Codable, Equatable {
    let chineseText: String
    let arabicPreview: String?
    let updatedAt: Date
}

struct TranslationResult: Codable, Equatable {
    let arabic: String
    let literal: String?
    let pinyin: String?
    let slangNote: String?
    let detectedTone: String?
}

struct SavedSession: Codable, Identifiable, Equatable {
    let id: UUID
    let startedAt: Date
    var endedAt: Date
    var title: String
    var segments: [TranscriptSegment]

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        endedAt: Date = Date(),
        title: String = "جلسة لايف صيني",
        segments: [TranscriptSegment]
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.title = title
        self.segments = segments
    }
}

struct SlangEntry: Identifiable, Hashable {
    let id = UUID()
    let chinese: String
    let pinyin: String
    let egyptian: String
    let literal: String
    let category: String
    let exampleCN: String
    let exampleEG: String
}
