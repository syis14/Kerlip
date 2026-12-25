// Write a three-item Finder icon layout and a Retina-ready background without
// opening Finder. The .DS_Store file records only the contents of this volume.
// Format: https://metacpan.org/dist/Mac-Finder-DSStore/view/DSStoreFormat.pod
import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let picture = root.appendingPathComponent(".Kerlip.tiff")
let width = 620, height = 422

func drawBackground() throws {
    let canvas = NSSize(width:width, height:height)
    let image = NSImage(size:canvas)
    for scale in [1,2] {
        let page = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width*scale,pixelsHigh:height*scale,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
            bytesPerRow:0,bitsPerPixel:0)!
        page.size = canvas
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:page)
        let start = NSColor(srgbRed:0.93,green:0.96,blue:1,alpha:1)
        let end = NSColor(srgbRed:0.975,green:0.98,blue:0.99,alpha:1)
        NSGradient(starting:start,ending:end)!.draw(in:NSRect(origin:.zero,size:canvas),angle:-90)
        func label(_ text:String, y:CGFloat, size:CGFloat, weight:NSFont.Weight, ink:NSColor) {
            let attributes: [NSAttributedString.Key: Any] = [
                .font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:ink]
            let box = (text as NSString).size(withAttributes:attributes)
            (text as NSString).draw(at:NSPoint(x:(canvas.width-box.width)/2,y:canvas.height-y-box.height/2),
                                    withAttributes:attributes)
        }
        label("Pasang Kerlip", y:42,size:25,weight:.bold,
              ink:NSColor(srgbRed:0.08,green:0.13,blue:0.23,alpha:1))
        label("Seret Kerlip ke folder Applications.",y:74,size:15,weight:.medium,
              ink:NSColor(srgbRed:0.27,green:0.34,blue:0.44,alpha:1))
        let arrow = NSBezierPath()
        arrow.lineWidth = 5
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        let y = canvas.height-170
        arrow.move(to:NSPoint(x:278,y:y))
        arrow.line(to:NSPoint(x:342,y:y))
        arrow.move(to:NSPoint(x:325,y:y+17))
        arrow.line(to:NSPoint(x:342,y:y))
        arrow.line(to:NSPoint(x:325,y:y-17))
        NSColor(srgbRed:0.04,green:0.43,blue:0.91,alpha:1).setStroke()
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(page)
    }
    try image.tiffRepresentation(using:.lzw,factor:1)!.write(to:picture)
}

extension Data {
    mutating func number<T: FixedWidthInteger>(_ value:T) {
        var n = value.bigEndian
        Swift.withUnsafeBytes(of:&n) { self.append(contentsOf:$0) }
    }
    mutating func word(_ n:Int) { number(UInt32(n)) }
    mutating func short(_ n:Int) { number(UInt16(n)) }
    mutating func text(_ s:String) { append(contentsOf:s.utf8) }
    mutating func pad(to limit:Int) {
        precondition(count <= limit)
        append(Data(count:limit-count))
    }
    mutating func extra(_ kind:Int,_ field:Data) {
        short(kind)
        short(field.count)
        append(field)
        if field.count%2 != 0 { append(0) }
    }
}

