import AppKit
import Foundation

/// Feed controlled landmarks through the full Desk workflow. Never arm the pointer.
@main enum Workflow {
    static func main() {
        let desk = Desk()
        desk.settings.hybridPoints = 1
        precondition(desk.hybrid)
        desk.stage = .starting
        var t = desk.clock
        func sample(_ p: Point) -> Eyes {
            let dx = p.x-0.5, dy = p.y-0.5
            return Eyes(iris:Point(-0.15*dx,0.064*dy), opening:Point(0.23-0.12*dy,0.217-0.11*dy),
                        lidY:0.07*dy,pose:Point(0.01,0.38),center:.center,span:0.16,roll:0.01)
        }
        func send(_ r: Reading, times: Int = 1) {
            for _ in 0..<times {
                t += 1/30
                desk.receive(r,at:t)
            }
        }
        let open = Reading.eyes(sample(.center))
        var lids = sample(.center)
        lids.opening = Point(0.021,0.018)
        let closed = Reading.eyes(lids)
        send(open)
        desk.calibrate()
        precondition(desk.stage == .centering && desk.calibration.singlePoint)
        send(open,times:30)
        let baseline = desk.calibration.progress
        precondition(baseline > 0.40 && baseline < 1)
        send(.missing,times:3)
        send(closed,times:3)
        precondition(desk.calibration.progress == baseline)
        send(open,times:20)
        precondition(desk.stage == .practice && desk.canStart)
        send(open,times:18)
        var turn = sample(.center)
        turn.pose.x -= 0.14
        turn.center.x -= 0.015
        send(.eyes(turn),times:35)
        precondition(desk.canStart && desk.position.x > 0.87)
        send(closed,times:11)
        send(open,times:27)
        precondition(desk.clicks == 1 && desk.doubles == 0)
        send(closed,times:12)
        send(open,times:6)
        send(closed,times:12)
        send(open,times:30)
        precondition(desk.clicks == 1 && desk.doubles == 1)
        var farther = sample(.center)
        farther.span /= 1.23
        send(.eyes(farther),times:45)
        precondition(desk.canStart && desk.distance > 1.20 && (desk.position - .center).length < 0.02)
        // Recenter outside the previous gate, even if normal tracking is suspended.
        farther.center.x += 0.25
        send(.eyes(farther))
        precondition(!desk.canStart && desk.eyes != nil)
        desk.calibrate(centerOnly:true)
        send(.eyes(farther),times:50)
        precondition(desk.stage == .practice && desk.canStart && abs(desk.distance-1) < 0.001)
        desk.dismiss()
        precondition(desk.stage == .ready)
        desk.settings.motion = .direct
        precondition(desk.stage == .setup)
        desk.settings.motion = .hybrid
        precondition(desk.stage == .ready)
        desk.settings.motion = .steer
        precondition(desk.stage == .setup)
        desk.settings.motion = .direct
        desk.stop()
        desk.stage = .starting
        print("PASS one target, brief interruptions, head motion, single/double clicks, simulated distance, recenter and mode separation.")
        send(.missing)
        precondition(desk.stage == .setup && !desk.canStart)
        send(open)
        precondition(desk.canStart)
        desk.calibrate()
        send(open,times:40)
        send(.multiple)
        precondition(desk.calibration.samples.isEmpty && desk.calibration.progress == 0)
        for _ in 0..<600 where desk.stage == .calibrating { send(.eyes(sample(desk.calibration.target))) }
        precondition(desk.stage == .practice && desk.clicks == 0 && desk.doubles == 0)
        send(open,times:20)
        send(closed,times:12)
        send(open,times:28)
        precondition(desk.clicks == 1 && desk.doubles == 0)
        send(closed,times:12)
        send(open,times:6)
        send(closed,times:12)
        send(open,times:31)
        precondition(desk.clicks == 1 && desk.doubles == 1)
        send(closed,times:12)
        send(open,times:5)
        send(.missing)
        send(open,times:27)
        precondition(desk.clicks == 1 && desk.doubles == 1)
        desk.dismiss()
        precondition(desk.stage == .ready)
        desk.calibrate(centerOnly:true)
        send(open,times:70)
        precondition(desk.stage == .ready && desk.canStart)
        desk.settings.enableClicks = false
        desk.practice()
        send(open,times:25)
        send(closed,times:12)
        send(open,times:27)
        precondition(desk.clicks == 0 && desk.doubles == 0)
        desk.stop()
        send(open)
        precondition(desk.stage == .idle && desk.eyes == nil)
        print("PASS workflow from setup through nine targets, practice, recentring, loss, disabled clicks and session shutdown.")
    }
}
