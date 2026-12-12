import AppKit
import ApplicationServices
import DictationCore

/// Main run loop only. Mouse clicks invalidate pending modifier taps, but always pass through.
final class HotKey {
    var send: (Session.Event) -> Void = { _ in }
    var active: () -> Bool = { false }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var shortcut = Shortcut()
    func select(_ trigger: Shortcut.Trigger) {
        if shortcut.trigger != trigger { shortcut = Shortcut(trigger) }
    }
    var listening: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func reset() { shortcut = Shortcut(shortcut.trigger) }
    func uninstall() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        reset()
    }

    func install() {
        guard AXIsProcessTrusted() else { return }
        if let tap, CFMachPortIsValid(tap) { CGEvent.tapEnable(tap: tap, enable: true); return }
        uninstall()
        let mask = [CGEventType.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown].reduce(CGEventMask(0)) {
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
        if type != .flagsChanged && type != .tapDisabledByTimeout && type != .tapDisabledByUserInput,
           !shortcut.tracking && !active() { return false }
        let result = route(type, event)
        if let event = result.event { enqueue(event) }
        return result.consume
    }

    // Accept in-memory events for native checks without sending keystrokes
    // to the host, requesting system permissions or installing a tap.
    func route(_ type: CGEventType, _ event: CGEvent) -> Shortcut.Response {
        let input: Shortcut.Input
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            input = .disconnected
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            switch type {
            case .flagsChanged where code == 58 || code == 61:
                let other: CGEventFlags = [.maskControl, .maskShift, .maskCommand, .maskSecondaryFn]
                input = .option(code: code, down: event.flags.contains(.maskAlternate),
                                modified: !event.flags.intersection(other).isEmpty,
                                timestamp: Double(event.timestamp) / 1e9)
            case .flagsChanged where code == 63:
                let modified = !event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
                input = .fn(down: event.flags.contains(.maskSecondaryFn), modified: modified,
                            timestamp: Double(event.timestamp) / 1e9)
            case .keyDown: input = .press(code)
            case .keyUp: input = .release(code)
            default: input = .interrupt
            }
        }
        return shortcut.handle(input, active: active())
    }
}

/// The app's trial editor has a local responder. Avoid a synchronous AX call back
/// into this process, and reject delayed results if the user has edited or moved.
@MainActor
final class LocalSelection {
    private weak var editor: NSTextView?
    private let selection: NSRange
    private let original: String

    init?(_ view: NSTextView) {
        guard view.isEditable, !view.isFieldEditor, !view.hasMarkedText(),
              view.selectedRanges.count == 1 else { return nil }
        editor = view
        selection = view.selectedRange()
        original = view.string
    }

    func insert(_ text: String, focused: NSTextView?) -> Bool {
        guard let editor, editor === focused, editor.isEditable, !editor.hasMarkedText(),
              editor.selectedRanges.count == 1,
              editor.selectedRange() == selection, editor.string == original else { return false }
        editor.insertText(text, replacementRange: selection)
        return editor.string == (original as NSString).replacingCharacters(in: selection, with: text)
    }
}

@MainActor
enum Destination {
    case local(LocalSelection)
    case remote(RemoteDestination)

    static func current() -> Destination? {
        if NSApp.isActive {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
                  let selection = LocalSelection(editor) else { return nil }
            return .local(selection)
        }
        return RemoteDestination.current().map { .remote($0) }
    }

    func insert(_ text: String) -> Bool {
        switch self {
        case .local(let selection):
            return NSApp.isActive && selection.insert(text, focused: NSApp.keyWindow?.firstResponder as? NSTextView)
        case .remote(let target):
            return !NSApp.isActive && target.insert(text)
        }
    }
}

@MainActor
struct RemoteDestination {
    let pid: pid_t
    let element: AXUIElement
    let selection: AXValue?
    let length: Int?

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    static func current() -> RemoteDestination? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.12)
        guard let value = attribute(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.12)
        guard (attribute(element, kAXSubroleAttribute) as? String) != "AXSecureTextField" else { return nil }
        var range: AXValue?
        if let raw = attribute(element, kAXSelectedTextRangeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() {
            range = (raw as! AXValue)
        }
        let length = attribute(element, kAXNumberOfCharactersAttribute) as? Int
        return RemoteDestination(pid: app.processIdentifier, element: element, selection: range, length: length)
    }

    private func stillFocused() -> Bool {
        guard let now = Self.current(), pid == now.pid, CFEqual(element, now.element),
              length == now.length else { return false }
        if let selection {
            guard let current = now.selection else { return false }
            var before = CFRange(), after = CFRange()
            guard AXValueGetValue(selection, .cfRange, &before), AXValueGetValue(current, .cfRange, &after),
                  before.location == after.location, before.length == after.length else { return false }
        }
        return true
    }

    func insert(_ text: String) -> Bool {
        guard stillFocused() else { return false }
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
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false),
              let backup = TemporaryPasteboard(board), stillFocused(), backup.put(text) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(pid)
        up.postToPid(pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { backup.restore() }
        return true
    }
}

@MainActor
final class TemporaryPasteboard {
    private let board: NSPasteboard
    private let original: Int
    private let items: [NSPasteboardItem]
    private var stamp: Int?

    init?(_ board: NSPasteboard) {
        self.board = board
        original = board.changeCount
        var saved: [NSPasteboardItem] = []
        var size = 0
        guard let contents = board.pasteboardItems else { return nil }
        for item in contents {
            guard !item.types.contains(where: { type in
                ["ConcealedType", "TransientType", "AutoGeneratedType", "FilePromise"].contains { type.rawValue.contains($0) }
                    || type == .tiff || type == .png
            }) else { return nil }
            let backup = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type) else { return nil }
                size += data.count
                guard size < 8_000_000, backup.setData(data, forType: type) else { return nil }
            }
            saved.append(backup)
        }
        items = saved
    }
    func put(_ text: String) -> Bool {
        guard board.changeCount == original else { return false }
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string),
              item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType")) else { return false }
        stamp = board.clearContents()
        guard board.writeObjects([item]) else { restore(); return false }
        stamp = board.changeCount
        return true
    }
    func restore() {
        guard board.changeCount == stamp else { return }
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
        stamp = nil
    }
}
