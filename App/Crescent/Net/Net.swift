import Foundation

// MARK: - 错误

enum NetError: LocalizedError {
    case badURL(String)
    case empty(String)
    case parse(String)
    case noPlayable
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .badURL(let s): return "地址无效：\(s)"
        case .empty(let s): return "没有结果：\(s)"
        case .parse(let s): return "解析失败：\(s)"
        case .noPlayable: return "这首暂时没有可用音源"
        case .transport(let s): return s
        }
    }
}

// MARK: - 基础 HTTP

enum Net {
    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.4 Mobile/15E148 Safari/604.1"

    /// 最近一次网络错误的可读描述，供界面提示使用
    static var lastError: String = ""

    /// 独立会话：显式允许蜂窝/计费网络、不等网络就绪、不吃本地缓存
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        c.waitsForConnectivity = false
        c.allowsCellularAccess = true
        c.allowsExpensiveNetworkAccess = true
        c.allowsConstrainedNetworkAccess = true
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func enc(_ s: String) -> String {
        var cs = CharacterSet.urlQueryAllowed
        cs.remove(charactersIn: "&+=?%#")
        return s.addingPercentEncoding(withAllowedCharacters: cs) ?? s
    }

    /// 统一把 http:// 提升为 https://（酷我全线支持 TLS，绕开明文限制）
    static func secure(_ s: String) -> String {
        if s.hasPrefix("http://") { return "https://" + s.dropFirst(7) }
        return s
    }