// Finder uses a classic Alias record in icvp. Construct it from the target's
// real HFS+ catalog ID and dates, never embedding the developer's mount paths.
func imageAlias() throws -> Data {
    let values = try picture.resourceValues(forKeys:[.creationDateKey,.volumeCreationDateKey])
    let file = try FileManager.default.attributesOfItem(atPath:picture.path)
    let id = (file[.systemFileNumber] as! NSNumber).uint32Value
    let volume = "Kerlip", name = picture.lastPathComponent
    func macTime(_ date:Date, local:Bool) -> UInt64 {
        let tz = local ? TimeZone.current.secondsFromGMT(for:date) : 0
        return UInt64(date.timeIntervalSince1970 + Double(tz) + 2_082_844_800)
    }
    let v = values.volumeCreationDate!, f = values.creationDate!
    var a = Data()
    a.word(0); a.short(0); a.short(2); a.short(0)
    a.append(UInt8(volume.utf8.count)); a.text(volume); a.pad(to:38)
    a.number(UInt32(macTime(v,local:true))); a.text("H+"); a.short(5); a.word(2)
    a.append(UInt8(name.utf8.count)); a.text(name); a.pad(to:114)
    a.number(id); a.number(UInt32(macTime(f,local:true)))
    a.pad(to:130); a.number(UInt32.max); a.word(0x0D02); a.pad(to:150)
    a.extra(0,Data(volume.utf8))
    for (kind, date) in [(16,v),(17,f)] {
        var field = Data()
        field.number(macTime(date,local:false) << 16)
        a.extra(kind,field)
    }
    a.extra(1,Data()); a.extra(2,Data((volume+":"+name).utf8))
    for (kind, string) in [(14,name),(15,volume)] {
        var field = Data()
        field.short(string.utf16.count)
        field.append(string.data(using:.utf16BigEndian)!)
        a.extra(kind,field)
    }
    a.extra(18,Data(("/"+name).utf8))
    a.extra(19,Data(("/Volumes/"+volume).utf8))
    a.extra(0xFFFF,Data())
    var length = Data()
    length.short(a.count)
    a.replaceSubrange(4..<6,with:length)
    return a
}

func layout(_ alias:Data) throws -> Data {
    let frames:[String:Any] = [
        "WindowBounds":"{{180, 140}, {\(width), \(height)}}", "SidebarWidth":0.0,
        "ShowToolbar":false, "ShowSidebar":false, "ShowStatusBar":false,
        "ShowTabView":false, "ShowPathbar":false, "ShowPreviewPane":false]
    let icons:[String:Any] = [
        "viewOptionsVersion":1, "arrangeBy":"none", "labelOnBottom":true,
        "showIconPreview":false, "showItemInfo":false, "gridOffsetX":0.0,
        "gridOffsetY":0.0, "gridSpacing":96.0, "scrollPositionX":0.0,
        "scrollPositionY":0.0, "textSize":14.0, "iconSize":92.0,
        "backgroundType":2, "backgroundImageAlias":alias]
    var entries = Data()
    var count = 0
    func add(_ file:String,_ id:String,_ kind:String,_ bytes:Data) {
        count += 1
        entries.word(file.utf16.count)
        entries.append(file.data(using:.utf16BigEndian)!)
        entries.text(id); entries.text(kind)
        if kind == "blob" { entries.word(bytes.count) }
        entries.append(bytes)
    }
    for (key,options) in [("bwsp",frames),("icvp",icons)] {
        let plist = try PropertyListSerialization.data(fromPropertyList:options,format:.binary,options:0)
        add(".",key,"blob",plist)
    }
    add(".","vSrn","long",Data([0,0,0,1]))
    add(".","vstl","type",Data("icnv".utf8))
    for (name,x,y) in [("Applications",458,170),("Kerlip.app",162,170),("Pasang.txt",310,318)] {
        var location = Data()
        location.word(x); location.word(y)
        location.number(UInt32.max); location.number(UInt32(0xFFFF0000))
        add(name,"Iloc","blob",location)
    }

    // Single-leaf B-tree. All offsets are relative to byte four.
    var data = Data()
    data.word(1); data.text("Bud1")
    data.word(2048); data.word(2048); data.word(2048)
    data.pad(to:4+32)
    for n in [2,0,count,1,4096] { data.word(n) }
    data.pad(to:4+2048)
    data.word(3); data.word(0)
    for offset in [2048+11,32+5,4096+12] { data.word(offset) }
    data.pad(to:4+2048+8+1024)
    data.word(1); data.append(4); data.text("DSDB"); data.word(1)
    for size in 0..<32 {
        if (6...10).contains(size) || (13...30).contains(size) {
            data.word(1); data.word(1<<size)
        } else { data.word(0) }
    }
    data.pad(to:4+4096)
    data.word(0); data.word(count); data.append(entries)
    data.pad(to:4+8192)
    return data
}

try drawBackground()
try layout(imageAlias()).write(to:root.appendingPathComponent(".DS_Store"))
