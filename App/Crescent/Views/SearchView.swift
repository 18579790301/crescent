import SwiftUI

struct SearchView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var results: [Track] = []
    @State private var searching = false
    @State private var didSearch = false
    @State private var filter: Source? = nil
    @State private var searchTask: Task<Void, Never>? = nil
    @FocusState private var focused: Bool

    private var filtered: [Track] {
        guard let f = filter else { return results }
        return results.filter { $0.source == f }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                chips
                countRow
                list
            }
            .background(T.bg.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .onAppear { focused = true }
        .onChange(of: keyword) { v in
            scheduleAutoSearch(v)
        }
    }

    // MARK: - 搜索条

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(T.ink3)
                TextField("搜索歌曲、歌手、专辑", text: $keyword)
                    .font(.system(size: 13.5))
                    .foregroundColor(T.ink)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { Task { await runSearch() } }
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                        results = []
                        didSearch = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(T.ink3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(T.field)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

            Button("取消") { dismiss() }
                .font(.system(size: 13.5))
                .foregroundColor(T.blue)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { filter = nil } label: { ChipView(text: "全部音源", on: filter == nil) }
                    .buttonStyle(.plain)
                ForEach(Source.allCases) { s in
                    Button { filter = s } label: { ChipView(text: s.label, on: filter == s) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 12)
    }

    private var countRow: some View {
        HStack {
            if searching {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.7)
                    Text("正在检索八家音源…")
                        .font(.system(size: 12.5))
                        .foregroundColor(T.ink2)
                }
            } else if didSearch {
                Text("找到 \(filtered.count) 首 · 点一行就播")
                    .font(.system(size: 12.5))
                    .foregroundColor(T.ink2)
            } else {
                Text("打一个字就开始找 · 只出标准原版")
                    .font(.system(size: 12.5))
                    .foregroundColor(T.ink2)
            }
            Spacer()
            if !filtered.isEmpty, !lib.playlists.isEmpty {
                Menu {
                    ForEach(lib.playlists) { pl in
                        Button("加入「\(pl.name)」") {
                            for t in filtered { lib.add(t, to: pl.id) }
                            lib.toast = "已把 \(filtered.count) 首加入「\(pl.name)」"
                        }
                    }
                } label: {
                    Text("全部加入歌单")
                        .font(.system(size: 12.5))
                        .foregroundColor(T.blue)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if didSearch && !searching && filtered.isEmpty {
                    EmptyHint(text: "没搜到，换个关键词试试")
                }
                ForEach(Array(filtered.enumerated()), id: \.element.uid) { idx, t in
                    row(t, idx: idx)
                    if idx < filtered.count - 1 {
                        HLine().padding(.leading, 66)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }

    private func row(_ t: Track, idx: Int) -> some View {
        let isCurrent = player.current?.uid == t.uid
        return Button {
            player.playAll(filtered, startAt: idx, origin: "搜索：\(keyword)")
        } label: {
            HStack(spacing: 11) {
                TrackCover(track: t, size: 42, radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title)
                        .font(.system(size: 14, weight: isCurrent ? .semibold : .medium))
                        .foregroundColor(isCurrent ? T.gold : T.ink)
                        .lineLimit(1)
                    Text(t.album.isEmpty ? t.artist : "\(t.artist) · \(t.album)")
                        .font(.system(size: 11.5))
                        .foregroundColor(T.ink2)
                        .lineLimit(1)
                }
                Spacer()
                Text(t.source.short)
                    .font(.system(size: 9.5))
                    .foregroundColor(T.ink2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(T.tagBg)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text(t.duration > 0 ? fmtTime(t.duration) : "—")
                    .font(.system(size: 11))
                    .foregroundColor(T.ink3)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, isCurrent ? 8 : 0)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isCurrent ? T.highlight : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(lib.isFavorite(t) ? "取消收藏" : "收藏") { lib.toggleFavorite(t) }
            if !lib.playlists.isEmpty {
                Menu("加入歌单") {
                    ForEach(lib.playlists) { pl in
                        Button(pl.name) { lib.add(t, to: pl.id) }
                    }
                }
            }
            Button("下一首播放") { player.enqueueNext(t) }
        }
    }

    // MARK: - 检索

    /// 边打字边搜：停手 0.5 秒就自动去搜，不用按回车也不用打全名
    private func scheduleAutoSearch(_ raw: String) {
        searchTask?.cancel()
        let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else {
            results = []
            didSearch = false
            searching = false
            return
        }
        searching = true
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            await runSearch(kw)
        }
    }

    /// 限时跑一条音源：到点没回就放弃，别拖着整个搜索页
    private func bounded(_ seconds: Double,
                         _ op: @escaping @Sendable () async throws -> [Track]) async -> [Track] {
        await withTaskGroup(of: [Track]?.self) { group in
            group.addTask { (try? await op()) ?? [] }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            for await first in group {
                group.cancelAll()
                return first ?? []
            }
            return []
        }
    }

    @MainActor
    private func runSearch(_ kwOverride: String? = nil) async {
        let kw = (kwOverride ?? keyword).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        searching = true
        didSearch = true
        focused = false

        // 一条音源卡住就整页转圈转到天荒地老，所以每家都限时，超时就当它没结果
        async let a = bounded(6) { try await KuwoAPI.search(kw, limit: 30) }
        async let b = bounded(6) { try await NetEaseAPI.search(kw, limit: 20) }
        async let c = bounded(6) { try await KugouAPI.search(kw, limit: 20) }
        async let d = bounded(5) { try await BiliAPI.tracks(kw, limit: 10) }
        async let e = bounded(5) { try await AudiusAPI.tracks(kw, limit: 6) }
        async let f = bounded(5) { await AggAPI.tracks(kw, limit: 5) }

        var list: [Track] = []
        list += await b
        list += await a
        list += await c
        list += await f
        list += await d
        list += await e

        if Task.isCancelled { return }

        // 只留标准原版：试听/伴奏/翻唱/演唱会/春晚/剪辑等一律剔除，同名不同版只留最优一条
        let ranked = SearchFilter.rank(list, query: kw)

        // B 站条目最多留 3 条，免得整屏都是视频版
        var trimmed: [Track] = []
        var biliCount = 0
        for item in ranked {
            if item.source == .bilibili {
                biliCount += 1
                if biliCount > 3 { continue }
            }
            trimmed.append(item)
        }

        results = trimmed
        searching = false
        CoverIndex.shared.prefetch(trimmed, limit: 60)
    }
}
