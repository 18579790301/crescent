import SwiftUI
import UIKit

// MARK: - 图片下载与缓存

/// 封面图下载器：内存 NSCache + 磁盘 Caches/covers，带 UA / Referer，失败自动换 https 重试
final class ImageStore {
    static let shared = ImageStore()

    private let mem = NSCache<NSString, UIImage>()
    private let fm = FileManager.default
    private let lock = NSLock()

    private var dir: URL {
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("covers", isDirectory: true)
    }

    init() {
        mem.countLimit = 400
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func key(_ url: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in url.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 16)
    }

    private func diskPath(_ url: String) -> URL {
        dir.appendingPathComponent(key(url) + ".img")
    }

    func cached(_ url: String) -> UIImage? {
        if let m = mem.object(forKey: url as NSString) { return m }
        let p = diskPath(url)
        if let d = try? Data(contentsOf: p), let img = UIImage(data: d) {
            mem.setObject(img, forKey: url as NSString)
            return img
        }
        return nil
    }

    /// 按域名给 Referer，缺了会被图床 403
    private func referer(for url: String) -> String? {
        if url.contains("hdslb.com") || url.contains("bilibili") { return "https://www.bilibili.com/" }
        if url.contains("126.net") || url.contains("music.163") { return "https://music.163.com/" }
        if url.contains("kuwo.cn") { return "https://www.kuwo.cn/" }
        if url.contains("kugou.com") { return "https://www.kugou.com/" }
        if url.contains("y.qq.com") || url.contains("qqmusic") { return "https://y.qq.com/" }
        return nil
    }

    private func fetch(_ raw: String) async -> UIImage? {
        var candidates = [raw]
        if raw.hasPrefix("http://") {
            candidates = ["https://" + raw.dropFirst(7), raw]
        }
        for link in candidates {
            guard let u = URL(string: link) else { continue }
            var req = URLRequest(url: u)
            req.timeoutInterval = 12
            req.setValue(Net.mobileUA, forHTTPHeaderField: "User-Agent")
            if let r = referer(for: link) { req.setValue(r, forHTTPHeaderField: "Referer") }
            guard let (d, resp) = try? await URLSession.shared.data(for: req) else { continue }
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 { continue }
            guard d.count > 800, let img = UIImage(data: d) else { continue }
            mem.setObject(img, forKey: raw as NSString)
            lock.lock()
            try? d.write(to: diskPath(raw))
            lock.unlock()
            return img
        }
        return nil
    }

    /// 取图：先缓存，再下载
    func image(_ url: String) async -> UIImage? {
        if let hit = cached(url) { return hit }
        return await fetch(url)
    }

    /// 只量尺寸（判断是不是正方形、够不够清晰）
    func probe(_ url: String) async -> CGSize? {
        if let hit = cached(url) { return hit.size }
        guard let img = await fetch(url) else { return nil }
        return img.size
    }
}

// MARK: - 单个网络图片视图（替代 AsyncImage，带磁盘缓存）

struct CachedImage: View {
    let url: String?
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Color.clear
            }
        }
        .task(id: url ?? "") { await load() }
    }

    private func load() async {
        guard let url, url.hasPrefix("http") else { return }
        if let hit = ImageStore.shared.cached(url) { image = hit; return }
        let img = await ImageStore.shared.image(url)
        if let img { await MainActor.run { image = img } }
    }
}

// MARK: - 封面索引：给每首歌找一张真封面

/// 多源封面链，一次拿好几张候选再**比对**，只留最像专辑封面的那张：
/// 曲目自带 → 聚合通道(QQ/Apple) → 网易云专辑图 → iTunes → B 站视频图(最低，须过方形校验)
/// 结果是 @Published，全 App 共用：拉到一次，各处都显示。
final class CoverIndex: ObservableObject {
    static let shared = CoverIndex()

    @Published private(set) var urls: [String: String] = [:]

    private var busy = Set<String>()
    private var missed = Set<String>()
    /// 同时在跑的封面比对，最多 4 个，别把网络和 CPU 挤爆
    private var active = 0

    /// 界面立刻能用的封面（还没比对完时先顶一下）
    func url(for track: Track) -> String? {
        if let u = urls[track.uid], u.hasPrefix("http") { return u }
        // B 站给的是视频缩略图，不能当专辑封面，等比对结果
        if track.source == .bilibili { return nil }
        if let c = CoverIndex.fullCover(track.cover) { return c }
        return nil
    }

