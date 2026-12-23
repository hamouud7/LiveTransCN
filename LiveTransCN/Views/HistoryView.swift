import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var viewModel: LiveSessionViewModel
    @State private var searchText = ""

    private var filteredSessions: [SavedSession] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return viewModel.savedSessions }
        return viewModel.savedSessions.filter { session in
            session.title.lowercased().contains(q) ||
            session.segments.contains {
                $0.arabicTranslation.lowercased().contains(q) ||
                $0.chineseText.lowercased().contains(q)
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.07, blue: 0.10).ignoresSafeArea()

                if viewModel.savedSessions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 46))
                            .foregroundColor(.white.opacity(0.3))
                        Text("مفيش جلسات محفوظة لسه")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text("لما تخلص أي لايف، الجلسة هتتحفظ هنا تلقائياً وتقدر تشاركها أو تبحث فيها.")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(filteredSessions) { session in
                            NavigationLink {
                                SessionDetailView(session: session)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(session.title)
                                        .font(.headline)
                                        .foregroundColor(.white)
                                    Text("\(session.segments.count) جملة • \(session.startedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundColor(.white.opacity(0.6))
                                    if let first = session.segments.first?.arabicTranslation {
                                        Text(first)
                                            .font(.subheadline)
                                            .foregroundColor(Color(red: 0.14, green: 0.85, blue: 0.62))
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .listRowBackground(Color(red: 0.10, green: 0.12, blue: 0.17))
                        }
                        .onDelete(perform: viewModel.deleteSession)
                    }
                    .scrollContentBackground(.hidden)
                    .searchable(text: $searchText, prompt: "ابحث في سجل اللايفات")
                }
            }
            .navigationTitle("سجل الترجمات")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct SessionDetailView: View {
    @EnvironmentObject private var viewModel: LiveSessionViewModel
    let session: SavedSession

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(session.segments) { seg in
                    TranscriptBubbleCard(segment: seg, settings: viewModel.settings)
                }
            }
            .padding(16)
        }
        .background(Color(red: 0.05, green: 0.07, blue: 0.10).ignoresSafeArea())
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ShareLink(item: viewModel.exportText(for: session)) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}
