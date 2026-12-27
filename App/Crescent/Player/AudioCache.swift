import Foundation

/// 音频缓存：文件落在 Caches/audio，清缓存时只删这里，动不到 Documents 里的歌单。
/// 钥匙按"歌本身"算（歌名+主唱+时长），不挂音源和码率，所以同一首歌换个源也能命中。
actor AudioCache {
    static let shared = AudioCache()

    private let fm = FileManager.default
    private struct Flight {
        let id: UUID
        let task: Task<URL, Error>
        let isHigh: Bool
    }
    private var inFlight: [String: Flight] = [:]
    private let limitBytes: Int64 = 500 * 1024 * 1024

    /// 已收藏歌的哈希名：满了也不删
    private var retained: Set<String> = []

    private var dir: URL {
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("audio", isDirectory: true)
    }

    private var metaDir: URL { dir.appendingPathComponent("meta", isDirectory: true) }

    init() {
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: metaDir, withIntermediateDirectories: true)
        // 旧版本遗留的 .audio 文件：后缀无法被 AVPlayer 识别，留着只占空间
        if let olds = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in olds where f.pathExtension == "audio" {
                try? fm.removeItem(at: f)
            }
        }
    }

    // MARK: - 钥匙：跟歌走，不跟源走

    static func norm(_ s: String) -> String {
        let lowered = s.lowercased()
        let kept = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(kept))
    }

    /// "歌名|主唱|时长(按 5 秒对齐)"，同一首歌不管从哪家来都算同一把钥匙
    static func songKey(_ t: Track) -> String {
        let main = t.artist.split(separator: "/").first.map(String.init) ?? t.artist
        let base = "song|" + norm(t.title) + "|" + norm(main)
        guard t.duration.isFinite, t.duration > 0 else {
            let variant = t.rawID.isEmpty ? t.uid : "\(t.source.rawValue):\(t.rawID)"
            return base + "|unknown-duration|" + norm(variant)
        }
        let bucket = Int((t.duration / 5).rounded()) * 5
        return base + "|" + String(bucket)
    }

    private func hashName(_ key: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in key.utf8 {
            h = (h ^ UInt64(b)) &* 1099511628211
        }
        return String(h, radix: 16)
    }

    private func path(for key: String, ext: String) -> URL {
        // 必须保留真实扩展名：AVPlayer 依赖它判断容器格式
        dir.appendingPathComponent(hashName(key) + "." + ext)
    }

    private func metaPath(_ key: String) -> URL {
        metaDir.appendingPathComponent(hashName(key) + ".txt")
    }

    // MARK: - 查

    /// 同一首歌可能存成 mp3 或 m4a，按哈希名匹配任意扩展名
    func local(for key: String) -> URL? {
        let base = hashName(key)
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return nil
        }
        for f in files where f.hasDirectoryPath == false {
            if f.deletingPathExtension().lastPathComponent == base {
                return f
            }
        }
        return nil
    }

    func localForSong(_ t: Track) -> URL? {
        local(for: AudioCache.songKey(t))
    }

    /// 存的时候顺手写下的"哪家 / 多少 k"，播放页直接显示
    func label(for key: String) -> String? {
        guard let d = try? Data(contentsOf: metaPath(key)),
              let s = String(data: d, encoding: .utf8) else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    func labelForSong(_ t: Track) async -> String? {
        label(for: AudioCache.songKey(t))
    }

    /// 这份缓存已经是高清（320k / 无损）吗
    func isHigh(_ t: Track) -> Bool {
        guard let l = labelForSongSync(AudioCache.songKey(t)) else { return false }
        return l.contains("320") || l.contains("无损") || l.contains("flac") || l.lowercased().contains("flac")
    }

    private func labelForSongSync(_ key: String) -> String? {
        guard let d = try? Data(contentsOf: metaPath(key)),
              let s = String(data: d, encoding: .utf8) else { return nil }
        return s
    }

    // MARK: - 存

    /// 命中缓存直接返回；否则下载后返回本地地址
    func load(_ remote: URL, key: String, ext: String = "mp3", referer: String? = nil,
              label: String? = nil) async throws -> URL {
        if let hit = local(for: key) { return hit }
        return try await fetch(remote: remote, key: key, ext: ext, referer: referer,
                               label: label, overwrite: false)
    }

    /// overwrite = true 时不管已有文件，直接下新的盖掉（收藏补高清走这条路）
    func fetch(remote: URL, key: String, ext: String = "mp3", referer: String? = nil,
               label: String? = nil, overwrite: Bool = false) async throws -> URL {
        if !overwrite, let hit = local(for: key) { return hit }

        // Only one writer may target a song at a time, even when sources return different formats.
        let flightKey = key
        if let running = inFlight[flightKey] {
            if !overwrite || running.isHigh { return try await running.task.value }
            // A high quality request waits for a regular cache download, then upgrades it.
            _ = try? await running.task.value
            if inFlight[flightKey]?.id == running.id { inFlight[flightKey] = nil }
            return try await fetch(remote: remote, key: key, ext: ext, referer: referer,
                                   label: label, overwrite: true)
        }

        let target = path(for: key, ext: ext)
        let task = Task<URL, Error> {
            var req = URLRequest(url: remote)
            req.timeoutInterval = 40
            req.setValue(Net.mobileUA, forHTTPHeaderField: "User-Agent")
            req.setValue(referer ?? "https://www.kuwo.cn/", forHTTPHeaderField: "Referer")
            let (tmp, resp) = try await URLSession.shared.download(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw NetError.badURL("download \(http.statusCode)")
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path)[.size] as? Int64) ?? 0
            if size < 300_000 {
                try? FileManager.default.removeItem(at: tmp)
                throw NetError.noPlayable
            }
            if overwrite {
                // 盖掉旧的（可能是低码率那份）
                if let old = self.local(for: key) { try? FileManager.default.removeItem(at: old) }
            }
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: tmp, to: target)
            if let label = label {
                try? label.data(using: .utf8)?.write(to: self.metaPath(key), options: .atomic)
            }
            return target
        }
        let flightID = UUID()
        inFlight[flightKey] = Flight(id: flightID, task: task, isHigh: overwrite)
        defer {
            if inFlight[flightKey]?.id == flightID { inFlight[flightKey] = nil }
        }
        let url = try await task.value
        trimIfNeeded()
        return url
    }

    /// 删掉某首歌已缓存的音频（拿到的是试听片段时用）
    func evict(for key: String) {
        if let f = local(for: key) { try? fm.removeItem(at: f) }
        try? fm.removeItem(at: metaPath(key))
    }

    /// 收藏（保留）那批文件一共占多少
    func retainedBytes() -> Int64 {
        guard let files = try? fm.contentsOfDirectory(at: dir,
                                                      includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for f in files where !f.hasDirectoryPath {
            guard retained.contains(f.deletingPathExtension().lastPathComponent) else { continue }
            let s = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(s)
        }
        return total
    }

    func size(for key: String) -> Int64 {
        guard let f = local(for: key) else { return 0 }
        let s = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return Int64(s)
    }

    func setRetained(_ keys: [String]) {
        retained = Set(keys.map { hashName($0) })
    }

    func totalSize() -> Int64 {
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for f in files where !f.hasDirectoryPath {
            let s = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(s)
        }
        return total
    }

    func clear() throws {
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files where !f.hasDirectoryPath { try? fm.removeItem(at: f) }
        }
        if let metas = try? fm.contentsOfDirectory(at: metaDir, includingPropertiesForKeys: nil) {
            for f in metas { try? fm.removeItem(at: f) }
        }
        URLCache.shared.removeAllCachedResponses()
    }

    /// 超过上限时，删掉最旧的非收藏文件
    private func trimIfNeeded() {
        guard let files = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }

        var entries: [(URL, Int64, Date)] = []
        var total: Int64 = 0
        for f in files where !f.hasDirectoryPath {
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(v?.fileSize ?? 0)
            total += size
            entries.append((f, size, v?.contentModificationDate ?? Date.distantPast))
        }
        guard total > limitBytes else { return }

        entries.sort { $0.2 < $1.2 }
        for e in entries {
            if total <= limitBytes * 8 / 10 { break }
            if retained.contains(e.0.deletingPathExtension().lastPathComponent) { continue }
            try? fm.removeItem(at: e.0)
            total -= e.1
        }
    }
}
