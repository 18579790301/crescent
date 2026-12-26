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

// MARK: - 统一解析播放地址（换源核心）

enum Resolver {
    /// 解析某首歌的可播地址；非酷我音源先用「歌名 + 歌手」回酷我找同曲
    static func playURL(for track: Track) async throws -> URL {
        if track.source == .kuwo {
            if let url = try? await KuwoAPI.playURL(rid: track.rawID) {
                return url
            }
        }
        // 回退：酷我按歌名+歌手重新检索
        let queries = [
            "\(track.title) \(track.artist)",
            track.title
        ]
        for q in queries {
            guard let list = try? await KuwoAPI.search(q, limit: 8) else { continue }
            for cand in list where !cand.rawID.isEmpty {
                if cand.title.contains(track.title) || track.title.contains(cand.title) {
                    if let url = try? await KuwoAPI.playURL(rid: cand.rawID) {
                        return url
                    }
                }
            }
        }
        throw NetError.noPlayable
    }
}

// MARK: - 小工具

func str(_ any: Any?) -> String {
    if let s = any as? String { return s }
    if let n = any as? NSNumber { return n.stringValue }
    if let i = any as? Int { return String(i) }
    return ""
}
