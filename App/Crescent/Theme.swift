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
    // 背景与卡片
    static let bg       = Color.dyn(0xF6F6F8, 0x0A0B0F)   // 页面底
    static let bgGroup  = Color.dyn(0xEFEFF3, 0x14151B)   // 分组底
    static let card     = Color.dyn(0xFFFFFF, 0x17181F)   // 卡片
    static let field    = Color.dyn(0xEDEDF1, 0x1D1E26)   // 搜索框
    static let tagBg    = Color.dyn(0xF0F0F5, 0x23242D)   // 小标签
    static let chipBg   = Color.dyn(0xEBEBF0, 0x23242D)   // 未选中胶囊
    static let chipInk  = Color.dyn(0x5C5C63, 0xC9C9D2)

    // 文字
    static let ink      = Color.dyn(0x101118, 0xF3F3F6)
    static let ink2     = Color.dyn(0x8A8A90, 0x9B9BA4)
    static let ink3     = Color.dyn(0xB4B4BA, 0x6C6C75)

    // 品牌色
    static let navy     = Color.dyn(0x1B2440, 0x24304F)
    static let accent   = Color.dyn(0x1B2440, 0xE9C178)   // 选中/强调（深色下用金色）
    static let gold     = Color.dyn(0xC08A3E, 0xE9C178)
    static let goldSoft = Color.dyn(0xE9C178, 0xF2D9A6)

    static let line     = Color.dyn(0xE9E9EE, 0x25262E)
    static let blue     = Color.dyn(0x2F6BFF, 0x74A0FF)
    static let green    = Color.dyn(0x34C759, 0x3DD468)
    static let red      = Color.dyn(0xE23B3B, 0xFF6B6B)
    static let highlight = Color.dyn(0xFBF4E8, 0x2A2318)  // 当前播放行

    /// 播放页以前固定这块深底，现在跟着外观走，留个名字兼容旧引用
    static let dark     = Color.dyn(0x0A0C16, 0x0A0C16)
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
                }
                .buttonStyle(.plain)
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

    var body: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(T.ink)
            TextField("歌单名", text: $text)
                .textFieldStyle(.plain)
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
            }
            .font(.system(size: 14, weight: .medium))
        }
        .padding(20)
        .frame(maxWidth: 300)
        .background(T.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                .frame(width: compact ? 34 : 38, height: compact ? 34 : 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
