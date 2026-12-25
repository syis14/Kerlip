import Foundation
import AppKit

@main enum Checks {
    static var passed = 0
    static func check(_ ok: @autoclosure () -> Bool, _ message: String) {
        guard ok() else { fatalError("Failed: \(message)") }
        print("PASS",message)
        passed += 1
    }
    static func reading(at p: Point, noise: Double = 0) -> Eyes {
        let dx = p.x-0.5, dy = p.y-0.5
        return Eyes(iris: Point(-dx*0.15+noise,0.078*dy + 0.005*dx + noise),
                    opening: Point(0.224-0.095*dy+noise,0.214-0.10*dy+noise),
                    lidY: dy*0.066+noise, pose: Point(0.02,0.38),center:Point(0.50,0.42),span:0.164,roll:0.035)
    }
    static func main() {
        let shut = Point(0.14,0.17), open = Point(0.90,1.05), wink = Point(0.17,0.95)
        func trace(_ phases: [(Double,Point)], rate: Double = 30, enabled: Bool = true, minimum: Double = 0.28) -> [Action] {
            var detector = Blink(), events = [Action](), t = 1.0
            for (duration, ratio) in phases {
                for _ in 0..<Int((duration*rate).rounded()) {
                    let a = detector.step(ratio,at:t,minimum:minimum,enabled:enabled)
                    if a != .move && a != .hold { events.append(a) }
                    t += 1/rate
                }
            }
            return events
        }
        let one = [(0.55,open),(0.38,shut),(0.9,open)]
        let two = [(0.55,open),(0.39,shut),(0.24,open),(0.36,shut),(0.86,open)]
        for rate: Double in [15,24,30,60] {
            check(trace(one,rate:rate) == [.single],"one intentional closure at \(rate) fps")
            check(trace(two,rate:rate) == [.double],"double without speculative single at \(rate) fps")
            check(trace([(0.5,open),(0.12,shut),(0.3,open),(0.1,shut),(0.9,open)],rate:rate).isEmpty,"natural blinks filtered at \(rate) fps")
        }
        check(trace([(0.5,open),(0.5,wink),(0.9,open)]).isEmpty,"wink ignored")
        check(trace([(0.5,open),(0.39,shut),(0.4,open)]).isEmpty,"single waits for pair")
        check(trace([(0.5,open),(1.0,shut),(0.8,open)]).isEmpty,"longer than maximum is not a click")
        check(trace([(0.5,open),(1.36,shut),(0.9,open)]) == [.pause],"long closure pauses")
        check(trace([(0.5,open),(0.36,shut),(0.2,open),(1.4,shut),(0.8,open)]) == [.pause],"hold cancels pending click")
        check(trace([(0.37,shut),(1,open)]).isEmpty,"starting with closed eyes is inert")
        check(trace(two,enabled:false).isEmpty,"movement only suppresses clicks")
        check(trace(one,minimum:0.49).isEmpty,"adjustable minimum respected")
        check(trace([(0.5,open),(0.36,shut),(1.25,open),(0.4,shut),(0.9,open)]) == [.single,.single],"separate singles")
        var lost = Blink()
        for i in 0..<31 { _ = lost.step(i < 15 || i >= 26 ? open : shut,at:Double(i)/30,minimum:0.28,enabled:true) }
        check(lost.firstUp != nil,"pending before camera gap")
        let postGap = (0..<30).map { lost.step(open,at:1.5+Double($0)/30,minimum:0.28,enabled:true) }
        check(!postGap.contains(.single) && !postGap.contains(.double) && lost.firstUp == nil,"frame gap cancels pending")
        var cal = Calibration()
        var t = 10.0
        for _ in 0..<800 {
            if cal.done { break }
            _ = cal.update(reading(at:cal.target,noise:sin(t*20)*0.003),time:t)
            t += 1/30
        }
        check(cal.done && cal.samples.count == 9,"nine timed targets")
        check((12...15).contains(t-10),"calibration sample duration")
        let map = GazeMap.fit(cal.samples)!
        check(map.fitError < 0.035,"calibration fit on controlled input")
        let independent = [Point(0.25,0.35),Point(0.65,0.25),Point(0.8,0.7)]
        check(independent.allSatisfy { (map.prediction(reading(at:$0))-$0).length < 0.04 },"interpolation with inverted camera X")
        check(GazeMap.fit(Array(repeating:cal.samples[0],count:9)) == nil,"flat calibration rejected")
        var bad = cal.samples
        bad[1].iris.x = .nan
        check(GazeMap.fit(bad) == nil,"nonfinite feature rejected")
        var turned = reading(at:.center)
        turned.pose = Point(0.4,0.5)
        check(!map.aligned(turned),"head turn blocked")
        check(Eyes.fromMesh([],frame:Point(640,480)) == nil,"invalid mesh rejected")
        var engine = Controller()
        var settings = Settings(motion:.direct)
        func advance(_ count:Int,_ sample: Eyes) -> [Action] {
            (0..<count).map { _ in
                defer { t += 1/30 }
                return engine.step(sample,at:t,using:map,settings:settings)
            }
        }
        let upright = reading(at:Point(0.80,0.20))
        _ = advance(45,upright)
        check(engine.position.x > 0.75 && engine.position.y < 0.25,"eye motion moves both pointer axes")
        var shutFrame = reading(at:Point(0.20,0.80))
        shutFrame.opening = Point(0.015,0.021)
        let locked = engine.position
        _ = advance(11,shutFrame)
        _ = advance(8,reading(at:.center))
        check(engine.position == locked,"position locked during blink and pairing window")
        _ = advance(12,shutFrame)
        let result = advance(1,upright)
        check(result == [.double] && engine.position == locked,"double uses original location")
        _ = advance(30,upright)
        _ = advance(12,shutFrame)
        _ = advance(2,upright)
        engine.interrupt()
        check(!advance(30,upright).contains(.single),"tracking loss cancels click")
        let before = engine.position
        check(advance(5,turned).allSatisfy { $0 == .hold } && engine.position == before,"head turn freezes pointer")
        settings.motion = .steer
        engine.reset()
        _ = advance(45,reading(at:.center))
        check(engine.position == .center,"steering dead zone")
        _ = advance(75,reading(at:Point(0,0.5)))
        check(engine.position.x < 0.01,"steering reaches left edge")
        _ = advance(125,reading(at:Point(1,1)))
        check(engine.position == Point(1,1),"steering clamps to display")
        var narrow = cal.samples
        for i in [5,6,7] { narrow[i].opening = Point(0.115,0.117) }
        if let personal = GazeMap.fit(narrow) {
            var down = Controller()
            for i in 0..<60 {
                let _ = down.step(i < 20 ? narrow[0] : narrow[6], at:Double(i)/30,using:personal,settings:Settings(motion:.direct))
            }
            check(down.position.y > 0.75 && down.blink.closedAt == nil,"downward gaze with narrow eyelids does not look like a blink")
        } else { fatalError("Narrow eye sample could not calibrate") }
        let screen = CGRect(x:-1470,y:112,width:1470,height:956)
        check(Pointer.location(Point(-1,1.1),in:screen) == CGPoint(x:-1470,y:1067),"global screen offset and clamp")
        let location = CGPoint(x:510,y:301)
        let single = Pointer.clicks(at:location,double:false,source:nil)
        let double = Pointer.clicks(at:location,double:true,source:nil)
        check(single.map(\.type) == [.leftMouseDown,.leftMouseUp],"single event pair")
        check(double.map(\.type) == [.leftMouseDown,.leftMouseUp,.leftMouseDown,.leftMouseUp],"two complete mouse event pairs")
        check(double.map { $0.getIntegerValueField(.mouseEventClickState) } == [1,1,2,2],"Quartz double click state")
        check(double.allSatisfy { $0.location == location && $0.flags.isEmpty },"event position and modifiers")
        for forward in [false,true] {
            let keys = Pointer.spaceShortcut(forward:forward,source:nil)
            check(keys.map(\.type) == [.keyDown,.keyUp],"complete shortcut for Spaces")
            check(keys.allSatisfy { $0.flags == .maskControl && $0.getIntegerValueField(.keyboardEventKeycode) == (forward ? 124 : 123) },
                  "only Control and the intended arrow for Spaces")
        }
        print("\(passed) checks passed. No camera used or input events posted.")
    }
}
