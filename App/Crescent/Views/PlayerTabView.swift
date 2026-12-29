import SwiftUI

/// 播放页作为第一个 tab：整页铺开，上下滑就切歌（上一个/下一个）
struct PlayerTabView: View {
    @Binding var selectedTab: Int
    @EnvironmentObject var player: PlayerEngine
    @State private var dragY: CGFloat = 0
    @State private var busy = false

    private func neighbor(_ dir: Int) -> Track? {
        guard !player.queue.isEmpty else { return nil }
        let i = player.index + dir
        guard i >= 0, i < player.queue.count else { return nil }
        return player.queue[i]
    }

    var body: some View {
        GeometryReader { geo in
            let h = max(geo.size.height, 1)

            ZStack {
                if let next = neighbor(1) {
                    preview(next, up: true)
                        .offset(y: h + dragY)
                }
                if let prev = neighbor(-1) {
                    preview(prev, up: false)
                        .offset(y: -h + dragY)
                }

                PlayerView(onExplore: { selectedTab = 1 })
                    .offset(y: dragY * 0.28)
                    .scaleEffect(1 - min(abs(dragY) / h, 1) * 0.05)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { v in
                        guard !busy else { return }
                        var dy = v.translation.height
                        // 没有下一首/上一首就别跟着走
                        if dy < 0 && neighbor(1) == nil { dy *= 0.18 }
                        if dy > 0 && neighbor(-1) == nil { dy *= 0.18 }
                        dragY = dy
                    }
                    .onEnded { v in
                        guard !busy else { return }
                        let dy = v.translation.height
                        if dy < -110, neighbor(1) != nil {
                            slide(h: h, dir: 1)
                        } else if dy > 110, neighbor(-1) != nil {
                            slide(h: h, dir: -1)
                        } else {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                dragY = 0
                            }
                        }
                    }
            )
        }
    }

    /// 动画滑出 → 切歌 → 复位
    private func slide(h: CGFloat, dir: Int) {
        busy = true
        withAnimation(.easeOut(duration: 0.2)) {
            dragY = dir > 0 ? -h : h
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 210_000_000)
            if dir > 0 { player.next() } else { player.prev() }
            dragY = 0
            try? await Task.sleep(nanoseconds: 60_000_000)
            busy = false
        }
    }

    private func preview(_ t: Track, up: Bool) -> some View {
        ZStack {
            T.bg
            VStack(spacing: 12) {
                Spacer()
                TrackCover(track: t, size: 250, radius: 22)
                    .shadow(color: Color.black.opacity(0.18), radius: 22, x: 0, y: 12)
                Text(t.title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(T.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Text(t.artist)
                    .font(.system(size: 12.5))
                    .foregroundColor(T.ink2)
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: up ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                    Text(up ? "松手切到下一首" : "松手回到上一首")
                        .font(.system(size: 11.5))
                }
                .foregroundColor(T.ink3)
                .padding(.bottom, 90)
            }
        }
    }
}
