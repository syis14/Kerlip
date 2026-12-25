import Foundation

/// Controlled head and eye responses, with no camera or pointer access.
@main enum MappingChecks {
    static var passed = 0
    static func verify(_ condition: Bool, _ message: String) {
        precondition(condition,message)
        passed += 1
        print("PASS",message)
    }
    static let neutral = Eyes(iris:Point(0.009,-0.03),opening:Point(0.22,0.21),lidY:-0.03,
                              pose:Point(0.015,0.41),center:Point(0.5,0.43),span:0.17,roll:0.02)

    // This user moves a little further to the right and down, with slight
    // cross-axis coupling. The iris contributes independently of the head.
    static func reading(_ p: Point, from ref: Eyes = neutral, noise: Double = 0) -> Eyes {
        let d = p - .center
        let x = d.x * (d.x < 0 ? 0.47 : 0.79) + 0.095*d.y
        let y = d.y * (d.y < 0 ? 0.59 : 0.92) + 0.073*d.x
        var e = ref
        e.pose = e.pose + Point(-x / (1.65*2.4) + noise,y / (2.2*2.6) - noise)
        e.iris = e.iris + Point(-d.x * 0.081 + noise,d.y * 0.055 - noise)
        return e
    }
    static func main() {
        let assist = 0.4
        let direct = Calibration()
        verify(direct.total == 9 && !direct.singlePoint,"legacy eye-only targets")
        verify(Calibration(singlePoint:true).total == 1,"legacy recentring")
        let one = GazeMap.fitHybrid([neutral],eyeAssist:assist)!
        let right = reading(Point(0.84,0.35))
        verify(one.hybridPointCount == 1 && one.hybridPrediction(right,eyeAssist:assist) ==
               Hybrid.prediction(right,from:neutral,eyeAssist:assist),"single-point profile preserves original control")
        verify(GazeMap.fitHybrid([],eyeAssist:assist) == nil &&
               GazeMap.fitHybrid([neutral,neutral],eyeAssist:assist) == nil &&
               GazeMap.fitHybrid([neutral],eyeAssist:.nan) == nil,"invalid counts and nonfinite settings rejected")
        verify(Calibration(hybridPoints:5).total == 5 &&
               Set(Calibration.hybridTargets(5).map { Int($0.x*100)*100 + Int($0.y*100) }).count == 5,
               "five distinct targets")
        verify(Calibration.hybridTargets(9) == Calibration.targets,"nine points match established grid")
        for n in [1,5,9] {
            for fps in [15.0,30.0,60.0] {
                var cal = Calibration(hybridPoints:n,eyeAssist:assist)
                var t = 0.0
                while !cal.done && t < 20 {
                    _ = cal.update(reading(cal.target,noise:0.001*sin(t*30)),time:t)
                    t += 1/fps
                }
                verify(cal.done && cal.samples.count == n && cal.total == n &&
                       GazeMap.fitHybrid(cal.samples,eyeAssist:assist) != nil,
                       "\(n) targets with jitter at \(Int(fps)) fps")
            }
        }
        var stalled = Calibration(hybridPoints:5)
        var hint: String?
        for i in 0..<100 { hint = stalled.update(neutral,time:Double(i)/30) }
        verify(stalled.samples.count == 1 && hint?.contains("kiri") == true,"stationary gaze at first corner gets a direction hint")
        for i in 100..<135 { _ = stalled.update(reading(stalled.target),time:Double(i)/30) }
        verify(stalled.samples.count == 2,"target continues once motion is present")
        for i in 135..<144 { _ = stalled.update(reading(stalled.target),time:Double(i)/30) }
        let snapshot = stalled.progress
        var closed = neutral
        closed.opening = Point(0.01,0.02)
        for i in 144..<147 { _ = stalled.update(closed,time:Double(i)/30) }
        verify(stalled.progress == snapshot && snapshot > 0,"blink pauses only the current sample")
        stalled.suspend(at:4.92,multiple:true)
        verify(stalled.progress == 0 && stalled.samples.count == 2,"multiple faces discard only the current point")

        for n in [5,9] {
            let targets = Calibration.hybridTargets(n)
            let points = targets.map { reading($0) }
            let map = GazeMap.fitHybrid(points,eyeAssist:assist)!
            verify(map.hybridPointCount == n && map.fitError < 0.04,"\(n)-point fit learns directional gains")
            let test = [Point(0.20,0.42),Point(0.5,0.79),Point(0.68,0.28),Point(0.88,0.70)]
            let initial = test.map { (one.hybridPrediction(reading($0),eyeAssist:assist)-$0).length }
            let learned = test.map { (map.hybridPrediction(reading($0),eyeAssist:assist)-$0).length }
            verify(learned.reduce(0,+) < initial.reduce(0,+) * 0.6 && learned.max()! < 0.05,
                   "\(n)-point interpolation improves held-out synthetic positions")
            var ref = neutral
            ref.iris = Point(-0.018,0.003)
            ref.pose = Point(-0.024,0.39)
            ref.center = Point(0.47,0.51)
            ref.span = 0.12
            let fresh = map.recentered(ref)
            verify(fresh.hybridPointCount == n && fresh.hybridPrediction(ref,eyeAssist:assist) == .center &&
                   test.allSatisfy { (fresh.hybridPrediction(reading($0,from:ref),eyeAssist:assist) -
                    map.hybridPrediction(reading($0),eyeAssist:assist)).length < 0.00001 },
                   "\(n)-point mapping survives a new pose and distance")
            let headOnly = GazeMap.fitHybrid(points,eyeAssist:0)!
            var still = neutral
            still.iris = Point(0.05,0.04)
            verify(headOnly.hybridPrediction(still,eyeAssist:0) == .center,"\(n)-point head-only control ignores iris")
            verify(GazeMap.fitHybrid(Array(repeating:neutral,count:n),eyeAssist:assist) == nil,
                   "\(n)-point flat response rejected")
            let wrong = targets.map { reading(Point(1-$0.x,$0.y)) }
            verify(GazeMap.fitHybrid(wrong,eyeAssist:assist) == nil,"\(n)-point reversed response rejected")
            var broken = points
            broken[1] = reading(Point(0.9,0.9))
            verify(GazeMap.fitHybrid(broken,eyeAssist:assist) == nil,"\(n)-point contradictory corner rejected")
            broken[1] = closed
            verify(GazeMap.fitHybrid(broken,eyeAssist:assist) == nil,"\(n)-point closed eye sample rejected")
            broken[1] = neutral
            broken[1].span = .nan
            verify(GazeMap.fitHybrid(broken,eyeAssist:assist) == nil,"\(n)-point nonfinite input rejected")
        }
        print("\(passed) calibration mapping checks passed.")
    }
}
