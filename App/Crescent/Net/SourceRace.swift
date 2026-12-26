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

    /// 主源（音质优先）
    static let premier: [Source] = [.qq, .netease]

    /// 音源排序：数字越小越优先
    static func rank(_ s: Source) -> Int {
        switch s {
        case .qq: return 0
        case .netease: return 1
        case .bilibili: return 2
        case .kuwo: return 3
        case .apple: return 4
        case .ytm: return 5
        case .audius: return 6
        case .kugou: return 9
        }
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

    static func pick(from s: Source, track t: Track) async -> SourcePick? {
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
            if t.source == .netease, let u = try? await NetEaseAPI.playURL(songID: t.rawID) {
                return SourcePick(key: .netease, label: "网易云", quality: "整首",
                                  url: u, ext: "mp3", referer: nil)
            }
            for q in queries(t) {
                guard let list = try? await NetEaseAPI.search(q, limit: 10), !list.isEmpty else { continue }
                for cand in Resolver.rankedPublic(list, like: t) {
                    if let u = try? await NetEaseAPI.playURL(songID: cand.rawID) {
                        return SourcePick(key: .netease, label: "网易云", quality: "整首",
                                          url: u, ext: "mp3", referer: nil)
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
            if t.source == .kuwo, let u = try? await KuwoAPI.playURL(rid: t.rawID) {
                return SourcePick(key: .kuwo, label: "酷我", quality: "", url: u, ext: "mp3", referer: nil)
            }
            for q in queries(t) {
                guard let list = try? await KuwoAPI.search(q, limit: 8) else { continue }
                for cand in Resolver.rankedPublic(list, like: t) where !cand.rawID.isEmpty {
                    if let u = try? await KuwoAPI.playURL(rid: cand.rawID) {
                        return SourcePick(key: .kuwo, label: "酷我", quality: "",
                                          url: u, ext: "mp3", referer: nil)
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
               let r = await AggAPI.playURL(platform: plat, id: t.rawID, query: t.title) {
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
        case tick
    }

    /// 所有源并发抢跑，按"谁先到"往 feed 里塞。
    /// - premierWindow：主源优先窗口（秒），窗口内优先等 QQ/网易云
    /// - overall：整体截止（秒），到点就不再多等
    static func start(_ feed: SourceFeed, track t: Track,
                      only: Source? = nil, avoid: Set<Source> = [],
                      premierWindow: Double = 0.8, overall: Double = 9) {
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

            func flush() {
                guard !flushed else { return }
                flushed = true
                for p in buffered.sorted(by: { rank($0.key) < rank($1.key) }) { feed.emit(p) }
                buffered = []
            }

            await withTaskGroup(of: Outcome.self) { group in
                for s in list {
                    group.addTask {
                        if let p = await pick(from: s, track: t) { return .pick(p) }
                        return .tick
                    }
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(overall * 1_000_000_000))
                    return .tick
                }

                outer: for await o in group {
                    let elapsed = Date().timeIntervalSince(t0)
                    switch o {
                    case .tick:
                        if elapsed >= overall { flush(); break outer }
                    case .pick(let p):
                        await SourceHealth.shared.ok(p.key)
                        if premier.contains(p.key) || elapsed < premierWindow {
                            flush()
                            feed.emit(p)
                        } else {
                            buffered.append(p)
                            if elapsed >= premierWindow { flush() }
                        }
                    }
                }
            }
            flush()
            feed.close()
        }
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
