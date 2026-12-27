import Foundation

/// 一条"能播的取流结果"：音源 + 码率 + 真地址
struct SourcePick: Identifiable {
    let key: Source
    let label: String
    let quality: String
    let url: URL
    let ext: String
    let referer: String?

    var id: String { key.rawValue + "|" + url.absoluteString }

    /// 显示给用户的名字，例：QQ 音乐 320k
    var display: String {
        quality.isEmpty ? label : "\(label) \(quality)"
    }
}

// MARK: - 并发取流

/// 不再一个源一个源地等：所有源同时起跑，谁先到谁先用。
/// 为了别让 B 站这种 184k 的源抢在 QQ 320k 前面，主源给 0.8 秒的"优先窗口"，
/// 窗口内主源没到就先用次源顶上，后面到了也不换了（用户要的是马上出声）。
enum SourceRace {

    /// 主源：跟着"音质偏好"里选的档位走，高音质就是 QQ 先上
    static var premier: [Source] {
        Array(QualityMode.current.order.prefix(2))
    }

    /// 音源排序：数字越小越优先
    static func rank(_ s: Source) -> Int {
        QualityMode.current.order.firstIndex(of: s) ?? 99
    }

    /// 能出整首的源；酷狗只有搜索，不参与取流
    static var playable: [Source] {
        Source.allCases.filter { $0 != .kugou }
    }

    private static func queries(_ t: Track) -> [String] {
        var out = ["\(t.title) \(t.artist)", t.title]
        if !t.artist.isEmpty { out.append("\(t.artist) \(t.title)") }
        return out
    }

    // MARK: 单源取流

