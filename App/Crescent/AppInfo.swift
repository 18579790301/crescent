import Foundation

/// 版本号只从 Info.plist 读一处，界面上所有地方都引用这里，别再往界面里写死数字。
enum AppInfo {
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
    }

    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "—"
    }

    /// 例：V8（build 1）
    static var versionText: String {
        "V\(version)（build \(build)）"
    }

    /// 大版本名，例：V8
    static var shortVersion: String {
        "V\(version)"
    }
}
