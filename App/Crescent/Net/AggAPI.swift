import Foundation

// MARK: - 聚合通道（music.op.wiki）
//
// 一个公开的聚合接口，覆盖 QQ 音乐 / Apple Music / YouTube Music / 网易云 / B 站。
// 用法是三步：搜索拿平台歌曲 id → 建播放任务 → 任务 completed 后取 audio_url。
// 好处：QQ 这类版权歌能拿到整首 320kbps，还附带专辑封面和带时间轴的歌词。

struct AggItem {
    let platform: String
    let id: String
    let song: String
    let singer: String
    let cover: String
}

enum AggAPI {
    static let base = "https://music.op.wiki"

    // 连不上就别一直干等：连续失败两次，三分钟内绕开这条路，其它音源照常用
    private static let stateLock = NSLock()
    private static var storedBlockedUntil = Date.distantPast
    private static var failStreak = 0

    static var blockedUntil: Date {
        stateLock.lock()
        defer { stateLock.unlock() }
        return storedBlockedUntil
    }

    static var usable: Bool { Date() > blockedUntil }

    static func markFail() {
        stateLock.lock()
        defer { stateLock.unlock() }
        failStreak += 1
        if failStreak >= 2 {
            storedBlockedUntil = Date().addingTimeInterval(180)
            failStreak = 0
        }
    }

    static func markOK() {
        stateLock.lock()
        defer { stateLock.unlock() }
        failStreak = 0
    }

    /// 平台 id → 本地 Source
    static func source(_ platform: String) -> Source? {
        switch platform {
        case "tencent": return .qq
        case "applemusic": return .apple
        case "youtubemusic": return .ytm
        case "netease": return .netease
        case "bilibili": return .bilibili
        default: return nil
        }
    }

    /// 搜索（不建任务，很轻）
    static func search(_ platform: String, _ q: String, limit: Int = 8) async -> [AggItem] {
        guard !q.isEmpty else { return [] }
        let u = "\(base)/api/v1/search?platform=\(platform)&q=\(Net.enc(q))&limit=\(limit)"
        guard let d = try? await Net.data(u, timeout: 7),
              let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { o -> AggItem? in
            let id = str(o["id"])
            let song = Net.clean(str(o["song"]))
            guard !id.isEmpty, !song.isEmpty else { return nil }
            var cover = Net.secure(str(o["cover"]))
            if cover.hasPrefix("http") == false { cover = "" }
            return AggItem(platform: platform,
                           id: id,
                           song: song,
                           singer: Net.clean(str(o["singer"])),
                           cover: cover)
        }
    }

    /// 一次搜多家，转成可点播曲目
    static func tracks(_ q: String, limit: Int = 6) async -> [Track] {
        async let qq = search("tencent", q, limit: limit)
        async let ap = search("applemusic", q, limit: limit)
        async let yt = search("youtubemusic", q, limit: limit)
        var out: [Track] = []
        out += (await qq).compactMap { track($0) }
        out += (await ap).compactMap { track($0) }
        out += (await yt).compactMap { track($0) }
        return out
    }

    static func track(_ item: AggItem) -> Track? {
        guard let src = source(item.platform) else { return nil }
        var cover: String? = nil
        if !item.cover.isEmpty {
            // Apple 的图是 100x100，换成 600x600 再交给封面链路
            var c = item.cover
            c = c.replacingOccurrences(of: "100x100bb", with: "600x600bb")
            c = c.replacingOccurrences(of: "110x110bb", with: "600x600bb")
            c = c.replacingOccurrences(of: "60x60bb", with: "600x600bb")
            cover = c
        }
        return Track(uid: "\(item.platform):\(item.id)",
                     title: item.song,
                     artist: item.singer,
                     album: "",
                     duration: 0,
                     source: src,
                     rawID: item.id,
                     cover: cover)
    }

