import AppKit
import ApplicationServices
import DictationCore

/// Main run loop only. Ignore synthesized function flags from arrows, brightness and media keys.
final class HotKey {
    var send: (Session.Event) -> Void = { _ in }
    var active: () -> Bool = { false }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var pressed = false
    private var swallowed: Set<Int64> = []
    var listening: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func install() {
        guard AXIsProcessTrusted() else { return }
        if let tap, CFMachPortIsValid(tap) { CGEvent.tapEnable(tap: tap, enable: true); return }
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        let callback: CGEventTapCallBack = { _, type, event, ptr in
            guard let ptr else { return Unmanaged.passUnretained(event) }
            let keys = Unmanaged<HotKey>.fromOpaque(ptr).takeUnretainedValue()
            return keys.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func enqueue(_ event: Session.Event) {
        DispatchQueue.main.async { self.send(event) }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            pressed = false
            swallowed.removeAll()
            enqueue(.cancel)
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .flagsChanged && code == 63 {
            let down = event.flags.contains(.maskSecondaryFn)
            guard down != pressed else { return false }
            if down && !event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty {
                return false
            }
            pressed = down
            let time = Double(event.timestamp) / 1e9
            enqueue(down ? .down(time) : .up(time))
            return true
        }
        if type == .keyUp { return swallowed.remove(code) != nil }
        guard type == .keyDown else { return false }
        if swallowed.contains(code) { return true }
        if code == 53 && (active() || pressed) {
            swallowed.insert(code)
            enqueue(.cancel)
            return true
        }
        if pressed {
            if code == 49 {
                swallowed.insert(code)
                enqueue(.lock)
                return true
            }
            enqueue(.cancel) // Keep Fn + arrow / delete / function combinations available.
        }
        return false
    }
}

struct Destination {
    let pid: pid_t
    let element: AXUIElement
    let selection: AXValue?

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func current() -> Destination? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let value = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        guard (attribute(element, kAXSubroleAttribute) as? String) != "AXSecureTextField" else { return nil }
        var range: AXValue?
        if let raw = attribute(element, kAXSelectedTextRangeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() {
            range = (raw as! AXValue)
        }
        return Destination(pid: app.processIdentifier, element: element, selection: range)
    }

    func insert(_ text: String) -> Bool {
        guard let now = Self.current(), pid == now.pid, CFEqual(element, now.element) else { return false }
        if let selection {
            guard let current = now.selection else { return false }
            var before = CFRange(), after = CFRange()
            guard AXValueGetValue(selection, .cfRange, &before), AXValueGetValue(current, .cfRange, &after),
                  before.location == after.location, before.length == after.length else { return false }
        }
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success,
           settable.boolValue {
            let status = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString)
            if status == .success { return true }
            if status == .cannotComplete { return false } // Ambiguous response. Do not duplicate a paste.
        }
        let role = Self.attribute(element, kAXRoleAttribute) as? String ?? ""
        guard selection != nil || ["AXTextField","AXTextArea","AXComboBox"].contains(role) else { return false }
        return paste(text)
    }

    private func paste(_ text: String) -> Bool {
        let board = NSPasteboard.general
        let original = board.changeCount
        var saved: [NSPasteboardItem] = []
        var size = 0
        for item in board.pasteboardItems ?? [] {
            let backup = NSPasteboardItem()
            for type in item.types {
                guard !type.rawValue.contains("ConcealedType"), !type.rawValue.contains("TransientType"),
                      let data = item.data(forType: type) else { return false }
                size += data.count
                guard size < 8_000_000, backup.setData(data, forType: type) else { return false }
            }
            saved.append(backup)
        }
        guard board.changeCount == original, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return false }
        board.clearContents()
        guard board.setString(text, forType: .string) else { board.writeObjects(saved); return false }
        let stamp = board.changeCount
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            guard board.changeCount == stamp else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        return true
    }
}
