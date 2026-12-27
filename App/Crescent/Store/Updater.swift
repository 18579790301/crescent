import Foundation
import Combine
import UIKit

/// 发布清单：仓库根目录的 version.json
struct AppVersionInfo: Codable {
    var version: String
    var notes: String
    var url: String
}

/// 检查更新：只负责告诉你有没有新版、更新了什么，并打开下载页。
/// iOS 侧载 App 不能自己装 IPA，这一步必须你手动点安装，我不会假装能全自动。
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    @Published private(set) var latest: AppVersionInfo?
    @Published private(set) var checking = false
    @Published var message: String?

    private var lastCheck: Date?

    private let mirrors = [
        "https://raw.githubusercontent.com/18579790301/crescent/main/version.json",
        "https://cdn.jsdelivr.net/gh/18579790301/crescent@main/version.json"
    ]

    var hasNew: Bool {
        guard let v = latest?.version else { return false }
        return Updater.newer(v, than: AppInfo.version)
    }

    /// 数字比大小：9.10 > 9.9
    static func newer(_ a: String, than b: String) -> Bool {
        func nums(_ s: String) -> [Int] {
            s.split(separator: ".").map { Int($0) ?? 0 }
        }
        let x = nums(a), y = nums(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// quiet = true 时不报错、不打扰（启动时悄悄查一次）
    func check(quiet: Bool = true) async {
        if checking { return }
        if quiet, let t = lastCheck, Date().timeIntervalSince(t) < 300 { return }
        checking = true
        defer { checking = false }

        for m in mirrors {
            guard var c = URLComponents(string: m) else { continue }
            c.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
            guard let u = c.url else { continue }
            var req = URLRequest(url: u)
            req.timeoutInterval = 8
            req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let info = try? JSONDecoder().decode(AppVersionInfo.self, from: data),
               !info.version.isEmpty {
                latest = info
                lastCheck = Date()
                if !quiet {
                    message = hasNew ? "有新版本 V\(info.version)" : "已经是最新版本"
                }
                return
            }
        }
        if !quiet { message = "没查到发布信息，可能是网络不通，稍后再试" }
    }

    func openDownloadPage() {
        guard let s = latest?.url, let u = URL(string: s) else { return }
        UIApplication.shared.open(u)
    }
}
