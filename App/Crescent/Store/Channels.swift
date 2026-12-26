import Foundation

/// 发现页的频道：每个频道背后是一池检索词，每次点开随机抽几个去搜，
/// 所以同一个频道今天和明天出来的歌不一样。
enum Channel: String, CaseIterable, Identifiable, Hashable {
    case mixed
    case piano
    case light
    case sad
    case power
    case oldies
    case instrumental

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mixed:        return "混合随机"
        case .piano:        return "钢琴曲"
        case .light:        return "轻音乐"
        case .sad:          return "伤感"
        case .power:        return "燃一点"
        case .oldies:       return "怀旧老歌"
        case .instrumental: return "纯音乐"
        }
    }

    var icon: String {
        switch self {
        case .mixed:        return "shuffle"
        case .piano:        return "pianokeys"
        case .light:        return "leaf"
        case .sad:          return "cloud.rain"
        case .power:        return "flame"
        case .oldies:       return "clock.arrow.circlepath"
        case .instrumental: return "music.note"
        }
    }

    /// 检索词池：抽到什么搜什么
    var keywords: [String] {
        switch self {
        case .mixed:
            return ["好听 华语", "流行 女声", "流行 男声", "经典 金曲", "深夜 单曲循环",
                    "民谣", "粤语 流行", "治愈 情歌", "轻快", "慢歌"]
        case .piano:
            return ["钢琴曲", "钢琴 纯音乐", "久石让", "理查德 克莱德曼", "治愈 钢琴",
                    "钢琴 安静", "夜的钢琴曲", "钢琴 轻音乐"]
        case .light:
            return ["轻音乐", "班得瑞", "雅尼", "纯音乐 放松", "轻音乐 睡前",
                    "背景音乐 安静", "小提琴 轻音乐", "长笛 轻音乐"]
        case .sad:
            return ["伤感 情歌", "失恋 慢歌", "催泪 华语", "雨天 情歌", "伤感 男声",
                    "伤感 女声", "遗憾 情歌"]
        case .power:
            return ["燃 热血", "摇滚", "节奏感 强", "跑步 音乐", "燃 战歌",
                    "电子 舞曲", "说唱 燃"]
        case .oldies:
            return ["怀旧 老歌", "90年代 金曲", "邓丽君", "张国荣", "经典 粤语",
                    "80年代 流行", "老歌 回忆"]
        case .instrumental:
            return ["纯音乐", "器乐", "吉他 纯音乐", "古筝", "二胡",
                    "萨克斯", "葫芦丝", "口琴"]
        }
    }

    /// 每次随机抽几个词，别每次搜一样的
    func pickWords(_ n: Int = 3) -> [String] {
        Array(keywords.shuffled().prefix(n))
    }
}

// MARK: - 频道歌单生成

enum ChannelFeed {

    /// 生成一批歌：
    /// - tasteOn = false：全随机
    /// - tasteOn = true：一半按口味（收藏 + 常听歌手），一半随机
    static func make(channel: Channel,
                     tasteOn: Bool,
                     favorites: [Track],
                     recentArtists: [String],
                     limit: Int = 30) async -> [Track] {

        let words = channel.pickWords(3)
        var pool: [Track] = []

        await withTaskGroup(of: (String, [Track]).self) { group in
            for w in words {
                group.addTask { (w, (try? await NetEaseAPI.search(w, limit: 10)) ?? []) }
                group.addTask { (w, await AggAPI.tracks(w, limit: 6)) }
                group.addTask { (w, (try? await KuwoAPI.search(w, limit: 10)) ?? []) }
            }
            for await (w, list) in group {
                pool += SearchFilter.rank(list, query: w)
            }
        }

        // 去重：同一个 uid、同一位歌手同一首歌都只留一条
        var seenUID = Set<String>()
        var seenKey = Set<String>()
        var unique: [Track] = []
        for t in pool {
            let key = (t.title + "|" + t.artist).lowercased()
                .replacingOccurrences(of: " ", with: "")
            if seenUID.contains(t.uid) || seenKey.contains(key) { continue }
            seenUID.insert(t.uid)
            seenKey.insert(key)
            unique.append(t)
        }

        let randomPart = unique.shuffled()

        guard tasteOn else {
            return Array(randomPart.prefix(limit))
        }

        // 口味一半：收藏过的歌 + 常听歌手的其它歌
        var taste: [Track] = []
        taste += favorites.shuffled()

        var artistPool = recentArtists.shuffled()
        for a in favorites.shuffled().prefix(4) where !a.artist.isEmpty {
            artistPool.append(a.artist)
        }
        var tried = Set<String>()
        for a in artistPool where !a.isEmpty {
            if tried.count >= 2 { break }
            guard !tried.contains(a) else { continue }
            tried.insert(a)
            if let list = try? await NetEaseAPI.search(a, limit: 8) {
                taste += SearchFilter.rank(list, query: a)
            }
        }

        // 口味那半也去重
        var tastePick: [Track] = []
        var used = Set<String>()
        for t in taste {
            let key = (t.title + "|" + t.artist).lowercased()
                .replacingOccurrences(of: " ", with: "")
            if used.contains(key) { continue }
            used.insert(key)
            tastePick.append(t)
        }

        let half = max(limit / 2, 1)
        let head = Array(tastePick.prefix(half))
        let tail = Array(randomPart.filter { t in
            let key = (t.title + "|" + t.artist).lowercased()
                .replacingOccurrences(of: " ", with: "")
            return !used.contains(key)
        }.prefix(limit - head.count))

        var out = head + tail
        out.shuffle()
        return out
    }
}
