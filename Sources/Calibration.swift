import Foundation

/// Hybrid samples centre first, followed by corners or a full grid.
/// Eye-only mode keeps the original nine-target sequence.
/// Brief gaps freeze progress. Never count missing or closed-eye frames as samples.
struct Calibration {
    static let targets = [Point.center, Point(0.085,0.105), Point(0.5,0.105), Point(0.915,0.105),
                          Point(0.915,0.5), Point(0.915,0.895), Point(0.5,0.895), Point(0.085,0.895), Point(0.085,0.5)]
    static func hybridTargets(_ count: Int) -> [Point] {
        switch count {
        case 9: return targets
        case 5: return [0,1,3,5,7].map { targets[$0] }
        default: return [.center]
        }
    }
    private let path: [Point]
    private let hybrid: Bool
    private let eyeAssist: Double
    var total: Int { path.count }
    var singlePoint: Bool { total == 1 }
    init(singlePoint: Bool = false) {
        path = singlePoint ? [.center] : Self.targets
        hybrid = false
        eyeAssist = 0
    }
    init(hybridPoints: Int, eyeAssist: Double = 0.4) {
        path = Self.hybridTargets(hybridPoints)
        hybrid = true
        self.eyeAssist = eyeAssist.limited(0,1)
    }
    private(set) var samples: [Eyes] = []
    private var current: [Eyes] = []
    private var settling = 0.0
    private var interrupted = false
    private var previous: Double?
    private var offTargetSince: Double?
    private var sampled = 0.0
    private(set) var progress = 0.0
    var done: Bool { samples.count == total }
    var target: Point { path[min(samples.count, total-1)] }

    mutating func restartPoint() {
        current.removeAll()
        settling = 0
        interrupted = false
        previous = nil
        offTargetSince = nil
        sampled = 0
        progress = 0
    }
    mutating func suspend(at time: Double, multiple: Bool = false) {
        if multiple || time - (previous ?? time) > 0.42 { restartPoint() }
        interrupted = true
    }
    private mutating func offTarget(at time: Double) {
        if offTargetSince == nil { offTargetSince = time }
        if time - (offTargetSince ?? time) > 0.42 {
            current.removeAll(keepingCapacity:true)
            sampled = 0
            progress = 0.32
        }
        interrupted = true
    }
    mutating func update(_ e: Eyes, time: Double) -> String? {
        guard !done else { return nil }
        guard time.isFinite else { restartPoint(); return "Tunggu isyarat kamera." }
        if let previous, time - previous > 0.42 || time < previous { restartPoint() }
        if time == previous { return nil }
        let floor = max(0.062, (samples.first?.opening.average ?? 0) * 0.45)
        guard min(e.opening.x,e.opening.y) > floor, e.sensible else {
            suspend(at:time)
            return "Buka kedua-dua mata."
        }
        if let ref = samples.first {
            let valid = hybrid ? Hybrid.aligned(e,with:ref) : GazeMap.aligned(e,with:ref)
            if !valid {
                suspend(at:time)
                return hybrid ? "Hadapkan muka ke skrin dan gerakkan kepala sedikit sahaja." : "Kembali ke posisi asal."
            }
        }
        let dt = interrupted ? 0 : (time - (previous ?? time)).limited(0,0.10)
        interrupted = false
        previous = time
        let settle = singlePoint || hybrid ? 0.62 : (samples.isEmpty ? 1.05 : 0.65)
        if settling < settle {
            settling += dt
            progress = 0.32 * min(settling / settle,1)
            return nil
        }
        if hybrid, let ref = samples.first {
            let motion = Hybrid.prediction(e,from:ref,eyeAssist:eyeAssist) - .center
            let destination = target - .center
            // A stationary head with no corresponding iris displacement would
            // make the fit singular. Keep the current target and offer a hint.
            if abs(destination.x) > 0.1 && motion.x * destination.x < 0.062 * abs(destination.x) {
                offTarget(at:time)
                return destination.x < 0 ? "Pandang titik dan pusing kepala sedikit ke kiri." :
                                           "Pandang titik dan pusing kepala sedikit ke kanan."
            }
            if abs(destination.y) > 0.1 && motion.y * destination.y < 0.062 * abs(destination.y) {
                offTarget(at:time)
                return destination.y < 0 ? "Pandang titik dan angkat dagu sedikit." :
                                           "Pandang titik dan tundukkan kepala sedikit."
            }
        }
        offTargetSince = nil
        // An actual change of position deserves a new baseline. Ordinary
        // eye, head and camera jitter do not interrupt the countdown.
        if singlePoint || hybrid, let start = current.first,
            (e.center - start.center).length > 0.10 || abs(log(e.span/start.span)) > 0.20 ||
            (e.pose-start.pose).length > 0.12 {
            current.removeAll()
            sampled = 0
            progress = 0.32
            return "Kekal seketika di posisi selesa."
        }
        sampled += dt
        current.append(e)
        let duration = singlePoint || (hybrid && samples.isEmpty) ? 0.76 : (hybrid ? 0.55 : 0.72)
        let fraction = min(sampled/duration, Double(current.count)/9)
        progress = 0.32 + 0.68 * min(fraction,1)
        if fraction >= 1 {
            samples.append(Eyes.median(current))
            restartPoint()
        }
        return nil
    }
}

struct GazeMap {
    let reference: Eyes
    let baseline: [Double]
    let coefficients: [Point]
    let origin: Point
    let fitError: Double
    let rows: [Point]
    var correction = Point.zero
    private(set) var hybridPointCount = 0
    private(set) var mapping: Hybrid.Mapping? = nil
    private static let scale = [0.05, 0.034, 0.035, 0.08]

