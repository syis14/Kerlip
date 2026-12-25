import AppKit
import AVFoundation
import SwiftUI

enum Stage: Equatable {
    case idle, starting, setup, calibrating, centering, practice, ready, live
    var overlay: Bool { self == .calibrating || self == .centering || self == .practice }
}

final class Desk: ObservableObject {
    @Published var stage: Stage = .idle {
        didSet { if oldValue != stage { changed?(oldValue, stage) } }
    }
    @Published var settings = Settings() {
        didSet {
            if settings != oldValue {
                let profileChanged = (oldValue.motion == .hybrid) != hybrid ||
                    (hybrid && oldValue.hybridPoints != settings.hybridPoints)
                if profileChanged && (stage == .setup || stage == .ready) {
                    stage = map == nil ? .setup : .ready
                    note = ""
                    hint = ""
                    lastGood = 0
                    autoCenter = false
                    distance = 1
                    refreshPermissions()
                }
                controller.reset()
                position = .center
                updateGesture("")
            }
        }
    }
    @Published var eyes: Eyes?
    @Published var position = Point.center
    @Published var hint = ""
    @Published var note = ""
    @Published var calibration = Calibration()
    @Published var gesture = ""
    @Published var clicks = 0
    @Published var doubles = 0
    @Published var permission = false
    @Published var requestedAccess = false
    @Published var cameraDenied = false
    @Published var fps = 0
    @Published var flash: Point?
    @Published var closed = false
    @Published var pending = false
    @Published var keyAvailable = true
    var changed: ((Stage,Stage)->Void)?
    private let camera = Camera()
    private let pointer = Pointer()
    @Published private(set) var distance = 1.0
    private var autoCenter = false
    private var resumePractice = false
    private var profiles: [Int:GazeMap] = [:]
    private var eyeMap: GazeMap?
    var hybrid: Bool { settings.motion == .hybrid }
    private var map: GazeMap? {
        get { hybrid ? profiles[settings.hybridPoints] : eyeMap }
        set { if hybrid { profiles[settings.hybridPoints] = newValue } else { eyeMap = newValue } }
    }
    var pointCount: Int { hybrid ? settings.hybridPoints : 9 }
    var calibrated: Bool { map != nil }
    @Published private(set) var turnMessage = ""
    var turnAvailable: Bool { map?.reference.rotation?.valid == true }
    var distanceText: String {
        let amount = Int((abs(distance - 1) * 100).rounded())
        if amount < 5 { return "Jarak asal" }
        return distance < 1 ? "Lebih dekat ~\(amount)%" : "Lebih jauh ~\(amount)%"
    }
    private var controller = Controller()
    private var epoch = 0
    private var lastFrame = 0.0
    private var lastGood = 0.0
    private var fpsStart = 0.0
    private var frames = 0
    private var lastEvent = 0.0
    private var liveAfter = 0.0
    private var startedAt = 0.0
    private var statusTimer: Timer?
    private var lastPermissionCheck = 0.0
    var running: Bool { stage != .idle && stage != .starting }
    var clock: Double { ProcessInfo.processInfo.systemUptime }
    var canStart: Bool { eyes != nil && clock - lastGood < 0.35 && hint.isEmpty }

    func startCamera() {
        guard stage == .idle else { return }
        guard NSScreen.laptop != nil else { note = "Buka skrin MacBook untuk menggunakan Kerlip."; return }
        epoch += 1
        let token = epoch
        note = ""
        hint = Reading.waiting.hint
        cameraDenied = false
        autoCenter = hybrid
        stage = .starting
        func begin(_ granted: Bool) {
            guard token == epoch else { return }
            guard granted else {
                cameraDenied = true
                stop("Benarkan Kerlip dalam Privacy & Security → Camera.")
                return
            }
            startedAt = clock
            lastFrame = 0
            lastGood = 0
            fpsStart = clock
            frames = 0
            let timer = Timer(timeInterval:0.20,repeats:true) { [weak self] _ in self?.watch() }
            RunLoop.main.add(timer,forMode:.common)
            statusTimer = timer
            camera.start(onReading: { [weak self] reading, t in
                guard let self, self.epoch == token else { return }
                self.receive(reading,at:t)
            }, onFailure: { [weak self] message in
                guard let self, self.epoch == token else { return }
                self.stop(message)
            })
        }
        switch AVCaptureDevice.authorizationStatus(for:.video) {
        case .authorized: begin(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for:.video) { granted in
                DispatchQueue.main.async { begin(granted) }
            }
        default: begin(false)
        }
    }

