import Foundation

/// Bidirectional WebSocket client running inside the ReplayKit Broadcast Upload Extension.
/// Supports:
///  1. Gemini Transcribe Live 1 (TEXT-only ASR) + fast Gemini 3.5 Flash-Lite Egyptian Gen Z translator (default)
///  2. Gemini Live 1 (AUDIO response modality with outputAudioTranscription -> Egyptian Gen Z text)
///  3. OpenAI Realtime API (GA WebSocket protocol)
final class LiveStreamClient: NSObject, URLSessionWebSocketDelegate {
    private let queue = DispatchQueue(label: "com.livetranscn.livestream", qos: .userInitiated)
    private let translationService = TranslationService(timeout: 12)
    private let store = SharedStore.shared

    private var settings: AppSettings = .default
    private var session: URLSession?
    private var webSocketTask: URLSessionWebSocketTask?
    private var isRunning = false
    private var isSetupComplete = false
    private var reconnectAttempt = 0
    private var sessionStartedAt: Date?
    private var sessionTimer: DispatchSourceTimer?

    // Pending buffers for streaming modes
    private var pendingChineseBuffer = ""
    private var pendingArabicBuffer = ""
    private var lastInterimSentAt = Date.distantPast
    private var lastSentAudioAt = Date()
    private var translationInFlight = 0
    private let maxConcurrentTranslations = 2

    // Backpressure guard so memory never grows past ReplayKit's 50 MB limit
    private var pendingChunks = 0
    private let maxPendingChunks = 12

    static func requiredSampleRate(for mode: LiveProviderMode) -> Double {
        mode == .openAIRealtime ? 24_000 : 16_000
    }

    var requiredSampleRate: Double {
        Self.requiredSampleRate(for: settings.providerMode)
    }

    init(settings: AppSettings = .default) {
        self.settings = settings
        super.init()
    }

    func start(settings: AppSettings) {
        self.settings = settings
        queue.async {
            self.settings = settings
            self.isRunning = true
            self.reconnectAttempt = 0
            self.pendingChineseBuffer = ""
            self.pendingArabicBuffer = ""
            self.store.setLastError(nil)
            self.store.setBroadcastState(.connecting)
            self.connect()
        }
    }

    func stop() {
        queue.async {
            self.isRunning = false
            self.isSetupComplete = false
            self.sessionTimer?.cancel()
            self.sessionTimer = nil
            self.webSocketTask?.cancel(with: .normalClosure, reason: nil)
            self.webSocketTask = nil
            self.session?.invalidateAndCancel()
            self.session = nil
            self.pendingChunks = 0
            self.store.setInterim(nil)
            self.store.setBroadcastState(.idle)
        }
    }

    func sendAudioChunk(_ chunk: PCMConverter.OutputChunk) {
        queue.async {
            guard self.isRunning, self.isSetupComplete, let ws = self.webSocketTask else { return }
            guard self.pendingChunks < self.maxPendingChunks else { return }

            let base64 = chunk.pcmData.base64EncodedString()
            let jsonString: String?

            switch self.settings.providerMode {
            case .geminiTranscribeAndTranslate, .geminiLiveDirect:
                let rate = Int(self.requiredSampleRate)
                let payload: [String: Any] = [
                    "realtimeInput": [
                        "audio": [
                            "data": base64,
                            "mimeType": "audio/pcm;rate=\(rate)"
                        ]
                    ]
                ]
                jsonString = self.encodeJSON(payload)

            case .openAIRealtime:
                let payload: [String: Any] = [
                    "type": "input_audio_buffer.append",
                    "audio": base64
                ]
                jsonString = self.encodeJSON(payload)
            }

            guard let messageText = jsonString else { return }
            self.pendingChunks += 1
            self.lastSentAudioAt = Date()
            ws.send(.string(messageText)) { [weak self] error in
                self?.queue.async {
                    self?.pendingChunks = max(0, (self?.pendingChunks ?? 1) - 1)
                    if let error {
                        self?.handleSocketFailure(error)
                    }
                }
            }

            // Hybrid VAD: prompt fast turn finalization when speaker pauses in live ASR mode.
            if chunk.isSilenceEnd && self.settings.providerMode == .geminiTranscribeAndTranslate {
                if let endJSON = self.encodeJSON(["realtimeInput": ["audioStreamEnd": true]]) {
                    ws.send(.string(endJSON)) { _ in }
                }
            }
        }
    }