    static func pick(from s: Source, track t: Track, hd: Bool = false) async -> SourcePick? {
        switch s {
        case .qq:
            guard AggAPI.usable else { return nil }
            if t.source == .qq,
               let r = await AggAPI.playURL(platform: "tencent", id: t.rawID,
                                            query: "\(t.title) \(t.artist)") {
                return SourcePick(key: .qq, label: "QQ 音乐", quality: "320k",
                                  url: r.url, ext: r.ext, referer: nil)
            }
            for q in queries(t) {
                let hits = await AggAPI.search("tencent", q, limit: 6)
                guard let pick = AggAPI.best(hits, title: t.title, artist: t.artist) else { continue }
                if let r = await AggAPI.playURL(platform: "tencent", id: pick.id, query: q) {
                    return SourcePick(key: .qq, label: "QQ 音乐", quality: "320k",
                                      url: r.url, ext: r.ext, referer: nil)
                }
                break
            }
            return nil

        case .netease:
            let nbrs = hd ? QualityMode.hdNeteaseBrs : QualityMode.current.neteaseBrs
            if t.source == .netease,
               let r = try? await NetEaseAPI.playURL(songID: t.rawID, brs: nbrs) {
                return SourcePick(key: .netease, label: "网易云", quality: r.1,
                                  url: r.0, ext: "mp3", referer: nil)
            }
            for q in queries(t) {
                guard let list = try? await NetEaseAPI.search(q, limit: 10), !list.isEmpty else { continue }
                for cand in Resolver.rankedPublic(list, like: t) {
                    if let r = try? await NetEaseAPI.playURL(songID: cand.rawID, brs: nbrs) {
                        return SourcePick(key: .netease, label: "网易云", quality: r.1,
                                          url: r.0, ext: "mp3", referer: nil)
                    }
                }
                break
            }
            return nil

        case .bilibili:
            if t.source == .bilibili, let u = try? await BiliAPI.audioURL(bvid: t.rawID) {
                return SourcePick(key: .bilibili, label: "B 站", quality: "184k",
                                  url: u, ext: "m4a", referer: BiliAPI.referer)
            }
            if let u = try? await BiliAPI.playURL(title: t.title, artist: t.artist, expect: t.duration) {
                return SourcePick(key: .bilibili, label: "B 站", quality: "184k",
                                  url: u, ext: "m4a", referer: BiliAPI.referer)
            }
            return nil

        case .kuwo:
            let kbrs = hd ? QualityMode.hdKuwoBrs : QualityMode.current.kuwoBrs
            if t.source == .kuwo, let r = try? await KuwoAPI.playURL(rid: t.rawID, brs: kbrs) {
                return SourcePick(key: .kuwo, label: "酷我", quality: r.1,
                                  url: r.0, ext: "mp3", referer: nil)
            }
            for q in queries(t) {
                guard let list = try? await KuwoAPI.search(q, limit: 8) else { continue }
                for cand in Resolver.rankedPublic(list, like: t) where !cand.rawID.isEmpty {
                    if let r = try? await KuwoAPI.playURL(rid: cand.rawID, brs: kbrs) {
                        return SourcePick(key: .kuwo, label: "酷我", quality: r.1,
                                          url: r.0, ext: "mp3", referer: nil)
                    }
                }
                break
            }
            return nil

        case .audius:
            if t.source == .audius,
               let u = URL(string: "\(AudiusAPI.host)/v1/tracks/\(t.rawID)/stream?app_name=\(AudiusAPI.app)") {
                return SourcePick(key: .audius, label: "Audius", quality: "",
                                  url: u, ext: "mp3", referer: nil)
            }
            if let u = try? await AudiusAPI.playURL(title: t.title, artist: t.artist) {
                return SourcePick(key: .audius, label: "Audius", quality: "",
                                  url: u, ext: "mp3", referer: nil)
            }
            return nil

        case .apple, .ytm:
            guard AggAPI.usable else { return nil }
            let plat = (s == .apple) ? "applemusic" : "youtubemusic"
            let name = (s == .apple) ? "Apple Music" : "YouTube"
            if t.source == s,
               let r = await AggAPI.playURL(platform: plat, id: t.rawID, query: t.title,
                                             quality: "high") {
                return SourcePick(key: s, label: name, quality: "整首",
                                  url: r.url, ext: r.ext, referer: nil)
            }
            let hits = await AggAPI.search(plat, queries(t)[0], limit: 5)
            if let pick = AggAPI.best(hits, title: t.title, artist: t.artist),
               let r = await AggAPI.playURL(platform: plat, id: pick.id, query: queries(t)[0]) {
                return SourcePick(key: s, label: name, quality: "整首",
                                  url: r.url, ext: r.ext, referer: nil)
            }
            return nil

        case .kugou:
            return nil
        }
    }

    // MARK: 起跑

    private enum Outcome {
        case pick(SourcePick)
        case tick(Source?)   // 谁跑完了没结果；nil 表示总超时的那个闹钟
        case window
    }

