import SwiftUI
import UIKit

// MARK: - 设计令牌（全部跟随系统 深色 / 浅色）

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red:   Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue:  Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }

    /// 一套色值两种外观：浅色 / 深色，系统切换自动生效
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: CGFloat((dark >> 16) & 0xFF) / 255.0,
                          green: CGFloat((dark >> 8) & 0xFF) / 255.0,
                          blue: CGFloat(dark & 0xFF) / 255.0,
                          alpha: 1)
                : UIColor(red: CGFloat((light >> 16) & 0xFF) / 255.0,
                          green: CGFloat((light >> 8) & 0xFF) / 255.0,
                          blue: CGFloat(light & 0xFF) / 255.0,
                          alpha: 1)
        })
    }
}

enum T {
    // 暖纸白承载浏览页面，深海蓝承载夜间层次；青玉绿是主操作色。
    static let bg        = Color.dyn(0xF5F3ED, 0x0C1823)
    static let bgGroup   = Color.dyn(0xEBE9E1, 0x132330)
    static let card      = Color.dyn(0xFFFDF8, 0x142635)
    static let field     = Color.dyn(0xEAE9E2, 0x1B3040)
    static let tagBg     = Color.dyn(0xEFEEE8, 0x1D3443)
    static let chipBg    = Color.dyn(0xE9E7DF, 0x1B3040)
    static let chipInk   = Color.dyn(0x607078, 0xCCD7D6)

    // 文字
    static let ink       = Color.dyn(0x202B36, 0xF1F2EC)
    static let ink2      = Color.dyn(0x687582, 0xAAB8BF)
    static let ink3      = Color.dyn(0x9AA5AD, 0x748891)

    // 品牌色
    static let navy      = Color.dyn(0x102638, 0x183549)
    static let accent    = Color.dyn(0x2F8276, 0x9EE0C9)
    static let gold      = Color.dyn(0xB9823D, 0xD9AD69)
    static let goldSoft  = Color.dyn(0xC9964E, 0xF0CF90)

    static let line      = Color.dyn(0xE7E5DC, 0x263B49)
    static let blue      = Color.dyn(0x587F99, 0x83B5D1)
    static let green     = Color.dyn(0x368C6D, 0x75D3A9)
    static let red       = Color.dyn(0xC45E55, 0xEF8076)
    static let highlight = Color.dyn(0xE9F2EC, 0x1A3940)
    static let dark      = Color.dyn(0x0C1823, 0x0C1823)
}
// MARK: - 卡片

struct CardBG: ViewModifier {
    var padding: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, padding)
            .background(T.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
    }
}

extension View {
    func cardBG(padding: CGFloat = 14) -> some View {
        modifier(CardBG(padding: padding))
    }
}

// MARK: - 区块标题

struct SectionHeader: View {
    let title: String
    var action: String? = nil
    var actionDisabled: Bool = false
    var onTap: () -> Void = {}

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(T.ink)
            Spacer()
            if let action = action {
                Button(action: { onTap() }) {
                    Text(action)
                        .font(.system(size: 12.5))
                        .foregroundColor(T.ink2)
                        .frame(minHeight: 40)
                }
                .buttonStyle(.plain)
                .disabled(actionDisabled)
                .opacity(actionDisabled ? 0.55 : 1)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

// MARK: - 胶囊标签

struct ChipView: View {
    let text: String
    var on: Bool = false
    var body: some View {
        Text(text)
            .font(.system(size: 12.5, weight: on ? .semibold : .regular))
            .foregroundColor(on ? Color.white : T.chipInk)
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(on ? T.navy : T.chipBg)
            .clipShape(Capsule())
    }
}

// MARK: - 封面（纯色块占位 / 指定 URL）

struct CoverArt: View {
    let seed: String
    var url: String? = nil
    var size: CGFloat = 50
    var radius: CGFloat = 11
    var showNote: Bool = true

    var body: some View {
        ZStack {
            LinearGradient(colors: CoverPalette.colors(for: seed),
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            if let s = url, s.hasPrefix("http") {
                CachedImage(url: s)
                    .frame(width: size, height: size)
                    .clipped()
            } else if showNote {
                noteMark
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private var noteMark: some View {
        Image(systemName: "music.note")
            .font(.system(size: size * 0.34, weight: .medium))
            .foregroundColor(.white.opacity(0.5))
    }
}

// MARK: - 细线

struct HLine: View {
    var body: some View {
        Rectangle()
            .fill(T.line)
            .frame(height: 0.5)
    }
}

// MARK: - 空状态

struct EmptyHint: View {
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 30, weight: .light))
                .foregroundColor(T.ink3)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(T.ink2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - 弹窗输入

struct TextPrompt: View {
    let title: String
    @Binding var text: String
    var onOK: () -> Void
    var onCancel: () -> Void
    @FocusState private var focused: Bool

    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(T.ink)
            TextField("歌单名", text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { if canSubmit { onOK() } }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(T.bgGroup)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            HStack(spacing: 10) {
                Button("取消") { onCancel() }
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(T.bgGroup)
                    .foregroundColor(T.ink)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Button("确定") { onOK() }
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(T.navy)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.5)
            }
            .font(.system(size: 14, weight: .medium))
        }
        .padding(20)
        .frame(maxWidth: 300)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onAppear { focused = true }
    }
}

// MARK: - 时长格式化

func fmtTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let s = Int(seconds)
    return String(format: "%d:%02d", s / 60, s % 60)
}

func fmtBytes(_ bytes: Int64) -> String {
    let mb = Double(bytes) / 1024.0 / 1024.0
    if mb >= 1024 { return String(format: "%.1f GB", mb / 1024.0) }
    if mb >= 0.1 { return String(format: "%.0f MB", mb) }
    return String(format: "%.0f KB", Double(bytes) / 1024.0)
}


// MARK: - 外观（浅色 / 深色 / 跟随系统）

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light:  return "浅色"
        case .dark:   return "深色"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

@MainActor
final class AppTheme: ObservableObject {
    static let shared = AppTheme()

    @Published var mode: AppearanceMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "appearanceMode") }
    }

    private init() {
        let raw = UserDefaults.standard.string(forKey: "appearanceMode") ?? ""
        mode = AppearanceMode(rawValue: raw) ?? .system
    }
}

// MARK: - 收藏心（点一下只收藏，不播放、不跳页）

struct HeartButton: View {
    let track: Track
    var compact: Bool = false
    @EnvironmentObject var lib: Library

    var body: some View {
        let fav = lib.isFavorite(track)
        Button {
            lib.toggleFavorite(track)
        } label: {
            Image(systemName: fav ? "heart.fill" : "heart")
                .font(.system(size: compact ? 15 : 17, weight: .regular))
                .foregroundColor(fav ? T.accent : T.ink3)
                .frame(width: compact ? 40 : 44, height: compact ? 40 : 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(fav ? "取消收藏：\(track.title)" : "收藏：\(track.title)")
        .accessibilityHint("只更改收藏状态，不会开始播放")
    }
}
