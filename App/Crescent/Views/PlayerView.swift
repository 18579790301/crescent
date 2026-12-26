import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss

    @State private var dragValue: Double = 0
    @State private var isDragging = false
    @State private var showPicker = false
    @State private var showQueue = false
    @State private var showLyrics = false
    @State private var coverURL: String?

    /// 优先用拉到的封面，其次用曲目自带封面
    private var shownCover: String? {
        if let c = coverURL, c.hasPrefix("http") { return c }
        if let c = player.current?.cover, c.hasPrefix("http") { return c }
        return nil
    }

    var body: some View {
        ZStack {
            T.dark.ignoresSafeArea()
            ambient.ignoresSafeArea()

            VStack(spacing: 0) {
                head
                if let track = player.current {
                    mainContent(track)
                } else {
                    Spacer()
                    Text("还没有在播放的歌")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: player.current?.uid) { await loadCover() }
        .sheet(isPresented: $showPicker) { pickerSheet }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showLyrics) { lyricsSheet }
    }

    // MARK: - 背景光晕（有封面就用封面铺满做模糊底）

    private var ambient: some View {
        ZStack {
            if let c = shownCover, let u = URL(string: c) {
                AsyncImage(url: u) { phase in
                    if let img = phase.image {
                        img.resizable()
                            .scaledToFill()
                            .frame(width: 460, height: 460)
                            .blur(radius: 55)
                            .opacity(0.5)
                            .offset(y: -110)
                    } else {
                        Color.clear
                    }
                }
                .overlay(
                    LinearGradient(
                        colors: [Color.clear, T.dark.opacity(0.85)],
                        startPoint: .center, endPoint: .bottom
                    )
                )
            }
            Circle()
                .fill(Color(hex: 0x5B3B8C).opacity(0.55))
                .frame(width: 320, height: 320)
                .blur(radius: 80)
                .offset(y: -180)
            Circle()
                .fill(Color(hex: 0x8C6A2E).opacity(0.3))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: 90, y: 220)
        }
    }

    // MARK: - 封面获取

    private func loadCover() async {
        coverURL = nil
        guard let t = player.current else { return }
        if let c = t.cover, c.hasPrefix("http") {
            coverURL = c
            return
        }
        let found = await CoverFetcher.find(title: t.title, artist: t.artist)
        guard let found else { return }
        if player.current?.uid == t.uid { coverURL = found }
    }

    // MARK: - 顶栏

    private var head: some View {
        HStack {
            Button {
                dismissPlayer()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
            }
            Spacer()
            Text("正在播放")
                .font(.system(size: 11.5, weight: .medium))
                .tracking(1.6)
                .foregroundColor(.white.opacity(0.45))
            Spacer()
            Menu {
                Button(player.shuffle ? "关闭随机播放" : "开启随机播放") {
                    player.setShuffle(!player.shuffle)
                }
                Button("切换到\(nextModeLabel)") { player.cycleMode() }
                Button("重新连接音源") { player.reload() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    private var nextModeLabel: String {
        switch player.mode {
        case .order: return "列表循环"
        case .loop: return "单曲循环"
        case .single: return "顺序播放"
        }
    }

    // MARK: - 主体

    private func mainContent(_ track: Track) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)

            ZStack(alignment: .bottomTrailing) {
                CoverArt(seed: track.seed, url: shownCover, size: 296, radius: 22)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.1), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 30, x: 0, y: 20)
                if player.isLoading {
                    ProgressView()
                        .tint(.white)
                        .padding(12)
                }
            }

            Spacer(minLength: 16)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(track.title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(subtitle(track))
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    lib.toggleFavorite(track)
                } label: {
                    Image(systemName: lib.isFavorite(track) ? "heart.fill" : "heart")
                        .font(.system(size: 21))
                        .foregroundColor(lib.isFavorite(track) ? T.goldSoft : .white.opacity(0.4))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)

            progressBar
            controls
            bottomBar(track)

            Spacer(minLength: 10)
        }
    }

    private func subtitle(_ t: Track) -> String {
        var parts: [String] = []
        if !t.artist.isEmpty { parts.append(t.artist) }
        if !t.album.isEmpty { parts.append(t.album) }
        parts.append(t.source.label)
        return parts.joined(separator: " · ")
    }

    // MARK: - 进度

    private var progressBar: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(
                    get: { isDragging ? dragValue : min(player.progress, max(player.duration, 1)) },
                    set: { dragValue = $0 }
                ),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        isDragging = true
                        dragValue = player.progress
                    } else {
                        player.seek(to: dragValue)
                        isDragging = false
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(fmtTime(isDragging ? dragValue : player.progress))
                Spacer()
                Text(fmtTime(player.duration))
            }
            .font(.system(size: 11))
            .foregroundColor(.white.opacity(0.45))
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
    }

    // MARK: - 控制

    private var controls: some View {
        HStack(spacing: 0) {
            Button {
                player.setShuffle(!player.shuffle)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(player.shuffle ? T.goldSoft : .white.opacity(0.32))
                    Circle()
                        .fill(player.shuffle ? T.goldSoft : .clear)
                        .frame(width: 4, height: 4)
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            // 快退 15 秒
            Button { player.seek(to: max(0, player.progress - 15)) } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 21, weight: .regular))
                    .foregroundColor(.white.opacity(0.55))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            // 上一首（三角 + 竖线，标准播放器图标）
            Button { player.prev() } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 23))
                    .foregroundColor(.white.opacity(0.92))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button {
                player.toggle()
            } label: {
                ZStack {
                    Circle().fill(Color.white).frame(width: 66, height: 66)
                    if player.isLoading {
                        ProgressView().tint(Color(hex: 0x14151C))
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundColor(Color(hex: 0x14151C))
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            // 下一首（竖线 + 三角）
            Button { player.next() } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 23))
                    .foregroundColor(.white.opacity(0.92))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            // 快进 15 秒
            Button { player.seek(to: min(max(player.duration, 0), player.progress + 15)) } label: {
                Image(systemName: "goforward.15")
                    .font(.system(size: 21, weight: .regular))
                    .foregroundColor(.white.opacity(0.55))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button { player.cycleMode() } label: {
                VStack(spacing: 4) {
                    Image(systemName: modeIcon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white.opacity(0.32))
                    Circle()
                        .fill(player.mode == .order ? .clear : T.goldSoft)
                        .frame(width: 4, height: 4)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 22)
    }

    private var modeIcon: String {
        switch player.mode {
        case .order: return "arrow.right"
        case .loop: return "repeat"
        case .single: return "repeat.1"
        }
    }

    // MARK: - 底部四项

    private func bottomBar(_ track: Track) -> some View {
        HStack {
            barItem("plus.circle", "加入歌单") { showPicker = true }
            barItem("arrow.triangle.2.circlepath", "换源") {
                player.reload()
                lib.toast = "正在重新连接音源"
            }
            barItem("list.bullet", "播放队列") { showQueue = true }
            barItem("text.quote", "歌词") { showLyrics = true }
        }
        .padding(.horizontal, 22)
        .padding(.top, 30)
    }

    private func barItem(_ icon: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .regular))
                Text(text).font(.system(size: 10))
            }
            .foregroundColor(.white.opacity(0.6))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 歌单选择

    private var pickerSheet: some View {
        NavigationStack {
            List {
                ForEach(lib.playlists) { pl in
                    Button {
                        if let t = player.current { lib.add(t, to: pl.id) }
                        showPicker = false
                    } label: {
                        HStack {
                            Text(pl.name)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(T.ink)
                            Spacer()
                            Text("\(pl.tracks.count) 首")
                                .font(.system(size: 12.5))
                                .foregroundColor(T.ink2)
                        }
                    }
                }
            }
            .navigationTitle("加入歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showPicker = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 队列

    private var queueSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, t in
                        Button {
                            player.play(track: t, in: player.queue, origin: "队列")
                        } label: {
                            HStack(spacing: 10) {
                                CoverArt(seed: t.seed, url: t.cover, size: 36, radius: 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(idx == player.index ? T.gold : T.ink)
                                        .lineLimit(1)
                                    Text(t.artist)
                                        .font(.system(size: 11.5))
                                        .foregroundColor(T.ink2)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }
                    }
                } header: {
                    Text("\(player.queue.count) 首 · \(player.playOrigin)")
                }
            }
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(player.shuffle ? "随机：开" : "随机：关") {
                        player.setShuffle(!player.shuffle)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showQueue = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 歌词

    private var lyricsSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let t = player.current {
                    Text(t.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(T.ink)
                    Text("\(t.artist) · \(t.source.label)")
                        .font(.system(size: 12.5))
                        .foregroundColor(T.ink2)
                    HLine()
                    Text("这一个版本的歌词接口还没接上。\n目前可以正常听歌、收藏、加歌单、随机播放；歌词会在下一个版本补上。")
                        .font(.system(size: 13.5))
                        .foregroundColor(T.ink2)
                        .lineSpacing(5)
                        .padding(.top, 6)
                }
            }
            .padding(20)
        }
        .presentationDetents([.medium])
    }

    private func dismissPlayer() {
        dismiss()
    }
}
