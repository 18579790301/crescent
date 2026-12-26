import Foundation

/// 缓存统计与清理：整个 App 的 Caches 目录都算进来
/// （Caches/audio 音频、Caches/covers 封面、系统 URLCache 的磁盘部分）
/// Documents 里的 library.json / session.json 不算缓存，清了歌单就没了
enum CacheStat {

    static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    /// 递归统计 Caches 目录里所有文件的大小
    static func bytes() -> Int64 {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root,
                                     includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en {
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard v?.isRegularFile == true else { continue }
            total += Int64(v?.fileSize ?? 0)
        }
        return total
    }

    /// 清掉 Caches 下所有内容（目录结构保留），并清空 URLCache
    static func clear() throws {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for item in items {
            // 系统会有几个必须留着的空目录，删掉也无害，重建即可
            try? fm.removeItem(at: item)
        }
        try? fm.createDirectory(at: root.appendingPathComponent("audio", isDirectory: true),
                                withIntermediateDirectories: true)
        try? fm.createDirectory(at: root.appendingPathComponent("covers", isDirectory: true),
                                withIntermediateDirectories: true)
        URLCache.shared.removeAllCachedResponses()
    }

    /// 例：12.3 MB / 0 KB
    static func text(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let mb = Double(bytes) / 1024.0 / 1024.0
        if mb < 1 {
            return String(format: "%.0f KB", Double(bytes) / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }
}
