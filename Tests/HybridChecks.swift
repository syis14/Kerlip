import Foundation

/// Synthetic, unmirrored image coordinates. No camera or system pointer access.
@main enum HybridChecks {
    static var passed = 0
    static func verify(_ condition: Bool, _ message: String) {
        precondition(condition,message)
        passed += 1
        print("PASS",message)
    }

    /// Small, deliberately flat synthetic mesh with independent in-plane roll and
    /// two known depth slopes. A single erroneous Z landmark must not dominate.
    static func mesh(yaw:Double, pitch:Double, roll:Double, useDepth:Bool = true) -> Eyes {
        var p = Array(repeating:Point.zero,count:478)
        func pair(_ left:Int,_ right:Int,_ x:Double,_ y:Double) {
            p[left] = Point(-x,y)
            p[right] = Point(x,y)
        }
        pair(33,263,80,0)
        pair(133,362,36,0)
        for i in [160,159,158] { p[i] = Point(-58,-5) }
        for i in [144,145,153] { p[i] = Point(-58,5) }
        for i in [385,386,387] { p[i] = Point(58,-5) }
        for i in [380,374,373] { p[i] = Point(58,5) }
        for i in 468...472 { p[i] = Point(-58,0); p[i+5] = Point(58,0) }
        p[1] = Point(0,65)
        for (a,b) in [(54,284),(70,300),(116,345),(50,280),(123,352),(234,454)] {
            pair(a,b,95,35)
        }
        for (a,b) in [(10,10),(151,151),(109,338),(103,332),(104,333),(69,299),(67,297)] {
            pair(a,b,a == b ? 0 : 60,-85)
        }
        for (a,b) in [(152,152),(199,199),(204,424),(187,411),(207,427),(205,425)] {
            pair(a,b,a == b ? 0 : 60,120)
        }
        var z = p.map { $0.x * tan(yaw) + $0.y * tan(pitch) }
        z[234] = 1000
        z[199] = .nan
        let image = p.map { Point(640 + $0.x*cos(roll) - $0.y*sin(roll),
                                   360 + $0.y*cos(roll) + $0.x*sin(roll)) }
        return Eyes.fromMesh(image,frame:Point(1280,720),depths:useDepth ? z : [])!
    }

    static func main() {
        let neutral = mesh(yaw:0,pitch:0,roll:0)
        let right = mesh(yaw:-0.20,pitch:0.12,roll:0.22)
        let left = mesh(yaw:0.20,pitch:-0.12,roll:-0.13)
        verify(Settings().motion == .hybrid,"hybrid mode is the default")
        verify((right.rotation! - Point(-0.20,0.12)).length < 1e-7,"depth slopes recover yaw and pitch despite roll and bad landmarks")
        verify(Hybrid.prediction(neutral,from:neutral) == .center,"neutral gaze stays centred")
        let toward = Hybrid.prediction(right,from:neutral)
        let away = Hybrid.prediction(left,from:neutral)
        verify(toward.x > 0.68 && toward.y > 0.65 && away.x < 0.32 && away.y < 0.35,"unmirrored mesh Z signs produce correct screen directions")
        verify(Eyes.median([right,neutral,right]).rotation == right.rotation,"calibration median keeps depth cues")
        var fallback = mesh(yaw:0,pitch:0,roll:0,useDepth:false)
        fallback.pose = fallback.pose + Point(-0.08,0.06)
        let plain = Hybrid.prediction(fallback,from:neutral)
        verify(fallback.rotation == nil && plain.x > 0.7 && plain.y > 0.7,"2D pose fallback works without depths")
        var far = neutral
        far.span *= 0.80
        verify(abs(Hybrid.distanceRatio(far,from:neutral)-1.25) < 1e-7,"smaller face indicates greater relative distance")
        verify(Hybrid.prediction(far,from:neutral) == .center,"depth change alone does not steer")
        var rotated = right
        rotated.span = neutral.span * cos(right.rotation!.x)
        verify(abs(Hybrid.distanceRatio(rotated,from:neutral)-1) < 1e-7,"yaw foreshortening does not change distance")
        var offset = neutral
        offset.center = Point(0.53,0.39)
        far.center = Point.center + (offset.center - .center)*0.80
        verify((Hybrid.prediction(far,from:offset) - .center).length < 1e-7,"off-axis axial motion is compensated")
        var slide = neutral
        slide.center = slide.center + Point(-0.025,0.015)
        far.center = Point.center + (slide.center - .center)*0.80
        let a = Hybrid.prediction(slide,from:neutral)
        let b = Hybrid.prediction(far,from:neutral)
        verify(a.x > 0.65 && a.y > 0.57 && (a-b).length < 1e-7,"physical head translation scales consistently with distance")
        var gaze = neutral
        gaze.iris = Point(-0.06,0.035)
        let assisted = Hybrid.prediction(gaze,from:neutral)
        verify(assisted.x > 0.60 && assisted.y > 0.59,"eye assist adjusts both axes")
        verify(Hybrid.prediction(gaze,from:neutral,eyeAssist:0) == .center,"zero eye assist permits head-only movement")
        var engine = Controller()
        let map = GazeMap.neutral(neutral)
        var t = 50.0
        @discardableResult func feed(_ eyes:Eyes,_ n:Int) -> [Action] {
            (0..<n).map { _ in
                t += 1/30
                return engine.step(eyes,at:t,using:map,settings:Settings())
            }
        }
        feed(neutral,20)
        feed(right,1)
        feed(neutral,4)
        verify(engine.position == .center,"one-frame spike is rejected")
        feed(right,45)
        let locked = engine.position
        verify(locked.x > 0.68 && locked.y > 0.65,"controller follows head movement")
        var blink = left
        blink.opening = Point(0.02,0.025)
        feed(blink,12)
        let after = feed(neutral,18)
        verify(after.filter { $0 == .single }.count == 1 && engine.position == locked,"blink locks the pre-closure position even if the head moves")
        feed(neutral,30)
        feed(blink,12)
        feed(neutral,6)
        feed(blink,12)
        let second = feed(neutral,20)
        verify(second.filter { $0 == .double }.count == 1 && !second.contains(.single),"hybrid emits a single double click")
        feed(neutral,30)
        feed(blink,12)
        feed(neutral,6)
        var invalid = neutral
        invalid.span *= 0.5
        verify(feed(invalid,1) == [.hold] && !feed(neutral,30).contains(.single),"out-of-range depth cancels pending click")
        verify(feed(blink,42).contains(.pause),"sustained closure pauses hybrid control")
        print("\(passed) hybrid checks passed.")
    }
}