    // MARK: - Connection Lifecycle

    private func connect() {
        guard isRunning else { return }

        let needsOpenAI = settings.providerMode.requiresOpenAIKey
        let apiKey = store.apiKey(forGemini: !needsOpenAI)
        guard !apiKey.isEmpty else {
            let name = needsOpenAI ? "OpenAI" : "Gemini"
            store.setLastError("مفيش مفتاح \(name) API — افتح التطبيق وحطه في الإعدادات.")
            store.setBroadcastState(.error)
            isRunning = false
            return
        }

        var request: URLRequest
        switch settings.providerMode {
        case .geminiTranscribeAndTranslate, .geminiLiveDirect:
            guard let url = URL(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=\(apiKey)") else {
                store.setLastError("رابط Gemini WebSocket غير صالح.")
                store.setBroadcastState(.error)
                return
            }
            request = URLRequest(url: url)

        case .openAIRealtime:
            let model = settings.openAIRealtimeModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? AppConstants.Defaults.openAIRealtimeModel
                : settings.openAIRealtimeModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: "wss://api.openai.com/v1/realtime?model=\(model)") else {
                store.setLastError("رابط OpenAI WebSocket غير صالح.")
                store.setBroadcastState(.error)
                return
            }
            request = URLRequest(url: url)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = true
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session

        let task = session.webSocketTask(with: request)
        self.webSocketTask = task
        self.isSetupComplete = false
        self.sessionStartedAt = Date()
        task.resume()
        receiveNextMessage(on: task)
        startMaintenanceTimer()
    }

    private func sendSetupMessage() {
        let setupPayload: [String: Any]
        switch settings.providerMode {
        case .geminiTranscribeAndTranslate:
            let modelName = normalizedGeminiModel(settings.geminiLiveTranscribeModel, fallback: AppConstants.Defaults.geminiLiveTranscribeModel)
            var inputTranscription: [String: Any] = [:]
            if !settings.dialectMode.languageCodes.isEmpty {
                inputTranscription["languageCodes"] = settings.dialectMode.languageCodes
            }
            setupPayload = [
                "setup": [
                    "model": modelName,
                    "generationConfig": [
                        "responseModalities": ["TEXT"]
                    ],
                    "inputAudioTranscription": inputTranscription
                ]
            ]

        case .geminiLiveDirect:
            let modelName = normalizedGeminiModel(settings.geminiLiveAudioModel, fallback: AppConstants.Defaults.geminiLiveAudioModel)
            var inputTranscription: [String: Any] = [:]
            if !settings.dialectMode.languageCodes.isEmpty {
                inputTranscription["languageCodes"] = settings.dialectMode.languageCodes
            }
            setupPayload = [
                "setup": [
                    "model": modelName,
                    "generationConfig": [
                        // Conversational Live models require AUDIO response modality (avoid Error 1007)
                        "responseModalities": ["AUDIO"],
                        "thinkingConfig": [
                            "thinkingLevel": "MINIMAL"
                        ]
                    ],
                    "inputAudioTranscription": inputTranscription,
                    "outputAudioTranscription": [String: Any](),
                    "systemInstruction": [
                        "parts": [
                            ["text": TranslationPrompts.liveAudioDirectInstruction(for: settings.vibe)]
                        ]
                    ]
                ]
            ]

        case .openAIRealtime:
            let model = settings.openAIRealtimeModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? AppConstants.Defaults.openAIRealtimeModel
                : settings.openAIRealtimeModel.trimmingCharacters(in: .whitespacesAndNewlines)
            setupPayload = [
                "type": "session.update",
                "session": [
                    "type": "realtime",
                    "model": model,
                    "output_modalities": ["text"],
                    "instructions": TranslationPrompts.liveAudioDirectInstruction(for: settings.vibe),
                    "audio": [
                        "input": [
                            "format": [
                                "type": "audio/pcm",
                                "rate": 24000
                            ],
                            "transcription": [
                                "model": "gpt-4o-mini-transcribe",
                                "language": "zh"
                            ],
                            "turn_detection": [
                                "type": "server_vad",
                                "create_response": true
                            ]
                        ]
                    ]
                ]
            ]
        }

        guard let text = encodeJSON(setupPayload), let ws = webSocketTask else { return }
        ws.send(.string(text)) { [weak self] error in
            self?.queue.async {
                if let error {
                    self?.handleSocketFailure(error)
                } else if self?.settings.providerMode == .openAIRealtime {
                    self?.isSetupComplete = true
                    self?.reconnectAttempt = 0
                    self?.store.setBroadcastState(.listening)
                }
            }
        }
    }

