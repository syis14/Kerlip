import AppKit
import Carbon.HIToolbox
import ApplicationServices

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }
    static var laptop: NSScreen? { screens.first { CGDisplayIsBuiltin($0.displayID) != 0 } }
}

/// Only registered while steering the real cursor. No keyboard event tap.
final class StopKey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var pressed: (() -> Void)?
    func register() -> Bool {
        remove()
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let error = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                          nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard error == noErr, id.signature == 0x4B524C50, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<StopKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { key.pressed?() }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { return false }
        let keyID = EventHotKeyID(signature:0x4B524C50,id:1)
        if RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | optionKey), keyID,
                               GetApplicationEventTarget(), 0, &key) != noErr {
            remove()
            return false
        }
        return true
    }
    func remove() {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        key = nil
    }
    deinit { remove() }
}

final class Pointer {
    private let source = CGEventSource(stateID:.combinedSessionState)
    private var bounds = CGRect.zero
    private var last: CGPoint?
    private var penultimate: CGPoint?
    private var movedAt = 0.0
    private var firstMismatch: Double?
    private let key = StopKey()
    private let switcher = WindowSwitcher()
    private(set) var shortcut = false
    static var allowed: Bool { AXIsProcessTrusted() && CGPreflightPostEventAccess() }

    static func requestAccess() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrusted() { _ = CGRequestPostEventAccess() }
        else { _ = AXIsProcessTrustedWithOptions([prompt:true] as CFDictionary) }
    }

    static func location(_ p: Point, in rect: CGRect) -> CGPoint {
        let q = p.bounded
        return CGPoint(x: rect.minX + (q.x * max(0,rect.width-1)).rounded(),
                       y: rect.minY + (q.y * max(0,rect.height-1)).rounded())
    }

    static func clicks(at point: CGPoint, double: Bool, source: CGEventSource?) -> [CGEvent] {
        var events = [CGEvent]()
        for count in 1...(double ? 2 : 1) {
            for type: CGEventType in [.leftMouseDown,.leftMouseUp] {
                guard let e = CGEvent(mouseEventSource:source,mouseType:type,mouseCursorPosition:point,mouseButton:.left)
                else { return [] }
                e.setIntegerValueField(.mouseEventClickState,value: Int64(count))
                e.flags = []
                events.append(e)
            }
        }
        return events
    }

    // Standard Mission Control shortcut. Only the arrow events have the
    // Control flag, so there is no synthetic modifier key to leave held.
    static func spaceShortcut(forward: Bool, source: CGEventSource?) -> [CGEvent] {
        let code = CGKeyCode(forward ? kVK_RightArrow : kVK_LeftArrow)
        guard let down = CGEvent(keyboardEventSource:source, virtualKey:code, keyDown:true),
              let up = CGEvent(keyboardEventSource:source, virtualKey:code, keyDown:false)
        else { return [] }
        for event in [down,up] { event.flags = .maskControl }
        return [down,up]
    }

    func arm(on screen: NSScreen, stop: @escaping ()->Void) -> Point? {
        disarm()
        guard Self.allowed, let source, let cursor = CGEvent(source:nil)?.location else { return nil }
        source.localEventsSuppressionInterval = 0
        bounds = CGDisplayBounds(screen.displayID)
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        key.pressed = stop
        shortcut = key.register()
        last = cursor
        return Point((cursor.x-bounds.minX)/bounds.width,(cursor.y-bounds.minY)/bounds.height).bounded
    }
    func disarm() {
        switcher.reset()
        key.remove()
        key.pressed = nil
        shortcut = false
        last = nil
        penultimate = nil
        firstMismatch = nil
        bounds = .zero
    }

    /// A physical pointer move takes priority, including during a pending blink.
    /// If WindowServer is one frame behind, hold until the event catches up.
    func deliver(_ action: Action, at position: Point, now: Double, mode: TurnMode) -> String? {
        guard let last, let source, let current = CGEvent(source:nil)?.location else { return "Kursor tidak tersedia." }
        guard NSEvent.pressedMouseButtons == 0 else { return "Kawalan dijeda oleh tetikus." }
        let delta = hypot(current.x-last.x,current.y-last.y)
        if delta > 3 {
            if firstMismatch == nil { firstMismatch = now }
            let lag = penultimate.map { hypot(current.x-$0.x,current.y-$0.y) <= 3 } ?? false
            if lag && now - movedAt < 0.10 && now - (firstMismatch ?? now) < 0.10 { return nil }
            return "Trackpad atau tetikus mengambil alih."
        }
        firstMismatch = nil
        switch action {
        case .move:
            let point = Self.location(position,in:bounds)
            guard point != last else { return nil }
            guard let event = CGEvent(mouseEventSource:source,mouseType:.mouseMoved,mouseCursorPosition:point,mouseButton:.left)
            else { return "Kursor tidak dapat digerakkan." }
            event.post(tap:.cghidEventTap)
            penultimate = last
            self.last = point
            movedAt = now
        case .single, .double:
            guard Self.allowed, bounds.contains(last), delta <= 2 else { return "Klik dibatalkan." }
            let events = Self.clicks(at:last,double:action == .double,source:source)
            guard !events.isEmpty else { return "Klik tidak tersedia." }
            for event in events { event.post(tap:.cghidEventTap) }
        case .previousWindow, .nextWindow:
            guard Self.allowed, delta <= 2 else { return "Pertukaran tetingkap dibatalkan." }
            let forward = action == .nextWindow
            if mode == .windows { return switcher.step(forward:forward) }
            let pressed = CGEventSource.flagsState(.combinedSessionState)
            guard pressed.intersection([.maskControl,.maskCommand,.maskAlternate,.maskShift]).isEmpty else {
                return "Lepaskan kekunci pengubah sebelum menukar desktop."
            }
            let pair = Self.spaceShortcut(forward:forward,source:source)
            guard pair.count == 2 else { return "Pintasan desktop tidak tersedia." }
            for event in pair { event.post(tap:.cghidEventTap) }
            return nil
        case .hold, .pause: break
        }
        return nil
    }
}
