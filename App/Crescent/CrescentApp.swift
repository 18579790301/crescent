import SwiftUI
import UIKit

@main
struct CrescentApp: App {
    @StateObject private var player = PlayerEngine.shared
    @StateObject private var lib = Library.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(player)
                .environmentObject(lib)
                .preferredColorScheme(.light)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = false
                }
        }
    }
}