    // Keep hybrid and eye-only mappings independent. Hybrid control can use
    // just a neutral pose, with optional personalised gains learned below.
    static func neutral(_ anchor: Eyes) -> GazeMap {
        GazeMap(reference:anchor, baseline:anchor.inputs,
                coefficients:Array(repeating:.zero,count:anchor.inputs.count),origin:.center,
                fitError:0,rows:Array(repeating:anchor.opening,count:3),hybridPointCount:1)
    }
    static func fitHybrid(_ samples: [Eyes], eyeAssist: Double) -> GazeMap? {
        guard let anchor = samples.first, [1,5,9].contains(samples.count),
              eyeAssist.isFinite, (0...1).contains(eyeAssist),
              samples.allSatisfy({ Hybrid.aligned($0,with:anchor) &&
                                    min($0.opening.x,$0.opening.y) > 0.062 }) else { return nil }
        if samples.count == 1 { return .neutral(anchor) }
        let target = Calibration.hybridTargets(samples.count)
        let raw = samples.map { Hybrid.prediction($0,from:anchor,eyeAssist:eyeAssist) - .center }
        guard let learned = Hybrid.Mapping.fit(raw,to:target) else { return nil }
        let neutral = Self.neutral(anchor)
        return GazeMap(reference:anchor,baseline:anchor.inputs,coefficients:neutral.coefficients,
                       origin:.center,fitError:learned.error,rows:neutral.rows,
                       hybridPointCount:samples.count,mapping:learned)
    }
    func hybridPrediction(_ e: Eyes, eyeAssist: Double) -> Point {
        let raw = Hybrid.prediction(e,from:reference,eyeAssist:eyeAssist)
        guard let mapping else { return raw + correction }
        return Point.center + mapping.apply(raw - .center) + correction
    }
    func recentered(_ sample: Eyes) -> GazeMap {
        guard sample.sensible, min(sample.opening.x,sample.opening.y) > 0.062 else { return self }
        if hybridPointCount == 0 {
            var copy = self
            copy.correction = correction + (Point.center - prediction(sample))
            return copy
        }
        return GazeMap(reference:sample,baseline:sample.inputs,coefficients:coefficients,
                       origin:.center,fitError:fitError,rows:Array(repeating:sample.opening,count:3),
                       hybridPointCount:hybridPointCount,mapping:mapping)
    }
    static func aligned(_ e: Eyes, with ref: Eyes) -> Bool {
        e.sensible && (e.center - ref.center).length < 0.125 && abs(e.roll - ref.roll) < 0.25 &&
        (0.74...1.32).contains(e.span/ref.span) && (e.pose - ref.pose).length < 0.135
    }
    func aligned(_ e: Eyes) -> Bool { Self.aligned(e, with: reference) }
    func prediction(_ e: Eyes) -> Point {
        let x = e.inputs
        return x.indices.reduce(origin + correction) { $0 + coefficients[$1] * ((x[$1]-baseline[$1])/Self.scale[$1]) }
    }
    func openLevel(at y: Double) -> Point {
        let index = ((y-0.105) / 0.395).limited(0,2)
        let i = min(1,Int(index))
        return rows[i] + (rows[i+1] - rows[i]) * (index - Double(i))
    }

    /// Fit two regularised regressions on medians. Horizontal movement comes
    /// primarily from the irises. The eyelids also carry vertical information.
    static func fit(_ s: [Eyes]) -> GazeMap? {
        let targets = Calibration.targets
        guard s.count == targets.count, s.allSatisfy({ $0.sensible && aligned($0, with: s[0]) }) else { return nil }
        let left = [1,7,8], right = [3,4,5]
        let groups = [[1,2,3],[0,4,8],[5,6,7]]
        let rows = groups.map { group in Point.median(group.map { s[$0].opening }) }
        let dx = abs(middle(left.map { s[$0].iris.x }) - middle(right.map { s[$0].iris.x }))
        let dy = abs(middle(groups[0].map { s[$0].iris.y }) - middle(groups[2].map { s[$0].iris.y }))
        guard dx > 0.022, dy > 0.007 || abs(rows[0].average - rows[2].average) > 0.04 else { return nil }
        let n = scale.count
        let base = (0..<n).map { k in s.reduce(0.0) { $0 + $1.inputs[k] } / Double(s.count) }
        let x = s.map { e in (0..<n).map { k in (e.inputs[k] - base[k])/scale[k] } }
        var a = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        var b = Array(repeating: Point.zero, count: n)
        for i in 0..<n {
            for k in x.indices {
                b[i] = b[i] + (targets[k] - .center) * x[k][i]
                for j in 0..<n { a[i][j] += x[k][i] * x[k][j] }
            }
            a[i][i] += [0.065,0.11,0.18,0.23][i]
        }
        // The regularised normal matrix is positive definite.
        for i in 0..<n {
            let d = a[i][i]
            guard d.isFinite && d > 0.000001 else { return nil }
            for j in i..<n { a[i][j] /= d }
            b[i] = b[i] / d
            for k in 0..<n where k != i {
                let f = a[k][i]
                for j in i..<n { a[k][j] -= f * a[i][j] }
                b[k] = b[k] - b[i] * f
            }
        }
        let errors = x.indices.map { i -> Double in
            let p = (0..<n).reduce(Point.center) { $0 + b[$1] * x[i][$1] }
            return (p - targets[i]).length
        }
        let meanError = errors.reduce(0,+) / Double(errors.count)
        guard meanError < 0.19, (errors.max() ?? 1) < 0.44 else { return nil }
        return GazeMap(reference: Eyes.median(s), baseline: base, coefficients: b, origin: .center,
                       fitError: meanError, rows: rows)
    }
}
