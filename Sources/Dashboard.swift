import SwiftUI

extension View {
    @ViewBuilder func kerlipButton(primary:Bool = false,compact:Bool = false) -> some View {
        if primary {
            self.buttonStyle(.borderedProminent).controlSize(compact ? .regular : .large).tint(Color.accentBlue)
        } else {
            self.buttonStyle(.bordered).controlSize(.regular)
        }
    }
}
struct SettingSymbol: View {
    let name: String
    let color: Color
    var body: some View {
        Image(systemName:name).font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
            .frame(width:27,height:27)
            .background(color.gradient,in:RoundedRectangle(cornerRadius:7,style:.continuous))
    }
}

struct Dashboard: View {
    @ObservedObject var desk: Desk
    @State private var guide = false
    static let size = CGSize(width:930,height:612)
    var body: some View {
        VStack(spacing:16) {
            HStack(spacing:10) {
                SettingSymbol(name:"eye.fill",color:.accentBlue)
                Text("Kawalan Mata").typeSize(22,.bold)
                Spacer()
                HStack(spacing:9) {
                    Text("Kalibrasi").typeSize(13,.medium).fixedSize().foregroundStyle(Color.mutedText)
                    if desk.hybrid {
                        Picker("Bilangan titik",selection:$desk.settings.hybridPoints) {
                            ForEach([1,5,9],id:\.self) { n in Text("\(n) titik").tag(n) }
                        }.labelsHidden().pickerStyle(.segmented).frame(width:215)
                        .help("1 titik untuk mula cepat. 5 atau 9 titik untuk melaras gerakan di bahagian tepi.")
                    } else { Text("9 titik").typeSize(13,.semibold) }
                }.fixedSize().disabled(desk.stage == .starting || desk.stage == .live)
                if desk.stage != .idle {
                    Button { desk.stop() } label: { Label("Matikan kamera",systemImage:"video.slash") }
                        .kerlipButton(compact:true)
                }
                Button { guide.toggle() } label: {
                    Image(systemName:"questionmark.circle").typeSize(20,.medium)
                        .foregroundStyle(Color.mutedText).frame(width:32,height:32).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Cara menggunakan Kerlip").accessibilityLabel("Panduan")
                    .popover(isPresented:$guide,arrowEdge:.bottom) { Guide(minimum:desk.settings.minimum) }
            }.frame(height:40)
            HStack(spacing:16) {
                Preview(desk:desk)
                Setup(desk:desk).frame(width:352)
            }.frame(height:290)
            HStack(spacing:16) {
                MotionPanel(settings:$desk.settings)
                ClickPanel(settings:$desk.settings)
            }.frame(height:197).disabled(desk.stage == .live)
            HStack(spacing:7) {
                Image(systemName:"lock.fill").foregroundStyle(Color.mutedText)
                Text("Imej diproses pada Mac ini sahaja")
                Spacer()
                Text("Jeda dengan").foregroundStyle(Color.mutedText)
                if desk.keyAvailable {
                    Text("⌃  ⌥  K").font(.system(size:12.5,weight:.semibold)).padding(.horizontal,8).padding(.vertical,4)
                        .background(.black.opacity(0.055),in:RoundedRectangle(cornerRadius:6))
                    Text("atau")
                }
                Text("pejam mata 1.2 saat")
            }.typeSize(12.5,.medium).foregroundStyle(Color.mutedText).frame(height:25)
        }
        .padding(.horizontal,26).padding(.top,8).padding(.bottom,16)
        .frame(width:Self.size.width,height:Self.size.height)
        .foregroundStyle(Color.primaryText)
        .background(Color.desktop.ignoresSafeArea())
        .tint(Color.accentBlue).preferredColorScheme(.light).environment(\.colorScheme,.light)
    }
}

struct Preview: View {
    @ObservedObject var desk: Desk
    var mapped: Bool { desk.stage == .ready || desk.stage == .live }
    var heading: String {
        if desk.stage == .idle { return desk.hybrid ? "Kawal dengan kepala dan mata" : "Gerakkan kursor dengan mata" }
        if desk.stage == .starting { return "Membuka kamera…" }
        if !desk.hint.isEmpty { return "Mencari mata" }
        if mapped {
            if !desk.turnMessage.isEmpty { return desk.turnMessage }
            if !desk.gesture.isEmpty { return desk.gesture }
            if desk.closed { return "Mata tertutup" }
            if desk.pending { return "Menunggu kelipan kedua" }
            return desk.stage == .live ? "Kursor Mac aktif" : "Pratonton pandangan"
        }
        return "Kedua-dua mata dikesan"
    }
    var subtitle: String {
        if !desk.hint.isEmpty { return desk.hint }
        if desk.stage == .idle { return "Kelip sekali untuk klik atau dua kali untuk klik berganda." }
        if mapped && desk.settings.switchWindows {
            if !desk.turnAvailable { return "Sudut kepala tidak dikesan. Cuba kalibrasi semula." }
            return "Pratonton sahaja. Pusing, tahan 0.5 saat, kemudian hadap tengah."
        }
        if mapped { return desk.stage == .live ? "Gerakkan trackpad untuk jeda." : "Titik ini mewakili kedudukan kursor pada skrin." }
        return desk.hybrid ? "Pandang ke tengah skrin pada posisi yang selesa." : "Duduk selesa dan pastikan kepala kekal pegun."
    }
    var body: some View {
        ZStack {
            LinearGradient(colors:[Color(rgb:0xF4F9FF),Color(rgb:0xE6F1FF)],startPoint:.topLeading,endPoint:.bottomTrailing)
            VStack {
                HStack {
                    HStack(spacing:7) {
                        Circle().fill(desk.running ? Color.green : Color.dim).frame(width:7,height:7)
                        Text(desk.running ? "Kamera aktif" : "Kamera mati").typeSize(12,.semibold)
                    }.padding(.vertical,6).padding(.horizontal,11).background(.white.opacity(0.8),in:Capsule())
                    Spacer()
                    if mapped && desk.hybrid && desk.canStart {
                        Label(desk.distanceText, systemImage:"arrow.left.and.right")
                            .typeSize(12,.medium).monospacedDigit().foregroundStyle(Color.mutedText)
                            .help("Anggaran perubahan jarak muka berbanding posisi asal.")
                    } else if desk.fps > 0 {
                        Text("\(desk.fps) fps").typeSize(11.5,.medium).monospacedDigit().foregroundStyle(Color.mutedText)
                    } else {
                        Image(systemName:"viewfinder").font(.system(size:18,weight:.medium)).foregroundStyle(Color.dim)
                    }
                }.padding(.horizontal,17).padding(.top,16)
                Spacer()
                VStack(spacing:6) {
                    Text(heading).typeSize(21,.semibold)
                    Text(subtitle).typeSize(13.5,.regular).foregroundStyle(Color.mutedText).multilineTextAlignment(.center)
                        .lineLimit(2).frame(maxWidth:470)
                }.padding(.bottom,22)
            }
            if mapped {
                ZStack {
                    RoundedRectangle(cornerRadius:12).fill(.white.opacity(0.9))
                    RoundedRectangle(cornerRadius:12).strokeBorder(Color.accentBlue.opacity(0.36),lineWidth:1.2)
                    let path = Calibration.hybridTargets(desk.pointCount)
                    ForEach(path.indices,id:\.self) { i in
                        let p = path[i]
                        Circle().fill(Color.mutedText.opacity(0.52)).frame(width:5,height:5)
                            .position(x:p.x*258,y:p.y*147)
                    }
                    if desk.canStart {
                        GazeDot(pending:desk.pending,closed:desk.closed,size:20)
                            .position(x:desk.position.x*258,y:desk.position.y*147)
                    }
                }.frame(width:258,height:147).offset(y:-18)
            } else {
                FocusArt(eyes:desk.eyes).offset(y:-22)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.line))
    }
}

struct Setup: View {
    @ObservedObject var desk: Desk
    var ready: Bool { desk.stage == .ready || desk.stage == .live }
    var primaryTitle: String {
        switch desk.stage {
        case .idle: return desk.cameraDenied ? "Buka tetapan kamera" : "Hidupkan kamera"
        case .starting: return "Menunggu kamera…"
        case .setup: return "Mula kalibrasi · \(desk.pointCount) titik"
        case .live: return "Jeda kawalan"
        default:
            if desk.permission { return "Aktifkan kursor" }
            return desk.requestedAccess ? "Buka Accessibility" : "Benarkan kawalan"
        }
    }
    func proceed() {
        switch desk.stage {
        case .idle: if desk.cameraDenied { desk.openSettings(camera:true) } else { desk.startCamera() }
        case .setup: desk.calibrate()
        case .ready: desk.requestControl()
        case .live: desk.pause("Kawalan dijeda.")
        default: break
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            if ready {
                HStack {
                    Text(desk.stage == .live ? "Kawalan aktif" : "Kalibrasi selesai").typeSize(19,.semibold)
                    Spacer()
                    Label("\(desk.pointCount) titik", systemImage:"checkmark.circle.fill")
                        .typeSize(12,.semibold).foregroundStyle(Color(nsColor:.systemGreen))
                }
                Spacer().frame(height:9)
                Text(desk.permission ? "Aktifkan kursor untuk mengawal aplikasi lain. Lepaskan trackpad selepas menekan butang." : "Benarkan kawalan untuk menggunakan kursor di luar Kerlip.")
                    .typeSize(13,.regular).foregroundStyle(Color.mutedText).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:5)
                VStack(spacing:9) {
                    Button { desk.recalibrate() } label: {
                        Label("Kalibrasi semula",systemImage:"arrow.clockwise").frame(maxWidth:.infinity,minHeight:21)
                    }.kerlipButton(compact:true)
                        .help("Ulang semua titik. Esc mengekalkan kalibrasi terdahulu.")
                    HStack(spacing:8) {
                        Button { desk.practice() } label: { Label("Latihan",systemImage:"scope").frame(maxWidth:.infinity) }.kerlipButton(compact:true)
                        Button { desk.calibrate(centerOnly:true) } label: {
                            Label("Pusatkan",systemImage:"dot.scope").frame(maxWidth:.infinity)
                        }.kerlipButton(compact:true).help("Laraskan tengah sahaja. Tetapan arah dikekalkan.")
                    }
                }.disabled(desk.stage == .live)
                Spacer(minLength:4)
                if desk.note.isEmpty {
                    Text(desk.hybrid ? "Pusatkan untuk melaras posisi tengah sahaja." : (desk.settings.motion == .direct ? "Gerakkan trackpad untuk jeda." : "Pandang ke tengah untuk berhenti."))
                        .typeSize(12.5,.medium).foregroundStyle(Color.mutedText)
                }
            } else {
                Text("Cara bermula").typeSize(19,.semibold).padding(.bottom,17)
                VStack(alignment:.leading,spacing:12) {
                    step(1,"Hidupkan kamera","Hadapkan muka ke skrin.",done:desk.running,current:!desk.running)
                    if desk.hybrid {
                        step(2,"Kalibrasi · \(desk.pointCount) titik",
                             desk.pointCount == 1 ? "Pandang tengah selama 1–2 saat." : "Ikut titik dengan mata dan kepala.",current:desk.running)
                        step(3,"Cuba dalam latihan","Uji gerakan dan kelipan dahulu.")
                    } else {
                        step(2,"Kalibrasi pandangan","Ikut sembilan titik dengan mata.",current:desk.running)
                        step(3,"Cuba dalam latihan","Kursor Mac kekal di tempatnya.")
                    }
                }
                Spacer(minLength:4)
            }
            if !desk.note.isEmpty {
                Text(desk.note).typeSize(12,.medium).foregroundStyle(Color.caution)
                    .lineLimit(3).minimumScaleFactor(0.88).fixedSize(horizontal:false, vertical:true)
            }
            Spacer(minLength:5)
            Button(action:proceed) {
                HStack(spacing:8) {
                    Image(systemName:desk.stage == .idle ? "video.fill" : (desk.stage == .live ? "pause.fill" : (ready ? "cursorarrow" : "scope")))
                    Text(primaryTitle)
                }.font(.system(size:14,weight:.semibold)).frame(maxWidth:.infinity,minHeight:24)
            }.kerlipButton(primary:true)
                .disabled(desk.stage == .starting ||
                          (desk.stage == .ready && desk.permission && !desk.canStart))
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).card()
    }
    func step(_ n: Int,_ title: String,_ description: String,done: Bool = false,current: Bool = false) -> some View {
        HStack(spacing:12) {
            ZStack {
                Circle().fill(current || done ? Color.accentBlue.opacity(0.14) : Color.black.opacity(0.05))
                if done { Image(systemName:"checkmark").typeSize(13,.bold).foregroundStyle(Color.accentBlue) }
                else { Text("\(n)").typeSize(14,.bold).foregroundStyle(current ? Color.accentBlue : Color.mutedText) }
            }.frame(width:30,height:30)
            VStack(alignment:.leading,spacing:3) {
                Text(title).typeSize(14,.semibold)
                Text(description).typeSize(13,.regular).foregroundStyle(Color.mutedText)
            }
        }
    }
}

