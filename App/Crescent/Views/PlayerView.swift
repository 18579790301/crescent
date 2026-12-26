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
    @State private var showSources = false
    @State private var health: [(Source, Int)] = []
    @State private var lyricLines: [LyricLine] = []
    @State private var lyricLoading = false
    @State private var lyricTried = false

    @ObservedObject private var coverIndex = CoverIndex.shared

    /// 封面：先用已解析到的，其次用曲目自带
    private var shownCover: String? {
        if let t = player.current { return coverIndex.url(for: t) }
        return nil
    }

    var body: some View {
        ZStack {
            T.dark.ignoresSafeArea()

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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // 背景光晕只做底，不参与布局：之前它 460 宽把整页撑宽，标题和按钮都被切掉一截
            .background(alignment: .top) {
                ambient
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
        .clipped()
        .overlay(alignment: .top) {
            if let n = player.notice {
                Text(n)
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.35)))
                    .padding(.top, 52)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPicker) { pickerSheet }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showLyrics) { lyricsSheet }
        .sheet(isPresented: $showSources) { sourceSheet }
        .onChange(of: player.current?.uid) { _ in
            lyricLines = []
            lyricTried = false
            if showLyrics { loadLyrics() }
        }
    }

    // MARK: - 背景光晕（有封面就用封面铺满做模糊底）

    private var ambient: some View {
        ZStack {
            if let c = shownCover {
                CachedImage(url: c)
                    .frame(width: 460, height: 460)
                    .blur(radius: 55)
                    .opacity(0.5)
                    .offset(y: -110)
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
            if player.switching {
                switchBanner
                    .padding(.top, 6)
            }

            Spacer(minLength: 8)

            TrackCover(track: track, size: 296, radius: 22)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.5), radius: 30, x: 0, y: 20)

            Spacer(minLength: 16)

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(track.title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle(track))
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.5))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                Button {
                    lib.toggleFavorite(track)
                } label: {
                    Image(systemName: lib.isFavorite(track) ? "heart.fill" : "heart")
                        .font(.system(size: 21))
                        .foregroundColor(lib.isFavorite(track) ? T.goldSoft : .white.opacity(0.4))
                }
                .buttonStyle(.plain)
                .fixedSize()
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
        // 这里显示"真实出声的那一路"，不是搜索结果来自哪个源
        parts.append(player.activeSource.isEmpty ? t.source.label : player.activeSource)
        return parts.joined(separator: " · ")
    }

    /// 切歌时旧歌还在响，给一条明确提示
    private var switchBanner: some View {
        HStack(spacing: 8) {
            ProgressView()
                .tint(.white)
                .scaleEffect(0.75)
            Text("正在切换… \(player.switchingTitle)")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.82))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .padding(.horizontal, 24)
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
            barItem("arrow.triangle.2.circlepath", "换源") { showSources = true }
            barItem("list.bullet", "播放队列") { showQueue = true }
            barItem("text.quote", "歌词") { showLyrics = true }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 26)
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

    // MARK: - 换源

    private var sourceSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Source.allCases) { s in
                        Button {
                            player.switchSource(to: s)
                            showSources = false
                        } label: {
                            sourceRow(s)
                        }
                    }
                } header: {
                    Text("点一家就用它。打勾的是现在正出声的那一路")
                }
                Section {
                    Button("自动挑最快的一路") {
                        player.switchSource(to: nil)
                        showSources = false
                    }
                    Button("重新搜索这首") {
                        player.reload()
                        showSources = false
                    }
                }
            }
            .navigationTitle("换源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showSources = false }
                }
            }
            .task { health = await player.sourceHealth() }
        }
        .presentationDetents([.medium, .large])
    }

    private func sourceRow(_ s: Source) -> some View {
        let cooling = health.first(where: { $0.0 == s })?.1 ?? 0
        let isCurrent = player.activeKey == s
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.label)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(T.ink)
                Text(roleText(s))
                    .font(.system(size: 11.5))
                    .foregroundColor(T.ink2)
                    .lineLimit(1)
            }
            Spacer()
            if cooling > 0 {
                Text("冷却中 \(cooling / 60 + 1) 分")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
            } else if s == .kugou {
                Text("仅搜索")
                    .font(.system(size: 11))
                    .foregroundColor(T.ink3)
            }
            if isCurrent {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(T.gold)
            }
        }
    }

    private func roleText(_ s: Source) -> String {
        switch s {
        case .qq: return "320k 整首 · 主力"
        case .netease: return "整首 · 备用主力"
        case .bilibili: return "184k 整首 · 覆盖面最广"
        case .kuwo: return "兜底 · 偶尔有广告"
        case .audius: return "国外公开曲库"
        case .apple: return "整首 · 外文曲库"
        case .ytm: return "整首 · 外文曲库"
        case .kugou: return "只贡献搜索结果，不参与播放"
        }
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
                                TrackCover(track: t, size: 36, radius: 9)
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

    private var activeIndex: Int {
        guard !lyricLines.isEmpty else { return -1 }
        var idx = -1
        for line in lyricLines {
            if line.time <= player.progress + 0.25 { idx = line.id } else { break }
        }
        return idx
    }

    private var lyricsSheet: some View {
        VStack(spacing: 0) {
            if let t = player.current {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(T.ink)
                        .lineLimit(1)
                    Text("\(t.artist) · \(t.source.label)")
                        .font(.system(size: 12))
                        .foregroundColor(T.ink2)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

                HLine().padding(.horizontal, 20)

                if lyricLoading {
                    Spacer()
                    ProgressView()
                    Spacer()
                } else if lyricLines.isEmpty {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 22))
                            .foregroundColor(T.ink3)
                        Text(lyricTried ? "这首暂时找不到歌词" : "正在取歌词…")
                            .font(.system(size: 13))
                            .foregroundColor(T.ink2)
                    }
                    Spacer()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(lyricLines) { line in
                                    Text(line.text)
                                        .font(.system(size: line.id == activeIndex ? 16 : 14,
                                                      weight: line.id == activeIndex ? .semibold : .regular))
                                        .foregroundColor(line.id == activeIndex ? T.gold : T.ink2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .id(line.id)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                        }
                        .onChange(of: activeIndex) { idx in
                            guard idx >= 0 else { return }
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo(idx, anchor: .center)
                            }
                        }
                        .onAppear {
                            if activeIndex >= 0 { proxy.scrollTo(activeIndex, anchor: .center) }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { loadLyrics() }
    }

    private func loadLyrics() {
        guard let t = player.current else { return }
        lyricLines = []
        lyricTried = false
        lyricLoading = true
        Task {
            let lines = await LyricsAPI.fetch(for: t)
            await MainActor.run {
                guard player.current?.uid == t.uid else { return }
                lyricLines = lines
                lyricLoading = false
                lyricTried = true
            }
        }
    }

    private func dismissPlayer() {
        dismiss()
    }
}
