import SwiftUI
import AVFoundation
import UIKit

/// Tiny UIView host so AVPictureInPictureController has an attached display layer in the hierarchy.
struct PiPLayerPreview: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> PiPLayerHostView {
        let view = PiPLayerHostView(displayLayer: displayLayer)
        return view
    }

    func updateUIView(_ uiView: PiPLayerHostView, context: Context) {
        uiView.setNeedsLayout()
    }
}

final class PiPLayerHostView: UIView {
    private let displayLayer: AVSampleBufferDisplayLayer

    init(displayLayer: AVSampleBufferDisplayLayer) {
        self.displayLayer = displayLayer
        super.init(frame: .zero)
        backgroundColor = .clear
        layer.addSublayer(displayLayer)
        layer.cornerRadius = 18
        layer.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        displayLayer.frame = bounds
    }
}

struct LiveView: View {
    @EnvironmentObject private var viewModel: LiveSessionViewModel
    let onOpenSettings: () -> Void

    private let emerald = Color(red: 0.14, green: 0.85, blue: 0.62)
    private let amber = Color(red: 0.96, green: 0.68, blue: 0.22)
    private let cardBG = Color(red: 0.10, green: 0.12, blue: 0.17)

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.06, blue: 0.09),
                        Color(red: 0.07, green: 0.10, blue: 0.15)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 16) {
                            if !viewModel.hasActiveAPIKey {
                                missingKeyBanner
                            }

                            statusHeaderCard

                            if let err = viewModel.lastError, !err.isEmpty {
                                errorBanner(err)
                            }

                            liveSubtitleStage

                            controlActionsRow

                            liveFeedSection
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                    .onChange(of: viewModel.segments.count) { _ in
                        if let lastID = viewModel.segments.last?.id {
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo(lastID, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .navigationTitle("ترجملي لايف 🇨🇳→🇪🇬")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        viewModel.clearCurrentFeed()
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(.secondary)
                    }
                    .disabled(viewModel.segments.isEmpty)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        viewModel.saveCurrentSessionManually()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .foregroundColor(viewModel.segments.isEmpty ? .secondary : emerald)
                    }
                    .disabled(viewModel.segments.isEmpty)
                }
            }
        }
    }

    private var missingKeyBanner: some View {
        Button(action: onOpenSettings) {
            HStack(spacing: 12) {
                Image(systemName: "key.fill")
                    .font(.title3)
                    .foregroundColor(amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("لسه محطتش مفتاح API")
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                    Text("دوس هنا وحط مفتاح Gemini أو OpenAI — أو جرّب «تجربة ديمو» تحت.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))
                }
                Spacer()
                Image(systemName: "chevron.left")
                    .font(.caption.bold())
                    .foregroundColor(amber)
            }
            .padding(14)
            .background(amber.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(amber.opacity(0.35), lineWidth: 1)
            )
            .cornerRadius(16)
        }
    }

    private var statusHeaderCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.18))
                    .frame(width: 52, height: 52)
                Circle()
                    .fill(statusColor)
                    .frame(width: 14, height: 14)
                    .shadow(color: statusColor.opacity(0.8), radius: viewModel.broadcastState == .listening ? 10 : 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.isDemoRunning ? "وضع التجربة شغال" : viewModel.broadcastState.labelAR)
                    .font(.headline)
                    .foregroundColor(.white)
                HStack(spacing: 8) {
                    Text(viewModel.settings.vibe.badgeAR)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(emerald.opacity(0.18))
                        .foregroundColor(emerald)
                        .clipShape(Capsule())
                    Text(viewModel.settings.providerMode.shortTitleAR)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.65))
                }
            }

            Spacer()

            // Official iOS ReplayKit Screen Recording Broadcast Picker
            VStack(spacing: 2) {
                BroadcastPickerRepresentable()
                    .frame(width: 52, height: 52)
                Text("بث الشاشة")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.7))
            }
        }
        .padding(14)
        .background(cardBG)
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .cornerRadius(20)
    }

    private var liveSubtitleStage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("شاشة الترجمة العائمة (PiP)", systemImage: "pip.enter")
                    .font(.caption.bold())
                    .foregroundColor(.white.opacity(0.75))
                Spacer()
                if viewModel.pipController.isPiPActive {
                    Text("عايمة الآن فوق الشاشة")
                        .font(.caption2.bold())
                        .foregroundColor(emerald)
                }
            }

            PiPLayerPreview(displayLayer: viewModel.pipController.displayLayer)
                .frame(height: 120)
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(
                            viewModel.broadcastState == .listening || viewModel.isDemoRunning
                                ? emerald.opacity(0.45)
                                : Color.white.opacity(0.10),
                            lineWidth: 1.2
                        )
                )

            if let interim = viewModel.interim, !interim.chineseText.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.75)
                        .tint(emerald)
                    Text(interim.chineseText)
                        .font(.caption)
                        .foregroundColor(Color(red: 0.65, green: 0.80, blue: 0.98))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(cardBG)
        .cornerRadius(20)
    }

    private var controlActionsRow: some View {
        HStack(spacing: 10) {
            Button {
                viewModel.pipController.togglePiP()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.pipController.isPiPActive ? "pip.exit" : "pip.enter")
                    Text(viewModel.pipController.isPiPActive ? "اقفل العائمة" : "افتح نافذة عائمة")
                        .font(.subheadline.bold())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(emerald)
                .foregroundColor(Color(red: 0.03, green: 0.08, blue: 0.06))
                .cornerRadius(14)
            }
            .disabled(!viewModel.pipController.isPiPPossible)

            Button {
                viewModel.toggleDemoMode()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.isDemoRunning ? "stop.fill" : "play.fill")
                    Text(viewModel.isDemoRunning ? "إيقاف" : "تجربة ديمو")
                        .font(.subheadline.bold())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .background(Color.white.opacity(0.10))
                .foregroundColor(.white)
                .cornerRadius(14)
            }
        }
    }

    private var liveFeedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("الترجمة المباشرة")
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Text("\(viewModel.segments.count) جملة")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.55))
            }

            if viewModel.segments.isEmpty {
                howItWorksCard
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(viewModel.segments) { seg in
                        TranscriptBubbleCard(segment: seg, settings: viewModel.settings)
                            .id(seg.id)
                    }
                }
            }
        }
    }

    private var howItWorksCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("إزاي تترجم أي لايف صيني في 3 خطوات:")
                .font(.subheadline.bold())
                .foregroundColor(.white)

            stepRow(num: "١", text: "دوس «افتح نافذة عائمة» عشان الترجمة تفضل فوق التطبيقات.")
            stepRow(num: "٢", text: "دوس زرار «بث الشاشة» فوق واختار «ترجملي لايف - بث» ثم بدء البث.")
            stepRow(num: "٣", text: "افتح Douyin أو TikTok أو Bilibili وهتلاقي المصري نازل لحظة بلحظة!")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBG.opacity(0.9))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
        .cornerRadius(18)
    }

    private func stepRow(num: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.caption.bold())
                .frame(width: 24, height: 24)
                .background(emerald.opacity(0.2))
                .foregroundColor(emerald)
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.84))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.red)
            Text(message)
                .font(.caption)
                .foregroundColor(.white.opacity(0.9))
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.16))
        .cornerRadius(14)
    }

    private var statusColor: Color {
        if viewModel.isDemoRunning { return emerald }
        switch viewModel.broadcastState {
        case .listening: return emerald
        case .connecting, .reconnecting: return amber
        case .error: return .red
        case .idle: return .gray
        }
    }
}

