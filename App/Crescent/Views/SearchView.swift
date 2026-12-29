import SwiftUI

struct SearchView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss

    /// 点了一行之后要干什么（发现页用来把第一个 tab 顶上来）
    var onPick: (() -> Void)? = nil

    init(onPick: (() -> Void)? = nil) {
        self.onPick = onPick
    }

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
        .onAppear {
            focused = true
            if !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && results.isEmpty {
                scheduleAutoSearch(keyword)
            }
        }
        .onChange(of: keyword) { v in
            scheduleAutoSearch(v)
        }
        .onDisappear {
            searchTask?.cancel()
            searchTask = nil
            searching = false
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
                    .onSubmit { submitSearch() }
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
                    Text("正在检索多个音源…")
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
                            let added = filtered.reduce(into: 0) { count, track in
                                if lib.add(track, to: pl.id) { count += 1 }
                            }
                            if added == filtered.count {
                                lib.toast = "已把 \(added) 首加入「\(pl.name)」"
                            } else if added > 0 {
                                lib.toast = "加入 \(added) 首，另有 \(filtered.count - added) 首已在歌单中"
                            } else {
                                lib.toast = "这些歌曲都已在「\(pl.name)」中"
                            }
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
        return HStack(spacing: 2) {
            Button {
                player.playAll(filtered, startAt: idx, origin: "搜索：\(keyword)")
                dismiss()
                onPick?()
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
                    Spacer(minLength: 4)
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
                .padding(.leading, isCurrent ? 8 : 0)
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

            HeartButton(track: t, compact: true)
        }
    }

    // MARK: - 检索

    /// 边打字边搜：停手 0.9 秒才去搜（打拼音不会被打断）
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
            try? await Task.sleep(nanoseconds: 900_000_000)
            if Task.isCancelled { return }
            await runSearch(kw)
        }
    }

    /// Explicit submit replaces the pending debounce, avoiding a duplicate search.
    private func submitSearch() {
        searchTask?.cancel()
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        searching = true
        searchTask = Task { await runSearch(kw) }
    }

    @MainActor
    private func runSearch(_ kwOverride: String? = nil) async {
        let kw = (kwOverride ?? keyword).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }

        // 缓存里有的先端上来，别让人干等
        if let hit = await SearchCache.shared.get(kw) {
            guard !Task.isCancelled else { return }
            results = hit
            searching = false
            didSearch = true
            CoverIndex.shared.prefetch(hit, limit: 60)
            return
        }

        searching = true
        didSearch = true
        // 注意：这里绝对不能再 focused = false，不然拼音还没打完键盘就没了

        var collected: [Track] = []
        var seen = Set<String>()
        results = []

        // 六家里谁先回来谁先上屏：网易云一般 1 秒内就有结果，不用等最慢的那家
        await withTaskGroup(of: [Track].self) { group in
            group.addTask { await boundedSearch(6) { try await NetEaseAPI.search(kw, limit: 20) } }
            group.addTask { await boundedSearch(6) { try await KuwoAPI.search(kw, limit: 30) } }
            group.addTask { await boundedSearch(6) { try await KugouAPI.search(kw, limit: 20) } }
            group.addTask { await boundedSearch(5) { await AggAPI.tracks(kw, limit: 5) } }
            group.addTask { await boundedSearch(5) { try await BiliAPI.tracks(kw, limit: 10) } }
            group.addTask { await boundedSearch(5) { try await AudiusAPI.tracks(kw, limit: 6) } }

            for await part in group {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    break
                }
                for t in part where !seen.contains(t.uid) {
                    seen.insert(t.uid)
                    collected.append(t)
                }
                results = rankAndTrim(collected, kw: kw)
            }
        }

        if Task.isCancelled { return }

        let final = rankAndTrim(collected, kw: kw)
        results = final
        searching = false
        await SearchCache.shared.put(kw, final)
        CoverIndex.shared.prefetch(final, limit: 60)
    }
}


// MARK: - 搜索辅助

/// 限时跑一条音源：到点没回就放弃，别拖着整个搜索页
private func boundedSearch(_ seconds: Double,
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

/// 只留标准原版 + B 站最多 3 条
private func rankAndTrim(_ list: [Track], kw: String) -> [Track] {
    let ranked = SearchFilter.rank(list, query: kw)
    var out: [Track] = []
    var bili = 0
    for item in ranked {
        if item.source == .bilibili {
            bili += 1
            if bili > 3 { continue }
        }
        out.append(item)
    }
    return out
}

/// 同一关键词搜过一次就直接给，翻来覆去搜同一首歌不再等
private actor SearchCache {
    static let shared = SearchCache()
    private var store: [String: [Track]] = [:]
    private var order: [String] = []

    func get(_ k: String) -> [Track]? { store[k] }

    func put(_ k: String, _ v: [Track]) {
        guard !v.isEmpty else { return }
        if store[k] == nil { order.append(k) }
        store[k] = v
        while order.count > 40 {
            let old = order.removeFirst()
            store[old] = nil
        }
    }
}
