import SwiftUI

struct PlaylistsView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    @State private var showNew = false
    @State private var newName = ""
    @State private var pendingDelete: Playlist? = nil

    /// “全部音乐” = 收藏 + 所有歌单去重
    private var allTracks: [Track] {
        var list: [Track] = lib.favorites
        for pl in lib.playlists { list += pl.tracks }
        var seen = Set<String>()
        return list.filter { seen.insert($0.uid).inserted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    listCard
                    newCard
                    hintText
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 140)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationBarHidden(true)
            .overlay {
                if showNew {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        TextPrompt(title: "新建歌单", text: $newName) {
                            lib.createPlaylist(name: newName)
                            newName = ""
                            showNew = false
                        } onCancel: {
                            newName = ""
                            showNew = false
                        }
                    }
                }
            }
            .confirmationDialog(
                "删除「\(pendingDelete?.name ?? "")」？",
                isPresented: Binding(
                    get: { pendingDelete != nil },
                    set: { if !$0 { pendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除歌单", role: .destructive) {
                    if let p = pendingDelete { lib.deletePlaylist(p.id) }
                    pendingDelete = nil
                }
                Button("取消", role: .cancel) { pendingDelete = nil }
            } message: {
                Text("歌单里的歌不会从别处消失，只是这个清单被删掉了。")
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text("歌单")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(T.ink)
                Text("\(lib.playlists.count) 个歌单 · \(lib.totalTracks) 首")
                    .font(.system(size: 12.5))
                    .foregroundColor(T.ink2)
            }
            Spacer()
            Button { showNew = true } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 22))
                    .foregroundColor(T.ink)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .padding(.top, 8)
    }

    private var listCard: some View {
        VStack(spacing: 0) {
            // 全部音乐
            Button {
                guard !allTracks.isEmpty else {
                    lib.toast = "还没有歌，先去发现页听听"
                    return
                }
                player.playAll(allTracks, startAt: 0, origin: "全部音乐")
            } label: {
                HStack(spacing: 13) {
                    CoverArt(seed: "全部音乐", url: allTracks.first?.cover, size: 50, radius: 12)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("全部音乐")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(T.gold)
                        Text("\(allTracks.count) 首\(player.playOrigin == "全部音乐" ? " · 正在播放" : "")")
                            .font(.system(size: 11.5))
                            .foregroundColor(T.ink2)
                    }
                    Spacer()
                    if player.playOrigin == "全部音乐" && player.isPlaying {
                        EqualizerIcon(color: T.gold)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(T.ink3)
                    }
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HLine()

            ForEach(Array(lib.playlists.enumerated()), id: \.element.id) { idx, pl in
                NavigationLink {
                    PlaylistDetailView(playlistID: pl.id)
                        .environmentObject(player)
                        .environmentObject(lib)
                } label: {
                    HStack(spacing: 13) {
                        CoverArt(seed: pl.name, url: pl.tracks.first?.cover, size: 50, radius: 12)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pl.name == "我喜欢的音乐" ? "我喜欢的音乐" : pl.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(T.ink)
                                .lineLimit(1)
                            Text("\(pl.tracks.count) 首")
                                .font(.system(size: 11.5))
                                .foregroundColor(T.ink2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(T.ink3)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        pendingDelete = pl
                    } label: {
                        Text("删除歌单")
                    }
                }

                if idx < lib.playlists.count - 1 { HLine() }
            }
        }
        .padding(.horizontal, 14)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.top, 14)
    }

    private var newCard: some View {
        Button { showNew = true } label: {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            Color(hex: 0xC9C9D2),
                            style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])
                        )
                        .frame(width: 46, height: 46)
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(T.ink3)
                }
                Text("新建歌单")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(T.ink)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(T.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    private var hintText: some View {
        Text("播放任意一首歌时点「加入歌单」就能存进来；清缓存不会删除歌单。")
            .font(.system(size: 11))
            .foregroundColor(T.ink2)
            .lineSpacing(3)
            .padding(.top, 14)
            .padding(.horizontal, 2)
    }
}

// MARK: - 歌单详情

struct PlaylistDetailView: View {
    let playlistID: String

    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    private var playlist: Playlist? {
        lib.playlists.first { $0.id == playlistID }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let pl = playlist {
                    if pl.tracks.isEmpty {
                        EmptyHint(text: "这个歌单还是空的\n在播放页点「加入歌单」就能存进来")
                            .padding(.top, 30)
                    } else {
                        ForEach(Array(pl.tracks.enumerated()), id: \.element.uid) { idx, t in
                            Button {
                                player.playAll(pl.tracks, startAt: idx, origin: pl.name)
                            } label: {
                                row(t)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("从歌单移除", role: .destructive) {
                                    lib.remove(t, from: playlistID)
                                }
                            }
                            if idx < pl.tracks.count - 1 { HLine().padding(.leading, 62) }
                        }
                    }
                }
            }
            .padding(.bottom, 140)
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle(playlist?.name ?? "歌单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let pl = playlist, !pl.tracks.isEmpty {
                    Button {
                        player.playAll(pl.tracks, startAt: 0, origin: pl.name)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                }
            }
        }
    }

    private func row(_ t: Track) -> some View {
        HStack(spacing: 11) {
            TrackCover(track: t, size: 42, radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(player.current?.uid == t.uid ? T.gold : T.ink)
                    .lineLimit(1)
                Text("\(t.artist) · \(t.source.short)")
                    .font(.system(size: 11.5))
                    .foregroundColor(T.ink2)
                    .lineLimit(1)
            }
            Spacer()
            Text(fmtTime(t.duration))
                .font(.system(size: 11))
                .foregroundColor(T.ink3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

// MARK: - 跳动条

struct EqualizerIcon: View {
    var color: Color = T.gold
    @State private var phase: CGFloat = 0

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(color)
                    .frame(width: 3, height: barHeight(i))
            }
        }
        .frame(width: 20, height: 16)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }

    private func barHeight(_ i: Int) -> CGFloat {
        let base: [CGFloat] = [6, 14, 9]
        return base[i] * (0.55 + 0.55 * phase)
    }
}
