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

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endToken: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var loadToken = 0
    private var playedIDs: Set<String> = []
    private var failStreak = 0
    /// 当前歌的全部可播候选，以及正在用第几个
    private var candidates: [PlayCandidate] = []
    private var candIndex = 0

    private init() {
        configureAudioSession()
        setupRemoteCommands()
    }

    // MARK: - 音频会话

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
        queue = list
        playOrigin = origin

        if shuffle {
            var rest = list.filter { $0.uid != track.uid }
            rest.shuffle()
            queue = [track] + rest
            index = 0
        } else {
            index = list.firstIndex(where: { $0.uid == track.uid }) ?? 0
        }
        playedIDs = [track.uid]
        loadCurrent(autoPlay: true)
    }

    func playAll(_ tracks: [Track], startAt: Int = 0, origin: String = "") {
        guard !tracks.isEmpty else { return }
        playOrigin = origin
        var list = tracks
        if shuffle { list.shuffle() }
        queue = list

        let target = tracks[min(startAt, tracks.count - 1)]
        index = list.firstIndex(where: { $0.uid == target.uid }) ?? 0
        playedIDs = [target.uid]
        loadCurrent(autoPlay: true)
    }

    func reload() {
        loadCurrent(autoPlay: isPlaying || current != nil)
    }

    func toggle() {
        guard let p = player else {
            if current != nil { loadCurrent(autoPlay: true) }
            return
        }
        if isPlaying {
            p.pause()
            isPlaying = false
        } else {
            p.play()
            isPlaying = true
        }
        updateNowPlaying()
    }

    func next(userTriggered: Bool = true) {
        guard !queue.isEmpty else { return }

        if mode == .single && !userTriggered {
            seek(to: 0)
            player?.play()
            isPlaying = true
            return
        }

        var nextIndex = index + 1

        if shuffle {
            let remaining = queue.enumerated().filter { !playedIDs.contains($0.element.uid) }.map { $0.offset }
            if let pick = remaining.randomElement() {
                nextIndex = pick
            } else if mode != .order {
                playedIDs.removeAll()
                nextIndex = Int.random(in: 0..<queue.count)
            } else {
                stopAtEnd()
                return
            }
        } else if nextIndex >= queue.count {
            if mode == .order {
                stopAtEnd()
                return
            }
            nextIndex = 0
            playedIDs.removeAll()
        }

        index = nextIndex
        playedIDs.insert(queue[index].uid)
        loadCurrent(autoPlay: true)
    }

    func prev() {
        guard !queue.isEmpty else { return }
        if progress > 4 {
            seek(to: 0)
            return
        }
        var i = index - 1
        if i < 0 { i = mode == .order ? 0 : queue.count - 1 }
        index = i
        loadCurrent(autoPlay: true)
    }

    func seek(to seconds: Double) {
        guard let p = player else { return }
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        p.seek(to: t)
        progress = max(0, seconds)
    }

    func seek(fraction: Double) {
        guard duration > 0 else { return }
        seek(to: duration * min(max(fraction, 0), 1))
    }

    func setShuffle(_ on: Bool) {
        shuffle = on
        if on {
            playedIDs = [current?.uid ?? ""]
            var rest = queue.filter { $0.uid != current?.uid }
            rest.shuffle()
            if let c = current {
                queue = [c] + rest
                index = 0
            } else {
                queue = rest
            }
        }
    }

    func cycleMode() {
        switch mode {
        case .order: mode = .loop
        case .loop: mode = .single
        case .single: mode = .order
        }
    }

    func enqueueNext(_ t: Track) {
        var list = queue
        if list.isEmpty {
            play(track: t)
            return
        }
        list.insert(t, at: min(index + 1, list.count))
        queue = list
    }

    private func stopAtEnd() {
        player?.pause()
        isPlaying = false
    }

    // MARK: - 加载

    private func loadCurrent(autoPlay: Bool) {
        guard index >= 0, index < queue.count else { return }
        let track = queue[index]
        current = track
        loadToken += 1
        let token = loadToken
        isLoading = true
        progress = 0
        duration = track.duration > 0 ? track.duration : 0
        errorText = nil
        candidates = []
        candIndex = 0

        Task { [weak self] in
            guard let self else { return }
            let list = await Resolver.candidates(for: track)
            if Task.isCancelled { return }
            await MainActor.run {
                guard token == self.loadToken else { return }
                guard !list.isEmpty else {
                    self.isLoading = false
                    self.errorText = "这首暂时没有能完整播放的音源"
                    self.autoSkip()
                    return
                }
                self.candidates = list
                self.playCandidate(0, track: track, autoPlay: autoPlay, token: token)
            }
        }
    }

    /// 依次尝试候选音源：下载失败就换下一个
    private func playCandidate(_ i: Int, track: Track, autoPlay: Bool, token: Int) {
        guard token == loadToken else { return }
        guard i < candidates.count else {
            isLoading = false
            errorText = "各路音源都只剩试听，先跳过这首"
            autoSkip()
            return
        }
        candIndex = i
        let c = candidates[i]
        isLoading = true

        Task { [weak self] in
            guard let self else { return }
            let ref = (c.label == "B 站") ? BiliAPI.referer : nil
            do {
                let local = try await AudioCache.shared.load(c.url, key: track.uid, ext: c.ext, referer: ref)
                if Task.isCancelled { return }
                await MainActor.run {
                    guard token == self.loadToken else { return }
                    self.startPlayer(url: local, track: track, autoPlay: autoPlay)
                }
            } catch {
                await MainActor.run {
                    guard token == self.loadToken else { return }
                    self.playCandidate(i + 1, track: track, autoPlay: autoPlay, token: token)
                }
            }
        }
    }

    /// 这个音源不可用（试听片段 / 解码失败）：删掉这份缓存，换下一个音源
    private func switchSource(track: Track, reason: String) {
        isLoading = true
        errorText = reason
        Task { [weak self] in
            guard let self else { return }
            await AudioCache.shared.evict(for: track.uid)
            await MainActor.run {
                let next = self.candIndex + 1
                if next < self.candidates.count {
                    self.playCandidate(next, track: track, autoPlay: true, token: self.loadToken)
                } else {
                    self.isLoading = false
                    self.errorText = "这首的各路音源都不给完整版，换一首吧"
                    self.autoSkip()
                }
            }
        }
    }

    private func startPlayer(url: URL, track: Track, autoPlay: Bool) {
        stopPlayer()

        // 每次播放前重新激活会话：被来电或其他 App 抢占后不会静默无声
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default,
                              options: [.allowAirPlay, .allowBluetoothA2DP, .allowBluetooth])
            try s.setActive(true)
        } catch {
            // 激活失败也继续尝试前台播放
        }

        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        p.volume = 1.0
        player = p

        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor in
                guard let self else { return }
                if it.status == .failed {
                    self.isLoading = false
                    self.switchSource(track: track, reason: "这个音源播不了，正在换源…")
                } else if it.status == .readyToPlay {
                    self.isLoading = false
                    self.failStreak = 0
                    let d = it.duration.seconds
                    if d.isFinite, d > 0 {
                        self.duration = d
                        // 只给了几十秒：这不是整首歌，直接换下一个音源
                        if d < 45, track.duration > 90 {
                            self.switchSource(track: track, reason: "这个音源只给了一段试听，正在换源…")
                        }
                    }
                }
            }
        }

        timeObserver = p.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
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

        if autoPlay {
            p.play()
            isPlaying = true
        }
        updateNowPlaying()

        // 看门狗：12 秒还没真正出声就给出明确原因，避免静默卡在 0:00
        let watch = loadToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, watch == self.loadToken, let pl = self.player else { return }
            guard pl.timeControlStatus != .playing else { return }
            self.isPlaying = false
            if let e = pl.currentItem?.error {
                self.errorText = "播放失败：\(e.localizedDescription)"
            } else if pl.currentItem?.status == .readyToPlay {
                self.errorText = "音频已就绪但没有出声，检查媒体音量和静音开关"
            } else {
                self.errorText = "音频加载超时，换个音源或检查网络"
            }
        }
    }

    private func autoSkip() {
        failStreak += 1
        if failStreak >= 3 {
            failStreak = 0
            player?.pause()
            isPlaying = false
            errorText = "连续几首都播不出来，检查一下网络，或者换个音源再试"
            return
        }
        if queue.count > 1 {
            next(userTriggered: true)
        }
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
        statusObs = nil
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
