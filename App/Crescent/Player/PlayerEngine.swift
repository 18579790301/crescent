import Foundation
import AVFoundation
import UIKit
import MediaPlayer
import Combine

@MainActor
final class PlayerEngine: ObservableObject {
    static let shared = PlayerEngine()

    @Published private(set) var current: Track?
    @Published private(set) var queue: [Track] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var shuffle = false
    @Published var mode: PlayMode = .loop
    @Published var errorText: String?
    @Published private(set) var playOrigin: String = ""

    /// 实际出声的那一路（不是搜索结果来源）
    @Published private(set) var activeSource: String = ""
    @Published private(set) var activeKey: Source?

    /// 正在准备下一首，但旧歌还在响
    @Published private(set) var switching = false
    @Published private(set) var switchingTitle = ""

    /// 一句短提示：3 秒后自动消失
    @Published var notice: String?

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endToken: NSObjectProtocol?
    private var loadToken = 0
    private var feed: SourceFeed?
    private var playedIDs: Set<String> = []
    /// Queue order before shuffle, so turning shuffle off restores the user's list.
    private var naturalQueue: [Track] = []
    private var shouldPlayAfterSwitch: Bool?
    private var failStreak = 0
    private var pendingIndex: Int = -1
    private var startAt: Double = 0
    private var prefetched: (uid: String, pick: SourcePick)?
    private var noticeTask: Task<Void, Never>?

    /// 这一次暂停是系统（电话、语音、别的 App 抢音频）造成的，不是用户按的
    private var interrupted = false
    private var disruptionTokens: [NSObjectProtocol] = []

    /// 上次启动是不是没走完（崩溃就会留下这个标记），这次就先别自动播
    private(set) var safeMode = false