struct TranscriptBubbleCard: View {
    let segment: TranscriptSegment
    let settings: AppSettings

    private let emerald = Color(red: 0.14, green: 0.85, blue: 0.62)
    private let amber = Color(red: 0.96, green: 0.68, blue: 0.22)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let tone = segment.detectedTone, !tone.isEmpty {
                    Text(tone)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(emerald.opacity(0.16))
                        .foregroundColor(emerald)
                        .clipShape(Capsule())
                }
                Spacer()
                Button {
                    UIPasteboard.general.string = segment.arabicTranslation
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                }
            }

            Text(segment.arabicTranslation)
                .font(.title3.bold())
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            if settings.showChineseSource && !segment.chineseText.isEmpty {
                Text(segment.chineseText)
                    .font(.subheadline)
                    .foregroundColor(Color(red: 0.64, green: 0.80, blue: 0.98))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if settings.showPinyin, let pinyin = segment.pinyin, !pinyin.isEmpty {
                Text(pinyin)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.55))
            }

            if settings.showLiteralBackup, let literal = segment.literalArabic, !literal.isEmpty {
                Text("حرفياً: \(literal)")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.62))
            }

            if settings.showSlangNotes, let note = segment.slangNote, !note.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption2)
                        .foregroundColor(amber)
                    Text(note)
                        .font(.caption)
                        .foregroundColor(amber.opacity(0.95))
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color(red: 0.11, green: 0.13, blue: 0.19))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
        .cornerRadius(16)
    }
}
