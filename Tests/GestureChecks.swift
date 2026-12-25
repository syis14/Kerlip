import Foundation

/// Synthetic, unmirrored landmarks. No camera, pointer arming or window switching.
private let origin = Eyes(iris:.zero, opening:Point(0.22,0.21), lidY:-0.03, pose:Point(0.01,0.38),
                          center:.center, span:0.16, roll:0, rotation:Point(0.02,-0.01))

private func face(_ yaw: Double, _ pitch: Double = 0, from ref: Eyes = origin) -> Eyes {
    var e = ref
    let base = ref.rotation!
    e.rotation = base + Point(yaw,pitch)
    e.pose = ref.pose + Point(yaw * 0.40,pitch * 0.375)
    e.span *= cos(base.x + yaw) / cos(base.x)
    return e
}

private func shut(_ e: Eyes) -> Eyes {
    var closed = e
    closed.opening = Point(0.018,0.015)
    return closed
}

private struct SequenceRunner {
    let fps: Int
    let map = GazeMap.neutral(origin)
    var settings = Settings()
    var controller = Controller()
    var time = 0.0
    var events = [Action]()

    init(_ fps: Int) {
        self.fps = fps
        settings.switchWindows = true
    }

    @discardableResult mutating func feed(_ e: Eyes, _ seconds: Double) -> [Action] {
        var actions = [Action]()
        for _ in 0..<max(1,Int((seconds * Double(fps)).rounded())) {
            time += 1 / Double(fps)
            let action = controller.step(e,at:time,using:map,settings:settings)
            if action != .move && action != .hold { events.append(action) }
            actions.append(action)
        }
        return actions
    }
}

@main enum GestureChecks {
    static var failures = 0
    static func check(_ ok: Bool, _ label: String) {
        if !ok { failures += 1; print("FAIL",label) }
    }

    static func turns(_ fps: Int) {
        let left = face(0.46), right = face(-0.46)
        var primed = SequenceRunner(fps)
        primed.feed(origin,0.6)
        for (sample,side,action) in [(right,HeadTurn.Side.right,Action.nextWindow),
                                     (left,.left,.previousWindow)] {
            var run = primed
            let held = run.feed(sample,0.7)
            check(held.allSatisfy { $0 == .hold } && run.controller.position == .center &&
                  run.controller.turn.state == .returning(side), "pointer held until return \(side) \(fps)")
            run.feed(origin,0.25)
            check(run.events == [action], "exactly one switch on return \(side) \(fps)")
            run.feed(sample,0.7)
            run.feed(origin,1.0)
            check(run.events == [action], "cooldown \(side) \(fps)")
            run.feed(sample,0.7)
            run.feed(origin,1.0)
            check(run.events == [action,action], "rearm \(side) \(fps)")
        }

        func cancelled(_ name: String, _ sequence: (inout SequenceRunner) -> Void) {
            var run = primed
            sequence(&run)
            run.feed(origin,1)
            check(run.events.isEmpty, "\(name) must not click or switch at \(fps) fps")
        }
        var disagreement = right
        disagreement.pose = left.pose
        var missingZ = right
        missingZ.rotation = nil
        cancelled("disabled") { $0.settings.switchWindows = false; $0.feed(right,0.7) }
        cancelled("starts turned") { $0 = SequenceRunner(fps); $0.feed(right,0.7) }
        cancelled("short hold") { $0.feed(right,0.38) }
        cancelled("ordinary aiming") { $0.feed(face(0.26),0.8) }
        cancelled("opposite nose") { $0.feed(disagreement,0.7) }
        cancelled("opposite return") { $0.feed(right,0.7); $0.feed(left,0.3) }
        cancelled("delayed return") { $0.feed(right,2.8) }
        cancelled("missing depth") { $0.feed(right,0.7); $0.feed(missingZ,0.1) }
        cancelled("camera gap") { $0.feed(right,0.7); $0.time += 0.4 }
        cancelled("eye closure before turn") { $0.feed(shut(left),0.65); $0.feed(left,0.7) }
        cancelled("closed while holding") { $0.feed(right,0.3); $0.feed(shut(right),0.36); $0.feed(right,0.6) }
        cancelled("closed on return") { $0.feed(right,0.7); $0.feed(shut(origin),0.36) }

        // A smooth turn must still work after passing through the normal aiming range.
        var gradual = primed
        gradual.feed(face(-0.18),0.15)
        gradual.feed(face(-0.32),0.15)
        gradual.feed(right,0.75)
        gradual.feed(face(-0.28),0.15)
        gradual.feed(origin,0.4)
        check(gradual.events == [.nextWindow], "gradual turn and return \(fps)")

        cancelled("turned with excessive pitch after a deliberate blink") {
            $0.feed(shut(origin),0.36)
            $0.feed(origin,0.35)
            $0.feed(face(0.46,0.30),0.7)
        }
        var pending = primed
        pending.feed(shut(origin),0.36)
        pending.feed(origin,0.35)
        check(pending.controller.blink.firstUp != nil, "pending blink \(fps)")
        pending.feed(left,0.7)
        pending.feed(origin,1)
        check(pending.events == [.previousWindow], "turn cancels pending click \(fps)")
        var pause = primed
        pause.settings.enableClicks = false
        pause.feed(left,0.7)
        pause.feed(shut(left),1.5)
        pause.feed(origin,1)
        check(pause.events == [.pause], "long closure pauses even with clicks disabled \(fps)")
    }

