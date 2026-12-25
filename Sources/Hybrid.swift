import Foundation

/// One-point head control with a bounded iris contribution. All displacements
/// are relative to the neutral sample. No camera intrinsics or metric depth
/// are assumed.
enum Hybrid {
    /// Eye-corner span shrinks as a person moves away. Correct the apparent
    /// shortening due to head turn before comparing widths with the baseline.
    static func distanceRatio(_ e: Eyes, from ref: Eyes) -> Double {
        guard e.span > 0, ref.span > 0 else { return 1 }
        var ratio = ref.span / e.span
        if let current = e.rotation, let start = ref.rotation, current.valid, start.valid {
            ratio *= cos(current.x.limited(-0.65,0.65)) / cos(start.x.limited(-0.65,0.65))
        }
        return ratio
    }

    static func aligned(_ e: Eyes, with ref: Eyes) -> Bool {
        guard e.sensible, ref.sensible, (e.center - ref.center).length < 0.24,
              abs(e.roll - ref.roll) < 0.38, (e.pose - ref.pose).length < 0.265,
              (0.60...1.65).contains(distanceRatio(e,from:ref)) else { return false }
        if let current = e.rotation, let start = ref.rotation, current.valid, start.valid {
            let turn = current - start
            return abs(turn.x) < 0.56 && abs(turn.y) < 0.45
        }
        return true
    }

    /// Project a small turn, a lateral head shift, and a gaze adjustment onto
    /// the display. A depth change by itself should leave the pointer still.
    static func prediction(_ e: Eyes, from ref: Eyes, eyeAssist: Double = 0.4) -> Point {
        let distance = distanceRatio(e,from:ref).limited(0.60,1.65)
        let nose = e.pose - ref.pose
        // The nose projection also works on a frame without usable Z estimates.
        let projected = Point(nose.x * 2.4, nose.y * 2.6)
        var turn = projected
        if let current = e.rotation, let start = ref.rotation, current.valid, start.valid {
            let measured = current - start
            turn = measured * 0.70 + projected * 0.30
        }

        // At an off-centre starting position, leaning closer may also move the
        // face radially outward in the image. Subtract only the part actually
        // observed along that path. A stationary image centre remains stationary.
        var shift = e.center - ref.center
        let radial = (ref.center - .center) * (1/distance - 1)
        let energy = radial.dot(radial)
        if energy > 1e-10 {
            shift = shift - radial * ((shift.dot(radial)/energy).limited(0,1))
        }
        // Both axes are now in eye-corner spans, corrected for camera aspect.
        let translation = Point(shift.x, shift.y/e.frameAspect) * (distance/ref.span)
        let head = Point(turn.x * 1.65 + translation.x,
                         turn.y * 2.20 + translation.y * 1.5)

        // Small eye motion supports aiming without allowing unstable iris data
        // to throw the pointer across the display. Never steer with eyelid height.
        func trim(_ delta: Double, _ sensitivity: Double) -> Double {
            let value = max(0,abs(delta) - 0.004) * sensitivity
            return (delta < 0 ? -1 : 1) * value.limited(0,0.50)
        }
        let iris = e.iris - ref.iris
        let assist = Point(trim(iris.x,6.0),trim(iris.y,9.0)) * eyeAssist.limited(0,1)
        let movement = head + assist
        // AVFoundation supplies unmirrored video. Screen right is image left.
        return Point(0.5 - movement.x,0.5 + movement.y)
    }
}

extension Hybrid {
    /// A centre-anchored map from relative hybrid displacement to screen offset.
    /// Users may turn more easily to one side or nod further than they can look
    /// up. Estimate each direction separately, then correct mild cross-axis drift.
    struct Mapping {
        private let negative: Point
        private let positive: Point
        private let xRow: Point
        private let yRow: Point
        let error: Double

        private static func scaled(_ p: Point, negative: Point, positive: Point) -> Point {
            Point(p.x * (p.x < 0 ? negative.x : positive.x),
                  p.y * (p.y < 0 ? negative.y : positive.y))
        }
        func apply(_ raw: Point) -> Point {
            let p = Self.scaled(raw,negative:negative,positive:positive)
            return Point(xRow.dot(p),yRow.dot(p))
        }

        static func fit(_ raw: [Point], to targets: [Point]) -> Mapping? {
            guard raw.count == targets.count, raw.count == 5 || raw.count == 9,
                  raw.allSatisfy(\.valid), targets.allSatisfy(\.valid) else { return nil }
            let offsets = targets.map { $0 - .center }
            func gain(for axis: KeyPath<Point,Double>, sign: Double) -> Double? {
                let indices = offsets.indices.filter { sign * offsets[$0][keyPath:axis] > 0.1 }
                guard indices.count >= 2 else { return nil }
                let observed = middle(indices.map { sign * raw[$0][keyPath:axis] })
                let wanted = middle(indices.map { sign * offsets[$0][keyPath:axis] })
                // Reject missing or reversed motion. Cap amplification of very
                // small movements, which otherwise magnifies frame jitter.
                guard observed > 0.06, observed < 1.55 else { return nil }
                return (wanted / observed).limited(0.28,4.0)
            }
            guard let left = gain(for:\.x,sign:-1), let right = gain(for:\.x,sign:1),
                  let up = gain(for:\.y,sign:-1), let down = gain(for:\.y,sign:1) else { return nil }
            let negative = Point(left,up), positive = Point(right,down)
            let u = raw.map { scaled($0,negative:negative,positive:positive) }
            var rowX = Point(1,0), rowY = Point(0,1)
            // Two robust least-squares passes. The identity prior favours an
            // axis-aligned map when the data do not support extra correction.
            for _ in 0..<2 {
                let prior = 0.08
                var xx = prior, xy = 0.0, yy = prior
                var bx = Point(prior,0), by = Point(0,prior)
                for i in u.indices {
                    let p = u[i]
                    let residual = Point(rowX.dot(p),rowY.dot(p)) - offsets[i]
                    let w = 0.13 / max(0.13,residual.length)
                    xx += w * p.x * p.x
                    xy += w * p.x * p.y
                    yy += w * p.y * p.y
                    bx = bx + offsets[i] * (w*p.x)
                    by = by + offsets[i] * (w*p.y)
                }
                let det = xx*yy - xy*xy
                guard det.isFinite, det > 1e-8 else { return nil }
                let colX = (bx*yy - by*xy) / det
                let colY = (by*xx - bx*xy) / det
                rowX = Point(colX.x,colY.x)
                rowY = Point(colX.y,colY.y)
            }
            guard (0.65...1.35).contains(rowX.x), (0.65...1.35).contains(rowY.y),
                  abs(rowX.y) < 0.55, abs(rowY.x) < 0.55,
                  rowX.x*rowY.y - rowX.y*rowY.x > 0.48 else { return nil }
            let errors = u.indices.dropFirst().map { i in
                (Point(rowX.dot(u[i]),rowY.dot(u[i])) - offsets[i]).length
            }
            let mean = errors.reduce(0,+) / Double(errors.count)
            guard mean < 0.16, (errors.max() ?? 1) < 0.375 else { return nil }
            return Mapping(negative:negative,positive:positive,xRow:rowX,yRow:rowY,error:mean)
        }
    }
}
