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
    private static let errorLock = NSLock()
    private static var storedLastError = ""
    static var lastError: String {
        errorLock.lock()
        defer { errorLock.unlock() }
        return storedLastError
    }

    private static func recordError(_ value: String) {
        errorLock.lock()
        storedLastError = value
        errorLock.unlock()
    }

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
                recordError(msg)
                throw NetError.badURL(msg)
            }
            return data
        } catch let e as NetError {
            throw e
        } catch {
            let ns = error as NSError
            let msg = "\(url.host ?? "") \(ns.code) \(ns.localizedDescription)"
            recordError(msg)
            throw NetError.transport(msg)
        }
    }

    static func text(_ urlString: String, referer: String? = nil, timeout: Double = 15) async throws -> String {
        let d = try await data(urlString, referer: referer, timeout: timeout)
        return String(data: d, encoding: .utf8)
            ?? String(data: d, encoding: .isoLatin1)
            ?? ""
    }

    static func object(_ urlString: String, referer: String? = nil, timeout: Double = 15) async throws -> [String: Any] {
        let d = try await data(urlString, referer: referer, timeout: timeout)
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw NetError.parse("不是合法 JSON")
        }
        return o
    }

    /// POST JSON（聚合接口建任务用）
    static func postJSON(_ urlString: String, body: [String: Any], timeout: Double = 20) async throws -> [String: Any] {
        guard let url = URL(string: secure(urlString)) else { throw NetError.badURL(urlString) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                let msg = "\(url.host ?? "") HTTP \(http.statusCode)"
                recordError(msg)
                throw NetError.badURL(msg)
            }
            guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NetError.parse("POST 返回不是 JSON")
            }
            return o
        } catch let e as NetError {
            throw e
        } catch {
            let ns = error as NSError
            let msg = "\(url.host ?? "") \(ns.code) \(ns.localizedDescription)"
            recordError(msg)
            throw NetError.transport(msg)
        }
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
            var cover = Net.secure(str(item["web_albumpic_short"]))
            if !cover.hasPrefix("http") { cover = "" }
            if cover.isEmpty {
                let p = Net.secure(str(item["PICPATH"]))
                if p.hasPrefix("http") { cover = p }
            }
            return Track(
                uid: "kuwo:\(rid)",
                title: name,
                artist: Net.clean(str(item["artist"])),
                album: Net.clean(str(item["album"])),
                duration: dur,
                source: .kuwo,
                rawID: rid,
                cover: cover.isEmpty ? nil : cover
            )
        }
    }

    /// 取播放直链（按音质档要码率，第一个拿不到就退下一个）
    static func playURL(rid: String) async throws -> URL {
        try await playURL(rid: rid, brs: QualityMode.current.kuwoBrs).0
    }

    /// 返回 (直链, 码率标签)，标签显示成 "320k" 这种
    static func playURL(rid: String, brs: [String]) async throws -> (URL, String) {
        var lastError: Error = NetError.noPlayable
        for br in brs {
            let u = "https://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&br=\(br)&response=url&rid=MUSIC_\(rid)"
            do {
                let s = try await Net.text(u, referer: "https://www.kuwo.cn/")
                let link = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if link.hasPrefix("http"), let url = URL(string: Net.secure(link)) {
                    return (url, br.replacingOccurrences(of: "kmp3", with: "k"))
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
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
            var cover: String? = nil
            if let a = item["album"] as? [String: Any] {
                if let an = a["name"] as? String { album = Net.clean(an) }
                let pic = Net.secure(str(a["picUrl"]))
                if pic.hasPrefix("http") { cover = pic }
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
                cover: cover
            )
        }
    }

    /// 取播放直链（免登录）。只回整首：返回里带 freeTrialInfo 说明只给几十秒试听，直接判为不可用
    static func playURL(songID: String) async throws -> URL {
        try await playURL(songID: songID, brs: QualityMode.current.neteaseBrs).0
    }

    /// 按码率档位要直链，返回 (直链, 标签)。拿不到 320 会自动往下降，不会死等
    static func playURL(songID: String, brs: [Int]) async throws -> (URL, String) {
        var lastError: Error = NetError.noPlayable
        for br in brs {
            do {
                let r = try await rawURL(songID: songID, br: br)
                return (r, "\(br / 1000)k")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func rawURL(songID: String, br: Int) async throws -> URL {
        let u = "https://music.163.com/api/song/enhance/player/url?ids=[\(songID)]&br=\(br)"
        let root = try await Net.object(u, referer: "https://music.163.com/")
        guard let data = root["data"] as? [[String: Any]],
              let first = data.first else {
            throw NetError.noPlayable
        }
        // 试听标记：有 freeTrialInfo 就别当成整首
        if let trial = first["freeTrialInfo"], !(trial is NSNull) {
            throw NetError.noPlayable
        }
        guard let link = first["url"] as? String,
              link.hasPrefix("http"),
              let url = URL(string: Net.secure(link)) else {
            throw NetError.noPlayable
        }
        // 文件太小基本是试听或占位
        if let size = first["size"] as? Int, size > 0, size < 800_000 {
            throw NetError.noPlayable
        }
        return url
    }
    /// 榜单（免登录）：热歌 3778678 / 新歌 3779629 / 飙升 19723756
    static func chart(_ playlistID: Int, limit: Int = 100) async throws -> [Track] {
        let u = "https://music.163.com/api/playlist/detail?id=\(playlistID)"
        let root = try await Net.object(u, referer: "https://music.163.com/")
        guard let result = root["result"] as? [String: Any],
              let songs = result["tracks"] as? [[String: Any]] else {
            throw NetError.parse("网易云榜单")
        }
        var out: [Track] = []
        for item in songs.prefix(limit) {
            let name = Net.clean(str(item["name"]))
            let sid = str(item["id"])
            guard !name.isEmpty, !sid.isEmpty else { continue }
            var artist = ""
            if let arr = item["artists"] as? [[String: Any]] {
                artist = arr.compactMap { $0["name"] as? String }.joined(separator: " / ")
            }
            var album = ""
            var cover: String? = nil
            if let a = item["album"] as? [String: Any] {
                if let an = a["name"] as? String { album = Net.clean(an) }
                let pic = Net.secure(str(a["picUrl"]))
                if pic.hasPrefix("http") { cover = pic }
            }
            let ms = Double(str(item["duration"])) ?? 0
            out.append(Track(
                uid: "netease:\(sid)",
                title: name,
                artist: Net.clean(artist),
                album: album,
                duration: ms / 1000.0,
                source: .netease,
                rawID: sid,
                cover: cover
            ))
        }
        return out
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

// MARK: - B 站（覆盖面最大的整首音频源：搜视频 → 取最高码率音轨，M4A）

struct BiliHit {
    let bvid: String
    let title: String
    let author: String
    let duration: Double
    let play: Int
    let pic: String
}

enum BiliAPI {
    static let referer = "https://www.bilibili.com/"

    static func cleanTitle(_ s: String) -> String {
        var t = s
            .replacingOccurrences(of: "<em class=\"keyword\">", with: "")
            .replacingOccurrences(of: "</em>", with: "")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        t = Net.clean(t)
        return t
    }

    /// "4:30" / "1:02:03" → 秒
    static func parseDuration(_ s: String) -> Double {
        let parts = s.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return 0 }
        var total: Double = 0
        for p in parts { total = total * 60 + p }
        return total
    }

    /// 搜索视频
    static func search(_ keyword: String, limit: Int = 12) async throws -> [BiliHit] {
        let u = "https://api.bilibili.com/x/web-interface/search/type?search_type=video&keyword=\(Net.enc(keyword))&page=1"
        let root = try await Net.object(u, referer: referer)
        guard let data = root["data"] as? [String: Any],
              let list = data["result"] as? [[String: Any]] else {
            throw NetError.parse("B 站搜索")
        }
        var out: [BiliHit] = []
        for item in list.prefix(limit) {
            let bv = str(item["bvid"])
            let t = cleanTitle(str(item["title"]))
            guard !bv.isEmpty, !t.isEmpty else { continue }
            var pic = str(item["pic"])
            if pic.hasPrefix("//") { pic = "https:" + pic }
            pic = Net.secure(pic)
            out.append(BiliHit(bvid: bv,
                               title: t,
                               author: cleanTitle(str(item["author"])),
                               duration: parseDuration(str(item["duration"])),
                               play: Int(str(item["play"])) ?? 0,
                               pic: pic))
        }
        return out
    }

    /// 把视频标题拆成「歌名 + 歌手」：歌手 - 歌名 / 《歌名》歌手 / 歌名-歌手
    static func splitTitle(_ raw: String) -> (title: String, artist: String) {
        var s = raw
        for junk in ["官方MV", "官方 MV", "官方mv", "MV", "mv", "4K", "4k", "1080P", "高音质",
                     "无损", "完整版", "hi-res", "Hires", "官方版", "正式版"] {
            s = s.replacingOccurrences(of: junk, with: "")
        }
        s = s.trimmingCharacters(in: .whitespaces)

        if let l = s.firstIndex(of: "《"), let r = s.firstIndex(of: "》"), l < r {
            let name = String(s[s.index(after: l)..<r]).trimmingCharacters(in: .whitespaces)
            var rest = s
            rest.removeSubrange(l...r)
            let artist = rest.trimmingCharacters(in: CharacterSet(charactersIn: " -—|｜_【】[]()（）"))
            if !name.isEmpty, rest.count > 0 { return (name, artist) }
        }

        for sep in [" - ", " – ", " — ", "-", "—", "_", "｜", "|", "【", "】"] {
            if let r = s.range(of: sep) {
                let left = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                if left.count >= 1, right.count >= 1 {
                    return left.count <= right.count ? (left, right) : (right, left)
                }
            }
        }
        return (s, "")
    }

    /// 搜索并转成可点播曲目（整首、无广告、免登录）
    static func tracks(_ keyword: String, limit: Int = 8) async throws -> [Track] {
        let hits = try await search(keyword, limit: limit)
        return hits.compactMap { h -> Track? in
            guard h.duration >= 45, h.duration <= 1200 else { return nil }
            let parts = splitTitle(h.title)
            guard !parts.title.isEmpty else { return nil }
            return Track(uid: "bilibili:\(h.bvid)",
                         title: parts.title,
                         artist: parts.artist.isEmpty ? h.author : parts.artist,
                         album: "",
                         duration: h.duration,
                         source: .bilibili,
                         rawID: h.bvid,
                         cover: h.pic.isEmpty ? nil : h.pic)
        }
    }

    /// 取某视频的最高码率音轨直链
    static func audioURL(bvid: String) async throws -> URL {
        let vroot = try await Net.object("https://api.bilibili.com/x/web-interface/view?bvid=\(bvid)", referer: referer)
        guard let vdata = vroot["data"] as? [String: Any] else { throw NetError.parse("B 站详情") }
        let cid = str(vdata["cid"])
        guard !cid.isEmpty else { throw NetError.noPlayable }

        let pu = "https://api.bilibili.com/x/player/playurl?bvid=\(bvid)&cid=\(cid)&fnval=16&fourk=1"
        let proot = try await Net.object(pu, referer: referer)
        guard let pdata = proot["data"] as? [String: Any],
              let dash = pdata["dash"] as? [String: Any],
              let audios = dash["audio"] as? [[String: Any]], !audios.isEmpty else {
            throw NetError.noPlayable
        }
        var bestBW = -1
        var bestLink = ""
        for a in audios {
            let bw = Int(str(a["bandwidth"])) ?? 0
            var link = str(a["baseUrl"])
            if link.isEmpty { link = str(a["base_url"]) }
            guard link.hasPrefix("http") else { continue }
            if bw > bestBW { bestBW = bw; bestLink = link }
        }
        guard let url = URL(string: bestLink) else { throw NetError.noPlayable }
        return url
    }

    /// 按歌名找一首整曲并给出音轨地址
    static func playURL(title: String, artist: String, expect: Double) async throws -> URL {
        guard !title.isEmpty else { throw NetError.noPlayable }
        var pool: [BiliHit] = []
        for q in ["\(title) \(artist)", "\(title) 完整版", title] {
            if let l = try? await search(q, limit: 12), !l.isEmpty {
                pool += l
                break
            }
        }
        guard !pool.isEmpty else { throw NetError.noPlayable }

        let want = title.lowercased().replacingOccurrences(of: " ", with: "")
        var scored: [(Int, String)] = []
        for c in pool {
            let name = c.title.lowercased().replacingOccurrences(of: " ", with: "")
            guard c.duration >= 60, c.duration <= 900 else { continue }
            var s = 0
            if name.contains(want) { s += 6 }
            if expect > 30 {
                let diff = abs(c.duration - expect)
                if diff < 12 { s += 5 } else if diff < 25 { s += 2 }
            }
            for bad in ["伴奏", "翻唱", "cover", "降调", "升调", "铃"] where name.contains(bad) { s -= 4 }
            s += min(c.play / 200_000, 4)
            if s > 4 { scored.append((s, c.bvid)) }
        }
        guard let pick = scored.max(by: { $0.0 < $1.0 }) else { throw NetError.noPlayable }
        return try await audioURL(bvid: pick.1)
    }
}

// MARK: - Audius（国外公开曲库，免 key，整首音频）

enum AudiusAPI {
    static let host = "https://api.audius.co"
    static let app = "Crescent"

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

    /// 转成可点播曲目
    static func tracks(_ keyword: String, limit: Int = 6) async throws -> [Track] {
        let u = "\(host)/v1/tracks/search?query=\(Net.enc(keyword))&app_name=\(app)&limit=\(limit)"
        let root = try await Net.object(u)
        guard let list = root["data"] as? [[String: Any]] else {
            throw NetError.parse("Audius 搜索")
        }
        return list.compactMap { item -> Track? in
            let id = str(item["id"])
            let title = Net.clean(str(item["title"]))
            guard !id.isEmpty, !title.isEmpty else { return nil }
            var artist = ""
            if let a = item["user"] as? [String: Any] { artist = Net.clean(str(a["name"])) }
            var cover: String? = nil
            if let art = item["artwork"] as? [String: Any] {
                for k in ["480x480", "1000x1000", "150x150"] {
                    let p = str(art[k])
                    if p.hasPrefix("http") { cover = Net.secure(p); break }
                }
            }
            let dur = Double(str(item["duration"])) ?? 0
            return Track(uid: "audius:\(id)", title: title, artist: artist, album: "",
                         duration: dur, source: .audius, rawID: id, cover: cover)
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

/// 一条可播候选（音源 + 容器格式 + 需要的 Referer）
struct PlayCandidate {
    let url: URL
    let ext: String
    let label: String
    var referer: String? = nil
}

enum Resolver {
    /// 按优先级返回全部候选。播放器从前往后试，发现只给了试听片段就自动换下一个。
    static func candidates(for track: Track) async -> [PlayCandidate] {
        var out: [PlayCandidate] = []
        let queries = ["\(track.title) \(track.artist)", track.title]

        // 0. 曲目本身来自某个"能整首播"的源：先走它自己的直链，最省事也最准
        switch track.source {
        case .bilibili:
            if let u = try? await BiliAPI.audioURL(bvid: track.rawID) {
                out.append(PlayCandidate(url: u, ext: "m4a", label: "B 站", referer: BiliAPI.referer))
            }
        case .audius:
            if let u = URL(string: "\(AudiusAPI.host)/v1/tracks/\(track.rawID)/stream?app_name=\(AudiusAPI.app)") {
                out.append(PlayCandidate(url: u, ext: "mp3", label: "Audius"))
            }
        case .netease:
            if let u = try? await NetEaseAPI.playURL(songID: track.rawID) {
                out.append(PlayCandidate(url: u, ext: "mp3", label: "网易云"))
            }
        case .kuwo:
            if let u = try? await KuwoAPI.playURL(rid: track.rawID) {
                out.append(PlayCandidate(url: u, ext: "mp3", label: "酷我"))
            }
        case .kugou:
            break
        case .qq:
            if AggAPI.usable,
               let r = await AggAPI.playURL(platform: "tencent", id: track.rawID,
                                            query: "\(track.title) \(track.artist)") {
                out.append(PlayCandidate(url: r.url, ext: r.ext, label: "QQ 音乐"))
            }
        case .apple:
            if AggAPI.usable,
               let r = await AggAPI.playURL(platform: "applemusic", id: track.rawID, query: track.title) {
                out.append(PlayCandidate(url: r.url, ext: r.ext, label: "Apple Music"))
            }
        case .ytm:
            if AggAPI.usable,
               let r = await AggAPI.playURL(platform: "youtubemusic", id: track.rawID, query: track.title) {
                out.append(PlayCandidate(url: r.url, ext: r.ext, label: "YouTube"))
            }
        }

        // 1. 聚合通道的 QQ 音乐：版权歌的正解（整首 320kbps），排在网易云前面
        if AggAPI.usable, !out.contains(where: { $0.label == "QQ 音乐" }) {
            for q in queries {
                let hits = await AggAPI.search("tencent", q, limit: 6)
                guard !hits.isEmpty else { continue }
                guard let pick = AggAPI.best(hits, title: track.title, artist: track.artist) else { continue }
                if let r = await AggAPI.playURL(platform: "tencent", id: pick.id, query: q) {
                    out.append(PlayCandidate(url: r.url, ext: r.ext, label: "QQ 音乐"))
                    break
                }
            }
        }

        // 2. 网易云：只要整首（接口内部已挡掉 freeTrialInfo 和小文件）
        if !out.contains(where: { $0.label == "网易云" }) {
            for q in queries {
                guard let list = try? await NetEaseAPI.search(q, limit: 10), !list.isEmpty else { continue }
                var got = false
                for cand in ranked(list, like: track) {
                    if let u = try? await NetEaseAPI.playURL(songID: cand.rawID) {
                        out.append(PlayCandidate(url: u, ext: "mp3", label: "网易云"))
                        got = true
                        break
                    }
                }
                if got { break }
            }
        }

        // 3. B 站：覆盖面最大的整曲音轨（M4A，免登录、无广告）
        if !out.contains(where: { $0.label == "B 站" }),
           let u = try? await BiliAPI.playURL(title: track.title,
                                              artist: track.artist,
                                              expect: track.duration) {
            out.append(PlayCandidate(url: u, ext: "m4a", label: "B 站", referer: BiliAPI.referer))
        }

        // 4. 酷我：先直取原 rid，再按名字重搜（放后面，避免它的广告限制影响体验）
        if !out.contains(where: { $0.label == "酷我" }) {
            for q in queries {
                guard let list = try? await KuwoAPI.search(q, limit: 8) else { continue }
                var got = false
                for cand in ranked(list, like: track) where !cand.rawID.isEmpty {
                    if let u = try? await KuwoAPI.playURL(rid: cand.rawID) {
                        out.append(PlayCandidate(url: u, ext: "mp3", label: "酷我"))
                        got = true
                        break
                    }
                }
                if got { break }
            }
        }

        // 5. Audius：国外公开曲库
        if !out.contains(where: { $0.label == "Audius" }),
           let u = try? await AudiusAPI.playURL(title: track.title, artist: track.artist) {
            out.append(PlayCandidate(url: u, ext: "mp3", label: "Audius"))
        }

        // 6. 聚合通道的 Apple / YouTube：国外与冷门曲目的补位
        if AggAPI.usable,
           !out.contains(where: { $0.label == "Apple Music" || $0.label == "YouTube" }) {
            for (plat, label) in [("applemusic", "Apple Music"), ("youtubemusic", "YouTube")] {
                let hits = await AggAPI.search(plat, queries[0], limit: 5)
                guard !hits.isEmpty,
                      let pick = AggAPI.best(hits, title: track.title, artist: track.artist) else { continue }
                if let r = await AggAPI.playURL(platform: plat, id: pick.id, query: queries[0]) {
                    out.append(PlayCandidate(url: r.url, ext: r.ext, label: label))
                    break
                }
            }
        }

        return out
    }

    /// 兼容旧调用：只取第一条
    static func playURL(for track: Track) async throws -> URL {
        guard let first = await candidates(for: track).first else {
            throw NetError.noPlayable
        }
        return first.url
    }

    /// 按「歌名吻合 + 歌手吻合 + 时长接近」排序，翻唱/伴奏/Live 往后排
    static func rankedPublic(_ list: [Track], like t: Track) -> [Track] { ranked(list, like: t) }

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