    /// 从聚合结果里挑最像原版的一条（名字对不上就当没有，别拿别的歌凑）
    static func best(_ hits: [AggItem], title: String, artist: String) -> AggItem? {
        func norm(_ s: String) -> String {
            s.lowercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "　", with: "")
                .replacingOccurrences(of: "《", with: "")
                .replacingOccurrences(of: "》", with: "")
        }
        let want = norm(title)
        let wantA = norm(artist)
        let noise = ["live", "伴奏", "翻唱", "cover", "remix", "dj", "片段", "铃声", "纯音乐", "钢琴版", "吉他版"]
        var scored: [(Int, AggItem)] = []
        for h in hits {
            let n = norm(h.song)
            guard !n.isEmpty, !want.isEmpty else { continue }
            var s = 0
            if n == want {
                s += 10
            } else if n.contains(want) || want.contains(n) {
                s += 4
            } else {
                continue
            }
            let a = norm(h.singer)
            if !wantA.isEmpty, !a.isEmpty, a.contains(wantA) || wantA.contains(a) { s += 5 }
            for k in noise where n.contains(k) { s -= 6 }
            scored.append((s, h))
        }
        return scored.max(by: { $0.0 < $1.0 })?.1
    }

    // MARK: - 播放任务

    /// 建任务 → 轮询 → 拿到整首直链（失败返回 nil）
    static func playURL(platform: String, id: String, query: String,
                        quality: String = "high") async -> (url: URL, ext: String, duration: Double)? {
        guard !id.isEmpty else { return nil }
        let body: [String: Any] = [
            "platform": platform,
            "query": query.isEmpty ? id : query,
            "selected_id": id,
            "quality": quality,
            "include_cover": false
        ]
        let root: [String: Any]
        do {
            root = try await Net.postJSON("\(base)/api/v1/playbacks", body: body, timeout: 8)
        } catch {
            markFail()
            return nil
        }

        var task = root["playback"] as? [String: Any] ?? [:]
        var status = str(task["status"])
        var statusPath = str(root["status_url"])
        if statusPath.isEmpty, !str(task["id"]).isEmpty {
            statusPath = "/api/v1/playbacks/\(str(task["id"]))"
        }

        var tries = 0
        while status != "completed" && status != "failed" && !status.isEmpty && tries < 20 {
            if statusPath.isEmpty { break }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let st = try? await Net.object("\(base)\(statusPath)", timeout: 6) else { break }
            task = st
            let s = str(st["status"])
            if s.isEmpty { break }
            status = s
            tries += 1
        }

        guard status == "completed" else { return nil }

        var audio = str(task["audio_url"])
        if audio.hasPrefix("/") { audio = base + audio }
        guard audio.hasPrefix("http"), let url = URL(string: audio) else { return nil }

        let bytes = Double(str(task["byte_size"])) ?? 0
        let dur = Double(str(task["duration"])) ?? 0
        // 太小 / 太短的一律当试听，不交给播放器
        if bytes > 0, bytes < 400_000, dur < 60 { return nil }

        var ext = str(task["format"])
        if ext.isEmpty { ext = "mp3" }
        if ext == "m4a" || ext == "flac" || ext == "mp3" || ext == "aac" || ext == "ogg" {
            // 保持
        } else {
            ext = "mp3"
        }
        markOK()
        return (url, ext, dur)
    }

    /// 任务 id 是可推导的，封面直接按规则拼（拿不到就被探测环节丢掉）
    static func coverURL(platform: String, id: String, quality: String = "high") -> String {
        "\(base)/api/v1/playbacks/\(platform)--\(id)--\(quality)/cover"
    }

    // MARK: - 歌词

    static func lyrics(platform: String, trackID: String) async -> String? {
        guard !trackID.isEmpty else { return nil }
        let u = "\(base)/api/v1/lyrics?platform=\(platform)&track_id=\(Net.enc(trackID))"
        guard let root = try? await Net.object(u, timeout: 12) else { return nil }
        if let ok = root["available"] as? Bool, ok == false { return nil }
        let plain = str(root["plain"])
        return plain.isEmpty ? nil : plain
    }

    /// 换成本地平台 id：QQ/Apple/YouTube 直接用，其它源先去 QQ 搜一遍
    static func lyricLookup(for t: Track) async -> (platform: String, id: String)? {
        switch t.source {
        case .qq: return ("tencent", t.rawID)
        case .apple: return ("applemusic", t.rawID)
        case .ytm: return ("youtubemusic", t.rawID)
        case .netease: return ("netease", t.rawID)
        default: break
        }
        let want = t.title.lowercased().replacingOccurrences(of: " ", with: "")
        for q in ["\(t.title) \(t.artist)", t.title] {
            let list = await search("tencent", q, limit: 5)
            for item in list {
                let name = item.song.lowercased().replacingOccurrences(of: " ", with: "")
                if name == want || name.contains(want) {
                    return ("tencent", item.id)
                }
            }
        }
        return nil
    }
}