    static func smoothing(_ fps: Int) {
        func jitter(_ smoothing: Double) -> Double {
            var run = SequenceRunner(fps)
            run.settings.smoothing = smoothing
            run.feed(origin,0.6)
            var energy = 0.0
            for i in 0..<(3 * fps) {
                let phase = 4 * Double.pi * Double(i) / Double(fps)
                run.feed(face(0.014*sin(phase),0.008*cos(phase)),0)
                let d = run.controller.position - .center
                energy += d.dot(d)
            }
            let target = face(-0.20)
            run.feed(target,0.4)
            let error = (run.controller.position - Hybrid.prediction(target,from:origin)).length
            check(error < 0.05, "step error \(error) after 400 ms at \(fps) fps, smoothing \(smoothing)")
            return sqrt(energy / Double(3 * fps))
        }
        let low = jitter(0), high = jitter(1)
        check(low > 0 && high < 0.65 * low, "jitter RMS \(low) → \(high) at \(fps) fps")
    }

    static func practice(_ count: Int, fps: Int) {
        let desk = Desk()
        desk.settings.hybridPoints = count
        desk.settings.switchWindows = true
        desk.stage = .starting
        var t = desk.clock
        func send(_ reading: Reading, _ seconds: Double = 0) {
            for _ in 0..<max(1,Int((seconds * Double(fps)).rounded())) {
                t += 1 / Double(fps)
                desk.receive(reading,at:t)
            }
        }
        var ref = origin
        var scale = 0.38
        func aim(_ p: Point) -> Reading {
            let d = p - .center
            return .eyes(face(-d.x*scale,d.y*0.33,from:ref))
        }
        func fit() {
            check(desk.stage == .calibrating && desk.calibration.total == count, "begin \(count) targets")
            for _ in 0..<(20 * fps) where desk.stage == .calibrating { send(aim(desk.calibration.target)) }
            check(desk.stage == .practice && desk.calibrated && desk.canStart && desk.turnAvailable,
                  "practice after \(count) targets, \(fps) fps. \(desk.note) \(desk.hint)")
        }
        func verifyAim() {
            let p = Point(0.82,0.70)
            send(aim(p),1)
            check((desk.position - p).length < 0.04, "\(count) targets, held-out aim \(desk.position) at \(fps) fps")
        }
        send(.eyes(ref))
        desk.calibrate()
        fit()
        guard desk.stage == .practice else { return }
        verifyAim()
        send(.eyes(ref),0.8)
        send(.eyes(face(-0.46)),0.7)
        check(!desk.turnMessage.isEmpty, "practice turn prompt")
        send(.missing)
        check(!desk.canStart && desk.turnMessage.isEmpty && !desk.pending, "tracking loss clears turn")
        send(.eyes(ref),1)
        check(desk.gesture.isEmpty, "tracking loss cancels switch")
        send(.eyes(face(0.46)),0.7)
        send(.multiple)
        send(.eyes(ref),1)
        check(desk.gesture.isEmpty && desk.stage == .practice, "extra face cancels switch")
        for (yaw,side) in [(-0.46,HeadTurn.Side.right),(0.46,.left)] {
            send(.eyes(face(yaw)),0.7)
            send(.eyes(ref),1)
            check(desk.gesture == desk.settings.turnMode.caption(for:side == .left ? .previousWindow : .nextWindow) && desk.stage == .practice &&
                  desk.clicks == 0 && desk.doubles == 0, "simulate \(side) switch in practice")
        }
        ref.center.x += 0.25
        ref.span *= 0.83
        send(.eyes(ref))
        check(!desk.canStart, "old baseline no longer valid")
        desk.calibrate(centerOnly:true)
        check(desk.stage == .centering && desk.calibration.singlePoint, "single-point recenter")
        send(.eyes(ref),1.8)
        check(desk.stage == .practice && desk.canStart && desk.position == .center &&
              abs(desk.distance-1) < 0.001, "recenter resumes practice")
        verifyAim()
        guard desk.stage == .practice else { return }
        scale = 0.27
        desk.recalibrate()
        fit()
        verifyAim()
        desk.dismiss()
        desk.settings.hybridPoints = count == 5 ? 9 : 5
        check(desk.stage == .setup && !desk.calibrated, "independent profiles")
        desk.settings.hybridPoints = count
        check(desk.stage == .ready && desk.calibrated, "restore \(count)-point profile")
    }

    static func main() {
        check(Settings().turnMode == .desktops, "default target is Spaces")
        check(TurnMode.windows.caption(for:.nextWindow).hasPrefix("Tetingkap"),"same-desktop option")
        check(!Settings().switchWindows, "window switching is opt-in")
        for fps in [15,30,60] {
            turns(fps)
            smoothing(fps)
            for count in [5,9] { practice(count,fps:fps) }
        }
        if failures != 0 { exit(1) }
        print("PASS synthetic turns, cancellations, click suppression, pause, smoothing and 5/9-point practice at 15/30/60 fps.")
    }
}
