import SwiftUI

struct MeView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var lib: Library

    @State private var clearing = false
    @State private var showClearConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                profile
                stats
                clearCard
                settingsCard
                about
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 140)
        }
        .background(T.bg.ignoresSafeArea())
        .task { await lib.refreshCacheSize() }
        .confirmationDialog(
            "清除缓存？",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清除 \(fmtBytes(lib.cacheBytes))", role: .destructive) {
                clearing = true
                Task {
                    await lib.clearCache()
                    clearing = false
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会删掉已缓存的音频和封面图片。歌单、收藏、播放记录都会保留。")
        }
    }

    // MARK: - 头部

    private var profile: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x2A3560), Color(hex: 0x151B33)],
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
                Text("弦月 · 1.0.0 · 无需登录")
                    .font(.system(size: 11.5))
                    .foregroundColor(T.ink2)
            }
            Spacer()
        }
    }

    private var stats: some View {
        HStack(spacing: 0) {
            statItem("\(lib.totalTracks)", "歌单歌曲")
            divider
            statItem("\(lib.favorites.count)", "收藏")
            divider
            statItem("3", "播放音源")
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
                        .fill(Color(hex: 0xF4F4F8))
                        .frame(height: 38)
                    if clearing {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Text("立即清理")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(T.red)
                    }
                }
            }
            .buttonStyle(.plain)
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
            HStack {
                Text("音源管理")
                    .font(.system(size: 14))
                    .foregroundColor(T.ink)
                Spacer()
                Text("酷我 / 网易云 / 酷狗")
                    .font(.system(size: 13))
                    .foregroundColor(T.ink2)
                Text("›").foregroundColor(T.ink3)
            }
            .frame(height: 52)
            HLine()

            HStack {
                Text("音质偏好")
                    .font(.system(size: 14))
                    .foregroundColor(T.ink)
                Spacer()
                Text("标准 MP3")
                    .font(.system(size: 13))
                    .foregroundColor(T.ink2)
                Text("›").foregroundColor(T.ink3)
            }
            .frame(height: 52)
            HLine()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每次打开换一批推荐")
                        .font(.system(size: 14))
                        .foregroundColor(T.ink)
                    Text("启动时重新洗牌，不会连着两遍一样")
                        .font(.system(size: 11))
                        .foregroundColor(T.ink2)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { lib.clearOnLaunch },
                    set: { v in
                        lib.clearOnLaunch = v
                        lib.save()
                    }
                ))
                .labelsHidden()
                .tint(T.green)
            }
            .frame(height: 60)
            HLine()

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
            HLine()

            HStack {
                Text("关于弦月")
                    .font(.system(size: 14))
                    .foregroundColor(T.ink)
                Spacer()
                Text("1.0.0")
                    .font(.system(size: 13))
                    .foregroundColor(T.ink2)
                Text("›").foregroundColor(T.ink3)
            }
            .frame(height: 52)
        }
        .padding(.horizontal, 14)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.top, 12)
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("弦月 Crescent")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(T.ink2)
            Text("在线音源来自公开接口，仅供个人试听。古典曲目检索自同一批接口，非官方发行版本。")
                .font(.system(size: 10.5))
                .foregroundColor(T.ink3)
                .lineSpacing(3)
        }
        .padding(.top, 18)
        .padding(.horizontal, 2)
    }
}
