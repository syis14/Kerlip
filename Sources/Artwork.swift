import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB,red:Double((rgb >> 16) & 255)/255,green:Double((rgb >> 8) & 255)/255,blue:Double(rgb & 255)/255,opacity:1)
    }
    static let desktop = Color(rgb:0xF5F5F7)
    static let panel = Color.white
    static let primaryText = Color(rgb:0x1D1D1F)
    static let mutedText = Color(rgb:0x60636B)
    static let line = Color.black.opacity(0.095)
    static let accentBlue = Color(nsColor:.systemBlue)
    static let caution = Color(rgb:0xA35200)
    static let dim = Color(rgb:0x868C96)
}

extension View {
    func card(_ radius: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius:radius,style:.continuous).fill(Color.panel)
            .shadow(color:.black.opacity(0.025),radius:2,y:1))
            .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).strokeBorder(Color.line,lineWidth:1))
    }
    func typeSize(_ size: CGFloat,_ weight: Font.Weight = .regular) -> some View {
        font(.system(size:size,weight:weight))
    }
}

/// Blue optical illustration. The iris follows the measured eye position.
struct EyeMark: View {
    var look = Point.zero
    var opening = 1.0
    var compact = false
    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width/220,size.height/144)
            ctx.translateBy(x:size.width/2,y:size.height/2)
            ctx.scaleBy(x:scale,y:scale)
            let h = max(0.03,opening)
            var lens = Path()
            lens.move(to:CGPoint(x:-100,y:0))
            lens.addCurve(to:CGPoint(x:100,y:0),control1:CGPoint(x:-48,y:-87*h),control2:CGPoint(x:48,y:-87*h))
            lens.addCurve(to:CGPoint(x:-100,y:0),control1:CGPoint(x:48,y:87*h),control2:CGPoint(x:-48,y:87*h))
            lens.closeSubpath()
            let whites = Gradient(colors:[Color(rgb:0xD7E7FA),.white,.white,Color(rgb:0xE9F3FF)])
            ctx.fill(lens,with:.linearGradient(whites,startPoint:CGPoint(x:0,y:-72),endPoint:CGPoint(x:0,y:69)))
            ctx.drawLayer { inner in
                inner.clip(to:lens)
                inner.translateBy(x:look.x*29,y:look.y*16)
                func circle(_ radius:Double,_ x:Double = 0,_ y:Double = 0) -> Path {
                    Path(ellipseIn:CGRect(x:x-radius,y:y-radius,width:radius*2,height:radius*2))
                }
                let blue = Gradient(colors:[Color(rgb:0x134CC4),Color(rgb:0x1381F6),Color(rgb:0x68C5FF)])
                inner.fill(circle(49),with:.linearGradient(blue,startPoint:CGPoint(x:-9,y:-51),endPoint:CGPoint(x:12,y:54)))
                inner.stroke(circle(48),with:.color(Color(rgb:0x1569CC).opacity(0.45)),lineWidth:2)
                if !compact {
                    for i in 0..<70 {
                        let angle = Double(i) * .pi / 35
                        let d = 28 + sin(Double(i)*3)*3
                        var line = Path()
                        line.move(to:CGPoint(x:cos(angle)*d,y:sin(angle)*d))
                        line.addLine(to:CGPoint(x:cos(angle)*44,y:sin(angle)*44))
                        inner.stroke(line,with:.color(.white.opacity(0.13)),lineWidth:1.5)
                    }
                }
                inner.fill(circle(27),with:.linearGradient(Gradient(colors:[Color(rgb:0x1857B8),Color(rgb:0x092A74)]),
                        startPoint:CGPoint(x:0,y:-24),endPoint:CGPoint(x:0,y:30)))
                inner.fill(circle(9,-13,-14),with:.color(.white))
                inner.fill(circle(4,12,12),with:.color(.white.opacity(0.76)))
            }
            ctx.stroke(lens,with:.color(compact ? .white : Color(rgb:0x94BDF0)),
                       style:StrokeStyle(lineWidth:compact ? 7 : 2.5,lineCap:.round,lineJoin:.round))
        }.accessibilityHidden(true)
    }
}

struct DockArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:187,style:.continuous)
                .fill(LinearGradient(colors:[Color(rgb:0x6DC6FF),Color(rgb:0x237EF7),Color(rgb:0x1054D9)],startPoint:.top,endPoint:.bottom))
                .overlay(RoundedRectangle(cornerRadius:187,style:.continuous).strokeBorder(Color.white.opacity(0.35),lineWidth:7))
                .frame(width:824,height:824)
                .shadow(color:.black.opacity(0.25),radius:20,y:16)
            EyeMark(compact:true).frame(width:680,height:460).shadow(color:Color(rgb:0x174B9C).opacity(0.38),radius:18,y:15)
        }.frame(width:1024,height:1024).environment(\.colorScheme,.light)
    }
}

struct FocusArt: View {
    let eyes: Eyes?
    var body: some View {
        let look = eyes.map { Point((-6*$0.iris.x).limited(-1,1),(6*($0.iris.y + 0.045)).limited(-1,1)) } ?? .zero
        let openness = eyes.map { (($0.opening.average - 0.045)*5.4).limited(0.03,1) } ?? 1
        ZStack {
            Circle().fill(.white.opacity(0.3)).frame(width:185,height:185)
            Circle().fill(.white.opacity(0.58)).frame(width:146,height:146)
                .overlay(Circle().stroke(.white.opacity(0.95),lineWidth:1))
                .shadow(color:Color(rgb:0x1660B2).opacity(0.07),radius:14,y:6)
            Image(systemName:"viewfinder").font(.system(size:160,weight:.ultraLight))
                .foregroundStyle(Color(rgb:0x77ACEB))
            EyeMark(look:look,opening:openness).frame(width:122,height:82)
                .shadow(color:Color(rgb:0x0A56BE).opacity(0.14),radius:6,y:5)
        }
    }
}
struct GazeDot: View {
    let pending: Bool
    let closed: Bool
    var size: Double = 30
    var body: some View {
        let color: Color = pending || closed ? .orange : .accentBlue
        ZStack {
            Circle().fill(.white.opacity(0.95))
            Circle().stroke(color,lineWidth:2.5)
            Circle().fill(color).frame(width:size*0.44,height:size*0.44)
        }.frame(width:size,height:size).shadow(color:.black.opacity(0.13),radius:3,y:1)
    }
}
