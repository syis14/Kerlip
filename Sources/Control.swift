import Foundation

enum Action: Equatable { case move, hold, single, double, pause, previousWindow, nextWindow }
enum TurnMode: String, CaseIterable {
    case desktops = "Desktop", windows = "Tetingkap"
    func caption(for action: Action) -> String {
        let name = self == .desktops ? "Desktop" : "Tetingkap"
        return action == .nextWindow ? name + " seterusnya →" : "← " + name + " sebelumnya"
    }
}
enum Motion: String, CaseIterable { case hybrid = "Gabungan", direct = "Terus", steer = "Arah" }

/// Time-based, using both eyes. A second closure must start inside the pairing
/// window. No speculative click is emitted while a double click is possible.
struct Blink {
    static let gap = 0.55
    static let maximum = 0.88
    static let pauseAfter = 1.20
    private(set) var closedAt: Double?
    private(set) var firstUp: Double?
    private var openSince: Double?
    private var mayClick = false
    private var lockUntil = 0.0
    private var ignoreUntil = 0.0
    private var last: Double?
    private var uncertainSince: Double?
    private var wasReady = false

    mutating func step(_ ratio: Point, at t: Double, minimum: Double, enabled: Bool) -> Action {
        if let last, t - last > 0.22 || t <= last { self = Blink() }
        last = t
        let closed = max(ratio.x, ratio.y) < 0.55
        let open = min(ratio.x, ratio.y) > 0.68
        if !enabled { firstUp = nil; mayClick = false }
        if let began = closedAt {
            let duration = t - began
            if duration >= Self.pauseAfter && !open {
                self = Blink()
                return .pause
            }
            if !open {
                // A prolonged wink or weak/uncertain signal cannot finish a click.
                if !closed {
                    if uncertainSince == nil { uncertainSince = t }
                    if t - (uncertainSince ?? t) > 0.14 { mayClick = false; firstUp = nil }
                } else { uncertainSince = nil }
                return .hold
            }
            closedAt = nil
            uncertainSince = nil
            lockUntil = t + 0.10
            openSince = t
            if duration > Self.maximum { firstUp = nil; return .hold }
            if duration >= minimum && mayClick && enabled {
                if let up = firstUp, began - up <= Self.gap, began - up >= 0.065 {
                    firstUp = nil
                    ignoreUntil = t + 0.35
                    lockUntil = t + 0.16
                    return .double
                }
                firstUp = t
            }
            return .hold
        }
        if closed {
            closedAt = t
            mayClick = enabled && t >= ignoreUntil && wasReady &&
                (firstUp != nil || t - (openSince ?? t) >= 0.18)
            if let up = firstUp, t - up > Self.gap || t - up < 0.065 {
                mayClick = false
                firstUp = nil
            }
            openSince = nil
            uncertainSince = nil
            return .hold
        }
        if !open {
            if uncertainSince == nil { uncertainSince = t }
            if t - (uncertainSince ?? t) > 0.15 {
                openSince = nil
                firstUp = nil
                wasReady = false
            }
            return .hold
        }
        uncertainSince = nil
        if openSince == nil { openSince = t }
        if t - (openSince ?? t) >= 0.25 { wasReady = true }
        if let up = firstUp {
            if t - up >= Self.gap && t >= lockUntil && enabled {
                firstUp = nil
                ignoreUntil = t + 0.18
                lockUntil = t + 0.12
                return .single
            }
            return .hold
        }
        return t < lockUntil ? .hold : .move
    }
}

struct Settings: Equatable {
    var motion = Motion.hybrid
    var gain = 1.0
    var eyeAssist = 0.4
    var minimum = 0.28
    var enableClicks = true
    var smoothing = 0.55
    var hybridPoints = 5
    var switchWindows = false
    var turnMode = TurnMode.desktops
}

struct Controller {
    private(set) var position = Point.center
    private(set) var blink = Blink()
    private(set) var turn = HeadTurn()
    private var history: [Point] = []
    private var filtered: Point?
    private var previous: Double?

