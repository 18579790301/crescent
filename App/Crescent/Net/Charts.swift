import Foundation

/// 榜单类别：全部由弦月自己融合生成，不直接照搬任何一家
enum ChartKind: String, CaseIterable, Identifiable {
    case hot, fresh, rising

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hot:    return "弦月热歌"
        case .fresh:  return "弦月新歌"
        case .rising: return "弦月飙升"
        }
    }

    var subtitle: String {
        switch self {
        case .hot:    return "酷我 · 网易云 · 全网热度"
        case .fresh:  return "几家新歌，按重合度排"
        case .rising: return "上升最快的那批"
        }
    }

    var kuwoID: Int {
        switch self {
        case .hot:    return 16
        case .fresh:  return 17
        case .rising: return 93
        }
    }

    var neteaseID: Int {
        switch self {
        case .hot:    return 3778678
        case .fresh:  return 3779629
        case .rising: return 19723756
        }
    }

    var colors: [UInt32] {
        switch self {
        case .hot:    return [0xC8492F, 0x3D1208]
        case .fresh:  return [0x2F6BFF, 0x0C1B45]
        case .rising: return [0x8B3FBF, 0x1E0B33]
        }
    }
}

struct ChartItem: Identifiable {
    let id: String
    var track: Track
    var heat: Double
    var from: [String]
}

enum CrescentChart {
    private struct Bucket {
        var track: Track
        var score: Double
        var from: Set<String>
    }

    /// 归一化键：去掉括号/feat 后缀，取第一顺位歌手
    static func key(_ t: Track) -> String {
        var title = t.title.lowercased()
        for mark in ["（", "(", "【", "["] {
            if let r = title.range(of: mark) {
                title = String(title[..<r.lowerBound])
            }
        }
        title = title.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "　", with: "")
        let firstArtist = t.artist
            .components(separatedBy: CharacterSet(charactersIn: "/、,&"))
            .first ?? t.artist
        let a = firstArtist.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
        return title + "|" + a
    }

    private static func merge(_ into buckets: inout [String: Bucket],
                              list: [Track], source: String, weight: Double) {
        let n = Double(max(list.count, 1))
        for (i, t) in list.enumerated() {
            let k = key(t)
            let pos = weight * (1.0 - Double(i) / n)
            if var b = buckets[k] {
                b.score += pos
                b.from.insert(source)
                buckets[k] = b
            } else {
                buckets[k] = Bucket(track: t, score: pos, from: [source])
            }
        }
    }

    static func build(_ kind: ChartKind, limit: Int = 80) async -> [ChartItem] {
        var buckets: [String: Bucket] = [:]

        // 两家榜单的位置分
        if let list = try? await KuwoAPI.bang(kind.kuwoID, limit: 80) {
            merge(&buckets, list: list, source: "酷我", weight: 14)
        }
        if let list = try? await NetEaseAPI.chart(kind.neteaseID, limit: 80) {
            merge(&buckets, list: list, source: "网易云", weight: 14)
        }
        guard !buckets.isEmpty else { return [] }

        // 抖音热歌耳熟能详的那批（从 B 站合集标题里提名字），命中就加权
        var douyinNames: [String] = []
        if let l = try? await BiliAPI.search("抖音热歌 合集", limit: 10) {
            douyinNames = l.map { $0.title.lowercased().replacingOccurrences(of: " ", with: "") }
        }

        // 前 25 名补全网热度：B 站播放量，分批并发
        let ranked = buckets.values.sorted { $0.score > $1.score }
        let top = Array(ranked.prefix(25))
        var heat: [String: Double] = [:]

        var cursor = 0
        while cursor < top.count {
            let slice = Array(top[cursor..<min(cursor + 5, top.count)])
            let got = await withTaskGroup(of: (String, Double).self) { group -> [(String, Double)] in
                for b in slice {
                    let k = key(b.track)
                    let q = "\(b.track.title) \(b.track.artist)"
                    group.addTask {
                        guard let l = try? await BiliAPI.search(q, limit: 4), !l.isEmpty else {
                            return (k, 0)
                        }
                        let play = l.map { $0.play }.max() ?? 0
                        guard play > 0 else { return (k, 0) }
                        return (k, min(6.0, log10(Double(play) + 1) * 1.3))
                    }
                }
                var out: [(String, Double)] = []
                for await r in group { out.append(r) }
                return out
            }
            for g in got { heat[g.0] = g.1 }
            cursor += 5
        }

        // 合并出最终分
        var items: [ChartItem] = []
        for b in ranked {
            let k = key(b.track)
            var s = b.score
            s += Double(max(b.from.count - 1, 0)) * 8      // 跨平台重合
            s += heat[k] ?? 0                               // 全网播放热度
            let nameOnly = k.split(separator: "|").first.map(String.init) ?? k
            if !douyinNames.isEmpty, !nameOnly.isEmpty,
               douyinNames.contains(where: { $0.contains(nameOnly) }) {
                s += 4                                      // 抖音热歌命中
            }
            var tags = Array(b.from).sorted()
            if douyinNames.contains(where: { $0.contains(nameOnly) }) { tags.append("抖音热") }
            items.append(ChartItem(id: k, track: b.track, heat: (s * 10).rounded() / 10, from: tags))
        }
        items.sort { $0.heat > $1.heat }
        return Array(items.prefix(limit))
    }
}
