import SwiftUI

struct RootView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    @State private var tab: Int = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                PlayerTabView(selectedTab: $tab)
                    .tabItem { Label("播放", systemImage: "play.circle") }
                    .tag(0)

                DiscoverView(selectedTab: $tab)
                    .tabItem { Label("发现", systemImage: "safari") }
                    .tag(1)

                ClassicalView()
                    .tabItem { Label("古典", systemImage: "music.quarternote.3") }
                    .tag(2)

                PlaylistsView()
                    .tabItem { Label("歌单", systemImage: "music.note.list") }
                    .tag(3)

                MeView()
                    .tabItem { Label("我的", systemImage: "person") }
                    .tag(4)
            }
            .tint(T.accent)

            if player.current != nil && tab != 0 {
                MiniPlayer { tab = 0 }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 49)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            toast
        }
        .onChange(of: player.current?.uid) { _ in
            if let t = player.current {
                lib.notePlayed(t)
            }
        }
    }

    private var toast: some View {
        Group {
            if let text = lib.toast {
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(T.navy.opacity(0.92))
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onAppear {
                        let captured = text
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_900_000_000)
                            if lib.toast == captured { lib.toast = nil }
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: lib.toast)
    }
}

// MARK: - 迷你播放条

struct MiniPlayer: View {
    @EnvironmentObject var player: PlayerEngine
    var onTap: () -> Void

    var body: some View {
        if let t = player.current {
            HStack(spacing: 10) {
                Button(action: onTap) {
                    HStack(spacing: 10) {
                        TrackCover(track: t, size: 42, radius: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(T.ink)
                                .lineLimit(1)
                            Text(t.artist)
                                .font(.system(size: 11))
                                .foregroundColor(T.ink2)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("打开播放器，正在播放：\(t.title)")

                Button {
                    player.toggle()
                } label: {
                    if player.isLoading {
                        ProgressView().scaleEffect(0.72).frame(width: 26, height: 26)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(T.ink)
                            .frame(width: 26, height: 26)
                    }
                }
                .buttonStyle(.plain)
                .disabled(player.isLoading)
                .accessibilityLabel(player.isLoading ? "歌曲加载中" : (player.isPlaying ? "暂停" : "播放"))

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(T.ink)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放下一首")
            }
            .padding(.horizontal, 8)
            .padding(.trailing, 4)
            .frame(height: 58)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.black.opacity(0.05), lineWidth: 0.5)
            )
            .shadow(color: T.navy.opacity(0.14), radius: 12, x: 0, y: 5)
        }
    }
}