    private func startMaintenanceTimer() {
        sessionTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 15, repeating: 15)
        timer.setEventHandler { [weak self] in
            guard let self, self.isRunning, self.isSetupComplete else { return }

            // Proactively rotate Gemini Transcribe Live session before the 10-minute server limit.
            if self.settings.providerMode == .geminiTranscribeAndTranslate,
               let started = self.sessionStartedAt,
               Date().timeIntervalSince(started) > 540 {
                self.scheduleReconnect(immediate: true)
                return
            }

            // Send tiny zero-PCM keepalive if the stream has been quiet > 25s (prevents 120s idle close).
            if Date().timeIntervalSince(self.lastSentAudioAt) > 25 {
                let silence = Data(count: 640)
                let fakeChunk = PCMConverter.OutputChunk(pcmData: silence, isSpeechStart: false, isSilenceEnd: false, rms: 0)
                self.sendAudioChunk(fakeChunk)
            }
        }
        timer.resume()
        self.sessionTimer = timer
    }

    // MARK: - Receive Loop

    private func receiveNextMessage(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard self.isRunning, self.webSocketTask === task else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        self.handleServerMessage(text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            self.handleServerMessage(text)
                        }
                    @unknown default:
                        break
                    }
                    self.receiveNextMessage(on: task)

                case .failure(let error):
                    self.handleSocketFailure(error)
                }
            }
        }
    }

    private func handleServerMessage(_ rawText: String) {
        guard let data = rawText.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        switch settings.providerMode {
        case .geminiTranscribeAndTranslate, .geminiLiveDirect:
            handleGeminiMessage(json)
        case .openAIRealtime:
            handleOpenAIMessage(json)
        }
    }

    private func handleGeminiMessage(_ json: [String: Any]) {
        if json["setupComplete"] != nil {
            isSetupComplete = true
            reconnectAttempt = 0
            store.setBroadcastState(.listening)
            return
        }

        if json["goAway"] != nil {
            scheduleReconnect(immediate: true)
            return
        }

        guard let serverContent = json["serverContent"] as? [String: Any] else { return }

        // Interim Chinese speech (low-latency partial caption)
        if let interim = serverContent["interimInputTranscription"] as? [String: Any],
           let text = interim["text"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && Date().timeIntervalSince(lastInterimSentAt) > 0.2 {
                lastInterimSentAt = Date()
                store.setInterim(InterimPayload(chineseText: trimmed, arabicPreview: nil, updatedAt: Date()))
            }
        }

        // Finalized Chinese speech chunk
        if let inputTx = serverContent["inputTranscription"] as? [String: Any],
           let text = inputTx["text"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if settings.providerMode == .geminiTranscribeAndTranslate {
                    store.setInterim(InterimPayload(chineseText: trimmed, arabicPreview: "جاري الترجمة...", updatedAt: Date()))
                    dispatchFastTranslation(chinese: trimmed)
                } else {
                    pendingChineseBuffer += (pendingChineseBuffer.isEmpty ? "" : " ") + trimmed
                }
            }
        }

        // Direct live audio output transcription (Egyptian Gen Z Arabic)
        if settings.providerMode == .geminiLiveDirect,
           let outputTx = serverContent["outputTranscription"] as? [String: Any],
           let text = outputTx["text"] as? String {
            pendingArabicBuffer += text
            let preview = pendingArabicBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !preview.isEmpty {
                store.setInterim(InterimPayload(chineseText: pendingChineseBuffer, arabicPreview: preview, updatedAt: Date()))
            }
        }

        let turnComplete = (serverContent["turnComplete"] as? Bool) ?? false
        if turnComplete && settings.providerMode == .geminiLiveDirect {
            flushDirectTurn()
        }
    }

    private func handleOpenAIMessage(_ json: [String: Any]) {
        guard let type = json["type"] as? String else { return }

        switch type {
        case "conversation.item.input_audio_transcription.delta":
            if let delta = json["delta"] as? String {
                pendingChineseBuffer += delta
                store.setInterim(InterimPayload(chineseText: pendingChineseBuffer, arabicPreview: nil, updatedAt: Date()))
            }
        case "conversation.item.input_audio_transcription.completed":
            if let transcript = json["transcript"] as? String {
                pendingChineseBuffer = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case "response.output_text.delta", "response.text.delta":
            if let delta = json["delta"] as? String {
                pendingArabicBuffer += delta
                store.setInterim(InterimPayload(chineseText: pendingChineseBuffer, arabicPreview: pendingArabicBuffer, updatedAt: Date()))
            }
        case "response.done":
            flushDirectTurn()
        case "error":
            if let err = json["error"] as? [String: Any],
               let msg = err["message"] as? String {
                store.setLastError("OpenAI: \(msg)")
            }
        default:
            break
        }
    }

    private func flushDirectTurn() {
        let ar = pendingArabicBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        let cn = pendingChineseBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingArabicBuffer = ""
        pendingChineseBuffer = ""
        store.setInterim(nil)
        guard !ar.isEmpty else { return }
        let segment = TranscriptSegment(chineseText: cn, arabicTranslation: ar, isFinal: true)
        store.appendLiveSegment(segment)
    }

    private func dispatchFastTranslation(chinese: String) {
        guard translationInFlight < maxConcurrentTranslations else { return }
        translationInFlight += 1
        let activeSettings = settings

        Task { [weak self] in
            defer {
                self?.queue.async {
                    self?.translationInFlight = max(0, (self?.translationInFlight ?? 1) - 1)
                }
            }
            guard let self else { return }
            do {
                let result = try await self.translationService.translate(
                    chineseText: chinese,
                    settings: activeSettings,
                    isLiveCaption: true
                )
                let arabic = result.arabic.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !arabic.isEmpty else {
                    self.store.setInterim(nil)
                    return
                }
                let segment = TranscriptSegment(
                    chineseText: chinese,
                    arabicTranslation: arabic,
                    literalArabic: result.literal,
                    pinyin: result.pinyin,
                    slangNote: result.slangNote,
                    detectedTone: result.detectedTone,
                    isFinal: true
                )
                self.store.setInterim(nil)
                self.store.appendLiveSegment(segment)
            } catch {
                self.store.setLastError(error.localizedDescription)
            }
        }
    }

    // MARK: - Reconnect & Errors

    private func handleSocketFailure(_ error: Error) {
        guard isRunning else { return }
        store.setLastError(error.localizedDescription)
        scheduleReconnect(immediate: false)
    }

    private func scheduleReconnect(immediate: Bool) {
        guard isRunning else { return }
        isSetupComplete = false
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        session?.invalidateAndCancel()
        session = nil
        pendingChunks = 0

        reconnectAttempt += 1
        guard reconnectAttempt <= 8 else {
            store.setBroadcastState(.error)
            store.setLastError("انقطع الاتصال أكثر من مرة، تأكد من الإنترنت ومفتاح الـ API.")
            isRunning = false
            return
        }

        store.setBroadcastState(.reconnecting)
        let delay = immediate ? 0.4 : min(6.0, pow(1.5, Double(reconnectAttempt - 1)))
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.connect()
        }
    }

    // MARK: - URLSessionWebSocketDelegate

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        queue.async {
            guard self.isRunning, self.webSocketTask === webSocketTask else { return }
            self.sendSetupMessage()
        }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        queue.async {
            guard self.isRunning, self.webSocketTask === webSocketTask else { return }
            if let reason, let reasonText = String(data: reason, encoding: .utf8), !reasonText.isEmpty {
                self.store.setLastError("WS \(closeCode.rawValue): \(reasonText)")
            }
            if closeCode == .policyViolation || closeCode == .invalidFramePayloadData {
                self.store.setBroadcastState(.error)
                self.isRunning = false
                return
            }
            self.scheduleReconnect(immediate: false)
        }
    }

    // MARK: - Helpers

    private func normalizedGeminiModel(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = trimmed.isEmpty ? fallback : trimmed
        return clean.hasPrefix("models/") ? clean : "models/\(clean)"
    }

    private func encodeJSON(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
