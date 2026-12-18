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
        if let txt = extractSelectedText(fromContainer: systemWide) {
            return txt
        }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            let appElement = AXUIElementCreateApplication(pid)
            if let txt = extractSelectedText(fromContainer: appElement) {
                return txt
            }
        }
        return nil
    }

    private static func extractSelectedText(fromContainer container: AXUIElement) -> String? {
        var focusedObj: CFTypeRef?
        let focusErr = AXUIElementCopyAttributeValue(container, kAXFocusedUIElementAttribute as CFString, &focusedObj)
        guard focusErr == .success, let focusedElement = focusedObj else {
            return nil
        }
        let axElement = focusedElement as! AXUIElement

        var selectedObj: CFTypeRef?
        let selErr = AXUIElementCopyAttributeValue(axElement, kAXSelectedTextAttribute as CFString, &selectedObj)
        if selErr == .success, let selectedText = selectedObj as? String, !selectedText.isEmpty {
            return selectedText
        }

        // Fallback for elements exposing AXSelectedTextRange + AXStringForRange instead of AXSelectedText
        var rangeObj: CFTypeRef?
        let rangeErr = AXUIElementCopyAttributeValue(axElement, kAXSelectedTextRangeAttribute as CFString, &rangeObj)
        if rangeErr == .success, let rangeVal = rangeObj {
            var strObj: CFTypeRef?
            let strErr = AXUIElementCopyParameterizedAttributeValue(
                axElement,
                kAXStringForRangeParameterizedAttribute as CFString,
                rangeVal,
                &strObj
            )
            if strErr == .success, let rangedText = strObj as? String, !rangedText.isEmpty {
                return rangedText
            }
        }
        return nil
    }

    /// Reads selected text via Cmd+C asynchronously without blocking the main run loop
    /// and waits for physically held modifiers (e.g. Control+Option from ⌃⌥T) to release first.
    @MainActor
    public static func readSelectedTextViaClipboardAsync() async -> String? {
        guard isTrusted(prompt: false) else { return nil }

        // Wait up to 450ms for physical modifier keys (⌃⌥⇧⌘) to be released so ⌘C
        // does not become ⌃⌥⌘C inside browsers/Electron/macOS apps.
        let modifierMask: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
        let releaseDeadline = Date().addingTimeInterval(0.45)
        while !CGEventSource.flagsState(.hidSystemState).intersection(modifierMask).isEmpty && Date() < releaseDeadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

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

        let deadline = Date().addingTimeInterval(0.36)
        while pasteboard.changeCount == changeCountBefore && Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        guard pasteboard.changeCount != changeCountBefore else {
            return nil
        }

        let copied = pasteboard.string(forType: .string)
            ?? pasteboard.string(forType: NSPasteboard.PasteboardType("public.utf8-plain-text"))

        // Restore previous pasteboard contents cleanly in a single write
        pasteboard.clearContents()
        let restoredObjects: [NSPasteboardItem] = previousItems.map { dict in
            let newItem = NSPasteboardItem()
            for (type, data) in dict {
                newItem.setData(data, forType: type)
            }
            return newItem
        }
        if !restoredObjects.isEmpty {
            pasteboard.writeObjects(restoredObjects)
        }

        guard let copied, !copied.isEmpty else { return nil }
        return copied
    }

    /// Synchronous convenience wrapper kept for non-async callers.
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

        let deadline = Date().addingTimeInterval(0.22)
        while pasteboard.changeCount == changeCountBefore && Date() < deadline {
            usleep(10_000)
        }

        guard pasteboard.changeCount != changeCountBefore else {
            return nil
        }

        let copied = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        let restoredObjects: [NSPasteboardItem] = previousItems.map { dict in
            let newItem = NSPasteboardItem()
            for (type, data) in dict {
                newItem.setData(data, forType: type)
            }
            return newItem
        }
        if !restoredObjects.isEmpty {
            pasteboard.writeObjects(restoredObjects)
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
