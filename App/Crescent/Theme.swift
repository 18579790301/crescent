import SwiftUI

// MARK: - 设计令牌

enum T {
    static let bg       = Color(hex: 0xF6F6F8)
    static let bgGroup  = Color(hex: 0xEFEFF3)
    static let card     = Color.white
    static let ink      = Color(hex: 0x101118)
    static let ink2     = Color(hex: 0x8A8A90)
    static let ink3     = Color(hex: 0xB4B4BA)
    static let navy     = Color(hex: 0x1B2440)
    static let gold     = Color(hex: 0xC08A3E)
    static let goldSoft = Color(hex: 0xE9C178)
    static let line     = Color(hex: 0xE9E9EE)
    static let blue     = Color(hex: 0x2F6BFF)
    static let green    = Color(hex: 0x34C759)
    static let red      = Color(hex: 0xE23B3B)
    static let dark     = Color(hex: 0x0A0C16)
}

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
            .foregroundColor(on ? .white : Color(hex: 0x5C5C63))
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(on ? T.navy : Color(hex: 0xEBEBF0))
            .clipShape(Capsule())
    }
}

// MARK: - 封面

struct CoverArt: View {
    let seed: String
    var url: String? = nil
    var size: CGFloat = 50
    var radius: CGFloat = 11
    var showNote: Bool = true

    private static let palettes: [[UInt32]] = [
        [0xC2563F, 0x3E1230], [0x5B3B8C, 0x1E1B45], [0x1E6E8C, 0x0D2A3E],
        [0x8C6A2E, 0x2A1D0C], [0x17253F, 0x0C1424], [0x3E5F4C, 0x16281E],
        [0x8A3F46, 0x2A1016], [0x4A4576, 0x201C3A], [0x7B5138, 0x2E1A10],
        [0x2A3560, 0x0F1428]
    ]

    private var colors: [Color] {
        var h = UInt32(2166136261)
        for u in seed.unicodeScalars {
            h = (h ^ UInt32(u.value)) &* 16777619
        }
        let p = CoverArt.palettes[Int(h % UInt32(CoverArt.palettes.count))]
        return [Color(hex: p[0]), Color(hex: p[1])]
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)

            if let s = url, let u = URL(string: s) {
                AsyncImage(url: u) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFill()
                    } else {
                        noteMark
                    }
                }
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