    static func data(_ urlString: String, referer: String? = nil, timeout: Double = 15) async throws -> Data {
        let fixed = secure(urlString)
        guard let url = URL(string: fixed) else { throw NetError.badURL(urlString) }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        if let r = referer { req.setValue(secure(r), forHTTPHeaderField: "Referer") }
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                let msg = "\(url.host ?? "") HTTP \(http.statusCode)"
                lastError = msg
                throw NetError.badURL(msg)
            }
            return data
        } catch let e as NetError {
            throw e
        } catch {
            let ns = error as NSError
            let msg = "\(url.host ?? "") \(ns.code) \(ns.localizedDescription)"
            lastError = msg
            throw NetError.transport(msg)
        }
    }

    static func text(_ urlString: String, referer: String? = nil) async throws -> String {
        let d = try await data(urlString, referer: referer)
        return String(data: d, encoding: .utf8)
            ?? String(data: d, encoding: .isoLatin1)
            ?? ""
    }

    static func object(_ urlString: String, referer: String? = nil) async throws -> [String: Any] {
        let d = try await data(urlString, referer: referer)
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw NetError.parse("不是合法 JSON")
        }
        return o
    }

    /// 清理 HTML 实体
    static func clean(_ s: String) -> String {
        var t = s
        let map = [
            "&nbsp;": " ", "&amp;": "&", "&apos;": "'", "&quot;": "\"",
            "&lt;": "<", "&gt;": ">", "&#39;": "'", "&#34;": "\""
        ]
        for (k, v) in map { t = t.replacingOccurrences(of: k, with: v) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 酷我

enum KuwoAPI {
    /// 搜索
    static func search(_ keyword: String, limit: Int = 30) async throws -> [Track] {
        let u = "https://search.kuwo.cn/r.s?all=\(Net.enc(keyword))&ft=music&itemset=web_2013&client=kt&pn=0&rn=\(limit)&rformat=json&encoding=utf8"
        var s = try await Net.text(u, referer: "https://www.kuwo.cn/")
        guard !s.isEmpty else { throw NetError.empty(keyword) }

        // 酷我返回的是单引号 JSON。先把转义单引号藏起来，避免歌名里的撇号被误替换
        let mark = "\u{F8FF}"
        s = s.replacingOccurrences(of: "\\'", with: mark)
        s = s.replacingOccurrences(of: "'", with: "\"")
        s = s.replacingOccurrences(of: "\\", with: "")
        s = s.replacingOccurrences(of: mark, with: "\\u0027")

        guard let d = s.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let list = root["abslist"] as? [[String: Any]] else {
            throw NetError.parse("酷我搜索")
        }

        return list.compactMap { item -> Track? in
            let name = Net.clean(str(item["SONGNAME"]))
            guard !name.isEmpty else { return nil }
            let rid = str(item["DC_TARGETID"])
            guard !rid.isEmpty else { return nil }
            let artist = Net.clean(str(item["ARTIST"]))
            let album = Net.clean(str(item["ALBUM"]))
            let dur = Double(str(item["DURATION"])) ?? 0
            var cover = Net.secure(str(item["web_albumpic_short"]))
            if cover.hasPrefix("http") == false { cover = "" }
            if cover.isEmpty {
                let p = Net.secure(str(item["PICPATH"]))
                if p.hasPrefix("http") { cover = p }
            }
            return Track(
                uid: "kuwo:\(rid)",
                title: name,
                artist: artist,
                album: album,
                duration: dur,
                source: .kuwo,
                rawID: rid,
                cover: cover.isEmpty ? nil : cover
            )
        }
    }

    /// 榜单（无需登录）
    static func bang(_ bangId: Int, limit: Int = 100) async throws -> [Track] {
        let u = "https://kbangserver.kuwo.cn/ksong.s?from=pc&fmt=json&pn=0&rn=\(limit)&type=bang&data=content&id=\(bangId)&show_copyright_off=1&pcmp4=1&isbang=1"
        let root = try await Net.object(u, referer: "https://www.kuwo.cn/")
        guard let list = root["musiclist"] as? [[String: Any]] else {
            throw NetError.parse("酷我榜单 \(bangId)")
        }
        return list.compactMap { item -> Track? in
            let name = Net.clean(str(item["name"]))
            let rid = str(item["id"])
            guard !name.isEmpty, !rid.isEmpty else { return nil }
            let rt = Double(str(item["duration"])) ?? 0
            let full = Double(str(item["song_duration"])) ?? 0
            let dur = full > rt ? full : rt
            return Track(
                uid: "kuwo:\(rid)",
                title: name,
                artist: Net.clean(str(item["artist"])),
                album: Net.clean(str(item["album"])),
                duration: dur,
                source: .kuwo,
                rawID: rid,
                cover: nil
            )
        }
    }

    /// 取播放直链
    static func playURL(rid: String) async throws -> URL {
        let u = "https://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&response=url&rid=MUSIC_\(rid)"
        let s = try await Net.text(u, referer: "https://www.kuwo.cn/")
        let link = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard link.hasPrefix("http"), let url = URL(string: Net.secure(link)) else {
            throw NetError.noPlayable
        }
        return url
    }
}

// MARK: - 网易云（搜索可用，播放需回退酷我）

enum NetEaseAPI {
    static func search(_ keyword: String, limit: Int = 20) async throws -> [Track] {
        let u = "https://music.163.com/api/search/get?s=\(Net.enc(keyword))&type=1&limit=\(limit)&offset=0"
        let root = try await Net.object(u, referer: "https://music.163.com/")
        guard let result = root["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else {
            throw NetError.parse("网易云搜索")
        }
        return songs.compactMap { item -> Track? in
            let name = Net.clean(str(item["name"]))
            let sid = str(item["id"])
            guard !name.isEmpty, !sid.isEmpty else { return nil }
            var artist = ""
            if let arr = item["artists"] as? [[String: Any]] {
                artist = arr.compactMap { $0["name"] as? String }.joined(separator: " / ")
            }
            var album = ""
            if let a = item["album"] as? [String: Any], let an = a["name"] as? String {
                album = Net.clean(an)
            }
            let ms = Double(str(item["duration"])) ?? 0
            return Track(
                uid: "netease:\(sid)",
                title: name,
                artist: Net.clean(artist),
                album: album,
                duration: ms / 1000.0,
                source: .netease,
                rawID: sid,
                cover: nil
            )
        }
    }

    /// 取播放直链（免登录，返回真实整首 MP3，不含试听广告）
    static func playURL(songID: String) async throws -> URL {
        let u = "https://music.163.com/api/song/enhance/player/url?ids=[\(songID)]&br=128000"
        let root = try await Net.object(u, referer: "https://music.163.com/")
        guard let data = root["data"] as? [[String: Any]],
              let first = data.first,
              let link = first["url"] as? String,
              link.hasPrefix("http"),
              let url = URL(string: Net.secure(link)) else {
            throw NetError.noPlayable
        }
        return url
    }
}

// MARK: - 酷狗（搜索可用，播放需回退）

enum KugouAPI {
    static func search(_ keyword: String, limit: Int = 20) async throws -> [Track] {
        let u = "https://mobileservice.kugou.com/api/v3/search/song?keyword=\(Net.enc(keyword))&page=1&pagesize=\(limit)&showtype=1"
        let root = try await Net.object(u, referer: "https://m.kugou.com/")
        guard let data = root["data"] as? [String: Any],
              let list = data["info"] as? [[String: Any]] else {
            throw NetError.parse("酷狗搜索")
        }
        return list.compactMap { item -> Track? in
            let name = Net.clean(str(item["songname"]))
            let hash = str(item["hash"])
            guard !name.isEmpty, !hash.isEmpty else { return nil }
            return Track(
                uid: "kugou:\(hash)",
                title: name,
                artist: Net.clean(str(item["singername"])),
                album: Net.clean(str(item["albumname"])),
                duration: Double(str(item["duration"])) ?? 0,
                source: .kugou,
                rawID: hash,
                cover: nil
            )
        }
    }
}

// MARK: - Audius（国外公开曲库，免 key，整首音频）

enum AudiusAPI {
    private static let host = "https://api.audius.co"
    private static let app = "Crescent"

    /// 搜索，返回 (id, 曲名, 艺人, 秒数)
    static func search(_ keyword: String, limit: Int = 10) async throws -> [(id: String, title: String, artist: String, duration: Double)] {
        let u = "\(host)/v1/tracks/search?query=\(Net.enc(keyword))&app_name=\(app)&limit=\(limit)"
        let root = try await Net.object(u)
        guard let list = root["data"] as? [[String: Any]] else {
            throw NetError.parse("Audius 搜索")
        }
        return list.compactMap { item -> (id: String, title: String, artist: String, duration: Double)? in
            let id = str(item["id"])
            let title = Net.clean(str(item["title"]))
            guard !id.isEmpty, !title.isEmpty else { return nil }
            var artist = ""
            if let a = item["user"] as? [String: Any] { artist = Net.clean(str(a["name"])) }
            let dur = Double(str(item["duration"])) ?? 0
            return (id: id, title: title, artist: artist, duration: dur)
        }
    }

    /// 按歌名找一首能播的：返回流地址（服务端 302 到 MP3，播放器会自己跟随）
    static func playURL(title: String, artist: String) async throws -> URL {
        guard !title.isEmpty else { throw NetError.noPlayable }
        let want = title.lowercased().replacingOccurrences(of: " ", with: "")
        for q in ["\(title) \(artist)", title] {
            guard let list = try? await search(q, limit: 8), !list.isEmpty else { continue }
            for c in list {
                let name = c.title.lowercased().replacingOccurrences(of: " ", with: "")
                guard !name.isEmpty else { continue }
                if name.contains(want) || want.contains(name) {
                    if let u = URL(string: "\(host)/v1/tracks/\(c.id)/stream?app_name=\(app)") {
                        return u
                    }
                }
            }
        }
        throw NetError.noPlayable
    }
}

// MARK: - 统一解析播放地址（换源核心）

enum Resolver {
    /// 解析某首歌的可播地址。音源优先级：网易云（整首、无试听广告） → 酷我直链
    static func playURL(for track: Track) async throws -> URL {
        // 1. 本身是网易云曲目，直取
        if track.source == .netease,
           let u = try? await NetEaseAPI.playURL(songID: track.rawID) {
            return u
        }

        let queries = ["\(track.title) \(track.artist)", track.title]

        // 2. 用「歌名 + 歌手」去网易云找同曲：覆盖面最好，也不会返回试听广告
        for q in queries {
            guard let list = try? await NetEaseAPI.search(q, limit: 10), !list.isEmpty else { continue }
            for cand in ranked(list, like: track) {
                if let u = try? await NetEaseAPI.playURL(songID: cand.rawID) {
                    return u
                }
            }
        }

        // 3. 回退酷我：先直取原 rid，再按名字重搜
        if track.source == .kuwo,
           let u = try? await KuwoAPI.playURL(rid: track.rawID) {
            return u
        }
        for q in queries {
            guard let list = try? await KuwoAPI.search(q, limit: 8) else { continue }
            for cand in ranked(list, like: track) where !cand.rawID.isEmpty {
                if let u = try? await KuwoAPI.playURL(rid: cand.rawID) {
                    return u
                }
            }
        }
        // 4. 最后兜底：Audius（国外公开曲库，完整音频）
        if let u = try? await AudiusAPI.playURL(title: track.title, artist: track.artist) {
            return u
        }
        throw NetError.noPlayable
    }

    /// 按「歌名吻合 + 歌手吻合 + 时长接近」排序，翻唱/伴奏/Live 往后排
    private static func ranked(_ list: [Track], like t: Track) -> [Track] {
        func norm(_ s: String) -> String {
            s.lowercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "《", with: "")
                .replacingOccurrences(of: "》", with: "")
        }
        let want = norm(t.title)
        let wantArtist = norm(t.artist)
        let karaoke = ["翻唱", "cover", "伴奏", "remix", "dj", "live", "铃声", "片段", "钢琴版", "纯音乐", "吉他版"]

        func score(_ c: Track) -> Int {
            var s = 0
            let name = norm(c.title)
            if name == want {
                s += 6
            } else if name.contains(want) || want.contains(name) {
                s += 3
            }
            let ca = norm(c.artist)
            if !wantArtist.isEmpty, !ca.isEmpty {
                if ca.contains(wantArtist) || wantArtist.contains(ca) { s += 4 }
            }
            for k in karaoke where name.contains(k) { s -= 3 }
            if t.duration > 30, c.duration > 30, abs(c.duration - t.duration) < 12 { s += 2 }
            return s
        }

        return list.sorted { score($0) > score($1) }
    }
}

// MARK: - 小工具

func str(_ any: Any?) -> String {
    if let s = any as? String { return s }
    if let n = any as? NSNumber { return n.stringValue }
    if let i = any as? Int { return String(i) }
    return ""
}
