import Foundation

// MARK: - 歌词（LRC）

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

enum LRC {
    /// 解析 "[00:12.34]歌词"；一行多个时间标签也认
    static func parse(_ raw: String) -> [LyricLine] {
        var buf: [(Double, String)] = []
        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            var rest = String(line).trimmingCharacters(in: .whitespaces)
            guard rest.hasPrefix("[") else { continue }
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                rest = String(rest[rest.index(after: close)...])
                if let t = seconds(tag) { times.append(t) }
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, !times.isEmpty else { continue }
            for t in times { buf.append((t, text)) }
        }
        let sorted = buf.sorted { $0.0 < $1.0 }
        return sorted.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }

    /// "[mm:ss.xx]" / "[mm:ss]"
    private static func seconds(_ tag: String) -> Double? {
        guard tag.contains(":") else { return nil }
        let parts = tag.split(separator: ":")
        guard parts.count >= 2, let m = Double(parts[0]) else { return nil }
        let sec = String(parts[1]).replacingOccurrences(of: ",", with: ".")
        guard let s = Double(sec) else { return nil }
        return m * 60 + s
    }
}

enum LyricsAPI {
    /// 先按这首歌自己的来源取，取不到再去 QQ 音乐按歌名+歌手找一次
    static func fetch(for t: Track) async -> [LyricLine] {
        if let look = await AggAPI.lyricLookup(for: t),
           let raw = await AggAPI.lyrics(platform: look.platform, trackID: look.id) {
            let lines = LRC.parse(raw)
            if !lines.isEmpty { return lines }
        }

        let hits = await AggAPI.search("tencent", "\(t.title) \(t.artist)", limit: 5)
        if let pick = AggAPI.best(hits, title: t.title, artist: t.artist),
           let raw = await AggAPI.lyrics(platform: "tencent", trackID: pick.id) {
            return LRC.parse(raw)
        }
        return []
    }
}