    /// 让这一首去后台找封面（不会重复请求）
    func request(_ track: Track) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.request(track) }
            return
        }
        let uid = track.uid
        if urls[uid] != nil || busy.contains(uid) || missed.contains(uid) { return }

        // 已经是正经平台的专辑图（网易云 / Apple），就没必要再满世界比对
        if let c = CoverIndex.fullCover(track.cover),
           c.contains("126.net") || c.contains("mzstatic") || c.contains("y.qq.com") || c.contains("qqmusic") {
            urls[uid] = c
            return
        }

        // 同时在跑的比对太多了：先放过，等界面滚回来再排
        if active >= 4 { return }

        active += 1
        busy.insert(uid)
        Task { [weak self] in
            let found = await CoverIndex.resolve(track)
            await MainActor.run {
                guard let self else { return }
                self.active -= 1
                self.busy.remove(uid)
                if let found {
                    self.urls[uid] = found
                } else if track.source != .bilibili, let c = CoverIndex.fullCover(track.cover) {
                    self.urls[uid] = c
                } else {
                    self.missed.insert(uid)
                }
            }
        }
    }

    /// 给一整批曲目排队找封面（列表级预热）
    func prefetch(_ tracks: [Track], limit: Int = 16) {
        for t in tracks.prefix(limit) { request(t) }
    }

    // MARK: - 解析链

    static func resolve(_ t: Track) async -> String? {
        var cands: [(url: String, weight: Double)] = []

        // 曲目自带（酷我这类给的是相对路径，先补全）
        if let c = fullCover(t.cover) { cands.append((c, 55)) }

        // 聚合通道自己的专辑封面：QQ 的最准
        if t.source == .qq {
            cands.append((AggAPI.coverURL(platform: "tencent", id: t.rawID), 88))
        }

        // 网易云专辑图（中文流行命中率高）
        if let list = try? await NetEaseAPI.search("\(t.title) \(t.artist)", limit: 8), !list.isEmpty {
            let want = norm(t.title)
            let wantA = norm(t.artist)
            // 歌名撞车的太多了（Last Christmas 就有十几版），必须歌手也对得上，
            // 不然界面就会出现"Taylor Swift 的歌配着 Carly Rae Jepsen 的专辑图"
            let hits = list.filter { h in
                let n = norm(h.title)
                guard !n.isEmpty, n == want || n.contains(want) else { return false }
                guard !wantA.isEmpty else { return true }
                let a = norm(h.artist)
                guard !a.isEmpty else { return false }
                return a == wantA || a.contains(wantA) || wantA.contains(a)
            }
            for h in hits.prefix(2) {
                if let c = fullCover(h.cover) { cands.append((sized(c, 600), 76)) }
            }
        }

        // 聚合通道按名字再搜一遍：QQ 封面 + 它的封面图
        if AggAPI.usable {
            let hits = await AggAPI.search("tencent", "\(t.title) \(t.artist)", limit: 6)
            if let pick = AggAPI.best(hits, title: t.title, artist: t.artist) {
                cands.append((AggAPI.coverURL(platform: "tencent", id: pick.id), 85))
                if let c = fullCover(pick.cover) { cands.append((c, 70)) }
            }
        }

        // iTunes / Apple 图库
        if let c = await itunesArt(title: t.title, artist: t.artist) { cands.append((c, 72)) }

        // B 站视频图：最后才考虑（它的方图也常是封面截图，靠校验兜着）
        if let c = await biliArt(title: t.title, artist: t.artist) { cands.append((c, 18)) }

        return await pickBest(cands)
    }

    /// 把候选图逐张下载量尺寸：方形、够清晰的才算，取加权分最高的
    private static func pickBest(_ cands: [(url: String, weight: Double)]) async -> String? {
        var seen = Set<String>()
        var queue: [(url: String, weight: Double)] = []
        for c in cands {
            let u = c.url.trimmingCharacters(in: .whitespaces)
            guard u.hasPrefix("http") else { continue }
            if seen.insert(u).inserted { queue.append((u, c.weight)) }
        }
        guard !queue.isEmpty else { return nil }

        var best: (url: String, score: Double)? = nil
        for c in queue.prefix(5) {
            guard let size = await ImageStore.shared.probe(c.url) else { continue }
            let w = size.width, h = size.height
            let px = min(w, h)
            guard px >= 180 else { continue }                 // 太小，放大也是糊的
            let ar = w / max(h, 1)
            guard ar > 0.82, ar < 1.22 else { continue }      // 非方形基本是横幅/视频封面
            var score = c.weight
            score += min(Double(px) / 100.0, 8)
            score -= abs(ar - 1) * 25
            if let b = best, b.score >= score { continue }
            best = (c.url, score)
        }
        return best?.url
    }

    private static func norm(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "　", with: "")
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
    }

    /// 各家返回的"半截地址"补全：酷我给的是 120/s4s62/73/xxxx.jpg 这种相对路径
    static func fullCover(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, s != "<nil>" else {
            return nil
        }
        if s.hasPrefix("//") { s = "https:" + s }
        if s.hasPrefix("http") { return Net.secure(s) }
        let low = s.lowercased()
        guard low.hasSuffix(".jpg") || low.hasSuffix(".jpeg") || low.hasSuffix(".png") || low.hasSuffix(".webp") else {
            return nil
        }
        return "https://img1.kuwo.cn/star/albumcover/" + s
    }

    /// 网易云图片带尺寸参数，省流量也更快
    static func sized(_ url: String, _ px: Int = 600) -> String {
        var u = Net.secure(url)
        guard u.contains("126.net") else { return u }
        if u.contains("?") { return u }
        u += "?param=\(px)y\(px)"
        return u
    }

    private static func itunesArt(title: String, artist: String) async -> String? {
        let term = Net.enc("\(title) \(artist)")
        for country in ["cn", "us"] {
            let u = "https://itunes.apple.com/search?term=\(term)&entity=song&limit=8&country=\(country)"
            guard let root = try? await Net.object(u),
                  let list = root["results"] as? [[String: Any]], !list.isEmpty else { continue }
            let want = norm(title)
            let wantArtist = norm(artist)

            func art(_ item: [String: Any]) -> String? {
                let a = str(item["artworkUrl100"])
                guard a.hasPrefix("http") else { return nil }
                return a.replacingOccurrences(of: "100x100bb", with: "600x600bb")
                    .replacingOccurrences(of: "100x100", with: "600x600")
            }

            if let hit = list.first(where: { item in
                norm(str(item["trackName"])) == want && !want.isEmpty
            }), let a = art(hit) { return a }

            if let hit = list.first(where: { item in
                let n = norm(str(item["trackName"]))
                let ar = norm(str(item["artistName"]))
                return n.contains(want) && (wantArtist.isEmpty || ar.contains(wantArtist) || wantArtist.contains(ar))
            }), let a = art(hit) { return a }
        }
        return nil
    }

    /// B 站视频图：只当"万不得已"，能不能用还要过 pickBest 的方形校验
    private static func biliArt(title: String, artist: String) async -> String? {
        guard let list = try? await BiliAPI.search("\(title) \(artist)", limit: 6),
              let first = list.first else { return nil }
        if first.pic.hasPrefix("http") { return first.pic }
        let u = "https://api.bilibili.com/x/web-interface/view?bvid=\(first.bvid)"
        if let root = try? await Net.object(u, referer: BiliAPI.referer),
           let data = root["data"] as? [String: Any] {
            var pic = str(data["pic"])
            if pic.hasPrefix("//") { pic = "https:" + pic }
            if pic.hasPrefix("http") { return Net.secure(pic) }
        }
        return nil
    }
}

