import Foundation

extension Double {
    func limited(_ low: Double, _ high: Double) -> Double { min(high, max(low, self)) }
}

struct Point: Equatable {
    var x: Double
    var y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static let zero = Point(0, 0)
    static let center = Point(0.5, 0.5)
    var length: Double { hypot(x, y) }
    var average: Double { (x + y) * 0.5 }
    var valid: Bool { x.isFinite && y.isFinite }
    var bounded: Point { Point(x.limited(0, 1), y.limited(0, 1)) }
    func dot(_ p: Point) -> Double { x * p.x + y * p.y }
    static func +(a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y) }
    static func -(a: Point, b: Point) -> Point { Point(a.x - b.x, a.y - b.y) }
    static func *(a: Point, s: Double) -> Point { Point(a.x * s, a.y * s) }
    static func /(a: Point, s: Double) -> Point { a * (1 / s) }
    static func median(_ points: [Point]) -> Point {
        Point(middle(points.map(\.x)), middle(points.map(\.y)))
    }
}

func middle(_ values: [Double]) -> Double {
    if values.isEmpty { return 0 }
    let sorted = values.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) * 0.5
}

/// Eye coordinates are measured in eye widths relative to the eye-corner line.
/// Camera coordinates are unmirrored. Positive X is image right, positive Y is down.
struct Eyes {
    var iris: Point
    var opening: Point
    var lidY: Double
    var pose: Point
    var center: Point
    var span: Double
    var roll: Double
    var rotation: Point? = nil
    var frameAspect: Double = 16.0 / 9.0

    var inputs: [Double] { [iris.x, iris.y, lidY, opening.average] }
    var sensible: Bool {
        inputs.allSatisfy(\.isFinite) && center.valid && pose.valid && roll.isFinite &&
        span.isFinite && span > 0.02 && frameAspect.isFinite && frameAspect > 0 &&
        abs(iris.x) < 0.48 && abs(iris.y) < 0.46 &&
        min(opening.x, opening.y) >= 0 && max(opening.x, opening.y) < 0.82
    }
    static func median(_ items: [Eyes]) -> Eyes {
        let turns = items.compactMap(\.rotation).filter(\.valid)
        return Eyes(iris: .median(items.map(\.iris)), opening: .median(items.map(\.opening)),
             lidY: middle(items.map(\.lidY)), pose: .median(items.map(\.pose)),
             center: .median(items.map(\.center)), span: middle(items.map(\.span)), roll: middle(items.map(\.roll)),
             rotation: turns.count > items.count / 2 ? .median(turns) : nil,
             frameAspect: middle(items.map(\.frameAspect)))
    }

    /// Estimate yaw and pitch in radians from the mesh's relative Z. Pitch includes
    /// facial shape, so it is used only as a difference from the person's baseline.
    /// The mesh uses smaller Z for nearer points, so a positive slope toward
    /// image right or down corresponds to turning toward that side of the image.
    private static func orientation(_ p: [Point], _ z: [Double], width: Double,
                                    right: Point, down: Point) -> Point? {
        guard z.count >= 468 else { return nil }
        let sides = [(33,263), (54,284), (70,300), (116,345), (50,280), (123,352), (234,454)]
        // Average left and right before estimating pitch to reduce yaw coupling.
        let vertical = [(10,10,152,152), (151,151,199,199), (109,338,204,424),
                        (103,332,187,411), (104,333,207,427), (69,299,205,425), (67,297,50,280)]
        func slope(_ run: Double, _ rise: Double) -> Double? {
            guard run.isFinite, rise.isFinite, run > width * 0.5, abs(rise) < run else { return nil }
            return atan2(rise,run)
        }
        let yaw = sides.compactMap { l,r in slope((p[r]-p[l]).dot(right), z[r]-z[l]) }
        let pitch = vertical.compactMap { a,b,c,d -> Double? in
            let run = ((p[c]-p[a]) + (p[d]-p[b])).dot(down) / 2
            return slope(run, ((z[c]-z[a]) + (z[d]-z[b])) / 2)
        }
        guard yaw.count >= 4, pitch.count >= 4 else { return nil }
        return Point(middle(yaw),middle(pitch))
    }

    // XY and optional relative Z are in the same pixel units.
    static func fromMesh(_ p: [Point], frame: Point, depths: [Double] = []) -> Eyes? {
        guard p.count >= 478, frame.x > 0, frame.y > 0 else { return nil }
        let axis = p[263] - p[33]
        let width = axis.length
        guard width > 0.01 else { return nil }
        let right = axis / width
        let down = Point(-right.y, right.x)
        let mid = (p[33] + p[263]) / 2
        func feature(_ a: Int, _ b: Int, _ iris: Int, _ top: [Int], _ bottom: [Int]) -> (Point, Double, Double)? {
            let eyeWidth = (p[b] - p[a]).dot(right)
            guard eyeWidth / width > 0.15, eyeWidth / width < 0.40 else { return nil }
            let origin = (p[a] + p[b]) / 2
            func height(_ indices: [Int]) -> Double {
                indices.reduce(0) { $0 + (p[$1] - origin).dot(down) } / (Double(indices.count) * eyeWidth)
            }
            // Combine the predicted centre with the mean of the four iris rim points.
            let rim = (p[iris+1] + p[iris+2] + p[iris+3] + p[iris+4]) / 4
            let delta = ((p[iris] + rim) / 2 - origin) / eyeWidth
            let upper = height(top), lower = height(bottom)
            return (Point(delta.dot(right), delta.dot(down)), max(0,lower - upper), (lower + upper) / 2)
        }
        guard let l = feature(33,133,468,[160,159,158],[144,145,153]),
              let r = feature(362,263,473,[385,386,387],[380,374,373]),
              abs(l.0.x - r.0.x) < 0.32, abs(l.0.y - r.0.y) < 0.26 else { return nil }
        let nose = (p[1] - mid) / width
        let result = Eyes(iris: (l.0 + r.0) / 2, opening: Point(l.1,r.1), lidY: (l.2 + r.2) / 2,
                          pose: Point(nose.dot(right), nose.dot(down)), center: Point(mid.x/frame.x,mid.y/frame.y),
                          span: width/frame.x, roll: atan2(right.y,right.x),
                          rotation: orientation(p,depths,width:width,right:right,down:down),
                          frameAspect: frame.x/frame.y)
        return result.sensible ? result : nil
    }
}

enum Reading {
    case eyes(Eyes)
    case missing, multiple, tooFar, turned, waiting
    var hint: String {
        switch self {
        case .eyes: return "Kedua-dua mata dikesan"
        case .missing: return "Pandang kamera dan pastikan muka jelas."
        case .multiple: return "Pastikan hanya satu muka dalam bingkai."
        case .tooFar: return "Duduk sedikit lebih dekat dengan skrin."
        case .turned: return "Hadapkan muka ke skrin dan tegakkan kepala."
        case .waiting: return "Menunggu imej kamera…"
        }
    }
}
