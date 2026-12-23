import SwiftUI

@main
struct LiveTransCNApp: App {
    @StateObject private var viewModel = LiveSessionViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
        }
    }
}
