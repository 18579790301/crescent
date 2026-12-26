import SwiftUI

struct RootView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    @State private var tab: Int = 0
    @State private var showPlayer = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                DiscoverView(selectedTab: $tab)
                    .tabItem { Label("发现", systemImage: "safari") }
                    .tag(0)

                ClassicalView()
                    .tabItem { Label("古典", systemImage: "music.quarternote.3") }
                    .tag(1)

                PlaylistsView()
                    .tabItem { Label("歌单", systemImage: "music.note.list") }
                    .tag(2)

                MeView()
                    .tabItem { Label("我的", systemImage: "person") }
                    .tag(3)
            }
            .tint(T.navy)

            if player.current != nil {
                MiniPlayer { showPlayer = true }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 49)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView()
                .environmentObject(player)
                .environmentObject(lib)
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
                    .background(Color(hex: 0x101118).opacity(0.92))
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
                CoverArt(seed: t.seed, url: t.cover, size: 42, radius: 10)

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

                Button {
                    player.toggle()
                } label: {
                    if player.isLoading {
                        ProgressView().scaleEffect(0.72).frame(width: 26, height: 26)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(Color(hex: 0x2B2B33))
                            .frame(width: 26, height: 26)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(Color(hex: 0x2B2B33))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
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
            .shadow(color: Color(hex: 0x101428).opacity(0.14), radius: 12, x: 0, y: 5)
            .contentShape(Rectangle())
            .onTapGesture { onTap() }
        }
    }
}
