import AppKit
import ApplicationServices

/// WindowServer supplies the current Space in front-to-back order. Only IDs
/// survive each gesture. A raise changes z-order, not the left/right cycle.
struct WindowCycle {
    struct Slot {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect

        init?(_ fields: [String:Any], excluding ownPID: pid_t) {
            guard let owner = fields[kCGWindowOwnerPID as String] as? NSNumber,
                  owner.int32Value > 0, owner.int32Value != ownPID,
                  let number = fields[kCGWindowNumber as String] as? NSNumber, number.uint32Value != 0,
                  (fields[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let alpha = fields[kCGWindowAlpha as String] as? NSNumber, alpha.doubleValue > 0,
                  let bounds = fields[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation:bounds), !rect.isInfinite,
                  rect.width >= 64, rect.height >= 40 else { return nil }
            id = number.uint32Value
            pid = owner.int32Value
            frame = rect
        }
    }

    private var order: [CGWindowID] = []

    mutating func candidates(_ visible: [Slot], active: pid_t?, forward: Bool) -> [Slot] {
        let slots = Dictionary(visible.map { ($0.id,$0) }, uniquingKeysWith: { first,_ in first })
        order.removeAll { slots[$0] == nil }
        var known = Set(order)
        for slot in visible where known.insert(slot.id).inserted { order.append(slot.id) }
        let current = visible.first { $0.pid == active }?.id
        let sequence = forward ? order : Array(order.reversed())
        guard let current, let start = sequence.firstIndex(of:current) else {
            return sequence.compactMap { slots[$0] }
        }
        return (1..<sequence.count).compactMap { slots[sequence[(start+$0) % sequence.count]] }
    }

    struct Standard {
        let frame: CGRect
        let main: Bool
        init?(role: String?, subrole: String?, minimized: Bool?, modal: Bool?, frame: CGRect, main: Bool) {
            guard role == kAXWindowRole, subrole == kAXStandardWindowSubrole,
                  minimized == false, modal != true else { return nil }
            self.frame = frame
            self.main = main
        }
    }

    /// AX does not expose a public WindowServer ID. Compare the two top-left
    /// coordinate systems within rounding error. Avoid ambiguous off-Space
    /// matches, and pair stacked equal-size windows in main-first order.
    static func match(_ slot: Slot, visible: [Slot], windows: [Standard]) -> Int? {
        func same(_ frame: CGRect) -> Bool {
            abs(frame.minX-slot.frame.minX) <= 1 && abs(frame.minY-slot.frame.minY) <= 1 &&
            abs(frame.width-slot.frame.width) <= 1 && abs(frame.height-slot.frame.height) <= 1
        }
        let stack = visible.filter { $0.pid == slot.pid && same($0.frame) }
        var indices = windows.indices.filter { same(windows[$0].frame) }
        guard indices.count == stack.count, let rank = stack.firstIndex(where: { $0.id == slot.id }) else { return nil }
        if let main = indices.firstIndex(where: { windows[$0].main }) {
            indices.insert(indices.remove(at:main),at:0)
        }
        return indices[rank]
    }
}

final class WindowSwitcher {
    private var cycle = WindowCycle()
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    func reset() { cycle = WindowCycle() }

    /// Only called on a confirmed live gesture, never during practice or on
    /// individual camera frames. No key events, screen capture, or window titles.
    func step(forward: Bool) -> String? {
        guard AXIsProcessTrusted() else { return "Benarkan kawalan Kerlip dalam tetapan Mac." }
        guard NSEvent.pressedMouseButtons == 0 else { return "Tukar tetingkap dibatalkan oleh tetikus." }
        let deadline = now + 0.11
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && !$0.isTerminated && $0.processIdentifier > 0
        }
        let byPID = Dictionary(apps.map { ($0.processIdentifier,$0) }, uniquingKeysWith: { first,_ in first })
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String:Any]] else {
            return "Senarai tetingkap tidak tersedia."
        }
        let visible = list.compactMap { WindowCycle.Slot($0,excluding:ownPID) }.filter { byPID[$0.pid] != nil }
        var cache: [pid_t:[Entry]] = [:]
        for slot in cycle.candidates(visible,active:active,forward:forward) {
            if now >= deadline { return "Tetingkap lambat memberi respons. Cuba lagi." }
            guard let app = byPID[slot.pid] else { continue }
            if cache[slot.pid] == nil { cache[slot.pid] = windows(slot.pid,before:deadline) }
            guard let entries = cache[slot.pid],
                  let index = WindowCycle.match(slot,visible:visible,windows:entries.map(\.info)) else { continue }
            let window = entries[index].element
            guard now < deadline, !app.isHidden, !app.isTerminated,
                  NSEvent.pressedMouseButtons == 0, AXIsProcessTrusted(),
                  AXUIElementPerformAction(window,kAXRaiseAction as CFString) == .success else {
                return "Tidak dapat menaikkan tetingkap. Cuba lagi."
            }
            // Set the intended main window before activating a background app.
            _ = AXUIElementSetAttributeValue(window,kAXMainAttribute as CFString,kCFBooleanTrue)
            if app.isActive || app.activate(options:[]) { return nil }
            let owner = AXUIElementCreateApplication(slot.pid)
            if AXUIElementSetMessagingTimeout(owner,0.035) == .success,
               AXUIElementSetAttributeValue(owner,kAXFrontmostAttribute as CFString,kCFBooleanTrue) == .success { return nil }
            return "Aplikasi itu tidak dapat diaktifkan."
        }
        return "Buka dua tetingkap biasa pada desktop yang sama."
    }

    private struct Entry {
        let element: AXUIElement
        let info: WindowCycle.Standard
    }

    private func windows(_ pid: pid_t, before deadline: Double) -> [Entry] {
        let owner = AXUIElementCreateApplication(pid)
        var raw: CFTypeRef?
        guard AXUIElementSetMessagingTimeout(owner,0.035) == .success,
              AXUIElementCopyAttributeValue(owner,kAXWindowsAttribute as CFString,&raw) == .success,
              let elements = raw as? [AnyObject] else { return [] }
        let keys = [kAXRoleAttribute,kAXSubroleAttribute,kAXMinimizedAttribute,kAXModalAttribute,
                    kAXPositionAttribute,kAXSizeAttribute,kAXMainAttribute] as CFArray
        var result: [Entry] = []
        for item in elements {
            guard now < deadline else { return [] }
            guard CFGetTypeID(item) == AXUIElementGetTypeID() else { continue }
            let element = item as! AXUIElement
            var values: CFArray?
            var origin = CGPoint.zero, size = CGSize.zero
            guard AXUIElementSetMessagingTimeout(element,0.035) == .success,
                  AXUIElementCopyMultipleAttributeValues(element,keys,[],&values) == .success,
                  let a = values as? [AnyObject], a.count == 7,
                  CFGetTypeID(a[4]) == AXValueGetTypeID(), CFGetTypeID(a[5]) == AXValueGetTypeID(),
                  AXValueGetValue(a[4] as! AXValue,.cgPoint,&origin),
                  AXValueGetValue(a[5] as! AXValue,.cgSize,&size),
                  let info = WindowCycle.Standard(role:a[0] as? String,subrole:a[1] as? String,
                                                  minimized:a[2] as? Bool,modal:a[3] as? Bool,
                                                  frame:CGRect(origin:origin,size:size),main:a[6] as? Bool == true)
            else { continue }
            result.append(Entry(element:element,info:info))
        }
        return result
    }
}
