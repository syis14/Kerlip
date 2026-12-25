import AppKit
import SwiftUI

@main enum IconTool {
    @MainActor static func main() throws {
        let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let renderer = ImageRenderer(content:DockArt())
                renderer.scale = CGFloat(size*scale) / 1024
                guard let image = renderer.cgImage else { fatalError("Icon rendering unavailable") }
                let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                let file = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
                try data.write(to:output.appendingPathComponent(file))
            }
        }
    }
}
