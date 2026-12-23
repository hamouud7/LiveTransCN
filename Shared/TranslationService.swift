import Foundation

enum TranslationServiceError: LocalizedError {
    case missingAPIKey(provider: String)
    case invalidURL
    case httpError(code: Int, body: String)
    case emptyResponse
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider):
            return "من فضلك حط مفتاح \(provider) API في صفحة الإعدادات الأول."
        case .invalidURL:
            return "رابط الـ API مش صحيح."
        case .httpError(let code, let body):
            let compact = body.prefix(180)
            return "خطأ من السيرفر (\(code)): \(compact)"
        case .emptyResponse:
            return "الترجمة رجعت فاضية، جرّب تاني."
        case .invalidJSON:
            return "تعذر قراءة صيغة الرد من الذكاء الاصطناعي."
        }
    }
}

/// Fast, lightweight REST translator shared between the main app (Text Translator tab)
/// and the Broadcast Extension (hybrid ASR -> Egyptian Gen Z Arabic mode).
final class TranslationService {
    private let session: URLSession

    init(timeout: TimeInterval = 18) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    func translate(
        chineseText: String,
        settings: AppSettings,
        isLiveCaption: Bool
    ) async throws -> TranslationResult {
        let trimmed = chineseText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return TranslationResult(arabic: "", literal: nil, pinyin: nil, slangNote: nil, detectedTone: nil)
        }

        if settings.providerMode.requiresOpenAIKey {
            let key = SharedStore.shared.apiKey(forGemini: false)
            guard !key.isEmpty else {
                // Smooth fallback to Gemini if user only entered a Gemini key
                let geminiKey = SharedStore.shared.apiKey(forGemini: true)
                if !geminiKey.isEmpty {
                    return try await translateWithGemini(text: trimmed, apiKey: geminiKey, settings: settings, isLiveCaption: isLiveCaption)
                }
                throw TranslationServiceError.missingAPIKey(provider: "OpenAI")
            }
            return try await translateWithOpenAI(text: trimmed, apiKey: key, settings: settings, isLiveCaption: isLiveCaption)
        } else {
            let key = SharedStore.shared.apiKey(forGemini: true)
            guard !key.isEmpty else {
                throw TranslationServiceError.missingAPIKey(provider: "Gemini")
            }
            return try await translateWithGemini(text: trimmed, apiKey: key, settings: settings, isLiveCaption: isLiveCaption)
        }
    }

    // MARK: - Gemini REST API (default: gemini-3.5-flash-lite)

    private func translateWithGemini(
        text: String,
        apiKey: String,
        settings: AppSettings,
        isLiveCaption: Bool
    ) async throws -> TranslationResult {
        let model = settings.geminiTextModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AppConstants.Defaults.geminiTextModel
            : settings.geminiTextModel.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            throw TranslationServiceError.invalidURL
        }

        let body: [String: Any] = [
            "systemInstruction": [
                "parts": [
                    ["text": TranslationPrompts.systemInstruction(for: settings.vibe, isLiveCaption: isLiveCaption)]
                ]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [
                        ["text": TranslationPrompts.textTranslationPrompt(chinese: text, vibe: settings.vibe, isLiveCaption: isLiveCaption)]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": isLiveCaption ? 0.35 : 0.45,
                "maxOutputTokens": isLiveCaption ? 220 : 600,
                "responseMimeType": "application/json"
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationServiceError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? ""
            throw TranslationServiceError.httpError(code: http.statusCode, body: errText)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw TranslationServiceError.emptyResponse
        }
        let rawText = parts.compactMap { $0["text"] as? String }.joined()
        guard !rawText.isEmpty else {
            throw TranslationServiceError.emptyResponse
        }

        return decodeTranslationResult(from: rawText)
    }

    // MARK: - OpenAI Chat Completions REST API (default: gpt-4.1-mini)

    private func translateWithOpenAI(
        text: String,
        apiKey: String,
        settings: AppSettings,
        isLiveCaption: Bool
    ) async throws -> TranslationResult {
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else {
            throw TranslationServiceError.invalidURL
        }

        let model = settings.openAITextModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AppConstants.Defaults.openAITextModel
            : settings.openAITextModel.trimmingCharacters(in: .whitespacesAndNewlines)

        let body: [String: Any] = [
            "model": model,
            "temperature": isLiveCaption ? 0.35 : 0.45,
            "max_tokens": isLiveCaption ? 220 : 600,
            "response_format": ["type": "json_object"],
            "messages": [
                [
                    "role": "system",
                    "content": TranslationPrompts.systemInstruction(for: settings.vibe, isLiveCaption: isLiveCaption)
                ],
                [
                    "role": "user",
                    "content": TranslationPrompts.textTranslationPrompt(chinese: text, vibe: settings.vibe, isLiveCaption: isLiveCaption)
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranslationServiceError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? ""
            throw TranslationServiceError.httpError(code: http.statusCode, body: errText)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw TranslationServiceError.emptyResponse
        }

        return decodeTranslationResult(from: content)
    }

    // MARK: - Defensive JSON parser

    private func decodeTranslationResult(from rawText: String) -> TranslationResult {
        let cleaned = stripMarkdownFences(rawText)
        if let jsonData = cleaned.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(TranslationResult.self, from: jsonData) {
            return decoded
        }
        // Try extracting the first {...} object in case the model wrapped text around JSON
        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}"),
           start <= end {
            let slice = String(cleaned[start...end])
            if let data = slice.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(TranslationResult.self, from: data) {
                return decoded
            }
        }
        // Graceful plain-text fallback so live captions never drop silently
        return TranslationResult(
            arabic: cleaned.trimmingCharacters(in: .whitespacesAndNewlines),
            literal: nil,
            pinyin: nil,
            slangNote: nil,
            detectedTone: nil
        )
    }

    private func stripMarkdownFences(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```json") {
            result = String(result.dropFirst(7))
        } else if result.hasPrefix("```") {
            result = String(result.dropFirst(3))
        }
        if result.hasSuffix("```") {
            result = String(result.dropLast(3))
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