    /// 所有源并发抢跑，按"谁先到"往 feed 里塞。
    /// - premierWindow：主源优先窗口（秒），窗口内优先等 QQ/网易云
    /// - overall：整体截止（秒），到点就不再多等
    static func start(_ feed: SourceFeed, track t: Track,
                      only: Source? = nil, avoid: Set<Source> = [],
                      premierWindow: Double? = nil, overall: Double = 9) {
        let window = premierWindow ?? QualityMode.current.premierWindow
        Task.detached(priority: .userInitiated) {
            if let only = only {
                if !(await SourceHealth.shared.blocked(only)),
                   let p = await pick(from: only, track: t) {
                    await SourceHealth.shared.ok(only)
                    feed.emit(p)
                } else {
                    await SourceHealth.shared.fail(only)
                }
                feed.close()
                return
            }

            var list: [Source] = []
            for s in playable where !avoid.contains(s) {
                if !(await SourceHealth.shared.blocked(s)) { list.append(s) }
            }
            // 本曲自带来源优先起跑
            list.sort { a, b in
                if a == t.source { return true }
                if b == t.source { return false }
                return rank(a) < rank(b)
            }

            let t0 = Date()
            var buffered: [SourcePick] = []
            var flushed = false
            var windowExpired = window <= 0

            func flush() {
                guard !flushed else { return }
                flushed = true
                for p in buffered.sorted(by: { rank($0.key) < rank($1.key) }) { feed.emit(p) }
                buffered = []
            }

            let highOnly = (QualityMode.current == .high) && only == nil
            let premierSet = Set(premier)
            var premierPending = list.filter { premierSet.contains($0) }.count
            var gotPremier = false

            await withTaskGroup(of: Outcome.self) { group in
                for s in list {
                    group.addTask {
                        if let p = await pick(from: s, track: t) { return .pick(p) }
                        return .tick(s)
                    }
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(overall * 1_000_000_000))
                    return .tick(nil)
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(max(0, window) * 1_000_000_000))
                    return .window
                }

                outer: for await o in group {
                    let elapsed = Date().timeIntervalSince(t0)
                    switch o {
                    case .window:
                        windowExpired = true
                        if !highOnly { flush() }
                    case .tick(let s):
                        if let s = s, premierSet.contains(s) {
                            premierPending = max(premierPending - 1, 0)
                            // 高音质档：主源全挂了才允许低码率顶上
                            if highOnly && premierPending == 0 && !gotPremier { flush() }
                        }
                        if elapsed >= overall { flush(); break outer }
                    case .pick(let p):
                        await SourceHealth.shared.ok(p.key)
                        let isPremier = premierSet.contains(p.key)
                        if isPremier {
                            gotPremier = true
                            feed.emit(p)
                            flush()
                        } else if highOnly {
                            // 高音质：低码率先扣着，不许抢先出声
                            buffered.append(p)
                            if premierPending == 0 { flush() }
                        } else if !windowExpired && elapsed < window {
                            buffered.append(p)
                        } else {
                            flush()
                            feed.emit(p)
                        }
                    }
                }
            }
            flush()
            feed.close()
        }
    }

    /// 收藏补无损：先 QQ/网易云要 flac，拿不到再退 320k
    static func losslessPick(_ t: Track) async -> SourcePick? {
        if AggAPI.usable {
            let q = "\(t.title) \(t.artist)"
            if t.source == .qq,
               let r = await AggAPI.playURL(platform: "tencent", id: t.rawID, query: q, quality: "lossless") {
                return SourcePick(key: .qq, label: "QQ 音乐", quality: "无损",
                                  url: r.url, ext: r.ext, referer: nil)
            }
            let hits = await AggAPI.search("tencent", q, limit: 6)
            if let best = AggAPI.best(hits, title: t.title, artist: t.artist),
               let r = await AggAPI.playURL(platform: "tencent", id: best.id, query: q, quality: "lossless") {
                return SourcePick(key: .qq, label: "QQ 音乐", quality: "无损",
                                  url: r.url, ext: r.ext, referer: nil)
            }
            let appleHits = await AggAPI.search("applemusic", q, limit: 6)
            if let apple = AggAPI.best(appleHits, title: t.title, artist: t.artist),
               let r = await AggAPI.playURL(platform: "applemusic", id: apple.id,
                                            query: q, quality: "lossless") {
                return SourcePick(key: .apple, label: "Apple", quality: "无损",
                                  url: r.url, ext: r.ext, referer: nil)
            }
        }
        return await hdPick(t)
    }

    /// 收藏补高清：只要最高码率那几路（QQ 320k / 网易云 320k / 酷我 320k），最后才退 B 站
    static func hdPick(_ t: Track) async -> SourcePick? {
        for s in [Source.qq, .netease, .kuwo] {
            if let p = await pick(from: s, track: t, hd: true) { return p }
        }
        if let p = await pick(from: .bilibili, track: t) { return p }
        return nil
    }

    /// 预取下一首：只抢主源，拿到就存着，切歌时直接用
    static func prefetch(_ t: Track) async -> SourcePick? {
        for s in premier {
            if await SourceHealth.shared.blocked(s) { continue }
            if let p = await pick(from: s, track: t) {
                await SourceHealth.shared.ok(s)
                return p
            }
        }
        if let p = await pick(from: .bilibili, track: t) { return p }
        return nil
    }
}
