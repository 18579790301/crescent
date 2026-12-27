import Foundation
import Combine

@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    @Published var playlists: [Playlist] = []
    @Published var favorites: [Track] = []
    @Published var recents: [Track] = []
    @Published var cacheBytes: Int64 = 0
    @Published var clearOnLaunch: Bool = true

    /// 推荐按口味一半：开=一半看口味一半随机，关=全随机
    @Published var tasteOn: Bool = (UserDefaults.standard.object(forKey: "tasteRecommend") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(tasteOn, forKey: "tasteRecommend") }
    }
    @Published var toast: String? = nil

    private var refreshTask: Task<Void, Never>?

    private struct Snapshot: Codable {
        var playlists: [Playlist] = []
        var favorites: [Track] = []
        var recents: [Track] = []
        var clearOnLaunch: Bool = true
    }

    private var fileURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("library.json")
    }

    private init() {
        load()
        if playlists.isEmpty {
            playlists = [
                Playlist(name: "我喜欢的音乐", tracks: []),
                Playlist(name: "深夜钢琴", tracks: []),
                Playlist(name: "通勤随机", tracks: [])
            ]
            save()
        }
        syncRetained()
        DownloadCenter.shared.start()
        DownloadCenter.shared.syncFavorites(favorites)
        Task { await refreshCacheSize() }
    }

    /// 缓存数字变了就刷一下（下载、播放落盘都会调）
    func scheduleCacheRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await refreshCacheSize()
        }
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        playlists = snap.playlists
        favorites = snap.favorites
        recents = snap.recents
        clearOnLaunch = snap.clearOnLaunch
    }

    func save() {
        let snap = Snapshot(
            playlists: playlists,
            favorites: favorites,
            recents: recents,
            clearOnLaunch: clearOnLaunch
        )
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - 收藏

    func isFavorite(_ t: Track) -> Bool {
        favorites.contains { $0.uid == t.uid }
    }

    func toggleFavorite(_ t: Track) {
        if let i = favorites.firstIndex(where: { $0.uid == t.uid }) {
            favorites.remove(at: i)
            toast = "已取消收藏"
            DownloadCenter.shared.cancelHD(t)
        } else {
            favorites.insert(t, at: 0)
            toast = "已收藏，正在补高清"
            // 点收藏就算排上队，用户不用再点第二次
            DownloadCenter.shared.enqueueHD(t)
        }
        save()
        syncRetained()
    }

    /// 收藏那几首的音频文件标成"保留"，缓存满了也不淘汰
    private func syncRetained() {
        let keys = favorites.map { AudioCache.songKey($0) }
        Task { await AudioCache.shared.setRetained(keys) }
    }

    /// 收藏补高清的排队/完成状态
    func isHDPending(_ t: Track) -> Bool { DownloadCenter.shared.isPending(t) }

    // MARK: - 歌单

    func createPlaylist(name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        playlists.append(Playlist(name: n))
        save()
        toast = "已创建「\(n)」"
    }

    func deletePlaylist(_ id: String) {
        playlists.removeAll { $0.id == id }
        save()
        toast = "歌单已删除"
    }

    func add(_ track: Track, to playlistID: String) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if playlists[i].tracks.contains(where: { $0.uid == track.uid }) {
            toast = "这首已经在「\(playlists[i].name)」里了"
            return
        }
        playlists[i].tracks.append(track)
        save()
        toast = "已加入「\(playlists[i].name)」"
    }

    func remove(_ track: Track, from playlistID: String) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[i].tracks.removeAll { $0.uid == track.uid }
        save()
        toast = "已从歌单移除"
    }

    // MARK: - 最近在听

    func notePlayed(_ t: Track) {
        recents.removeAll { $0.uid == t.uid }
        recents.insert(t, at: 0)
        if recents.count > 60 { recents = Array(recents.prefix(60)) }
        save()
    }

    /// 用于"每次打开都不一样"：最近听过的 uid 集合
    var recentIDs: Set<String> {
        Set(recents.map { $0.uid })
    }

    // MARK: - 缓存

    func refreshCacheSize() async {
        let bytes = await Task.detached(priority: .utility) { CacheStat.bytes() }.value
        cacheBytes = bytes
    }

    func clearCache() async {
        do {
            try await Task.detached(priority: .userInitiated) { try CacheStat.clear() }.value
            await refreshCacheSize()
            toast = "缓存已清理，歌单和收藏都还在"
        } catch {
            toast = "清理失败，请稍后重试"
        }
    }

    // MARK: - 全部计数

    var totalTracks: Int {
        playlists.reduce(0) { $0 + $1.tracks.count }
    }
}
