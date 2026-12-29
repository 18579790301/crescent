import SwiftUI

/// 曲目列表：可以挑某一首播，也可以整单随机播
struct TrackListSheet: View {
    let title: String
    let tracks: [Track]
    let origin: String

    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var list: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(T.ink3)
                    TextField("在这 \(tracks.count) 首里搜索", text: $query)
                        .font(.system(size: 13.5))
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(T.ink3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(T.field)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 6)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && list.isEmpty {
                            EmptyHint(text: "这批歌里没有匹配结果")
                        }
                        ForEach(Array(list.enumerated()), id: \.element.uid) { idx, t in
                            HStack(spacing: 2) {
                            Button {
                                player.playAll(list, startAt: idx, origin: origin)
                                dismiss()
                            } label: {
                                HStack(spacing: 11) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 12, design: .rounded))
                                        .foregroundColor(T.ink3)
                                        .frame(width: 24, alignment: .trailing)
                                    TrackCover(track: t, size: 38, radius: 9)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(t.title)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(T.ink)
                                            .lineLimit(1)
                                        Text(t.artist)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(T.ink2)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(.leading, 16)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            HeartButton(track: t, compact: true)
                                .padding(.trailing, 10)
                            }
                            if idx < list.count - 1 { HLine().padding(.leading, 75) }
                        }
                    }
                    .padding(.bottom, 30)
                }
            }
            .background(T.bg.ignoresSafeArea())
            .onAppear { CoverIndex.shared.prefetch(tracks, limit: 60) }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !list.isEmpty {
                        Button {
                            player.playAll(list.shuffled(), startAt: 0, origin: origin)
                            dismiss()
                        } label: {
                            Label("随机", systemImage: "shuffle")
                        }
                    }
                }
            }
        }
    }
}
