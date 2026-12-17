import AppKit
import Carbon.HIToolbox
import Foundation
import PuntoCore

private let newPuntoHotKeySignature: OSType = 0x4E505452 // 'NPTR'

private func translationHotKeyCallback(
    _ next: EventHandlerCallRef?,
    _ event: EventRef?,
    _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var hot = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hot
    )
    guard status == noErr,
          hot.signature == newPuntoHotKeySignature,
          let command = TranslationCommand(rawValue: Int(hot.id)) else {
        return OSStatus(eventNotHandledErr)
    }
    let controller = Unmanaged<TranslationHotkeysController>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in
        controller.onPress?(command)
    }
    return noErr
}

/// Manages Carbon global hotkeys (`⌃⌥T`, `⌃⌥R`, `⌃⌥E`, `⌃⌥S`) for instant translation.
final class TranslationHotkeysController: @unchecked Sendable {
    private var handler: EventHandlerRef?
    private var entries: [TranslationCommand: EventHotKeyRef] = [:]

    var onPress: (@MainActor (TranslationCommand) -> Void)?
    private(set) var conflicts: Set<TranslationCommand> = []

    deinit {
        clear()
    }

    @discardableResult
    func registerAll(from config: TranslationConfig) -> Set<TranslationCommand> {
        clear()
        guard config.isEnabled else {
            conflicts = []
            return []
        }

        var nextConflicts: Set<TranslationCommand> = []
        for cmd in TranslationCommand.allCases {
            let combo = config.combo(for: cmd)
            if !register(combo, for: cmd) {
                nextConflicts.insert(cmd)
            }
        }
        conflicts = nextConflicts
        return nextConflicts
    }

    func clear() {
        for ref in entries.values {
            UnregisterEventHotKey(ref)
        }
        entries.removeAll()
        if let handler {
            RemoveEventHandler(handler)
        }
        handler = nil
    }

    private func ensureHandlerInstalled() -> Bool {
        if handler != nil { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            translationHotKeyCallback,
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
        return status == noErr
    }

    private func register(_ combo: TranslationKeyCombo, for command: TranslationCommand) -> Bool {
        guard ensureHandlerInstalled() else { return false }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: newPuntoHotKeySignature, id: UInt32(command.rawValue))
        let status = RegisterEventHotKey(combo.code, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        entries[command] = ref
        return true
    }
}
