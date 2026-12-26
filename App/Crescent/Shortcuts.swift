import Foundation
import AppIntents

/// 深链接：crescent://next / prev / toggle / play / pause
/// 兜里想切歌的两条路：
/// 1) App 意图（推荐）：快捷指令里选「弦月：下一首」，绑到 设置→辅助功能→触控→轻点背面→双击，
///    这条不会把界面弹出来（openAppWhenRun = false），手机在兜里、屏幕黑着就能切。
/// 2) 兜底：快捷指令用「打开 URL」填 crescent://next（会拉起 App 界面）。
enum CrescentLink {
    static func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "crescent" else { return }
        let raw = (url.host ?? "") + url.path
        let cmd = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        Task { @MainActor in
            let p = PlayerEngine.shared
            if p.current == nil { p.resumeLastSessionIfNeeded() }
            switch cmd {
            case "next": p.next()
            case "prev", "previous": p.prev()
            case "play": if !p.isPlaying { p.toggle() }
            case "pause": if p.isPlaying { p.toggle() }
            case "toggle", "": p.toggle()
            default: break
            }
        }
    }
}

@available(iOS 16.0, *)
struct CrescentNextIntent: AppIntent {
    static var title: LocalizedStringResource = "弦月：下一首"
    static var description = IntentDescription("不打开界面，直接切到下一首")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let p = PlayerEngine.shared
            if p.current == nil { p.resumeLastSessionIfNeeded() }
            p.next()
        }
        return .result()
    }
}

@available(iOS 16.0, *)
struct CrescentPrevIntent: AppIntent {
    static var title: LocalizedStringResource = "弦月：上一首"
    static var description = IntentDescription("不打开界面，切到上一首")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let p = PlayerEngine.shared
            if p.current == nil { p.resumeLastSessionIfNeeded() }
            p.prev()
        }
        return .result()
    }
}

@available(iOS 16.0, *)
struct CrescentToggleIntent: AppIntent {
    static var title: LocalizedStringResource = "弦月：播放/暂停"
    static var description = IntentDescription("不打开界面，切换播放与暂停")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            let p = PlayerEngine.shared
            if p.current == nil { p.resumeLastSessionIfNeeded() }
            p.toggle()
        }
        return .result()
    }
}