// MARK: - 列表 / 播放页统一使用的封面视图

struct TrackCover: View {
    let track: Track
    var size: CGFloat = 42
    var radius: CGFloat = 10

    @ObservedObject private var index = CoverIndex.shared
    @State private var image: UIImage?

    private var url: String? { index.url(for: track) }

    var body: some View {
        ZStack {
            LinearGradient(colors: CoverPalette.colors(for: track.seed),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.32, weight: .medium))
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onAppear { index.request(track) }
        .task(id: url ?? track.uid) { await load() }
    }

    private func load() async {
        guard let url else { image = nil; return }
        if let hit = ImageStore.shared.cached(url) {
            await MainActor.run { image = hit }
            return
        }
        let img = await ImageStore.shared.image(url)
        await MainActor.run { if let img { image = img } }
    }
}

// MARK: - 占位渐变（与原 CoverArt 保持同一套配色）

enum CoverPalette {
    private static let palettes: [[UInt32]] = [
        [0x397C75, 0x17394A], [0x547A8E, 0x26374D], [0xBA866A, 0x5B3E42],
        [0x9B8B64, 0x454D46], [0x30506A, 0x17283A], [0x467663, 0x203F39],
        [0xB17C6B, 0x593E4A], [0x58716C, 0x33424F], [0xC09B63, 0x5C4C37],
        [0x346B69, 0x1D3C4B]
    ]

    static func colors(for seed: String) -> [Color] {
        var h = UInt32(2166136261)
        for u in seed.unicodeScalars {
            h = (h ^ UInt32(u.value)) &* 16777619
        }
        let p = palettes[Int(h % UInt32(palettes.count))]
        return [Color(hex: p[0]), Color(hex: p[1])]
    }
}
