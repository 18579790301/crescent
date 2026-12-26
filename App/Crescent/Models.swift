import Foundation

// MARK: - 音源

enum Source: String, Codable, CaseIterable, Identifiable {
    case netease, bilibili, kuwo, audius, kugou, qq, apple, ytm

    var id: String { rawValue }

    var label: String {
        switch self {
        case .netease: return "网易云"
        case .bilibili: return "B 站"
        case .kuwo: return "酷我"
        case .audius: return "Audius"
        case .kugou: return "酷狗"
        case .qq: return "QQ 音乐"
        case .apple: return "Apple"
        case .ytm: return "YouTube"
        }
    }

    /// 这一源是不是"保证整首"的源
    var fullTrack: Bool {
        switch self {
        case .netease, .bilibili, .audius, .qq, .apple, .ytm: return true
        case .kuwo, .kugou: return false
        }
    }

    var short: String { label }
}

// MARK: - 歌曲

struct Track: Identifiable, Codable, Hashable {
    var uid: String          // "kuwo:493628806"
    var title: String
    var artist: String
    var album: String
    var duration: Double     // 秒
    var source: Source
    var rawID: String        // rid / songid / hash
    var cover: String?       // 封面 URL

    var id: String { uid }

    init(uid: String, title: String, artist: String, album: String,
         duration: Double, source: Source, rawID: String, cover: String? = nil) {
        self.uid = uid
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.source = source
        self.rawID = rawID
        self.cover = cover
    }

    var seed: String { title + artist }
}

// MARK: - 榜单

struct BangCard: Identifiable {
    var id: Int              // 酷我 bangId，0 表示本地随机精选
    var title: String
    var subtitle: String
    var colors: [UInt32]
    var word: String?        // 本地随机时使用的检索词
}

// MARK: - 古典曲目

struct ClassicalWork: Identifiable, Codable, Hashable {
    var id: String { "\(composer)|\(title)" }
    var composer: String
    var title: String
    var hint: String          // 演奏者/关键词，用于提升检索命中率
    var era: String           // 巴洛克 / 古典 / 浪漫 / 印象
}

// MARK: - 歌单

struct Playlist: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var tracks: [Track]
    var createdAt: Date

    init(id: String = UUID().uuidString, name: String, tracks: [Track] = [], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.createdAt = createdAt
    }
}

// MARK: - 播放模式

enum PlayMode: String, Codable {
    case order      // 顺序
    case loop       // 列表循环
    case single     // 单曲循环

    var label: String {
        switch self {
        case .order: return "顺序播放"
        case .loop: return "列表循环"
        case .single: return "单曲循环"
        }
    }
}