    mutating func reset(at p: Point = .center) {
        self = Controller()
        position = p.bounded
    }
    mutating func interrupt() { reset(at: position) }

    mutating func step(_ e: Eyes, at t: Double, using map: GazeMap, settings: Settings) -> Action {
        let hybrid = settings.motion == .hybrid
        let aligned = hybrid ? Hybrid.aligned(e,with:map.reference) : map.aligned(e)
        let mayTurn = settings.switchWindows && HeadTurn.compatible(e,map.reference)
        guard aligned || mayTurn else { interrupt(); return .hold }
        if let previous, t - previous > 0.22 || t <= previous { interrupt() }
        let dt = (t - (previous ?? t - 1/30)).limited(0.001,0.08)
        previous = t
        // A downward gaze may narrow the eyes even before the pointer follows.
        // Limit the transition threshold by the user's narrowest calibrated row.
        let expected = map.openLevel(at: filtered?.y ?? 0.5)
        // The one-point profile has no lower row. Leave extra room for normal
        // narrowing of the eyelids when looking down at the keyboard or Dock.
        let level = hybrid ? map.reference.opening * 0.83 : map.rows.reduce(expected) { level, row in
            Point(min(level.x, 1.32*row.x), min(level.y, 1.32*row.y))
        }
        let ratio = Point(e.opening.x/max(level.x,0.065), e.opening.y/max(level.y,0.065))
        let state = settings.switchWindows ? turn.step(e,ref:map.reference,time:t) : .idle
        let blocked = state != .idle || !aligned
        let action = blink.step(ratio, at: t, minimum: settings.minimum, enabled: settings.enableClicks && !blocked)
        if blocked {
            history.removeAll(keepingCapacity:true)
            filtered = nil
            if action == .pause { return .pause }
            if case let .completed(side) = state {
                blink = Blink()
                return side == .right ? .nextWindow : .previousWindow
            }
            return .hold
        }
        guard action == .move else {
            history.removeAll(keepingCapacity:true)
            return action
        }

        let raw = hybrid ? map.hybridPrediction(e,eyeAssist:settings.eyeAssist) : map.prediction(e)
        guard raw.valid else { interrupt(); return .hold }
        history.append(raw)
        if history.count > (hybrid ? 3 : 5) { history.removeFirst() }
        // Do not move on the first frames as eyelids open.
        guard history.count >= 3 else { return .hold }
        let target = Point.median(history)
        let prior = filtered ?? target
        let jump = (target-prior).length
        // Smoothing has its strongest effect during fixation. A quick change
        // of target shortens the time constant without changing calibration.
        let smoothing = settings.smoothing.limited(0,1)
        let tau = (hybrid ? 0.031 : 0.043) + 0.014*smoothing +
            (hybrid ? 0.10 : 0.135) * (0.38 + 3.0*smoothing) * exp(-jump * (hybrid ? 14 : 10))
        let gaze = prior + (target-prior) * (1-exp(-dt/tau))
        filtered = gaze
        switch settings.motion {
        case .hybrid, .direct:
            let gain = (hybrid ? 1.0 : 1.11) * settings.gain
            let aim = (Point.center + (gaze - .center) * gain).bounded
            let delta = aim - position
            let amount = delta.length
            if amount > (hybrid ? 0.003 : 0.005) + 0.007*smoothing {
                let speed = hybrid ? 0.025 + 0.076 * exp(-amount * 28) : 0.032 + 0.092 * exp(-amount * 18)
                let travel = min(1-exp(-dt/speed), dt * 3.6/amount)
                position = (position + delta * travel).bounded
            }
        case .steer:
            func speed(_ d: Double) -> Double {
                let m = ((abs(d) - 0.115)/0.385).limited(0,1)
                return (d < 0 ? -1 : 1) * (0.08*m + 0.76*m*m)
            }
            let velocity = Point(speed(gaze.x-0.5), speed(gaze.y-0.5))
            position = (position + velocity * (dt * settings.gain)).bounded
        }
        return .move
    }
}
