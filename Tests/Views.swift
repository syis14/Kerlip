import AppKit
import SwiftUI
@main enum Views {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named:.aqua)
        let desk = Desk()
        desk.settings.hybridPoints = 5
        let directory = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        func capture<V:View>(_ name:String,_ content:V,_ size:CGSize) throws {
            let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
            window.backgroundColor = NSColor(Color.desktop)
            let view = NSHostingView(rootView:content.ignoresSafeArea().environment(\.controlActiveState,.key))
            view.sizingOptions = []
            window.contentView = view
            window.setContentSize(size)
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until:Date(timeIntervalSinceNow:0.12))
            let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width),pixelsHigh:Int(size.height),
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            view.cacheDisplay(in:view.bounds,to:rep)
            let data = rep.representation(using:.png,properties:[:])!
            try data.write(to:directory.appendingPathComponent(name+".png"))
        }
        try capture("home",Dashboard(desk:desk),Dashboard.size)
        desk.note = "Benarkan Kerlip dalam Privacy & Security → Camera."
        desk.cameraDenied = true
        try capture("denied",Dashboard(desk:desk),Dashboard.size)
        desk.note = ""
        desk.settings.hybridPoints = 1
        desk.stage = .starting
        desk.fps = 30
        let eyes = Eyes(iris:.zero,opening:Point(0.23,0.23),lidY:0,pose:Point(0.01,0.40),center:.center,span:0.17,roll:0)
        let full = CGSize(width:1280,height:800)
        let now = desk.clock
        desk.receive(.eyes(eyes),at:now)
        desk.calibrate()
        for i in 1...29 { desk.receive(.eyes(eyes),at:now+Double(i)/30) }
        try capture("calibration",FullScreen(desk:desk),full)
        for i in 30...65 { desk.receive(.eyes(eyes),at:now+Double(i)/30) }
        try capture("practice",FullScreen(desk:desk),full)
        desk.leaveOverlay()
        try capture("ready",Dashboard(desk:desk),Dashboard.size)
        desk.settings.hybridPoints = 5
        desk.recalibrate()
        var t = now+3
        for _ in 0..<250 where desk.stage == .calibrating {
            let p = desk.calibration.target - .center
            var sample = eyes
            sample.pose = eyes.pose + Point(-p.x*0.25,p.y*0.18)
            sample.rotation = Point(-p.x*0.5,p.y*0.4)
            t += 1.0/30
            desk.receive(.eyes(sample),at:t)
        }
        precondition(desk.stage == .practice)
        desk.leaveOverlay()
        desk.settings.switchWindows = true
        desk.note = "Benarkan Kerlip di Privacy & Security → Accessibility atau Device Control and Data Access."
        desk.permission = false
        try capture("five",Dashboard(desk:desk),Dashboard.size)
        desk.recalibrate()
        for _ in 0..<60 {
            var sample = eyes
            sample.rotation = .zero
            t += 1.0/30
            desk.receive(.eyes(sample),at:t)
        }
        try capture("multicalibration",FullScreen(desk:desk),full)
    }
}