struct MotionPanel: View {
    @Binding var settings: Settings
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                SettingSymbol(name:"cursorarrow.motionlines",color:.accentBlue)
                Text("Pergerakan").typeSize(15,.semibold)
                Spacer()
                Picker("Pergerakan",selection:$settings.motion) {
                    ForEach(Motion.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:216)
            }.frame(height:30)
            Text(settings.motion == .hybrid ? "Gerakkan kepala untuk menghala, mata untuk melaras." :
                 (settings.motion == .direct ? "Kursor ikut tempat yang dipandang." : "Pandang ke tepi untuk bergerak, ke tengah untuk henti."))
                .typeSize(13).foregroundStyle(Color.mutedText).padding(.top,7).lineLimit(1).minimumScaleFactor(0.92)
            Divider().padding(.vertical,10)
            HybridSliders(settings:$settings)
            Spacer(minLength:0)
        }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:.infinity,maxHeight:.infinity).card()
    }
}
struct HybridSliders: View {
    @Binding var settings: Settings
    var body: some View {
        VStack(spacing:5) {
            line(settings.motion == .steer ? "Kelajuan" : "Kepekaan", $settings.gain, 0.65...1.65)
                .help("Naikkan jika sukar mencapai bahagian tepi skrin.")
            if settings.motion == .hybrid {
                line("Bantuan mata", $settings.eyeAssist, 0...1)
                    .help("Kurangkan jika kursor bergetar. Pada 0%, hanya kepala menggerakkan kursor. Kelipan masih boleh digunakan.")
            }
            line("Kelancaran", $settings.smoothing, 0...1)
                .help("Naikkan untuk kurangkan gegaran. Turunkan untuk respons lebih cepat.")
        }
    }
    func line(_ label:String, _ binding:Binding<Double>, _ limits:ClosedRange<Double>) -> some View {
        HStack(spacing:10) {
            Text(label).typeSize(13).frame(width:92,alignment:.leading)
            Slider(value:binding,in:limits,step:0.05) { Text(label) }.labelsHidden().controlSize(.regular)
            Text(String(format:"%.0f%%",binding.wrappedValue*100)).typeSize(12.5,.medium)
                .monospacedDigit().foregroundStyle(Color.mutedText).frame(width:43,alignment:.trailing)
        }.frame(height:25)
    }
}
struct ClickPanel: View {
    @Binding var settings: Settings
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            option("Klik dengan kelipan","eye",.indigo,$settings.enableClicks)
            HStack(spacing:10) {
                Text("Tempoh minimum").typeSize(13)
                Slider(value:$settings.minimum,in:0.18...0.50,step:0.02) { Text("Tempoh minimum") }.labelsHidden()
                Text("\(Int((settings.minimum*1000).rounded())) ms").typeSize(12.5,.medium).monospacedDigit().foregroundStyle(Color.mutedText)
            }.frame(height:30).padding(.top,5).disabled(!settings.enableClicks).opacity(settings.enableClicks ? 1 : 0.5)
            Divider().padding(.vertical,11)
            HStack(spacing:7) {
                SettingSymbol(name:"macwindow.on.rectangle",color:.teal)
                Text("Pusing kepala").typeSize(14,.semibold).fixedSize()
                Spacer(minLength:0)
                Picker("Tindakan pusing kepala",selection:$settings.turnMode) {
                    ForEach(TurnMode.allCases,id:\.self) { mode in Text(mode.rawValue).tag(mode) }
                }.labelsHidden().frame(width:125).controlSize(.regular)
                Toggle("Pusing kepala",isOn:$settings.switchWindows).labelsHidden().toggleStyle(.switch)
            }.frame(height:30)
            Text(settings.turnMode == .desktops
                 ? "Pusing 22° kiri atau kanan, tahan 0.5 saat dan hadap tengah. Sediakan dua desktop atau aplikasi skrin penuh."
                 : "Pusing 22° kiri atau kanan, tahan 0.5 saat dan hadap tengah. Pilih antara tetingkap pada desktop yang sama.")
                .typeSize(12.5).foregroundStyle(Color.mutedText).padding(.top,7).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
        }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:.infinity,maxHeight:.infinity).card()
    }
    func option(_ title:String,_ symbol:String,_ color:Color,_ value:Binding<Bool>) -> some View {
        HStack(spacing:9) {
            SettingSymbol(name:symbol,color:color)
            Text(title).typeSize(15,.semibold)
            Spacer()
            Toggle(title,isOn:value).labelsHidden().toggleStyle(.switch).controlSize(.regular)
        }.frame(height:30)
    }
}
struct Guide: View {
    let minimum: Double
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Text("Cara menggunakan Kerlip").typeSize(19,.bold)
            info("scope","Gabungan","Pilih 1 titik untuk mula cepat, 5 untuk tengah dan penjuru, atau 9 untuk seluruh grid. Ikut sasaran dengan mata dan sedikit gerakan kepala.")
            info("eye","Klik","Pejam kedua-dua mata selama \(Int((minimum*1000).rounded()))–880 ms, kemudian buka. Ulang dalam 550 ms untuk klik dua kali. Kursor terkunci sekejap semasa menunggu.")
            info("cursorarrow.motionlines","Larasan","Naikkan Kelancaran jika kursor bergetar. Space melaras titik tengah semasa latihan. Kalibrasi semula (⌘R) mengulang semua titik.")
            info("macwindow.on.rectangle","Pusing kepala","Kiri untuk sebelumnya, kanan untuk seterusnya. Desktop menggunakan Control + ← atau → seperti leretan tiga jari. Tetingkap memilih aplikasi dalam desktop semasa.")
            info("pause.circle","Jeda","Gerakkan trackpad, tekan Control + Option + K atau pejam mata selama 1.2 saat. Esc menutup latihan atau kalibrasi.")
            info("lock","Privasi","Kamera terbina dalam sahaja. Imej dan kalibrasi tidak disimpan. Matikan kamera untuk menamatkan sesi.")
        }.padding(20).frame(width:420).foregroundStyle(Color.primaryText).background(Color.panel).environment(\.colorScheme,.light)
    }
    func info(_ symbol:String,_ title:String,_ body:String) -> some View {
        HStack(alignment:.top,spacing:10) {
            Image(systemName:symbol).foregroundStyle(Color.accentBlue).frame(width:20)
            VStack(alignment:.leading,spacing:3) {
                Text(title).typeSize(14,.bold)
                Text(body).typeSize(13,.regular).foregroundStyle(Color.mutedText).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
