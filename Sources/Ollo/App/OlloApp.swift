import SwiftUI

@main
struct OlloApp: App {
    var body: some Scene {
        WindowGroup("Ollo") {
            ContentView()
                .frame(minWidth: 680, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 760, height: 620)
    }
}
