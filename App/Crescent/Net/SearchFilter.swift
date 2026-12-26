import Foundation

/// 搜索结果的"只要原版"过滤：剔除试听/伴奏/翻唱/演唱会/春晚/剪辑等杂版，并把原版排到最前
enum SearchFilter {
    /// 命中即剔除的杂版标记
    static let noiseWords: [String] = [
        "试听", "试听版", "伴奏", "纯音乐", "翻唱", "cover", "live", "现场",
        "演唱会", "春晚", "联欢", "晚会", "片段", "剪辑", "串烧", "remix",
        "鬼畜", "降调", "升调", "加速版", "减速版", "慢速", "女声版", "男声版",
        "童声", "抖音版", "铃声", "彩铃", "钢琴版", "吉他版", "古筝", "8d",
        "环绕", "改编", "清唱", "acoustic", "instrumental", "karaoke",
        "off vocal", "和声版", "教程", "教学", "扒带", "reaction", "解说",
        "合集", "纯享", "八音盒", "音乐盒", "口琴", "萨克斯", "dj", "slowed",
        "reverb", "混剪", "高燃", "比较版", "对比",
        "4k", "1080", "720p", "高音质", "无损", "hires", "hi-res", "官方mv",
        "高清", "超清", "字幕版", "歌词版", "动态歌词", "完整版", "试看"
    ]

    /// 去掉括号尾注（（Live）（伴奏）等）
    static func bareTitle(_ s: String) -> String {
        var out = s
        for mark in ["（", "(", "【", "["] {
            if let r = out.range(of: mark) { out = String(out[..<r.lowerBound]) }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func isNoise(_ t: Track) -> Bool {
        if t.title.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        let hay = (t.title + " " + t.artist).lowercased()
        for w in noiseWords where hay.contains(w) { return true }
        return false
    }

    private static func norm(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
    }

    /// 打分：歌名与搜索词越贴合越前，歌手命中加权，去重后返回
    static func rank(_ list: [Track], query: String) -> [Track] {
        let q = norm(query)
        let qBare = norm(bareTitle(query))
        // 搜索词拆成词元，用于歌名/歌手匹配
        let tokens = q.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "·" }).map(String.init)
        let words = tokens.isEmpty ? [q] : tokens

        func score(_ t: Track) -> Double {
            let title = norm(t.title)
            let bare = norm(bareTitle(t.title))
            let artist = norm(t.artist)
            var s: Double = 0

            if bare == q || bare == qBare { s += 120 }          // 歌名就是搜索词
            if title == q { s += 20 }
            if bare.hasPrefix(q) || qBare.hasPrefix(bare) { s += 35 }
            if !bare.isEmpty, q.contains(bare) { s += 25 }
            if artist.contains(q) || (qBare.count >= 2 && artist.contains(qBare)) { s += 70 }
            for w in words where w.count >= 2 {
                if bare.contains(w) { s += 18 }
                if artist.contains(w) { s += 30 }
            }
            // 带括号尾注、标题过长、看起来像混剪的降权
            if t.title.contains("（") || t.title.contains("(") { s -= 14 }
            if t.title.contains("/") || t.title.contains("|") { s -= 10 }
            s -= Double(t.title.count) * 0.25
            // 时长过短的（多为片段）降权
            if t.duration > 0 && t.duration < 75 { s -= 40 }
            if t.duration > 600 { s -= 25 }
            return s
        }

        var seen = Set<String>()
        return list
            .filter { !isNoise($0) }
            .map { ($0, score($0)) }
            .sorted { $0.1 > $1.1 }
            .compactMap { pair -> Track? in
                let key = norm(bareTitle(pair.0.title)) + "|" + norm(pair.0.artist)
                return seen.insert(key).inserted ? pair.0 : nil
            }
    }
}
