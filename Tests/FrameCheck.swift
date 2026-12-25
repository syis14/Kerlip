import Foundation
import CoreImage

@main enum FrameCheck {
    static func main() throws {
        guard CommandLine.arguments.count >= 3 else { fatalError("Provide model and test image paths.") }
        let model = URL(fileURLWithPath: CommandLine.arguments[1])
        for path in CommandLine.arguments.dropFirst(2) {
            let tracker = try Tracker(modelURL:model)
            let frame = CIImage(contentsOf:URL(fileURLWithPath:path))!
            let start = ProcessInfo.processInfo.systemUptime
            var times = [Double]()
            var samples = [Eyes]()
            for i in 0..<40 {
                let time = ProcessInfo.processInfo.systemUptime
                let r = try autoreleasepool { try tracker.process(frame,now:start+Double(i)/30) }
                if i > 7 { times.append((ProcessInfo.processInfo.systemUptime - time)*1000) }
                if case .eyes(let e) = r, i >= 10 { samples.append(e) }
                if ProcessInfo.processInfo.environment["EXPECT_FACE"] == "1" {
                    guard case .eyes(let e) = r, e.sensible, e.rotation?.valid == true else { fatalError("Missing face orientation or eye landmarks") }
                }
            }
            print("Median per frame, ms", middle(times))
            if !samples.isEmpty {
                let base = Eyes.median(samples)
                print("Face rotation available", base.rotation?.valid == true)
                // Scale a test input in memory, keeping the eye line at the same
                // coordinates. This is a projection check, not a live range test.
                let factor = 0.85
                let tx = base.center.x * frame.extent.width * (1-factor)
                let ty = (1-base.center.y) * frame.extent.height * (1-factor)
                let smaller = frame.clampedToExtent().transformed(by:
                    CGAffineTransform(a:factor,b:0,c:0,d:factor,tx:tx,ty:ty)).cropped(to:frame.extent)
                var scaled = [Eyes]()
                for i in 0..<30 {
                    if case .eyes(let e) = try tracker.process(smaller,now:start+Double(40+i)/30), i >= 15 {
                        scaled.append(e)
                    }
                }
                guard scaled.count >= 10 else { fatalError("Missing scaled face") }
                let measured = Hybrid.distanceRatio(.median(scaled),from:base)
                let drift = (Hybrid.prediction(.median(scaled),from:base) - .center).length
                print("Scale check. Expected relative distance",1/factor,"observed",measured,"normalized drift",drift)
                guard abs(measured-1/factor) < 0.09, drift < 0.15 else { fatalError("Scale or pointer drift") }
            }
            let blank = CIImage(color:.black).cropped(to:frame.extent)
            let empty = try tracker.process(blank,now:start+5)
            guard case .missing = empty else { fatalError("Blank frame accepted") }
        }
    }
}
