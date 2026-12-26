import SwiftUI
import UIKit

@main
struct CrescentApp: App {
    @StateObject private var player = PlayerEngine.shared
    @StateObject private var lib = Library.shared
    @StateObject private var theme = AppTheme.shared

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(player)
                .environmentObject(lib)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = false
                }
                .task {
                    // 启动即播放：接着上次那首、上次的位置继续（可在「我的」里关）
                    PlayerEngine.shared.resumeLastSessionIfNeeded()
                }
                .onOpenURL { url in
                    CrescentLink.handle(url)
                }
                .preferredColorScheme(theme.mode.scheme)
                .onChange(of: scenePhase) { phase in
                    // 从别的 App / 语音对话切回来，接着放刚才被打断的
                    if phase == .active { PlayerEngine.shared.resumeAfterInterruption() }
                }
        }
    }
}