    private init() {
        let d = UserDefaults.standard
        safeMode = d.bool(forKey: "launchUnclean")
        d.set(true, forKey: "launchUnclean")

        configureAudioSession()
        setupRemoteCommands()
        observeAudioDisruptions()

        // 能撑过 10 秒就算这次启动没问题，把标记清掉
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            UserDefaults.standard.set(false, forKey: "launchUnclean")
            self.safeMode = false
        }
    }

    // MARK: - 被抢了音频之后自己接回去

    private func observeAudioDisruptions() {
        let nc = NotificationCenter.default
        let sess = AVAudioSession.sharedInstance()

        disruptionTokens.append(nc.addObserver(forName: AVAudioSession.interruptionNotification,
                                               object: sess, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor in
                switch type {
                case .began:
                    self?.pauseBySystem()
                case .ended:
                    // 系统有时给 shouldResume，有时什么都不给（语音助手就常这样），
                    // 一律接回去，别让用户回到界面还要按两下
                    self?.resumeAfterInterruption()
                @unknown default:
                    break
                }
            }
        })

        disruptionTokens.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification,
                                               object: sess, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            Task { @MainActor in
                switch reason {
                case .oldDeviceUnavailable:
                    // 拔耳机：暂停，但不记住"要接着放"
                    self?.pauseBySystem(resumable: false)
                case .newDeviceAvailable:
                    self?.resumeAfterInterruption()
                default:
                    break
                }
            }
        })
    }

    private func pauseBySystem(resumable: Bool = true) {
        guard isPlaying else { return }
        player?.pause()
        isPlaying = false
        interrupted = resumable
        updateNowPlaying()
    }

    /// 打断结束 / 回到前台时调用：把刚才被掐断的继续放
    func resumeAfterInterruption() {
        guard interrupted, let t = current else { return }
        interrupted = false
        activateSession()
        guard let p = player else {
            reconnect(t, avoid: [])
            return
        }
        p.play()
        isPlaying = true
        updateNowPlaying()
        saveSession()

        // 系统偶尔还没把音频让出来，一秒后确认一下，没声就再要一次
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard self.current?.uid == t.uid, self.isPlaying else { return }
            if self.player?.rate == 0 {
                try? AVAudioSession.sharedInstance().setActive(true)
                self.player?.play()
            }
        }
    }

    private func activateSession() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default,
                              options: [.allowAirPlay, .allowBluetoothA2DP, .allowBluetooth])
            try s.setActive(true)
        } catch {
            // 稍后再要一次
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                try? AVAudioSession.sharedInstance().setActive(true)
            }
        }
    }

    // MARK: - 上次听到哪（启动接着播）

    private struct Session: Codable {
        var queue: [Track]
        var index: Int
        var progress: Double
        var shuffle: Bool
        var mode: String
        var origin: String
        var naturalQueue: [Track]? = nil
    }

    /// 启动即播放（「我的」里可以关）
    static var autoPlayOnLaunch: Bool {
        get {
            if UserDefaults.standard.object(forKey: "autoPlayOnLaunch") == nil { return true }
            return UserDefaults.standard.bool(forKey: "autoPlayOnLaunch")
        }
        set { UserDefaults.standard.set(newValue, forKey: "autoPlayOnLaunch") }
    }

    private static var sessionURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("session.json")
    }

    /// 切歌、暂停、拖动、播完都存一次
    func saveSession() {
        guard let current,
              queue.indices.contains(index),
              queue[index].uid == current.uid else { return }
        let s = Session(queue: queue, index: index, progress: progress,
                        shuffle: shuffle, mode: mode.rawValue, origin: playOrigin,
                        naturalQueue: naturalQueue)
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: Self.sessionURL, options: .atomic)
        }
    }

    /// 打开 App 就接着上次那首、上次的位置放，不用用户点任何东西
    func resumeLastSessionIfNeeded() {
        guard current == nil, PlayerEngine.autoPlayOnLaunch else { return }
        if safeMode {
            showNotice("上次启动没走完，这次先不自动播")
            return
        }
        guard let data = try? Data(contentsOf: Self.sessionURL),
              let s = try? JSONDecoder().decode(Session.self, from: data),
              !s.queue.isEmpty else { return }

        queue = s.queue
        naturalQueue = s.naturalQueue ?? s.queue
        index = min(max(s.index, 0), s.queue.count - 1)
        shuffle = s.shuffle
        mode = PlayMode(rawValue: s.mode) ?? .loop
        playOrigin = s.origin.isEmpty ? "上次播放" : s.origin

        let t = queue[index]
        let safe = (s.progress > 3 && s.progress < max(t.duration - 3, 5)) ? s.progress : 0
        current = t
        duration = t.duration
        progress = safe
        playedIDs = [t.uid]
        isLoading = true
        startAt = safe
        loadToken += 1
        beginLoad(t, token: loadToken)
    }

    private func configureAudioSession() {
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default, options: [.allowAirPlay, .allowBluetooth])
            try s.setActive(true)
        } catch {
            // 静默失败，仍可前台播放
        }
    }

    // MARK: - 对外操作

    func play(track: Track, in tracks: [Track]? = nil, origin: String = "") {
        var list = tracks ?? [track]
        if list.isEmpty { list = [track] }
        if !list.contains(where: { $0.uid == track.uid }) { list.append(track) }
        naturalQueue = list
        queue = list
        playOrigin = origin

        if shuffle {
            var rest = list.filter { $0.uid != track.uid }
            rest.shuffle()
            queue = [track] + rest
        }
        if let current, let currentIndex = queue.firstIndex(where: { $0.uid == current.uid }) {
            index = currentIndex
        } else {
            index = queue.firstIndex(where: { $0.uid == track.uid }) ?? 0
        }
        playedIDs = [track.uid]
        prefetched = nil
        let targetIndex = queue.firstIndex(where: { $0.uid == track.uid }) ?? 0
        go(to: targetIndex, userTriggered: true)
    }

    func playAll(_ tracks: [Track], startAt: Int = 0, origin: String = "") {
        guard !tracks.isEmpty else { return }
        playOrigin = origin
        naturalQueue = tracks
        var list = tracks
        if shuffle { list.shuffle() }
        queue = list

        let target = tracks[min(startAt, tracks.count - 1)]
        if let current, let currentIndex = list.firstIndex(where: { $0.uid == current.uid }) {
            index = currentIndex
        } else {
            index = list.firstIndex(where: { $0.uid == target.uid }) ?? 0
        }
        playedIDs = [target.uid]
        prefetched = nil
        let targetIndex = list.firstIndex(where: { $0.uid == target.uid }) ?? 0
        go(to: targetIndex, userTriggered: true)
    }

    /// 重连当前这首（保留进度）
    func reload() {
        guard let t = current else { return }
        reconnect(t, avoid: Set(activeKey.map { [$0] } ?? []))
    }

    func toggle() {
        guard let p = player else {
            if current != nil { reconnect(current!, avoid: []) }
            return
        }
        if isPlaying {
            p.pause()
            isPlaying = false
            interrupted = false
        } else {
            activateSession()
            p.play()
            isPlaying = true
            interrupted = false
        }
        if pendingIndex >= 0 || switching { shouldPlayAfterSwitch = isPlaying }
        updateNowPlaying()
        saveSession()
    }

    func next(userTriggered: Bool = true) {
        guard !queue.isEmpty else { return }

        if mode == .single && !userTriggered {
            seek(to: 0)
            player?.play()
            isPlaying = true
            return
        }

        let baseIndex = pendingIndex >= 0 ? pendingIndex : index
        var nextIndex = baseIndex + 1

        if shuffle {
            let remaining = queue.enumerated().filter { !playedIDs.contains($0.element.uid) }.map { $0.offset }
            if let pick = remaining.randomElement() {
                nextIndex = pick
            } else if mode != .order {
                playedIDs.removeAll()
                nextIndex = Int.random(in: 0..<queue.count)
            } else {
                showNotice("已到播放列表末尾")
                stopAtEnd()
                return
            }
        } else if nextIndex >= queue.count {
            if mode == .order {
                showNotice("已到播放列表末尾")
                stopAtEnd()
                return
            }
            nextIndex = 0
            playedIDs.removeAll()
        }

        playedIDs.insert(queue[nextIndex].uid)
        go(to: nextIndex, userTriggered: userTriggered)
    }

    func prev() {
        guard !queue.isEmpty else { return }
        let baseIndex = pendingIndex >= 0 ? pendingIndex : index
        if pendingIndex < 0 && progress > 4 {
            seek(to: 0)
            return
        }
        var i = baseIndex - 1
        if i < 0 { i = mode == .order ? 0 : queue.count - 1 }
        if pendingIndex >= 0, queue[i].uid == current?.uid, player != nil {
            loadToken += 1
            feed?.close()
            pendingIndex = -1
            switching = false
            switchingTitle = ""
            isLoading = false
            shouldPlayAfterSwitch = nil
            return
        }
        playedIDs.insert(queue[i].uid)
        go(to: i, userTriggered: true)
    }

    func seek(to seconds: Double) {
        guard let p = player else { return }
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        p.seek(to: t)
        progress = max(0, seconds)
        saveSession()
    }

    func seek(fraction: Double) {
        guard duration > 0 else { return }
        seek(to: duration * min(max(fraction, 0), 1))
    }

    func setShuffle(_ on: Bool) {
        guard shuffle != on else { return }
        if naturalQueue.isEmpty { naturalQueue = queue }

        let pendingTrack = queue.indices.contains(pendingIndex) ? queue[pendingIndex] : nil
        let selectedTrack: Track?
        if let pendingTrack { selectedTrack = pendingTrack }
        else if let current { selectedTrack = current }
        else { selectedTrack = queue.indices.contains(index) ? queue[index] : nil }

        shuffle = on
        if on {
            guard let selectedTrack else { return }
            var rest = naturalQueue.filter { $0.uid != selectedTrack.uid }
            rest.shuffle()
            queue = [selectedTrack] + rest
            if let current { index = queue.firstIndex(where: { $0.uid == current.uid }) ?? 0 }
            else { index = 0 }
            pendingIndex = pendingTrack == nil ? -1 : 0
            playedIDs = Set([current?.uid, selectedTrack.uid].compactMap { $0 })
        } else {
            queue = naturalQueue
            if let current, let currentIndex = queue.firstIndex(where: { $0.uid == current.uid }) {
                index = currentIndex
            } else if let selectedTrack,
                      let selectedIndex = queue.firstIndex(where: { $0.uid == selectedTrack.uid }) {
                index = selectedIndex
            }
            if let pendingTrack {
                pendingIndex = queue.firstIndex(where: { $0.uid == pendingTrack.uid }) ?? -1
            } else {
                pendingIndex = -1
            }
        }
        saveSession()
    }

    func cycleMode() {
        switch mode {
        case .order: mode = .loop
        case .loop: mode = .single
        case .single: mode = .order
        }
        saveSession()
    }

    func enqueueNext(_ t: Track) {
        var list = queue
        if list.isEmpty {
            play(track: t)
            return
        }
        let baseIndex = pendingIndex >= 0 ? pendingIndex : index
        let insertionIndex = min(baseIndex + 1, list.count)
        list.insert(t, at: insertionIndex)
        queue = list

        if naturalQueue.isEmpty { naturalQueue = list }
        let anchorID = pendingIndex >= 0 && queue.indices.contains(baseIndex)
            ? queue[baseIndex].uid : current?.uid
        if let anchorID, let naturalIndex = naturalQueue.firstIndex(where: { $0.uid == anchorID }) {
            naturalQueue.insert(t, at: min(naturalIndex + 1, naturalQueue.count))
        } else {
            naturalQueue.append(t)
        }
        saveSession()
    }

    /// 手动换源：key 传 nil 表示"随便下一个能出的源"，传具体值表示"就用这家"
    func switchSource(to key: Source? = nil) {
        guard let t = current else { return }
        if let key = key {
            reconnect(t, only: key)
        } else {
            reconnect(t, avoid: Set(activeKey.map { [$0] } ?? []))
        }
    }

    /// 音源现状（给音源管理页用）：(音源, 剩余熔断秒数)
    func sourceHealth() async -> [(Source, Int)] {
        var out: [(Source, Int)] = []
        for s in Source.allCases {
            let r = await SourceHealth.shared.remain(s)
            out.append((s, r))
        }
        return out
    }

    private func stopAtEnd() {
        pendingIndex = -1
        shouldPlayAfterSwitch = nil
        player?.pause()
        isPlaying = false
        saveSession()
    }

    private func showNotice(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: - 切歌

    /// 起播顺序：本地缓存 → 已预取好的直链 → 现搜
    private func beginLoad(_ target: Track, token: Int) {
        Task { @MainActor in
            // 1) 本地缓存：断网也能响、基本是秒起
            if let local = await AudioCache.shared.local(for: AudioCache.songKey(target)) {
                guard token == self.loadToken else { return }
                self.playLocal(local, track: target, token: token)
                return
            }
            guard token == self.loadToken else { return }

            // 2) 预取命中
            if let pre = self.prefetched, pre.uid == target.uid {
                self.prefetched = nil
                self.consumeOne(pre.pick, track: target, token: token)
                return
            }

            // 3) 现搜
            let f = SourceFeed()
            self.feed?.close()
            self.feed = f
            SourceRace.start(f, track: target)
            self.consume(f, track: target, token: token)
        }
    }

    /// 直接放本地文件
    private func playLocal(_ url: URL, track: Track, token: Int) {
        let item = AVPlayerItem(url: url)
        Task { @MainActor in
            let loaded = try? await item.asset.load(.duration)
            guard token == self.loadToken else { return }
            let secs = loaded?.seconds ?? 0
            let label = await AudioCache.shared.label(for: AudioCache.songKey(track)) ?? "已存本地"
            let pick = SourcePick(key: track.source, label: label, quality: "",
                                  url: url, ext: url.pathExtension, referer: nil)
            if secs.isFinite, secs > 1 {
                self.commit(item: item, seconds: secs, pick: pick, track: track)
            } else {
                // 这份缓存坏了（比如换成了 flac 但解不了），删掉重取
                await AudioCache.shared.evict(for: AudioCache.songKey(track))
                guard token == self.loadToken else { return }
                self.beginLoad(track, token: token)
            }
        }
    }

    /// 切到队列里的第 i 首：旧歌继续响，新的准备好了才换过去
    private func go(to newIndex: Int, userTriggered: Bool) {
        guard newIndex >= 0, newIndex < queue.count else { return }
        let target = queue[newIndex]
        pendingIndex = newIndex
        shouldPlayAfterSwitch = true
        loadToken += 1
        let token = loadToken
        startAt = 0

        let oldAlive = (player != nil) && isPlaying && current != nil
        if oldAlive {
            switching = true
            switchingTitle = target.title
            isLoading = false
        } else {
            stopPlayer()
            current = target
            isLoading = true
            switching = false
            switchingTitle = ""
            progress = 0
            duration = target.duration
            activeSource = ""
            activeKey = nil
        }
        errorText = nil

        beginLoad(target, token: token)
    }

    /// 重连：不换歌，只换源，保留进度
    private func reconnect(_ t: Track, only: Source? = nil, avoid: Set<Source> = [], quiet: Bool = false) {
        if queue.indices.contains(pendingIndex), queue[pendingIndex].uid != t.uid {
            pendingIndex = -1
            switching = false
            switchingTitle = ""
            if !queue.contains(where: { $0.uid == t.uid }) {
                queue = [t]
                naturalQueue = [t]
                index = 0
                playedIDs = [t.uid]
            } else if let currentIndex = queue.firstIndex(where: { $0.uid == t.uid }) {
                index = currentIndex
            }
        }
        loadToken += 1
        let token = loadToken
        shouldPlayAfterSwitch = player == nil
            ? (shouldPlayAfterSwitch ?? true)
            : isPlaying
        startAt = progress
        errorText = nil
        if player != nil && isPlaying {
            switching = true
            switchingTitle = t.title
            isLoading = false
        } else {
            isLoading = true
        }
        let f = SourceFeed()
        feed?.close()
        feed = f
        if let only = only {
            SourceRace.start(f, track: t, only: only)
            if !quiet { showNotice("正在切到 \(only.label)…") }
        } else {
            SourceRace.start(f, track: t, avoid: avoid)
            if !quiet { showNotice("正在换源…") }
        }
        consume(f, track: t, token: token)
    }

    private func consume(_ f: SourceFeed, track: Track, token: Int) {
        Task { [weak self] in
            guard let self else { return }
            for await pick in f.stream {
                if Task.isCancelled { return }
                let done = await self.attempt(pick, track: track, token: token)
                if done { return }
            }
            self.exhausted(track: track, token: token)
        }
    }

    private func consumeOne(_ pick: SourcePick, track: Track, token: Int) {
        Task { [weak self] in
            guard let self else { return }
            let done = await self.attempt(pick, track: track, token: token)
            if !done { self.exhausted(track: track, token: token) }
        }
    }

    /// 试着用这条地址起播：先读时长确认真是整首，再交给播放器
    private func attempt(_ pick: SourcePick, track: Track, token: Int) async -> Bool {
        guard token == loadToken else { return false }

        let item = makeItem(pick)
        let asset = item.asset

        let loaded = try? await asset.load(.duration)
        guard let cm = loaded, cm.isNumeric else {
            await SourceHealth.shared.fail(pick.key)
            return false
        }
        let secs = cm.seconds
        guard secs.isFinite, secs > 1 else {
            await SourceHealth.shared.fail(pick.key)
            return false
        }
        // 只给一段试听：判这个源不灵，继续下一个
        if secs < 45 && track.duration > 90 {
            await SourceHealth.shared.fail(pick.key)
            return false
        }
        if token != loadToken { return false }

        await SourceHealth.shared.ok(pick.key)
        commit(item: item, seconds: secs, pick: pick, track: track)
        return true
    }

    private func makeItem(_ pick: SourcePick) -> AVPlayerItem {
        var headers: [String: String] = ["User-Agent": Net.mobileUA]
        if let r = pick.referer, !r.isEmpty { headers["Referer"] = r }
        let asset = AVURLAsset(url: pick.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        return AVPlayerItem(asset: asset)
    }

    /// 真正确认可以播了，才把播放器换掉
    private func commit(item: AVPlayerItem, seconds: Double, pick: SourcePick, track: Track) {
        stopPlayer()

        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default,
                              options: [.allowAirPlay, .allowBluetoothA2DP, .allowBluetooth])
            try s.setActive(true)
        } catch {
            // 激活失败也继续尝试
        }

        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        p.volume = 1.0
        player = p

        timeObserver = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let s = time.seconds
                if s.isFinite { self.progress = s }
                let d = self.player?.currentItem?.duration.seconds ?? 0
                if d.isFinite, d > 0 { self.duration = d }
            }
        }

        endToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.next(userTriggered: false) }
        }

        let resume = startAt
        if resume > 1 {
            p.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
        } else {
            progress = 0
        }

        let shouldPlay = shouldPlayAfterSwitch ?? true
        if shouldPlay { p.play() } else { p.pause() }

        current = track
        if pendingIndex >= 0 { index = pendingIndex; pendingIndex = -1 }
        duration = seconds > 0 ? seconds : track.duration
        isPlaying = shouldPlay
        shouldPlayAfterSwitch = nil
        interrupted = false
        isLoading = false
        switching = false
        switchingTitle = ""
        activeSource = pick.display
        activeKey = pick.key
        failStreak = 0
        startAt = 0
        updateNowPlaying()
        saveSession()

        showNotice("正在播放 · \(pick.display)")
        DownloadCenter.shared.cachePlayback(track, pick: pick)
        prefetchNext()
    }

    // MARK: - 预取

    private func prefetchNext() {
        guard queue.count > 1, let cur = current else { return }
        var ni = index + 1
        if shuffle {
            let remaining = queue.enumerated().filter { !playedIDs.contains($0.element.uid) }.map { $0.offset }
            ni = remaining.first ?? index
        } else if ni >= queue.count {
            guard mode != .order else { return }
            ni = 0
        }
        guard ni >= 0, ni < queue.count else { return }
        let target = queue[ni]
        guard target.uid != cur.uid else { return }
        if let pre = prefetched, pre.uid == target.uid { return }

        // 下一首整首落盘：切歌的时候就能本地秒切
        DownloadCenter.shared.prefetch(target)

        Task.detached(priority: .utility) { [weak self] in
            guard let pick = await SourceRace.prefetch(target) else { return }
            await MainActor.run { self?.prefetched = (target.uid, pick) }
        }
    }

    // MARK: - 全军覆没

    private func exhausted(track: Track, token: Int) {
        guard token == loadToken else { return }
        isLoading = false
        switching = false
        switchingTitle = ""

        // 断网兜底：队列里找一首已经存到本地的先顶上，别让界面空转
        Task { @MainActor in
            guard token == self.loadToken else { return }
            // 换当前歌曲的音源失败时，保留仍在播放的原音源，不要误跳到下一首。
            if self.player != nil, self.current?.uid == track.uid {
                self.pendingIndex = -1
                self.shouldPlayAfterSwitch = nil
                self.showNotice("换源失败，继续当前音源")
                return
            }

            let failedIndex = self.pendingIndex >= 0 ? self.pendingIndex : self.index
            if self.queue.count > 1 {
                for off in 1...self.queue.count {
                    let i = (failedIndex + off) % self.queue.count
                    let cand = self.queue[i]
                    if cand.uid == track.uid { continue }
                    if await AudioCache.shared.local(for: AudioCache.songKey(cand)) != nil {
                        guard token == self.loadToken else { return }
                        self.showNotice("没连上，先放已存好的《\(cand.title)》")
                        self.go(to: i, userTriggered: false)
                        return
                    }
                }
            }
            self.errorText = "这首没存过，联网才能放"
            self.autoSkip(after: failedIndex)
        }
    }

    private func autoSkip(after failedIndex: Int) {
        failStreak += 1
        if failStreak >= 3 {
            failStreak = 0
            pendingIndex = -1
            player?.pause()
            isPlaying = false
            errorText = "连着三首都取不到，先停一下。等会儿再试，或者去我的—音源管理里看看哪家在冷却"
            return
        }
        guard queue.count > 1 else {
            pendingIndex = -1
            return
        }

        let ni: Int
        if shuffle {
            let remaining = queue.indices.filter {
                $0 != failedIndex && !playedIDs.contains(queue[$0].uid)
            }
            if let pick = remaining.randomElement() {
                ni = pick
            } else if mode != .order {
                playedIDs.removeAll()
                ni = queue.indices.filter { $0 != failedIndex }.randomElement() ?? failedIndex
            } else {
                pendingIndex = -1
                stopAtEnd()
                return
            }
        } else {
            let next = failedIndex + 1
            if next < queue.count {
                ni = next
            } else if mode != .order {
                ni = 0
            } else {
                pendingIndex = -1
                stopAtEnd()
                return
            }
        }
        guard ni != failedIndex else {
            pendingIndex = -1
            stopAtEnd()
            return
        }
        playedIDs.insert(queue[ni].uid)
        showNotice("这首取不到，已跳到下一首")
        go(to: ni, userTriggered: false)
    }

    private func stopPlayer() {
        if let t = timeObserver, let p = player {
            p.removeTimeObserver(t)
        }
        timeObserver = nil
        if let e = endToken {
            NotificationCenter.default.removeObserver(e)
        }
        endToken = nil
        player?.pause()
        player = nil
    }

    // MARK: - 锁屏

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.isEnabled = true
        c.pauseCommand.isEnabled = true
        c.nextTrackCommand.isEnabled = true
        c.previousTrackCommand.isEnabled = true
        c.changePlaybackPositionCommand.isEnabled = true

        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.isPlaying { self.toggle() }
            }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying { self.toggle() }
            }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.prev() }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let t = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let c = t.cover, let u = URL(string: c) {
            info["coverURL"] = u.absoluteString
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: u),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        var now = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? info
                        now[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                        MPNowPlayingInfoCenter.default().nowPlayingInfo = now
                    }
                }
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
