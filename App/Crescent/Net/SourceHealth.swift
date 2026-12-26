import Foundation

/// 音源健康度：某一源连续几首取流失败就临时熔断，过一阵自动放回来。
/// 规则（用户定的）：同一源连续 2 首失败 → 停用 10 分钟；成功一首立刻复活。
actor SourceHealth {
    static let shared = SourceHealth()

    private var fails: [Source: Int] = [:]
    private var until: [Source: Date] = [:]

    private let threshold = 2
    private let cooldown: TimeInterval = 600

    func ok(_ s: Source?) {
        guard let s else { return }
        fails[s] = 0
        until[s] = nil
    }

    func fail(_ s: Source?) {
        guard let s else { return }
        let n = (fails[s] ?? 0) + 1
        fails[s] = n
        if n >= threshold {
            until[s] = Date().addingTimeInterval(cooldown)
        }
    }

    /// true 表示该源正在熔断期，取流时应直接跳过
    func blocked(_ s: Source) -> Bool {
        guard let u = until[s] else { return false }
        if Date() >= u {
            until[s] = nil
            fails[s] = 0
            return false
        }
        return true
    }

    /// 剩余熔断秒数，0 表示正常
    func remain(_ s: Source) -> Int {
        guard let u = until[s] else { return 0 }
        let d = u.timeIntervalSinceNow
        return d > 0 ? Int(d.rounded(.up)) : 0
    }

    func reset() {
        fails.removeAll()
        until.removeAll()
    }
}

/// 待播候选队列：解析器往里塞，播放器按到达顺序取
final class SourceFeed {
    private(set) var stream: AsyncStream<PlayCandidate>!
    private var cont: AsyncStream<PlayCandidate>.Continuation?
    private var closed = false

    init() {
        stream = AsyncStream(bufferingPolicy: .bufferingNewest(12)) { c in
            self.cont = c
        }
    }

    func emit(_ c: PlayCandidate) {
        guard !closed else { return }
        cont?.yield(c)
    }

    func close() {
        guard !closed else { return }
        closed = true
        cont?.finish()
    }
}
