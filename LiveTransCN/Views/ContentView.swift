import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var viewModel: LiveSessionViewModel
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            LiveView(onOpenSettings: { selectedTab = 3 })
                .tabItem {
                    Label("اللايف", systemImage: "waveform.badge.mic")
                }
                .tag(0)

            TextTranslatorView(onOpenSettings: { selectedTab = 3 })
                .tabItem {
                    Label("ترجمة + سلانج", systemImage: "character.bubble.fill")
                }
                .tag(1)

            HistoryView()
                .tabItem {
                    Label("السجل", systemImage: "clock.arrow.circlepath")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("الإعدادات", systemImage: "slider.horizontal.3")
                }
                .tag(3)
        }
        .tint(Color(red: 0.14, green: 0.85, blue: 0.62))
        .onAppear {
            viewModel.syncFromSharedStore()
        }
    }
}
