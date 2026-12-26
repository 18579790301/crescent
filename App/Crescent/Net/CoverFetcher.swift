import Foundation

/// 给没有封面的曲目补一张专辑图：先找网易云专辑图，再退到 B 站视频封面
enum CoverFetcher {
    private static var cache: [String: String] = [:]
    private static var missed: Set<String> = []

    static func find(title: String, artist: String) async -> String? {
        let key = title + "|" + artist
        if let hit = cache[key] { return hit }
        if missed.contains(key) { return nil }

        let want = norm(title)

        // 1. 网易云：专辑封面最像样
        if let list = try? await NetEaseAPI.search("\(title) \(artist)", limit: 8) {
            for t in list where (t.cover ?? "").hasPrefix("http") {
                if norm(t.title) == want {
                    cache[key] = t.cover!
                    return t.cover
                }
            }
            if let hit = list.first(where: { (($0.cover) ?? "").hasPrefix("http") }), let c = hit.cover {
                cache[key] = c
                return c
            }
        }

        // 2. B 站：视频封面兜底
        if let pic = try? await biliPic(title: title, artist: artist), !pic.isEmpty {
            cache[key] = pic
            return pic
        }

        missed.insert(key)
        return nil
    }

    private static func norm(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
    }

    private static func biliPic(title: String, artist: String) async throws -> String {
        let kw = Net.enc("\(title) \(artist)")
        let u = "https://api.bilibili.com/x/web-interface/search/type?search_type=video&keyword=\(kw)&page=1"
        let root = try await Net.object(u, referer: BiliAPI.referer)
        guard let data = root["data"] as? [String: Any],
              let list = data["result"] as? [[String: Any]],
              let first = list.first else { return "" }
        var pic = str(first["pic"])
        if pic.hasPrefix("//") { pic = "https:" + pic }
        if pic.hasPrefix("http") { pic = Net.secure(pic) }
        return pic
    }
}
