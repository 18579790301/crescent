import Foundation

/// 音频缓存：文件落在 Caches/audio，清缓存时只删这里，动不到 Documents 里的歌单
actor AudioCache {
    static let shared = AudioCache()

    private let fm = FileManager.default
    private var inFlight: [String: Task<URL, Error>] = [:]
    private let limitBytes: Int64 = 500 * 1024 * 1024

    private var dir: URL {
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("audio", isDirectory: true)
    }

    init() {
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // 清掉旧版本遗留的 .audio 文件：后缀无法被 AVPlayer 识别，留着只会白占空间
        if let olds = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in olds where f.pathExtension == "audio" {
                try? fm.removeItem(at: f)
            }
        }
    }

    private func path(for key: String) -> URL {
        var h: UInt64 = 1469598103934665603
        for b in key.utf8 {
            h = (h ^ UInt64(b)) &* 1099511628211
        }
        // 必须保留真实扩展名：AVPlayer 依赖它判断容器格式，未知后缀会静默卡在 0:00
        return dir.appendingPathComponent(String(h, radix: 16) + ".mp3")
    }

    func local(for key: String) -> URL? {
        let p = path(for: key)
        return fm.fileExists(atPath: p.path) ? p : nil
    }

    /// 命中缓存直接返回；否则下载后返回本地地址
    func load(_ remote: URL, key: String) async throws -> URL {
        if let hit = local(for: key) { return hit }
        if let running = inFlight[key] { return try await running.value }

        let target = path(for: key)
        let task = Task<URL, Error> {
            var req = URLRequest(url: remote)
            req.timeoutInterval = 12
            req.setValue(Net.mobileUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://www.kuwo.cn/", forHTTPHeaderField: "Referer")
            let (tmp, resp) = try await URLSession.shared.download(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw NetError.badURL("download \(http.statusCode)")
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path)[.size] as? Int64) ?? 0
            if size < 20000 {
                try? FileManager.default.removeItem(at: tmp)
                throw NetError.noPlayable
            }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: tmp, to: target)
            return target
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let url = try await task.value
        trimIfNeeded()
        return url
    }

    func totalSize() -> Int64 {
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for f in files {
            let s = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(s)
        }
        return total
    }

    func clear() throws {
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files { try? fm.removeItem(at: f) }
        }
        URLCache.shared.removeAllCachedResponses()
    }

    /// 超过上限时，删掉最旧的文件
    private func trimIfNeeded() {
        guard let files = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }

        var entries: [(URL, Int64, Date)] = []
        var total: Int64 = 0
        for f in files {
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(v?.fileSize ?? 0)
            total += size
            entries.append((f, size, v?.contentModificationDate ?? Date.distantPast))
        }
        guard total > limitBytes else { return }

        entries.sort { $0.2 < $1.2 }
        for e in entries {
            if total <= limitBytes * 8 / 10 { break }
            try? fm.removeItem(at: e.0)
            total -= e.1
        }
    }
}
