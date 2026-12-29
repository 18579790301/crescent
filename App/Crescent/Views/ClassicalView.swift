import SwiftUI

// 固定种子随机数：让“今日曲单”一天内保持一致，隔天自动换
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct ComposerStat: Identifiable {
    let id: String
    let count: Int
}

struct ClassicalView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    @State private var works: [ClassicalWork] = []
    @State private var era: String = "全部"
    @State private var resolving = false

    private let eras = ["全部", "巴洛克", "古典", "浪漫", "印象"]

    private var filteredWorks: [ClassicalWork] {
        era == "全部" ? works : works.filter { $0.era == era }
    }

    private var composers: [ComposerStat] {
        var map: [String: Int] = [:]
        for w in filteredWorks { map[w.composer, default: 0] += 1 }
        // 数量相同时按名字排序：保证每次重算顺序一致，界面不会跳
        return map.sorted { a, b in
            a.value == b.value ? a.key < b.key : a.value > b.value
        }.map { ComposerStat(id: $0.key, count: $0.value) }
    }

    private var todayList: [ClassicalWork] {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        let seed = UInt64(f.string(from: Date())) ?? 1
        var rng = SeededRandom(seed: seed)
        let pool = filteredWorks
        return Array(pool.shuffled(using: &rng).prefix(12))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    eraChips
                    composerSection
                    todaySection
                    browseAll
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 140)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationBarHidden(true)
            .task { loadWorks() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("古典")
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(T.ink)
            Text("\(composers.count) 位作曲家 · \(works.count) 首 · 每天换一批曲单")
                .font(.system(size: 12.5))
                .foregroundColor(T.ink2)
        }
        .padding(.top, 8)
    }

    private var eraChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(eras, id: \.self) { e in
                    Button { era = e } label: { ChipView(text: e, on: era == e) }
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 14)
    }

    // MARK: - 作曲家

    private var composerSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "作曲家")
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)],
                spacing: 11
            ) {
                ForEach(composers.prefix(8)) { item in
                    NavigationLink {
                        ComposerWorksView(
                            composer: item.id,
                            works: filteredWorks.filter { $0.composer == item.id }
                        )
                        .environmentObject(player)
                        .environmentObject(lib)
                    } label: {
                        HStack(spacing: 11) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: composerColors(item.id),
                                            startPoint: .topLeading, endPoint: .bottomTrailing
                                        )
                                    )
                                Text(String(item.id.prefix(1)))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.id)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(T.ink)
                                    .lineLimit(1)
                                Text("\(item.count) 首")
                                    .font(.system(size: 11))
                                    .foregroundColor(T.ink2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(13)
                        .background(T.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func composerColors(_ name: String) -> [Color] {
        let table: [String: [UInt32]] = [
            "巴赫": [0x456C7D, 0x243C50],
            "莫扎特": [0x9E6C4D, 0x593D2D],
            "贝多芬": [0x52715E, 0x2A4336],
            "肖邦": [0xA2676A, 0x593840],
            "德彪西": [0x5E728C, 0x303E53],
            "维瓦尔第": [0xA98649, 0x55462C],
            "柴可夫斯基": [0x4B7188, 0x263D52],
            "拉赫玛尼诺夫": [0x766676, 0x393744]
        ]
        if let c = table[name] { return [Color(hex: c[0]), Color(hex: c[1])] }
        return [Color(hex: 0x244B5B), Color(hex: 0x142A38)]
    }

    // MARK: - 今日曲单

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "今晚的曲单",
                          action: resolving ? "准备中…" : "播放全部",
                          actionDisabled: resolving) {
                guard !resolving else { return }
                playWorks(todayList)
            }

            if todayList.isEmpty {
                EmptyHint(text: "曲库加载中…")
            } else {
                ZStack(alignment: .leading) {
                    LinearGradient(
                        colors: [Color(hex: 0x143748), Color(hex: 0x367367)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    VStack(alignment: .leading, spacing: 5) {
                        Text("深夜钢琴 · \(todayList.count) 首")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundColor(.white)
                        Text(todayList.prefix(3).map { $0.composer }.joined(separator: " / "))
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .padding(.leading, 15)
                }
                .frame(height: 106)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        guard !resolving else { return }
                        playWorks(todayList)
                    } label: {
                        ZStack {
                            Circle().fill(Color.white.opacity(0.94)).frame(width: 34, height: 34)
                            if resolving {
                                ProgressView().scaleEffect(0.7).tint(T.navy)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(T.navy)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(resolving)
                    .padding(.trailing, 13)
                    .padding(.bottom, 12)
                }
                .padding(.bottom, 4)

                VStack(spacing: 0) {
                    ForEach(Array(todayList.prefix(5).enumerated()), id: \.element.id) { idx, w in
                        Button {
                            playWorks(todayList, startAt: idx)
                        } label: {
                            workRow(w)
                        }
                        .buttonStyle(.plain)
                        .disabled(resolving)
                        if idx < 4 { HLine().padding(.leading, 44) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(T.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func workRow(_ w: ClassicalWork) -> some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(composerColors(w.composer)[0].opacity(0.14))
                Image(systemName: "music.note")
                    .font(.system(size: 13))
                    .foregroundColor(composerColors(w.composer)[0])
            }
            .frame(width: 33, height: 33)

            VStack(alignment: .leading, spacing: 2) {
                Text(w.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(T.ink)
                    .lineLimit(1)
                Text(w.composer)
                    .font(.system(size: 11))
                    .foregroundColor(T.ink2)
            }
            Spacer()
            Image(systemName: "play.circle")
                .font(.system(size: 16))
                .foregroundColor(T.ink3)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    // MARK: - 全部

    private var browseAll: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "全部曲目")
            NavigationLink {
                ComposerWorksView(composer: "全部", works: filteredWorks)
                    .environmentObject(player)
                    .environmentObject(lib)
            } label: {
                HStack {
                    Text("按时期浏览 \(filteredWorks.count) 首")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text("›").font(.system(size: 13)).foregroundColor(T.ink3)
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(T.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 数据

    private func loadWorks() {
        guard works.isEmpty else { return }
        works = ClassicalBank.works
    }

    @MainActor
    private func playWorks(_ list: [ClassicalWork], startAt: Int = 0) {
        guard !list.isEmpty, !resolving else { return }
        resolving = true
        Task {
            let tracks = await ClassicalResolver.resolve(list, from: startAt)
            resolving = false
            guard !tracks.isEmpty else {
                lib.toast = "古典曲目取不到：\(String(Net.lastError.prefix(40)))"
                return
            }
            player.playAll(tracks, startAt: 0, origin: "古典")
        }
    }
}

// MARK: - 作曲家曲目页

struct ComposerWorksView: View {
    let composer: String
    let works: [ClassicalWork]

    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library
    @State private var resolving = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(works.enumerated()), id: \.element.id) { idx, w in
                    Button {
                        play(at: idx)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundColor(T.ink3)
                                .frame(width: 22, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(w.title)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(T.ink)
                                    .lineLimit(1)
                                Text("\(w.composer) · \(w.era)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(T.ink2)
                            }
                            Spacer()
                            Image(systemName: "play.circle")
                                .font(.system(size: 17))
                                .foregroundColor(T.ink3)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(resolving)
                    if idx < works.count - 1 { HLine().padding(.leading, 50) }
                }
            }
            .padding(.bottom, 140)
        }
        .background(T.bg.ignoresSafeArea())
        .navigationTitle(composer)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if resolving {
                    ProgressView().scaleEffect(0.8)
                }
            }
        }
    }

    @MainActor
    private func play(at index: Int) {
        guard !resolving else { return }
        resolving = true
        Task {
            let tracks = await ClassicalResolver.resolve(works, from: index)
            resolving = false
            guard !tracks.isEmpty else {
                lib.toast = "这批曲目取不到：\(String(Net.lastError.prefix(40)))"
                return
            }
            player.playAll(tracks, startAt: 0, origin: composer)
        }
    }
}

// MARK: - 古典曲目解析

enum ClassicalResolver {
    /// 只解析从 start 开始的 count 首：曲库上千首时，整批发请求会拖死界面
    static func resolve(_ works: [ClassicalWork], from start: Int = 0, count: Int = 20) async -> [Track] {
        guard !works.isEmpty else { return [] }
        let lo = min(max(start, 0), works.count - 1)
        let hi = min(works.count, lo + max(count, 1))
        let slice = Array(works[lo..<hi])
        return await withTaskGroup(of: (Int, Track?).self) { group in
            for (i, w) in slice.enumerated() {
                group.addTask {
                    // 1. 酷我：古典标签下曲库挺全
                    var picked = pick((try? await KuwoAPI.search(w.hint, limit: 8)) ?? [], work: w)
                    // 2. 网易云
                    if picked == nil {
                        picked = pick((try? await NetEaseAPI.search("\(w.title) \(w.composer)", limit: 8)) ?? [], work: w)
                    }
                    // 3. 聚合通道：Apple Music 的古典库最全（这一步把「只有 40 首」补起来）
                    if picked == nil, AggAPI.usable {
                        var hits = await AggAPI.search("applemusic", "\(w.title) \(w.composer)", limit: 8)
                        if hits.isEmpty { hits = await AggAPI.search("applemusic", w.hint, limit: 8) }
                        if let hit = AggAPI.best(hits, title: w.title, artist: w.composer) {
                            picked = AggAPI.track(hit)
                        }
                    }
                    guard var t = picked else {
                        return (i, nil)
                    }
                    t.uid = "cl:\(w.id)"
                    t.title = w.title
                    t.artist = w.composer
                    t.album = w.hint
                        .replacingOccurrences(of: w.composer, with: "")
                        .trimmingCharacters(in: .whitespaces)
                    return (i, t)
                }
            }
            var buf: [(Int, Track)] = []
            for await r in group {
                if let t = r.1 { buf.append((r.0, t)) }
            }
            return buf.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }

    /// 只认和这首曲目对得上的结果：歌名或歌手里得出现作曲家/曲目关键词，别拿别的曲子凑数
    private static func pick(_ list: [Track], work: ClassicalWork) -> Track? {
        guard !list.isEmpty else { return nil }
        let core = work.title.split(separator: "：").last.map(String.init) ?? work.title
        let key = String(core.prefix(8)).trimmingCharacters(in: .whitespaces)
        for t in list {
            let hay = t.title + " " + t.artist
            if hay.contains(work.composer) { return t }
            if key.count >= 3, hay.contains(key) { return t }
        }
        return nil
    }
}

// MARK: - 本地古典曲库（整库只解码一次）

enum ClassicalBank {
    static let works: [ClassicalWork] = {
        guard let url = Bundle.main.url(forResource: "classical", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([ClassicalWork].self, from: data) else {
            return []
        }
        return list
    }()

    static var count: Int { works.count }

    static var composerCount: Int {
        Set(works.map { $0.composer }).count
    }
}
