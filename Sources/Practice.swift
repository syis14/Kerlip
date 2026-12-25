import SwiftUI

struct FullScreen: View {
    @ObservedObject var desk: Desk
    var body: some View {
        GeometryReader { g in
            let s = g.size
            ZStack {
                Color.desktop
                if desk.stage == .practice {
                    practice(s)
                } else {
                    let single = desk.stage == .centering
                    let target = single ? Point.center : desk.calibration.target
                    let progress = desk.calibration.progress
                    let count = min(desk.calibration.samples.count + 1,desk.calibration.total)
                    let p = CGPoint(x:target.x*s.width,y:target.y*s.height)
                    ZStack {
                        Circle().fill(Color.accentBlue.opacity(0.09)).frame(width:110,height:110)
                        Circle().stroke(Color.accentBlue.opacity(0.18),lineWidth:3).frame(width:63,height:63)
                        Circle().trim(from:0,to:progress).stroke(desk.hint.isEmpty ? Color.accentBlue : Color.caution,
                                style:StrokeStyle(lineWidth:4,lineCap:.round))
                            .rotationEffect(.degrees(-90)).frame(width:63,height:63)
                        Circle().fill(desk.hint.isEmpty ? Color.accentBlue : .caution).frame(width:20,height:20)
                        Circle().fill(Color.desktop).frame(width:6,height:6)
                    }.position(p)
                    VStack(spacing:9) {
                        Text(single ? "Pusatkan pandangan" : "Kalibrasi   \(count) / \(desk.calibration.total)")
                            .typeSize(19,.bold).monospacedDigit()
                        Text(desk.hint.isEmpty ? (desk.hybrid ? (count == 1 ? "Duduk selesa dan pandang titik tengah sehingga bulatan penuh." : "Pandang titik dan gerakkan kepala sedikit ke arahnya.") : "Pandang titik sehingga bulatan penuh. Pastikan kepala pegun.") : desk.hint)
                            .typeSize(15,.medium).foregroundStyle(desk.hint.isEmpty ? Color.mutedText : .caution)
                    }.position(x:s.width/2,y:s.height * (target.y > 0.73 ? 0.28 : 0.73))
                    HStack(spacing:10) {
                        Button("Kalibrasi semula") { desk.leaveOverlay(); desk.recalibrate() }.kerlipButton(compact:true)
                        Button("Batal   esc") { desk.leaveOverlay() }.kerlipButton(compact:true)
                    }.position(x:s.width/2,y:s.height - 23)
                }
            }.foregroundStyle(Color.primaryText).tint(Color.accentBlue)
        }.ignoresSafeArea().environment(\.colorScheme,.light)
    }

    @ViewBuilder func practice(_ s: CGSize) -> some View {
        let targets = [Point(0.16,0.24), Point(0.84,0.24), Point.center, Point(0.16,0.72), Point(0.84,0.72)]
        let diameter = min(118.0, s.height*0.145)
        ForEach(0..<targets.count,id:\.self) { i in
            let p = targets[i]
            let hit = desk.flash.map { hypot(($0.x-p.x)*s.width,($0.y-p.y)*s.height) <= diameter/2 } ?? false
            let selected = desk.canStart && hypot((desk.position.x-p.x)*s.width,(desk.position.y-p.y)*s.height) <= diameter/2
            ZStack {
                Circle().fill(hit ? Color.accentBlue : Color.panel.opacity(0.92))
                Circle().strokeBorder(selected || hit ? Color.accentBlue : Color.line,lineWidth:2)
                Circle().strokeBorder(hit ? Color.desktop.opacity(0.25) : Color.mutedText.opacity(0.24),lineWidth:1).padding(12)
                Image(systemName:hit ? "checkmark" : (i == 2 ? "scope" : "plus"))
                    .typeSize(24,.medium).foregroundStyle(hit ? Color.desktop : (selected ? .accentBlue : .mutedText))
            }.frame(width:diameter,height:diameter).position(x:p.x*s.width,y:p.y*s.height)
        }
        VStack(spacing:10) {
            Text("Mod latihan").typeSize(26,.bold)
            Text(desk.settings.switchWindows ? "Simulasi \(desk.settings.turnMode.rawValue). Pusing 22° kiri atau kanan, tahan 0.5 saat dan hadap tengah." : (desk.hybrid ? "Pusing kepala sedikit atau angguk untuk menghala. Pandang sasaran untuk melaras." : "Cuba sasarkan bulatan. Kursor Mac tidak bergerak dalam mod ini.")).typeSize(15,.medium).foregroundStyle(Color.mutedText)
            if !desk.hint.isEmpty {
                Text(desk.hint).typeSize(14,.bold).foregroundStyle(Color.caution)
            } else if desk.settings.enableClicks {
                Text("Pejam \(Int((desk.settings.minimum*1000).rounded()))–880 ms untuk klik. Ulang dalam 550 ms untuk klik dua kali.")
                    .typeSize(14,.medium).foregroundStyle(Color.accentBlue)
            } else {
                Text("Klik dimatikan.").typeSize(14,.semibold).foregroundStyle(Color.caution)
            }
        }.position(x:s.width/2,y:s.height*0.145)
        VStack(spacing:10) {
            let status = !desk.turnMessage.isEmpty ? desk.turnMessage : (desk.closed ? "Mata tertutup" : (desk.pending ? "Menunggu kelipan kedua…" : desk.gesture))
            let motion = desk.hybrid ? (desk.canStart ? "Anggaran jarak  ·  " + desk.distanceText : "Mencari muka") : (desk.settings.motion == .direct ? "Kursor ikut pandangan" : "Pandang tengah untuk henti")
            Text(status.isEmpty ? motion : status)
                .typeSize(17,.bold).foregroundStyle(status.isEmpty ? Color.mutedText : .caution)
            HStack(spacing:24) {
                Label("\(desk.clicks) klik",systemImage:"hand.tap")
                Label("\(desk.doubles) klik dua kali",systemImage:"hand.tap.fill")
            }.typeSize(15,.semibold).monospacedDigit()
        }.position(x:s.width/2,y:s.height*(desk.hybrid ? 0.63 : 0.72))
        if desk.hybrid {
            HybridSliders(settings:$desk.settings).padding(.horizontal,20).padding(.vertical,11)
                .frame(width:420).card().position(x:s.width/2,y:s.height*0.772)
        }
        HStack(spacing:10) {
            Button("Kalibrasi semula") { desk.recalibrate() }.kerlipButton(compact:true)
            if desk.hybrid {
                Button("Pusatkan   Space") { desk.calibrate(centerOnly:true) }.kerlipButton(compact:true)
            }
            Button("Selesai   esc") { desk.leaveOverlay() }.kerlipButton(primary:true,compact:true)
        }.position(x:s.width/2,y:s.height*0.922)
        if desk.canStart {
            GazeDot(pending:desk.pending,closed:desk.closed)
                .position(x:(desk.position.x*s.width).limited(16,s.width-16),
                          y:(desk.position.y*s.height).limited(16,s.height-16))
                .allowsHitTesting(false)
        }
    }
}
