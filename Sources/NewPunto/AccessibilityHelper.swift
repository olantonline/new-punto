import AppKit
import ApplicationServices
import Carbon
import Foundation

/// Helpers for Accessibility permissions, selected text reading, and synthetic keystroke posting.
public enum AccessibilityHelper {
    /// Magic userData tag applied to all synthetic CGEvents posted by NewPunto so the tap ignores them.
    public static let syntheticEventTag: Int64 = 0x50554E54

    public static func isTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Reads currently selected text from the focused UI element using Accessibility API.
    public static func readSelectedTextViaAX() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        let focusErr = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj)
        guard focusErr == .success, let focusedElement = focusedObj else {
            return nil
        }

        let axElement = focusedElement as! AXUIElement
        var selectedObj: CFTypeRef?
        let selErr = AXUIElementCopyAttributeValue(axElement, kAXSelectedTextAttribute as CFString, &selectedObj)
        guard selErr == .success, let selectedText = selectedObj as? String, !selectedText.isEmpty else {
            return nil
        }
        return selectedText
    }

    /// Reads selected text via Cmd+C while preserving the user's existing pasteboard contents.
    public static func readSelectedTextViaClipboard() -> String? {
        let pasteboard = NSPasteboard.general
        let previousItems = pasteboard.pasteboardItems?.compactMap { item -> [NSPasteboard.PasteboardType: Data]? in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict.isEmpty ? nil : dict
        } ?? []

        let changeCountBefore = pasteboard.changeCount
        postShortcut(keyCode: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)

        // Wait briefly for the target app to populate the pasteboard
        let deadline = Date().addingTimeInterval(0.22)
        while pasteboard.changeCount == changeCountBefore && Date() < deadline {
            usleep(10_000)
        }

        guard pasteboard.changeCount != changeCountBefore else {
            return nil
        }

        let copied = pasteboard.string(forType: .string)

        // Restore previous pasteboard contents
        pasteboard.clearContents()
        for dict in previousItems {
            let newItem = NSPasteboardItem()
            for (type, data) in dict {
                newItem.setData(data, forType: type)
            }
            pasteboard.writeObjects([newItem])
        }

        guard let copied, !copied.isEmpty else { return nil }
        return copied
    }

    /// Posts N Backspace keystrokes.
    public static func postBackspaces(count: Int) {
        guard count > 0 else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<count {
            if let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Delete), keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Delete), keyDown: false) {
                down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
                up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
            usleep(1_500)
        }
    }

    /// Posts arbitrary Unicode text using CGEventKeyboardSetUnicodeString (layout-independent!).
    public static func postUnicodeText(_ text: String) {
        guard !text.isEmpty else { return }
        let source = CGEventSource(stateID: .hidSystemState)

        // Post character-by-character (or small chunks) for maximum compatibility with Electron, browsers, and native apps
        for scalarChunk in text {
            if scalarChunk == "\n" || scalarChunk == "\r" {
                postKey(keyCode: CGKeyCode(kVK_Return))
                continue
            }
            if scalarChunk == "\t" {
                postKey(keyCode: CGKeyCode(kVK_Tab))
                continue
            }
            let utf16 = Array(String(scalarChunk).utf16)
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
                up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
                down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
                up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
            usleep(1_500)
        }
    }

    public static func postKey(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .hidSystemState)
        if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            down.flags = flags
            up.flags = flags
            down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    public static func postShortcut(keyCode: CGKeyCode, flags: CGEventFlags) {
        // Use .privateState so physically held modifiers (e.g. Control+Option from ⌃⌥T)
        // do not bleed into synthetic Command+C.
        let source = CGEventSource(stateID: .privateState)
        if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            down.flags = flags
            up.flags = flags
            down.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            up.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }
}