    func stop(_ message: String = "") {
        epoch += 1
        statusTimer?.invalidate()
        statusTimer = nil
        pointer.disarm()
        camera.stop()
        controller.reset()
        profiles.removeAll()
        eyeMap = nil
        autoCenter = false
        distance = 1
        eyes = nil
        position = .center
        hint = ""
        note = message
        fps = 0
        calibration = Calibration()
        resetDisplay()
        stage = .idle
    }
    func refreshPermissions() {
        if cameraDenied && AVCaptureDevice.authorizationStatus(for:.video) == .authorized {
            cameraDenied = false
            note = ""
        }
        if stage == .ready || stage == .live {
            let current = Pointer.allowed
            if permission != current { permission = current }
            if stage == .live && !current { pause("Kebenaran Accessibility diperlukan semula.") }
            if current && requestedAccess { requestedAccess = false; note = "" }
        }
    }
    func openSettings(camera: Bool) {
        let part = camera ? "Camera" : "Accessibility"
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + part) {
            NSWorkspace.shared.open(url)
        }
    }
    func requestControl() {
        guard stage == .ready else { return }
        refreshPermissions()
        if permission { activate(); return }
        if requestedAccess && !AXIsProcessTrusted() { openSettings(camera:false) }
        else { requestedAccess = true; Pointer.requestAccess() }
        note = "Benarkan Kerlip di Privacy & Security → Accessibility atau Device Control and Data Access."
    }

    func recalibrate() {
        if stage == .live { pause("Kawalan dijeda.") }
        if stage == .idle { startCamera(); autoCenter = true; return }
        calibrate()
    }
    func calibrate(centerOnly: Bool = false) {
        guard stage == .setup || stage == .ready || stage == .practice else { return }
        // Permit starting even while the face is out of range. Reacquire
        // against the new target, never against an obsolete calibration.
        if centerOnly && map == nil { return }
        autoCenter = false
        resumePractice = stage == .practice || !centerOnly || map == nil
        if hybrid && !centerOnly {
            calibration = Calibration(hybridPoints:pointCount,eyeAssist:settings.eyeAssist)
        } else { calibration = Calibration(singlePoint:centerOnly) }
        controller.reset()
        resetDisplay()
        note = ""
        hint = ""
        stage = calibration.singlePoint ? .centering : .calibrating
    }
    func practice() {
        guard map != nil, stage != .live else { return }
        resetDisplay()
        controller.reset()
        position = .center
        note = ""
        stage = .practice
    }
    func leaveOverlay(_ message: String = "") {
        guard stage.overlay else { return }
        calibration = Calibration()
        controller.reset()
        updateGesture("")
        position = .center
        note = message
        stage = map == nil ? .setup : .ready
        refreshPermissions()
    }
    func dismiss() {
        if stage.overlay { leaveOverlay() }
        else if stage == .live { pause("Kawalan dijeda.") }
    }

    private func activate() {
        guard stage == .ready, canStart, map != nil, let screen = NSScreen.laptop else {
            note = "Kembali ke posisi kalibrasi dahulu."
            return
        }
        guard let initial = pointer.arm(on:screen,stop:{ [weak self] in self?.pause("Kawalan dijeda.") }) else {
            refreshPermissions()
            note = "Semak kebenaran Accessibility untuk Kerlip."
            return
        }
        keyAvailable = pointer.shortcut
        controller.reset(at:initial)
        resetDisplay()
        note = ""
        liveAfter = clock + 1.25
        stage = .live
    }
    func pause(_ reason: String) {
        guard stage == .live else { return }
        pointer.disarm()
        controller.reset()
        resetDisplay()
        note = reason
        stage = .ready
    }

    private func resetDisplay() {
        clicks = 0
        doubles = 0
        updateGesture("")
    }
    private func updateGesture(_ text: String) {
        turnMessage = ""
        gesture = text
        lastEvent = clock
        closed = false
        pending = false
        flash = nil
    }
    private func watch() {
        let now = clock
        if now - lastPermissionCheck >= 0.8 {
            refreshPermissions()
            lastPermissionCheck = now
        }
        if now - (lastFrame == 0 ? startedAt : lastFrame) > 8.0 {
            stop("Kamera tidak menghantar imej. Cuba hidupkan semula.")
            return
        }
        if lastFrame > 0 && now - lastFrame > 0.35 {
            lost("Isyarat kamera terputus.")
        }
        if stage == .live && now - lastGood > 1.0 { pause("Isyarat mata hilang. Kawalan dijeda.") }
        if now - lastEvent > 0.90 && !gesture.isEmpty { gesture = ""; flash = nil }
    }
    private func lost(_ reason: String, at t: Double? = nil, multiple: Bool = false) {
        eyes = nil
        turnMessage = ""
        hint = reason
        controller.interrupt()
        if closed { closed = false }
        if pending { pending = false }
        if stage == .calibrating || stage == .centering { calibration.suspend(at:t ?? clock, multiple:multiple) }
    }
    func receive(_ reading: Reading, at t: Double) {
        guard stage != .idle else { return }
        if clock - t > 0.20 { lost("Menunggu bingkai baharu…"); return }
        if stage == .starting { stage = .setup }
        if lastFrame > 0 && t - lastFrame > 0.22 {
            controller.interrupt()
            if t - lastFrame > 0.85 { pause("Isyarat kamera terputus. Kawalan dijeda.") }
        }
        lastFrame = t
        frames += 1
        if t - fpsStart >= 1 {
            fps = Int((Double(frames)/(t-fpsStart)).rounded())
            fpsStart = t
            frames = 0
        }
        guard case .eyes(let e) = reading else {
            if case .multiple = reading {
                lost(reading.hint, at:t, multiple:true)
                pause("Lebih daripada satu muka dikesan.")
            } else { lost(reading.hint,at:t) }
            return
        }
        if let map, stage != .calibrating, stage != .centering {
            let aligned = hybrid ? Hybrid.aligned(e,with:map.reference) : map.aligned(e)
            let turning = settings.switchWindows && HeadTurn.compatible(e,map.reference)
            if !aligned && !turning {
                lost(hybrid ? "Hadapkan muka ke skrin atau tekan Pusatkan." : "Kembali ke posisi asal atau kalibrasi semula.",at:t)
                if stage == .ready || stage == .practice { eyes = e }
                return
            }
            if hybrid {
                let ratio = Hybrid.distanceRatio(e,from:map.reference)
                if ratio.isFinite { distance += (ratio - distance) * 0.12 }
            }
        }
        eyes = e
        lastGood = t
        if !hint.isEmpty { hint = "" }
        switch stage {
        case .setup:
            if autoCenter && NSApp?.isActive == true && NSApp?.keyWindow != nil {
                calibrate()
            }
        case .calibrating, .centering:
            if let message = calibration.update(e,time:t) { hint = message }
            if stage == .centering, let sample = calibration.samples.first, hybrid {
                map = map?.recentered(sample) ?? .neutral(sample)
                distance = 1
                calibration = Calibration()
                if resumePractice { practice() }
                else { leaveOverlay("Posisi kepala dan mata dikemas kini.") }
            } else if stage == .centering, let sample = calibration.samples.first, var corrected = map {
                let change = Point.center - corrected.prediction(sample)
                guard change.length < 0.32 else {
                    leaveOverlay("Perubahan terlalu besar. Jalankan kalibrasi semula.")
                    return
                }
                corrected.correction = corrected.correction + change
                map = corrected
                leaveOverlay("Titik tengah dikemas kini.")
            } else if calibration.done {
                let fitted = hybrid ? GazeMap.fitHybrid(calibration.samples,eyeAssist:settings.eyeAssist)
                                    : GazeMap.fit(calibration.samples)
                guard let learned = fitted else {
                    leaveOverlay(hybrid ? "Bacaan kurang konsisten. Cuba lagi atau pilih 1 titik." :
                                          "Bacaan mata kurang jelas. Cuba Gabungan dengan 1 titik.")
                    return
                }
                map = learned
                distance = 1
                calibration = Calibration()
                practice()
            }
        case .practice, .ready, .live:
            guard let map else { return }
            if stage == .live && t < liveAfter { return }
            let action = controller.step(e,at:t,using:map,settings:settings)
            position = controller.position
            if turnMessage != controller.turn.state.message { turnMessage = controller.turn.state.message }
            let isClosed = controller.blink.closedAt != nil
            let isPending = controller.blink.firstUp != nil
            if isClosed != closed { closed = isClosed }
            if isPending != pending { pending = isPending }
            if action == .pause {
                pause("Mata dipejam lama. Kawalan dijeda.")
                return
            }
            if stage == .live {
                if let reason = pointer.deliver(action,at:position,now:clock,mode:settings.turnMode) {
                    pause(reason)
                } else if action == .nextWindow || action == .previousWindow {
                    // Suppress motion and start a new blink/turn sequence after
                    // the system's transition to the next window or Space.
                    liveAfter = clock + 0.68
                    controller.interrupt()
                }
            } else if action == .nextWindow || action == .previousWindow {
                updateGesture(settings.turnMode.caption(for:action))
            } else if action == .single || action == .double {
                if action == .single { clicks += 1 } else { doubles += 1 }
                updateGesture(action == .single ? "Klik" : "Klik dua kali")
                flash = position
            }
        default: break
        }
    }
}
