import SwiftUI
import UIKit

struct MeView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    @State private var clearing = false
    @State private var showClearConfirm = false
    @State private var info: MeInfo? = nil
    @State private var showAppearance = false
    @State private var showQuality = false
    @State private var quality = QualityMode.current
    @State private var showHDMode = false
    @State private var hdMode = HDMode.current

    @ObservedObject private var dl = DownloadCenter.shared
    @ObservedObject private var up = Updater.shared

    @State private var showUpdate = false

    @ObservedObject private var theme = AppTheme.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                profile
                stats
                if dl.retainedBytes > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.badge.magnifyingglass")
                            .font(.system(size: 11))
                        Text("收藏无损已占 \(fmtBytes(dl.retainedBytes)) / 上限 \(fmtBytes(DownloadCenter.losslessQuota))\(dl.quotaFull ? " · 已满，不再补" : "")")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(T.ink2)
                    .padding(.top, 6)
                }
                if !dl.pending.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 11))
                        Text("有 \(dl.pending.count) 首收藏在等高清，\(HDMode.current == .wifiOnly ? "连上 Wi-Fi 自动补" : "正在后台下")")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(T.ink2)
                    .padding(.top, 8)
                }
                clearCard
                settingsCard
                about
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 140)
        }
        .background(T.bg.ignoresSafeArea())
        .task {
            await lib.refreshCacheSize()
            dl.refreshQuota()
            await Updater.shared.check(quiet: true)
        }
        .confirmationDialog(
            "清除缓存？",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清除 \(fmtBytes(lib.cacheBytes))", role: .destructive) {
                clearing = true
                Task {
                    await lib.clearCache()
                    DownloadCenter.shared.resetAfterClear(lib.favorites)
                    clearing = false
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会删掉已缓存的音频和封面图片。歌单、收藏、播放记录都会保留。")
        }
        .sheet(item: $info) { it in
            MeInfoSheet(info: it)
                .environmentObject(lib)
        }
        .confirmationDialog("音质偏好", isPresented: $showQuality, titleVisibility: .visible) {
            ForEach(QualityMode.allCases) { m in
                Button(m.label) {
                    QualityMode.set(m)
                    quality = m
                    lib.toast = "音质已切到「\(m.label)」，下一首开始按新的顺序找音源"
                }
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $showUpdate) {
            UpdateSheet()
                .environmentObject(lib)
        }
        .confirmationDialog("收藏后什么时候下高清", isPresented: $showHDMode, titleVisibility: .visible) {
            ForEach(HDMode.allCases) { m in
                Button(m.label) {
                    HDMode.set(m)
                    hdMode = m
                    DownloadCenter.shared.syncFavorites(lib.favorites)
                    lib.toast = m == .immediate ? "收藏后会立刻下高清" : "收藏后连上 Wi-Fi 自动补高清"
                }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("选择外观", isPresented: $showAppearance, titleVisibility: .visible) {
            ForEach(AppearanceMode.allCases) { m in
                Button(m.label) { theme.mode = m }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 头部

    private var profile: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x24576A), Color(hex: 0x153541)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 24))
                    .foregroundColor(T.goldSoft)
            }
            .frame(width: 62, height: 62)

            VStack(alignment: .leading, spacing: 4) {
                Text("本地用户")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(T.ink)
                Text("弦月 \(AppInfo.shortVersion) · 无需登录")
                    .font(.system(size: 11.5))
                    .foregroundColor(T.ink2)
                Text("开发者：月亮维修工 · 一个热爱音乐的人")
                    .font(.system(size: 11.5))
                    .foregroundColor(T.gold)
            }
            Spacer()
        }
    }

    private var stats: some View {
        HStack(spacing: 0) {
            statItem("\(lib.totalTracks)", "已收录歌曲")
            divider
            statItem("\(lib.favorites.count)", "收藏")
            divider
            statItem("\(Source.allCases.filter { $0 != .kugou }.count)", "播放音源")
        }
        .padding(.vertical, 14)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.top, 14)
    }

    private func statItem(_ value: String, _ key: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(T.ink)
            Text(key)
                .font(.system(size: 11))
                .foregroundColor(T.ink2)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(T.line)
            .frame(width: 0.5, height: 26)
    }

    // MARK: - 清缓存

    private var clearCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("一键清除缓存")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(T.ink)
                Spacer()
                Text(fmtBytes(lib.cacheBytes))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(T.gold)
            }
            Text("清掉封面图、试听缓存与临时文件，歌单、收藏和播放记录全部保留。")
                .font(.system(size: 11.5))
                .foregroundColor(T.ink2)
                .lineSpacing(4)
                .padding(.top, 7)

            Button {
                showClearConfirm = true
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(T.bgGroup)
                        .frame(height: 38)
                    if clearing {
                        ProgressView().scaleEffect(0.8)
                    } else if lib.cacheBytes == 0 {
                        Text("暂无缓存")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(T.ink3)
                    } else {
                        Text("立即清理")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(T.red)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(clearing || lib.cacheBytes == 0)
            .padding(.top, 12)
        }
        .padding(16)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.top, 12)
    }

    // MARK: - 设置

    private var settingsCard: some View {
        VStack(spacing: 0) {
            Button {
                showAppearance = true
            } label: {
                HStack {
                    Text("外观")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text(theme.mode.label)
                        .font(.system(size: 13))
                        .foregroundColor(T.ink2)
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Button {
                info = .sources
            } label: {
                HStack {
                    Text("音源管理")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text("QQ / 网易云 / B 站 等 7 家")
                        .font(.system(size: 13))
                        .foregroundColor(T.ink2)
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Button {
                showQuality = true
            } label: {
                HStack {
                    Text("音质偏好")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text(quality.label)
                        .font(.system(size: 13))
                        .foregroundColor(T.ink2)
                    Text(quality.summary)
                        .font(.system(size: 11))
                        .foregroundColor(T.ink3)
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Button {
                showHDMode = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("收藏后下高清")
                            .font(.system(size: 14))
                            .foregroundColor(T.ink)
                        Text(hdMode.detail)
                            .font(.system(size: 11.5))
                            .foregroundColor(T.ink2)
                    }
                    Spacer()
                    Text(hdMode.label)
                        .font(.system(size: 13))
                        .foregroundColor(T.ink2)
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Toggle(isOn: $lib.tasteOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("推荐按口味一半")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Text("开：一半按你口味，一半纯随机；关：全部随机")
                        .font(.system(size: 11.5))
                        .foregroundColor(T.ink2)
                }
            }
            .tint(T.green)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            HLine()

            Toggle(isOn: Binding(
                get: { lib.clearOnLaunch },
                set: { v in
                    lib.clearOnLaunch = v
                    lib.save()
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启动时换一批推荐")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Text("开启后启动时重新洗牌；关闭后沿用上次推荐")
                        .font(.system(size: 11))
                        .foregroundColor(T.ink2)
                }
            }
            .tint(T.green)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            HLine()

            Toggle(isOn: Binding(
                get: { PlayerEngine.autoPlayOnLaunch },
                set: { PlayerEngine.autoPlayOnLaunch = $0 }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启动即播放")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Text("打开 App 后继续上次的歌曲和进度")
                        .font(.system(size: 11))
                        .foregroundColor(T.ink2)
                }
            }
            .tint(T.green)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            HLine()


            Button {
                info = .cacheLimit
            } label: {
                HStack {
                    Text("缓存上限")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text("500 MB")
                        .font(.system(size: 13))
                        .foregroundColor(T.ink2)
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Button {
                showUpdate = true
                Task { await Updater.shared.check(quiet: false) }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("检查更新")
                            .font(.system(size: 14))
                            .foregroundColor(T.ink)
                        Text("当前 \(AppInfo.versionText)")
                            .font(.system(size: 11.5))
                            .foregroundColor(T.ink2)
                    }
                    Spacer()
                    if up.hasNew, let v = up.latest?.version {
                        Text("有新版本 V\(v)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(T.accent)
                    } else if up.latest != nil {
                        Text("已是最新")
                            .font(.system(size: 13))
                            .foregroundColor(T.ink2)
                    }
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Button {
                info = .about
            } label: {
                HStack {
                    Text("关于弦月")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HLine()

            Button {
                info = .developer
            } label: {
                HStack {
                    Text("开发者")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Spacer()
                    Text("月亮维修工")
                        .font(.system(size: 13))
                        .foregroundColor(T.ink2)
                    Text("›").foregroundColor(T.ink3)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.top, 12)
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("弦月 Crescent · 月亮维修工")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(T.ink2)
            Text("一个热爱音乐的人做的播放器。在线音源来自公开接口，仅供个人试听。古典曲目检索自同一批接口，非官方发行版本。")
                .font(.system(size: 10.5))
                .foregroundColor(T.ink3)
                .lineSpacing(3)
        }
        .padding(.top, 18)
        .padding(.horizontal, 2)
    }
}

// MARK: - 设置项说明

enum MeInfo: String, Identifiable {
    case sources, quality, cacheLimit, about, developer
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sources:    return "音源管理"
        case .quality:    return "音质偏好"
        case .cacheLimit: return "缓存上限"
        case .about:      return "关于弦月"
        case .developer:  return "开发者"
        }
    }

    var rows: [(String, String)] {
        switch self {
        case .sources:
            return []
        case .quality:
            return [
                ("当前", "\(QualityMode.current.label)　\(QualityMode.current.summary)"),
                ("说明", QualityMode.current.detail)
            ]
        case .cacheLimit:
            return [
                ("上限", "500 MB"),
                ("策略", "超出后优先淘汰最久未播放的缓存")
            ]
        case .about:
            return [
                ("版本", AppInfo.versionText),
                ("内容", "本地曲库 + 在线音源 + 古典专区（\(ClassicalBank.count) 首）"),
                ("说明", "在线音源来自公开接口，仅供个人试听")
            ]
        case .developer:
            return [
                ("名字", "月亮维修工"),
                ("自我介绍", "一个热爱音乐的人。白天修东西，晚上修歌单。"),
                ("为什么做弦月", "想给自己做一个安静的播放器：不要账号，不塞广告，点开就是完整的一首歌，听得清、放得下。"),
                ("想说的话", "如果哪首放不出来，那就是我还没修好，跟我说一声。")
            ]
        }
    }
}

struct MeInfoSheet: View {
    let info: MeInfo
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if info == .sources {
                        sourceStatusList
                    }
                    ForEach(Array(info.rows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.0)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(T.ink)
                            Text(row.1)
                                .font(.system(size: 12))
                                .foregroundColor(T.ink2)
                                .lineSpacing(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                        HLine()
                    }

                    if info == .cacheLimit {
                        HStack {
                            Text("当前占用")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(T.ink)
                            Spacer()
                            Text(fmtBytes(lib.cacheBytes))
                                .font(.system(size: 13))
                                .foregroundColor(T.ink2)
                        }
                        .frame(height: 44)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle(info.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .foregroundColor(T.blue)
                }
            }
            .task {
                await lib.refreshCacheSize()
                health = await PlayerEngine.shared.sourceHealth()
            }
        }
    }

    @State private var health: [(Source, Int)] = []

    private var sourceStatusList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Source.allCases) { s in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(s.label)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(T.ink)
                            if cooling(s) > 0 {
                                Text("临时不可用")
                                    .font(.system(size: 10))
                                    .foregroundColor(.orange)
                            } else if s == .kugou {
                                Text("仅搜索")
                                    .font(.system(size: 10))
                                    .foregroundColor(T.ink3)
                            }
                        }
                        Text(sourceNote(s, cooling: cooling(s)))
                            .font(.system(size: 12))
                            .foregroundColor(T.ink2)
                            .lineSpacing(2)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                HLine()
            }
        }
    }

    private func cooling(_ s: Source) -> Int {
        health.first(where: { $0.0 == s })?.1 ?? 0
    }

    private func sourceNote(_ s: Source, cooling: Int) -> String {
        if cooling > 0 {
            return "连续取流失败，已暂停 \(cooling / 60 + 1) 分钟后再试；成功一首就会立刻恢复"
        }
        switch s {
        case .qq: return "整首 320k，主力。带上版权歌基本都从这一路出声"
        case .netease: return "整首，备用主力。VIP 曲只给 45 秒的会自动跳过"
        case .bilibili: return "整首音轨，覆盖面最广，音质 184k"
        case .kuwo: return "兜底源，偶尔会在开头插一段广告"
        case .audius: return "国外公开曲库，冷门和中古曲子靠它"
        case .apple: return "整首，外文与古典曲目补位"
        case .ytm: return "整首，外文与冷门曲目补位"
        case .kugou: return "只贡献搜索结果，不参与播放"
        }
    }
}

// MARK: - 检查更新

struct UpdateSheet: View {
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var up = Updater.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(up.hasNew ? "有新版本" : "版本信息")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(T.ink)
                        Spacer()
                        if let v = up.latest?.version {
                            Text("V\(v)")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(T.accent)
                        }
                    }

                    Text("你现在是 \(AppInfo.versionText)")
                        .font(.system(size: 12.5))
                        .foregroundColor(T.ink2)

                    if up.checking {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.8)
                            Text("正在查最新版本…")
                                .font(.system(size: 12.5))
                                .foregroundColor(T.ink2)
                        }
                        .padding(.top, 6)
                    }

                    if let msg = up.message, up.latest == nil {
                        Text(msg)
                            .font(.system(size: 12.5))
                            .foregroundColor(T.ink2)
                            .padding(.top, 6)
                    }

                    if let info = up.latest {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("更新内容")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(T.ink3)
                            Text(info.notes)
                                .font(.system(size: 13))
                                .foregroundColor(T.ink)
                                .lineSpacing(4)
                        }
                        .padding(.top, 6)

                        Button {
                            up.openDownloadPage()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.circle.fill")
                                Text(up.hasNew ? "去下载新版本" : "打开发布页")
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(T.card)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(T.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 8)

                        Text("下载完的 IPA 用 Sideloadly 覆盖安装即可，歌单、收藏和缓存的歌都会留着。iOS 不允许自签 App 自己安装自己，所以最后这一步必须你点一下。")
                            .font(.system(size: 11))
                            .foregroundColor(T.ink3)
                            .lineSpacing(3)
                    }

                    Button {
                        Task { await Updater.shared.check(quiet: false) }
                    } label: {
                        Text("重新检查")
                            .font(.system(size: 12.5))
                            .foregroundColor(T.ink2)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .padding(18)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle("检查更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
