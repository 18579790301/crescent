import Foundation
import Network
import Combine

// MARK: - 下载时机（用户自己选，不写死）

enum HDMode: String, CaseIterable, Identifiable {
    case immediate
    case wifiOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .immediate: return "立刻下载"
        case .wifiOnly:  return "只在 Wi-Fi 下载"
        }
    }

    var detail: String {
        switch self {
        case .immediate:
            return "点收藏就马上后台下高清，流量也照下"
        case .wifiOnly:
            return "点收藏先记下来，连上 Wi-Fi 自动补高清；这期间照常能放"
        }
    }

    static var current: HDMode {
        HDMode(rawValue: UserDefaults.standard.string(forKey: "hdMode") ?? "") ?? .immediate
    }

    static func set(_ m: HDMode) {
        UserDefaults.standard.set(m.rawValue, forKey: "hdMode")
    }
}

// MARK: - 后台下载中心

/// 管三件事：收藏补高清、播放时顺手把整首落盘、下一首预下。
/// 用户永远不需要点"下载"——收藏那一刻就算排上队了。
@MainActor
final class DownloadCenter: ObservableObject {
    static let shared = DownloadCenter()

    /// 收藏无损的额度：4 GB（一首无损约 50MB，够 70 多首）；满了就不再下，已有的不动
    static let losslessQuota: Int64 = 4 * 1024 * 1024 * 1024

    /// 额度是不是已经满了
    @Published private(set) var quotaFull: Bool = false
    /// 收藏无损当前占用
    @Published private(set) var retainedBytes: Int64 = 0

    /// 还没补成高清的收藏（uid）
    @Published private(set) var pending: Set<String> = []
    @Published private(set) var isWifi: Bool = false

    private let monitor = NWPathMonitor()
    private var started = false
    private var queue: [Track] = []
    private var running = false
    /// 本次运行已经补好的（避免反复重下）
    private var done: Set<String> = []
    /// 下载失败过的，等下次机会再试
    private var failed: Set<String> = []
    private var pathKnown = false
    private var lastFavorites: [Track] = []

    private init() {}

    // MARK: 启动

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            Task { @MainActor in
                guard let self else { return }
                let was = self.isWifi
                self.isWifi = wifi
                let firstPath = !self.pathKnown
                self.pathKnown = true
                if wifi && (!was || firstPath) {
                    self.failed.removeAll()
                    self.syncFavorites(self.lastFavorites)
                } else if wifi {
                    self.pump()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "crescent.net.monitor"))
    }

    /// 收藏列表变了：把还没补高清的排上队（启动、从后台回来也调一次）
    func syncFavorites(_ favs: [Track]) {
        lastFavorites = favs
        if quotaFull { return }
        for t in favs {
            if done.contains(t.uid) { continue }
            failed.remove(t.uid)
            queue.removeAll { $0.uid == t.uid }
            queue.append(t)
            pending.insert(t.uid)
        }
        pump()
    }

    /// Foreground entry is a fresh retry opportunity for downloads that failed earlier.
    func retryPendingFavorites() {
        guard !quotaFull else { return }
        failed.removeAll()
        syncFavorites(lastFavorites)
    }

    func enqueueHD(_ t: Track) {
        pending.insert(t.uid)
        done.remove(t.uid)
        failed.remove(t.uid)
        queue.removeAll { $0.uid == t.uid }
        queue.append(t)
        pump()
    }

    func cancelHD(_ t: Track) {
        pending.remove(t.uid)
        queue.removeAll { $0.uid == t.uid }
    }

    func isPending(_ t: Track) -> Bool { pending.contains(t.uid) }

    // MARK: 播放时顺手缓存（不是高清，只是别白听）

    func cachePlayback(_ t: Track, pick: SourcePick) {
        guard pick.url.scheme == "http" || pick.url.scheme == "https" else { return }
        // 已经存过就别重复下
        Task.detached(priority: .utility) {
            let key = AudioCache.songKey(t)
            if await AudioCache.shared.local(for: key) != nil { return }
            _ = try? await AudioCache.shared.fetch(remote: pick.url, key: key,
                                                   ext: pick.ext, referer: pick.referer,
                                                   label: pick.display, overwrite: false)
            await MainActor.run { Library.shared.scheduleCacheRefresh() }
        }
    }

    /// 下一首预下：切歌时能本地秒切
    func prefetch(_ t: Track) {
        Task.detached(priority: .utility) {
            let key = AudioCache.songKey(t)
            if await AudioCache.shared.local(for: key) != nil { return }
            guard let pick = await SourceRace.prefetch(t) else { return }
            _ = try? await AudioCache.shared.fetch(remote: pick.url, key: key,
                                                   ext: pick.ext, referer: pick.referer,
                                                   label: pick.display, overwrite: false)
            await MainActor.run { Library.shared.scheduleCacheRefresh() }
        }
    }

    /// 用户清空了缓存：把"已补好"的记录擦掉，收藏重新排队
    func resetAfterClear(_ favs: [Track]) {
        quotaFull = false
        retainedBytes = 0
        done.removeAll()
        failed.removeAll()
        pending.removeAll()
        queue.removeAll()
        syncFavorites(favs)
    }

    // MARK: 队列

    private func pump() {
        guard !running, !queue.isEmpty else { return }
        // 选了「只在 Wi-Fi」又没连 Wi-Fi，就只挂着等
        if HDMode.current == .wifiOnly && (!pathKnown || !isWifi) { return }

        let t = queue.removeFirst()
        running = true
        Task { @MainActor in
            await self.downloadHD(t)
            self.running = false
            self.pump()
        }
    }

    private func downloadHD(_ t: Track) async {
        let key = AudioCache.songKey(t)
        // 已经是无损就不用再下一遍
        let had = await AudioCache.shared.label(for: key) ?? ""
        if had.contains("无损") {
            done.insert(t.uid)
            pending.remove(t.uid)
            return
        }

        retainedBytes = await AudioCache.shared.retainedBytes()
        if retainedBytes >= DownloadCenter.losslessQuota {
            quotaFull = true
            pending.remove(t.uid)
            for queued in queue { pending.remove(queued.uid) }
            queue.removeAll()
            return
        }

        var pick: SourcePick? = nil
        for _ in 0..<2 {
            pick = await SourceRace.losslessPick(t)
            if pick != nil { break }
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        guard let p = pick else {
            failed.insert(t.uid)
            return
        }

        do {
            _ = try await AudioCache.shared.fetch(remote: p.url, key: key, ext: p.ext,
                                                 referer: p.referer, label: p.display,
                                                 overwrite: true)
            retainedBytes = await AudioCache.shared.retainedBytes()
            if retainedBytes >= DownloadCenter.losslessQuota { quotaFull = true }
            done.insert(t.uid)
            failed.remove(t.uid)
            pending.remove(t.uid)
            Library.shared.scheduleCacheRefresh()
        } catch {
            failed.insert(t.uid)
        }
    }

    /// 刷新额度占用（我的页展示用）
    func refreshQuota() {
        Task { @MainActor in
            retainedBytes = await AudioCache.shared.retainedBytes()
            quotaFull = retainedBytes >= DownloadCenter.losslessQuota
        }
    }
}
