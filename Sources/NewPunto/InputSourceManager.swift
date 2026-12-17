import Carbon
import Foundation
import PuntoCore

/// Manages macOS keyboard input sources (Russian & English) via Carbon TIS APIs.
/// All Carbon TIS calls are dispatched onto the main queue because HIToolbox asserts main-queue execution.
public final class InputSourceManager: @unchecked Sendable {
    public static let layoutChangedNotification = Notification.Name("NewPuntoLayoutChanged")

    private var englishSource: TISInputSource?
    private var russianSource: TISInputSource?
    private var observer: NSObjectProtocol?

    public init() {
        runOnMainSync {
            self.refreshSourcesOnMain()
        }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { _ in
            NotificationCenter.default.post(name: InputSourceManager.layoutChangedNotification, object: nil)
        }
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    private func runOnMainSync<T: Sendable>(_ work: @MainActor () -> T) -> T {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { work() }
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated { work() }
        }
    }

    /// Discovers enabled English and Russian keyboard layouts on the system.
    public func refreshSources() {
        runOnMainSync {
            self.refreshSourcesOnMain()
        }
    }

    @MainActor
    private func refreshSourcesOnMain() {
        let filter = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable as String: true
        ] as CFDictionary

        guard let rawList = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
            return
        }

        var foundEn: TISInputSource?
        var foundRu: TISInputSource?

        for src in rawList {
            let sourceID = stringProperty(src, kTISPropertyInputSourceID) ?? ""
            let langs = arrayProperty(src, kTISPropertyInputSourceLanguages)

            if foundEn == nil && (langs.contains("en") || sourceID.contains("keylayout.US") || sourceID.contains("keylayout.ABC")) {
                foundEn = src
            }
            if foundRu == nil && (langs.contains("ru") || sourceID.contains("keylayout.Russian")) {
                foundRu = src
            }
        }

        self.englishSource = foundEn
        self.russianSource = foundRu
    }

    public func currentLanguage() -> LayoutLanguage? {
        runOnMainSync {
            guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
                return nil
            }
            let sourceID = self.stringProperty(current, kTISPropertyInputSourceID) ?? ""
            let langs = self.arrayProperty(current, kTISPropertyInputSourceLanguages)

            if langs.contains("ru") || sourceID.contains("Russian") {
                return .russian
            }
            if langs.contains("en") || sourceID.contains("US") || sourceID.contains("ABC") || sourceID.contains("British") {
                return .english
            }
            return nil
        }
    }

    public func currentLayoutDisplayName() -> String {
        runOnMainSync {
            guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
                return "?"
            }
            return self.stringProperty(current, kTISPropertyLocalizedName) ?? "?"
        }
    }

    @discardableResult
    public func select(language: LayoutLanguage) -> Bool {
        runOnMainSync {
            var target = (language == .russian) ? self.russianSource : self.englishSource
            if target == nil {
                self.refreshSourcesOnMain()
                target = (language == .russian) ? self.russianSource : self.englishSource
            }
            guard let source = target else { return false }
            let status = TISSelectInputSource(source)
            return status == noErr
        }
    }

    /// Builds an exact KeyMappingTable from the system's installed English & Russian UCKeyboardLayouts.
    public func buildLiveMappingTable() -> KeyMappingTable? {
        runOnMainSync {
            guard let enSrc = self.englishSource, let ruSrc = self.russianSource else { return nil }
            guard
                let enMap = self.extractKeyMap(from: enSrc),
                let ruMap = self.extractKeyMap(from: ruSrc)
            else {
                return nil
            }

            return KeyMappingTable(
                enUnshifted: enMap.unshifted,
                enShifted: enMap.shifted,
                ruUnshifted: ruMap.unshifted,
                ruShifted: ruMap.shifted
            )
        }
    }

    private func extractKeyMap(from source: TISInputSource) -> (unshifted: [UInt16: Character], shifted: [UInt16: Character])? {
        guard let dataPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let cfData = Unmanaged<CFData>.fromOpaque(dataPtr).takeUnretainedValue()
        guard let bytePtr = CFDataGetBytePtr(cfData) else { return nil }
        let layout = UnsafeRawPointer(bytePtr).assumingMemoryBound(to: UCKeyboardLayout.self)

        let ansiKeyCodes: [UInt16] = [
            50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24,
            12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42,
            0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39,
            6, 7, 8, 9, 11, 45, 46, 43, 47, 44
        ]

        var unshifted: [UInt16: Character] = [:]
        var shifted: [UInt16: Character] = [:]
        let kbdType = UInt32(LMGetKbdType())

        for code in ansiKeyCodes {
            if let ch = translate(layout: layout, keyCode: code, modifiers: 0, kbdType: kbdType) {
                unshifted[code] = ch
            }
            if let ch = translate(layout: layout, keyCode: code, modifiers: UInt32(shiftKey >> 8), kbdType: kbdType) {
                shifted[code] = ch
            }
        }
        return (unshifted, shifted)
    }

    private func translate(
        layout: UnsafePointer<UCKeyboardLayout>,
        keyCode: UInt16,
        modifiers: UInt32,
        kbdType: UInt32
    ) -> Character? {
        var deadKeyState: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout,
            keyCode,
            UInt16(kUCKeyActionDisplay),
            modifiers,
            kbdType,
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            4,
            &length,
            &chars
        )
        guard status == noErr, length > 0 else { return nil }
        let str = String(utf16CodeUnits: chars, count: length)
        return str.first
    }

    private func stringProperty(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    private func arrayProperty(_ source: TISInputSource, _ key: CFString) -> [String] {
        guard let ptr = TISGetInputSourceProperty(source, key) else { return [] }
        return (Unmanaged<CFArray>.fromOpaque(ptr).takeUnretainedValue() as? [String]) ?? []
    }
}
