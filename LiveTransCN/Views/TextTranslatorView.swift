import SwiftUI
import UIKit

struct TextTranslatorView: View {
    @EnvironmentObject private var viewModel: LiveSessionViewModel
    let onOpenSettings: () -> Void

    @State private var chineseInput = ""
    @State private var isTranslating = false
    @State private var result: TranslationResult?
    @State private var errorMessage: String?
    @State private var selectedCategory = "الكل"
    @State private var slangQuery = ""

    private let translationService = TranslationService()
    private let emerald = Color(red: 0.14, green: 0.85, blue: 0.62)
    private let amber = Color(red: 0.96, green: 0.68, blue: 0.22)
    private let cardBG = Color(red: 0.10, green: 0.12, blue: 0.17)

    private var filteredSlang: [SlangEntry] {
        SlangDictionary.entries.filter { entry in
            let matchesCat = (selectedCategory == "الكل" || entry.category == selectedCategory)
            let q = slangQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesQuery = q.isEmpty ||
                entry.chinese.lowercased().contains(q) ||
                entry.pinyin.lowercased().contains(q) ||
                entry.egyptian.lowercased().contains(q) ||
                entry.literal.lowercased().contains(q)
            return matchesCat && matchesQuery
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.10).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        translatorBox

                        if let errorMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundColor(.red)
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundColor(.white)
                                Spacer()
                                if !viewModel.hasActiveAPIKey {
                                    Button("الإعدادات", action: onOpenSettings)
                                        .font(.caption.bold())
                                        .foregroundColor(emerald)
                                }
                            }
                            .padding(12)
                            .background(Color.red.opacity(0.16))
                            .cornerRadius(14)
                        }

                        if let result {
                            resultCard(result)
                        }

                        slangDictionarySection
                    }
                    .padding(16)
                }
            }
            .navigationTitle("ترجمة + قاموس Gen Z")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var translatorBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("الصق أو اكتب أي كلام صيني")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                Spacer()
                Button("لصق") {
                    if let pasted = UIPasteboard.general.string {
                        chineseInput = pasted
                    }
                }
                .font(.caption.bold())
                .foregroundColor(emerald)
            }

            TextEditor(text: $chineseInput)
                .frame(minHeight: 110)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color.black.opacity(0.32))
                .cornerRadius(14)
                .foregroundColor(.white)
                .font(.body)
                .overlay(alignment: .topLeading) {
                    if chineseInput.isEmpty {
                        Text("مثال: 家人们谁懂啊，这也太绝绝子了！yyds")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.3))
                            .padding(14)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 10) {
                Button {
                    Task { await runTranslation() }
                } label: {
                    HStack(spacing: 8) {
                        if isTranslating {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(isTranslating ? "بيترجم..." : "ترجم بالمصري Gen Z")
                            .font(.subheadline.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(chineseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? emerald.opacity(0.4) : emerald)
                    .foregroundColor(.black)
                    .cornerRadius(14)
                }
                .disabled(isTranslating || chineseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if !chineseInput.isEmpty {
                    Button {
                        chineseInput = ""
                        result = nil
                        errorMessage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(.white.opacity(0.5))
                            .padding(10)
                    }
                }
            }
        }
        .padding(14)
        .background(cardBG)
        .cornerRadius(20)
    }

    private func resultCard(_ res: TranslationResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let tone = res.detectedTone, !tone.isEmpty {
                    Text("النبرة: \(tone)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(emerald.opacity(0.18))
                        .foregroundColor(emerald)
                        .clipShape(Capsule())
                }
                Spacer()
                Button {
                    UIPasteboard.general.string = res.arabic
                } label: {
                    Label("نسخ", systemImage: "doc.on.doc")
                        .font(.caption.bold())
                        .foregroundColor(emerald)
                }
            }

            Text(res.arabic)
                .font(.title3.bold())
                .foregroundColor(.white)

            if let pinyin = res.pinyin, !pinyin.isEmpty {
                Text(pinyin)
                    .font(.caption)
                    .foregroundColor(Color(red: 0.64, green: 0.80, blue: 0.98))
            }

            if let literal = res.literal, !literal.isEmpty {
                Text("المعنى الحرفي / الفصحى: \(literal)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.72))
            }

            if let note = res.slangNote, !note.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "lightbulb.fill")
                        .foregroundColor(amber)
                        .font(.caption)
                    Text(note)
                        .font(.caption)
                        .foregroundColor(amber)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(amber.opacity(0.12))
                .cornerRadius(12)
            }
        }
        .padding(16)
        .background(cardBG)
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(emerald.opacity(0.35), lineWidth: 1)
        )
        .cornerRadius(20)
    }

    private var slangDictionarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("قاموس سلانج اللايفات والـ Gen Z (أوفلاين)")
                .font(.headline)
                .foregroundColor(.white)

            TextField("دوّر في المصطلحات الصيني أو المصري...", text: $slangQuery)
                .padding(10)
                .background(Color.white.opacity(0.08))
                .cornerRadius(12)
                .foregroundColor(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SlangDictionary.categories, id: \.self) { cat in
                        Button {
                            selectedCategory = cat
                        } label: {
                            Text(cat)
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedCategory == cat ? emerald : Color.white.opacity(0.08))
                                .foregroundColor(selectedCategory == cat ? .black : .white)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            LazyVStack(spacing: 10) {
                ForEach(filteredSlang) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.chinese)
                                .font(.headline)
                                .foregroundColor(Color(red: 0.64, green: 0.82, blue: 0.99))
                            Spacer()
                            Text(entry.category)
                                .font(.caption2)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.08))
                                .foregroundColor(.white.opacity(0.7))
                                .clipShape(Capsule())
                        }
                        Text(entry.pinyin)
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.55))
                        Text(entry.egyptian)
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                        Text("حرفياً: \(entry.literal)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.6))
                        Divider().background(Color.white.opacity(0.08))
                        Text(entry.exampleCN)
                            .font(.caption)
                            .foregroundColor(Color(red: 0.64, green: 0.82, blue: 0.99).opacity(0.9))
                        Text(entry.exampleEG)
                            .font(.caption)
                            .foregroundColor(emerald)
                    }
                    .padding(14)
                    .background(cardBG)
                    .cornerRadius(16)
                    .onTapGesture {
                        chineseInput = entry.exampleCN
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private func runTranslation() async {
        isTranslating = true
        errorMessage = nil
        defer { isTranslating = false }

        do {
            result = try await translationService.translate(
                chineseText: chineseInput,
                settings: viewModel.settings,
                isLiveCaption: false
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
