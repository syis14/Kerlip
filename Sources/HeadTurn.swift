import Foundation

/// A deliberate turn has three phases: face the screen, hold a wider yaw,
/// then face the screen again. Only the return can change focus.
struct HeadTurn {
    enum Side: Equatable {
        case left, right
        var label: String { self == .left ? "kiri" : "kanan" }
    }
    enum State: Equatable {
        case idle, holding(Side,Int), returning(Side), cancelled, completed(Side)
        var message: String {
            switch self {
            case .idle: return ""
            case let .holding(side,pct): return "Tahan di " + side.label + " · \(pct)%"
            case .returning: return "Kembali ke tengah"
            case .cancelled: return "Hadap tengah untuk cuba lagi"
            case .completed(let side): return side == .left ? "← Tetingkap sebelumnya" : "Tetingkap seterusnya →"
            }
        }
    }
    private(set) var state = State.idle
    private var neutralSince: Double?
    private var ready = false
    private var started = 0.0
    private var cooldown = 0.0
    private var previous: Double?
    static let trigger = 22.0 * Double.pi / 180.0
    private static let center = 0.135

    static func compatible(_ e: Eyes, _ ref: Eyes) -> Bool {
        guard let r = e.rotation, let origin = ref.rotation, r.valid, origin.valid,
              e.sensible, ref.sensible, abs(e.roll-ref.roll) < 0.25,
              abs(r.x-origin.x) < 0.71, abs(r.y-origin.y) < 0.27,
              (e.center - ref.center).length < 0.17, (e.pose-ref.pose).length < 0.31,
              (0.70...1.44).contains(Hybrid.distanceRatio(e,from:ref)) else { return false }
        return true
    }

    mutating func step(_ e: Eyes, ref: Eyes, time t: Double) -> State {
        if let previous, t <= previous || t-previous > 0.20 { self = HeadTurn() }
        previous = t
        guard Self.compatible(e,ref), let rotation = e.rotation, let start = ref.rotation else {
            // An invalid pitch or distance must not turn a large rotation
            // into an ordinary pointer movement or finish a pending click.
            let yaw = (e.rotation?.x ?? ref.rotation?.x ?? 0) - (ref.rotation?.x ?? 0)
            if state != .idle || abs(yaw) >= Self.trigger || abs(e.pose.x-ref.pose.x) > 0.17 {
                state = .cancelled
            }
            if ref.rotation == nil && abs(e.pose.x-ref.pose.x) < 0.075 { state = .idle }
            ready = false
            neutralSince = nil
            return state
        }
        let yaw = rotation.x - start.x
        let neutral = abs(yaw) < Self.center && abs(e.pose.x-ref.pose.x) < 0.085
        let open = e.opening.x > 0.61 * ref.opening.x && e.opening.y > 0.61 * ref.opening.y
        // Capture is unmirrored: image right is the user's left.
        let side: Side = yaw > 0 ? .left : .right
        let agrees = (e.pose.x-ref.pose.x) * (yaw > 0 ? 1 : -1) > 0.055
        if !neutral || !open { neutralSince = nil }
        else if neutralSince == nil { neutralSince = t }
        let steady = t - (neutralSince ?? t)

        switch state {
        case .idle:
            if steady >= 0.22 && t >= cooldown { ready = true }
            if !open { ready = false }
            if abs(yaw) >= Self.trigger {
                started = t
                state = ready && agrees && open ? .holding(side,0) : .cancelled
                ready = false
            }
        case .holding(let direction,_):
            guard side == direction, open, agrees, abs(yaw) >= Self.trigger-0.045 else {
                state = .cancelled
                return state
            }
            let elapsed = t-started
            state = elapsed >= 0.5 ? .returning(direction) : .holding(direction,Int(elapsed * 200))
        case .returning(let direction):
            if !open || t-started > 2.5 || (abs(yaw) > 0.18 && side != direction) {
                state = .cancelled
            } else if steady >= 0.10 {
                state = .completed(direction)
                cooldown = t + 0.70
            }
        case .completed:
            state = .idle
        case .cancelled:
            if neutral && open && steady >= 0.16 { state = .idle }
            else { state = .cancelled }
        }
        return state
    }
}
