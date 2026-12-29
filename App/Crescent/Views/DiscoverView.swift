import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library
    @Binding var selectedTab: Int

    @State private var reco: [Track] = []
    @State private var loadingReco = false
    @State private var busyBang: Int? = nil
    @State private var busyChart: ChartKind? = nil
    @State private var showSearch = false
    @State private var listTracks: [Track] = []
    @State private var listTitle = ""
    @State private var showList = false

    @State private var channel: Channel = .mixed
    @State private var channelTracks: [Track] = []
    @State private var loadingChannel = false
    @State private var channelRequestID = UUID()

    private let charts: [ChartKind] = [.hot, .fresh, .rising]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    searchEntry
                    channelSection
                    recoSection
                    bangSection
                    classicalEntry
                    recentSection
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 140)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationBarHidden(true)
            .refreshable { await loadReco(force: true) }
            .task {
                if reco.isEmpty { await loadReco() }
                if channelTracks.isEmpty { await loadChannel() }
            }
            .sheet(isPresented: $showSearch) {
                SearchView(onPick: { selectedTab = 0 })
                    .environmentObject(player)
                    .environmentObject(lib)
            }
            .sheet(isPresented: $showList) {
                TrackListSheet(title: listTitle, tracks: listTracks, origin: listTitle)
                    .environmentObject(player)
                    .environmentObject(lib)
            }
        }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("发现")
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(T.ink)
            Text("每次打开都不一样 · 随机 \(reco.count > 0 ? "\(max(reco.count, 3)) 张" : "一批")")
                .font(.system(size: 12.5))
                .foregroundColor(T.ink2)
        }
        .padding(.top, 8)
    }

    private var searchEntry: some View {
        Button { showSearch = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(T.ink3)
                Text("搜索歌曲、歌手、专辑")
                    .font(.system(size: 13.5))
                    .foregroundColor(T.ink3)
                Spacer()
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(T.field)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    // MARK: - 频道（每次点开都不一样）

    private var channelSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Channel.allCases) { c in
                        Button { select(c) } label: {
                            HStack(spacing: 5) {
                                Image(systemName: c.icon)
                                    .font(.system(size: 11, weight: .medium))
                                Text(c.title)
                                    .font(.system(size: 12.5, weight: channel == c ? .semibold : .regular))
                            }
                            .foregroundColor(channel == c ? T.card : T.chipInk)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(channel == c ? T.accent : T.chipBg)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            .padding(.top, 12)

            SectionHeader(title: channel.title,
                          action: loadingChannel ? "正在更新…" : "换一批 ⟳",
                          actionDisabled: loadingChannel) {
                Task { await loadChannel() }
            }

            HStack(spacing: 4) {
                Text(lib.tasteOn ? "一半按你口味，一半纯随机" : "全部纯随机")
                    .font(.system(size: 11))
                    .foregroundColor(T.ink3)
                Spacer()
                if !channelTracks.isEmpty {
                    Text("\(channelTracks.count) 首")
                        .font(.system(size: 11))
                        .foregroundColor(T.ink3)
                }
            }
            .padding(.bottom, 8)

            if loadingChannel && channelTracks.isEmpty {
                VStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { _ in
                        HStack(spacing: 11) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(T.bgGroup)
                                .frame(width: 42, height: 42)
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(T.bgGroup)
                                .frame(height: 13)
                                .frame(maxWidth: 150, alignment: .leading)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
            } else if channelTracks.isEmpty {
                EmptyHint(text: "这批没取到，点「换一批」再试")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(channelTracks.prefix(8).enumerated()), id: \.element.uid) { idx, t in
                        HStack(spacing: 2) {
                            Button {
                                player.playAll(channelTracks, startAt: idx, origin: "\(channel.title) · 频道")
                                selectedTab = 0
                            } label: {
                                HStack(spacing: 11) {
                                    TrackCover(track: t, size: 42, radius: 10)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.title)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(T.ink)
                                            .lineLimit(1)
                                        Text("\(t.artist) · \(t.source.label)")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(T.ink2)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            HeartButton(track: t)
                        }
                        if idx < min(channelTracks.count, 8) - 1 {
                            HLine().padding(.leading, 53)
                        }
                    }
                }

                Button {
                    player.playAll(channelTracks, startAt: 0, origin: "\(channel.title) · 频道")
                    selectedTab = 0
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                        Text("播放这批 \(channelTracks.count) 首").font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(T.card)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(T.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
        }
    }

    private func select(_ c: Channel) {
        guard channel != c else { return }
        channel = c
        channelTracks = []
        Task { await loadChannel() }
    }

    @MainActor
    private func loadChannel() async {
        let requestedChannel = channel
        let requestID = UUID()
        channelRequestID = requestID
        loadingChannel = true
        defer {
            if channelRequestID == requestID { loadingChannel = false }
        }

        let artists = Array(lib.recents.prefix(6).map { $0.artist })
        let list = await ChannelFeed.make(channel: requestedChannel,
                                         tasteOn: lib.tasteOn,
                                         favorites: lib.favorites,
                                         recentArtists: artists,
                                         limit: 30)
        guard !Task.isCancelled,
              channelRequestID == requestID,
              channel == requestedChannel else { return }
        if !list.isEmpty { channelTracks = list }
    }

    // MARK: - 今日推荐

    private var recoSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "今日推荐",
                          action: loadingReco ? "正在更新…" : "换一批 ⟳",
                          actionDisabled: loadingReco) {
                Task { await loadReco(force: true) }
            }

            if loadingReco && reco.isEmpty {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(T.bgGroup)
                            .frame(width: 118, height: 118)
                    }
                }
            } else if reco.isEmpty {
                EmptyHint(text: "没取到推荐，下拉刷新试试")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(reco) { t in
                            Button {
                                player.playAll(reco, startAt: reco.firstIndex(of: t) ?? 0, origin: "今日推荐")
                                selectedTab = 0
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    TrackCover(track: t, size: 118, radius: 14)
                                    Text(t.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(T.ink)
                                        .lineLimit(1)
                                    Text("\(t.artist) · \(t.source.label)")
                                        .font(.system(size: 11))
                                        .foregroundColor(T.ink2)
                                        .lineLimit(1)
                                }
                                .frame(width: 118, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
        }
    }

    // MARK: - 排行榜（弦月自己融合的）

    private var bangSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "弦月榜")

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)],
                spacing: 9
            ) {
                ForEach(charts) { k in
                    Button { openChart(k) } label: {
                        chartTile(k)
                    }
                    .buttonStyle(.plain)
                    .disabled(busyChart != nil)
                }
                Button {
                    playBang(BangCard(id: 0, title: "每日随机", subtitle: "每次都不一样",
                                      colors: [0x3B8176, 0x1B4252], word: nil))
                } label: {
                    bangTile(BangCard(id: 0, title: "每日随机", subtitle: "每次都不一样",
                                      colors: [0x3B8176, 0x1B4252], word: nil))
                }
                .buttonStyle(.plain)
                .disabled(busyBang != nil)
            }
        }
    }

    private func chartTile(_ k: ChartKind) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: k.colors[0]), Color(hex: k.colors[1])],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(k.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text(k.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.72))
                    .lineLimit(1)
            }
            .padding(.leading, 12)
            .padding(.top, 11)

            if busyChart == k {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ZStack {
                    Circle().fill(Color.white.opacity(0.92)).frame(width: 23, height: 23)
                    Image(systemName: "arrow.triangle.merge")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color(hex: k.colors[1]))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 9)
                .padding(.bottom, 10)
            }
        }
        .frame(height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 3)
    }

    private func bangTile(_ b: BangCard) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: b.colors[0]), Color(hex: b.colors[1])],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(b.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text(b.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.72))
            }
            .padding(.leading, 12)
            .padding(.top, 11)

            if busyBang == b.id {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ZStack {
                    Circle().fill(Color.white.opacity(0.92)).frame(width: 23, height: 23)
                    Image(systemName: "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(Color(hex: b.colors[1]))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 9)
                .padding(.bottom, 10)
            }
        }
        .frame(height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 3)
    }

    // MARK: - 古典入口

    private var classicalEntry: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "古典专区", action: "全部 ›") { selectedTab = 2 }

            Button { selectedTab = 2 } label: {
                ZStack(alignment: .leading) {
                    LinearGradient(
                        colors: [Color(hex: 0x15384A), Color(hex: 0x23615F), Color(hex: 0x4A7668)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("古典音乐 · \(ClassicalBank.count) 首")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.white)
                            Text("\(ClassicalBank.composerCount) 位作曲家 · 巴洛克到现代")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.6))
                        }
                        Spacer()
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 26))
                            .foregroundColor(T.goldSoft.opacity(0.85))
                            .padding(.trailing, 14)
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 最近在听

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "最近在听")
            if lib.recents.isEmpty {
                EmptyHint(text: "还没有播放记录，随便点一首开始")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(lib.recents.prefix(4).enumerated()), id: \.offset) { idx, t in
                        Button {
                            player.playAll(lib.recents, startAt: idx, origin: "最近在听")
                        } label: {
                            HStack(spacing: 11) {
                                TrackCover(track: t, size: 42, radius: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(T.ink)
                                        .lineLimit(1)
                                    Text("\(t.artist) · \(t.source.label)")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(T.ink2)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(fmtTime(t.duration))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(T.ink3)
                            }
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .background(T.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
            }
        }
    }

    // MARK: - 数据

    @MainActor
    private func loadReco(force: Bool = false) async {
        if loadingReco { return }
        loadingReco = true
        defer { loadingReco = false }

        let cacheKey = "discover.recommendations.v1"
        if !force && !lib.clearOnLaunch,
           let data = UserDefaults.standard.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode([Track].self, from: data),
           !cached.isEmpty {
            reco = cached
            CoverIndex.shared.prefetch(cached)
            return
        }

        async let a = KuwoAPI.bang(16, limit: 40)
        async let b = KuwoAPI.bang(17, limit: 40)
        async let c = KuwoAPI.bang(93, limit: 40)

        let r1 = (try? await a) ?? []
        let r2 = (try? await b) ?? []
        let r3 = (try? await c) ?? []

        var pool = r1 + r2 + r3
        var seen = Set<String>()
        pool = pool.filter { seen.insert($0.uid).inserted }

        // 排除最近听过的，保证“每次打开都不一样”
        let recent = lib.recentIDs
        let fresh = pool.filter { !recent.contains($0.uid) }
        let base = fresh.count >= 6 ? fresh : pool

        var picked: [Track] = []
        var pickedIDs = Set<String>()
        var shuffled = base.shuffled()
        var guardCount = 0
        while picked.count < 6 && !shuffled.isEmpty && guardCount < 200 {
            guardCount += 1
            let t = shuffled.removeFirst()
            if pickedIDs.insert(t.uid).inserted { picked.append(t) }
        }
        reco = picked
        if let data = try? JSONEncoder().encode(picked) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
        CoverIndex.shared.prefetch(picked)
    }

    /// 生成弦月自己的融合榜：两家排名 + 全网热度 + 抖音热度
    @MainActor
    private func openChart(_ k: ChartKind) {
        guard busyChart == nil else { return }
        busyChart = k
        Task {
            let items = await CrescentChart.build(k, limit: 80)
            busyChart = nil
            guard !items.isEmpty else {
                lib.toast = "榜单暂时取不到，稍后再试"
                return
            }
            listTitle = "\(k.title) · \(items.count) 首"
            listTracks = items.map { $0.track }
            CoverIndex.shared.prefetch(listTracks)
            showList = true
        }
    }

    @MainActor
    private func playBang(_ b: BangCard) {
        guard busyBang == nil else { return }
        busyBang = b.id
        Task {
            var list: [Track] = []
            if b.id == 0 {
                if reco.isEmpty { await loadReco(force: true) }
                var pool = reco
                async let a = KuwoAPI.bang(16, limit: 60)
                async let c = KuwoAPI.bang(93, limit: 60)
                pool += ((try? await a) ?? []) + ((try? await c) ?? [])
                var seen = Set<String>()
                list = pool.filter { seen.insert($0.uid).inserted }
            } else {
                list = (try? await KuwoAPI.bang(b.id, limit: 100)) ?? []
            }

            busyBang = nil
            guard !list.isEmpty else {
                lib.toast = "榜单取不到：\(String(Net.lastError.prefix(40)))"
                return
            }
            // 不再直接随机播：先给出完整列表，可挑某一首，也可以整单随机
            listTitle = "\(b.title) · \(list.count) 首"
            listTracks = list
            CoverIndex.shared.prefetch(list)
            showList = true
        }
    }
}
