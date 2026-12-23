import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var viewModel: LiveSessionViewModel
    @State private var showSavedToast = false

    private let emerald = Color(red: 0.14, green: 0.85, blue: 0.62)

    var body: some View {
        NavigationStack {
            Form {
                Section("محرك الترجمة الصوتية") {
                    Picker("الوضع", selection: $viewModel.settings.providerMode) {
                        ForEach(LiveProviderMode.allCases) { mode in
                            Text(mode.titleAR).tag(mode)
                        }
                    }
                    .pickerStyle(.navigationLink)

                    Text(viewModel.settings.providerMode.subtitleAR)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("أسلوب اللهجة المصرية") {
                    Picker("الڤايب", selection: $viewModel.settings.vibe) {
                        ForEach(TranslationVibe.allCases) { vibe in
                            Text(vibe.titleAR).tag(vibe)
                        }
                    }

                    Picker("اللهجة الصينية", selection: $viewModel.settings.dialectMode) {
                        ForEach(ChineseDialectMode.allCases) { dialect in
                            Text(dialect.titleAR).tag(dialect)
                        }
                    }
                }

                Section("مفاتيح الـ API") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("مفتاح Gemini API (موصى به)")
                            .font(.caption.bold())
                        SecureField("AIza...", text: $viewModel.geminiAPIKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("مفتاح OpenAI API (اختياري)")
                            .font(.caption.bold())
                        SecureField("sk-...", text: $viewModel.openAIAPIKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Button {
                        viewModel.saveAPIKeys()
                        viewModel.saveSettings()
                        showSavedToast = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            showSavedToast = false
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Label(showSavedToast ? "تم الحفظ!" : "حفظ الإعدادات والمفاتيح", systemImage: showSavedToast ? "checkmark.circle.fill" : "lock.shield.fill")
                                .bold()
                                .foregroundColor(.black)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                    .listRowBackground(emerald)
                }

                Section("شكل العرض والترجمة") {
                    Toggle("عرض النص الصيني الأصلي", isOn: $viewModel.settings.showChineseSource)
                    Toggle("عرض النطق (Pinyin)", isOn: $viewModel.settings.showPinyin)
                    Toggle("عرض شرح السلانج والإيفيهات", isOn: $viewModel.settings.showSlangNotes)
                    Toggle("عرض المعنى الحرفي/الفصحى", isOn: $viewModel.settings.showLiteralBackup)
                    Toggle("إبقاء الشاشة مضيئة أثناء اللايف", isOn: $viewModel.settings.keepScreenAwake)
                }

                Section("النافذة العائمة (PiP)") {
                    VStack(alignment: .leading) {
                        Text("حجم الخط: \(Int(viewModel.settings.pipFontSize))")
                            .font(.caption)
                        Slider(value: $viewModel.settings.pipFontSize, in: 20...42, step: 2)
                    }

                    VStack(alignment: .leading) {
                        Text("عتامة الخلفية: \(Int(viewModel.settings.pipBackgroundOpacity * 100))%")
                            .font(.caption)
                        Slider(value: $viewModel.settings.pipBackgroundOpacity, in: 0.6...1.0, step: 0.05)
                    }

                    Toggle("إظهار السطر الصيني في العائمة", isOn: $viewModel.settings.pipShowChineseLine)
                }

                Section("أسماء الموديلات (متقدم)") {
                    TextField("Gemini Transcribe Live", text: $viewModel.settings.geminiLiveTranscribeModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Gemini Text Translator", text: $viewModel.settings.geminiTextModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Gemini Live Audio", text: $viewModel.settings.geminiLiveAudioModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("OpenAI Realtime", text: $viewModel.settings.openAIRealtimeModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.05, green: 0.07, blue: 0.10))
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: viewModel.settings) { _ in
                viewModel.saveSettings()
            }
        }
    }
}
