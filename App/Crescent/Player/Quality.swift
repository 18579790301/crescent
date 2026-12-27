import Foundation

/// 音质偏好：只改"先去哪个源问"，不动播放链路
enum QualityMode: String, CaseIterable, Identifiable {
    case high       // 高音质
    case standard   // 标准
    case saver      // 省流量

    var id: String { rawValue }

    var label: String {
        switch self {
        case .high:     return "高音质"
        case .standard: return "标准"
        case .saver:    return "省流量"
        }
    }

    /// 设置行右边那行小字
    var summary: String {
        switch self {
        case .high:     return "QQ 320k 优先"
        case .standard: return "网易云整首为主"
        case .saver:    return "B 站 / 酷我 更快出声"
        }
    }

    var detail: String {
        switch self {
        case .high:
            return "先去 QQ 音乐要 320k 整首，拿不到再退网易云；网慢的时候第一声会晚半秒左右"
        case .standard:
            return "网易云整首为主、QQ 兜底，速度和质量折中，日常听歌用这个"
        case .saver:
            return "优先 B 站 184k 和酷我，流量小、出声快，音质会比另外两档差一点"
        }
    }

    /// 取流优先级（排在前面的先起跑、先被采用）
    var order: [Source] {
        switch self {
        case .high:
            return [.qq, .netease, .apple, .ytm, .kuwo, .bilibili, .audius, .kugou]
        case .standard:
            return [.netease, .qq, .kuwo, .apple, .ytm, .bilibili, .audius, .kugou]
        case .saver:
            return [.bilibili, .kuwo, .netease, .qq, .apple, .ytm, .audius, .kugou]
        }
    }

    /// 网易云接口按顺序要的码率（第一个不行就退下一个）
    var neteaseBrs: [Int] {
        switch self {
        case .high:     return [320000, 192000, 128000]
        case .standard: return [192000, 128000]
        case .saver:    return [128000]
        }
    }

    /// 酷我 anti 接口的 br 参数
    var kuwoBrs: [String] {
        switch self {
        case .high:     return ["320kmp3", "192kmp3", "128kmp3"]
        case .standard: return ["192kmp3", "128kmp3"]
        case .saver:    return ["128kmp3"]
        }
    }

    /// 补高清时固定要最高
    static var hdNeteaseBrs: [Int] { [320000, 192000] }
    static var hdKuwoBrs: [String] { ["320kmp3", "192kmp3"] }

    /// 主源优先窗口（秒）：高音质愿意多等一会儿好音源
    var premierWindow: Double {
        switch self {
        case .high:     return 2.2
        case .standard: return 0.8
        case .saver:    return 0.4
        }
    }

    static var current: QualityMode {
        QualityMode(rawValue: UserDefaults.standard.string(forKey: "qualityMode") ?? "") ?? .high
    }

    static func set(_ m: QualityMode) {
        UserDefaults.standard.set(m.rawValue, forKey: "qualityMode")
    }
}
