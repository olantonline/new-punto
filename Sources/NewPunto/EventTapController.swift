import AppKit
import Carbon
import Foundation
import PuntoCore

/// Global keyboard & mouse event monitor performing Punto Switcher auto-switching,
/// configurable hotkeys, adaptive rule learning, and optional AI disambiguation.
public final class EventTapController: @unchecked Sendable {
    private let mapper: KeyMapper
    private let detector: LanguageDetector
    private let buffer: TypingBuffer
    private let inputSources: InputSourceManager
    private let settingsStore: SettingsStore
    private let ruleStore: AdaptiveRuleStore
    private let aiClient: AILearningClient

    private let actionQueue = DispatchQueue(label: "com.newpunto.actions", qos: .userInteractive)
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var workspaceObserver: NSObjectProtocol?
    private var selfPtr: Unmanaged<EventTapController>?

    // Double-Shift detection state
    private var shiftIsDown = false
    private var shiftUsedWithKey = false
    private var lastCleanShiftTapTime: TimeInterval = 0
    private var lastAutoTrainAttempt: Date = .distantPast

    public var onStatusUpdate: (@Sendable () -> Void)?
    public var onOpenQuickFeedback: (@Sendable (FeedbackContext, NSPoint?) -> Void)?

    public init(
        mapper: KeyMapper,
        detector: LanguageDetector,
        buffer: TypingBuffer,
        inputSources: InputSourceManager,
        settingsStore: SettingsStore,
        ruleStore: AdaptiveRuleStore,
        aiClient: AILearningClient = AILearningClient()
    ) {
        self.mapper = mapper
        self.detector = detector
        self.buffer = buffer
        self.inputSources = inputSources
        self.settingsStore = settingsStore
        self.ruleStore = ruleStore
        self.aiClient = aiClient

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.buffer.clearAll()
        }
    }

    deinit {
        stop()
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    public var isRunning: Bool {
        eventTap != nil
    }

    @discardableResult
    public func start() -> Bool {
        if eventTap != nil { return true }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue)

        let retainedSelf = Unmanaged.passRetained(self)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: EventTapController.tapCallback,
            userInfo: retainedSelf.toOpaque()
        ) else {
            retainedSelf.release()
            return false
        }

        self.selfPtr = retainedSelf
        self.eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    public func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
        }
        eventTap = nil
        runLoopSource = nil
        if let ptr = selfPtr {
            ptr.release()
            selfPtr = nil
        }
    }

    private static let tapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let controller = Unmanaged<EventTapController>.fromOpaque(userInfo).takeUnretainedValue()
        return controller.handleEvent(type: type, event: event)
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == AccessibilityHelper.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown || type == .otherMouseDown {
            buffer.clearAll()
            return Unmanaged.passUnretained(event)
        }

        if type == .rightMouseDown {
            let settings = settingsStore.current
            let flags = event.flags
            if settings.optionRightClickFeedbackEnabled &&
               flags.contains(.maskAlternate) &&
               !flags.contains(.maskCommand) &&
               !flags.contains(.maskControl) &&
               !IsSecureEventInputEnabled()
            {
                let mouseLocation = NSEvent.mouseLocation
                actionQueue.async { [weak self] in
                    guard let self else { return }
                    let ctx = self.captureFeedbackContext(selectedOverride: nil)
                    DispatchQueue.main.async {
                        self.onOpenQuickFeedback?(ctx, mouseLocation)
                    }
                }
                return nil
            }
            buffer.clearAll()
            return Unmanaged.passUnretained(event)
        }

        if IsSecureEventInputEnabled() {
            buffer.clearAll()
            return Unmanaged.passUnretained(event)
        }

        let settings = settingsStore.current

        if type == .flagsChanged {
            handleFlagsChanged(event: event, settings: settings)
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        // Any keyDown invalidates a pure Shift tap (e.g. typing an uppercase letter)
        shiftUsedWithKey = true

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if matchesManualHotkey(keyCode: keyCode, flags: flags, preset: settings.manualHotkeyPreset) {
            actionQueue.async { [weak self] in
                self?.performManualConversion()
            }
            return nil
        }

        // Undo last auto-switch with Escape (within 5 seconds)
        if settings.undoOnEscape,
           keyCode == UInt16(kVK_Escape),
           !flags.contains(.maskCommand), !flags.contains(.maskControl), !flags.contains(.maskAlternate),
           let record = buffer.consumeUndoRecord(maxAgeSeconds: 5.0)
        {
            actionQueue.async { [weak self] in
                self?.revertSwitch(record)
            }
            return nil
        }

        if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) {
            buffer.clearAll()
            return Unmanaged.passUnretained(event)
        }

        if !settings.isAutoSwitchEnabled || isFrontmostAppExcluded(settings.excludedBundleIds) {
            buffer.clearAll()
            return Unmanaged.passUnretained(event)
        }

        if keyCode == UInt16(kVK_Delete) {
            buffer.handleBackspace()
            return Unmanaged.passUnretained(event)
        }

        if Self.navigationKeyCodes.contains(keyCode) {
            buffer.clearAll()
            return Unmanaged.passUnretained(event)
        }

        let isShift = flags.contains(.maskShift) || flags.contains(.maskAlphaShift)
        let unicode = extractUnicode(from: event)

        // Word-ending delimiters (Space, Return, Enter, Tab)
        if let delimiter = Self.delimiterString(for: keyCode) {
            let currentLang = inputSources.currentLanguage()
            let preStrokes = buffer.currentStrokes
            let renderedOrig = currentLang.map { mapper.convert(keyStrokes: preStrokes, to: $0) }
            let strokes = buffer.completeWord(delimiter: delimiter, renderedWord: renderedOrig, language: currentLang)

            if !strokes.isEmpty, let currentLang {
                let analysis = detector.analyzeDetailed(keyStrokes: strokes, currentLanguage: currentLang)
                if case let .switchLayout(targetLang, converted, _, _) = analysis.decision {
                    let original = mapper.convert(keyStrokes: strokes, to: currentLang)
                    let record = SwitchRecord(
                        originalWord: original,
                        convertedWord: converted,
                        fromLanguage: currentLang,
                        toLanguage: targetLang,
                        trailingText: delimiter
                    )
                    buffer.recordAutoSwitch(record)

                    actionQueue.async { [weak self] in
                        self?.applyReplacement(
                            deleteCount: strokes.count,
                            targetLanguage: targetLang,
                            replacementText: converted,
                            trailingKeyCode: keyCode,
                            trailingFlags: flags
                        )
                    }
                    return nil
                } else if analysis.isUncertain {
                    let context = buffer.recentContextWords
                    let generation = buffer.typingGeneration
                    handleUncertainWord(
                        original: analysis.originalText,
                        candidate: analysis.candidateText,
                        fromLanguage: currentLang,
                        delimiter: delimiter,
                        contextWords: context,
                        generation: generation,
                        settings: settings
                    )
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // Unambiguous punctuation in both layouts
        if Self.unambiguousPunctuationChars.contains(unicode) {
            let currentLang = inputSources.currentLanguage()
            let preStrokes = buffer.currentStrokes
            let renderedOrig = currentLang.map { mapper.convert(keyStrokes: preStrokes, to: $0) }
            let strokes = buffer.completeWord(delimiter: unicode, renderedWord: renderedOrig, language: currentLang)

            if !strokes.isEmpty, let currentLang {
                let analysis = detector.analyzeDetailed(keyStrokes: strokes, currentLanguage: currentLang)
                if case let .switchLayout(targetLang, converted, _, _) = analysis.decision {
                    let original = mapper.convert(keyStrokes: strokes, to: currentLang)
                    let record = SwitchRecord(
                        originalWord: original,
                        convertedWord: converted,
                        fromLanguage: currentLang,
                        toLanguage: targetLang,
                        trailingText: unicode
                    )
                    buffer.recordAutoSwitch(record)

                    actionQueue.async { [weak self] in
                        self?.applyReplacement(
                            deleteCount: strokes.count,
                            targetLanguage: targetLang,
                            replacementText: converted + unicode,
                            trailingKeyCode: nil,
                            trailingFlags: []
                        )
                    }
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // Regular keystroke
        if mapper.isPotentialWordKey(keyCode: keyCode, isShift: isShift) ||
           unicode == "-" ||
           unicode.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.contains($0) })
        {
            buffer.append(KeyStroke(keyCode: keyCode, isShift: isShift, unicode: unicode))

            // Optional mid-word instant switching when >= 5 chars form a high-confidence wrong-layout word
            if settings.midWordSwitchEnabled,
               buffer.currentStrokes.count >= 5,
               let currentLang = inputSources.currentLanguage(),
               case let .switchLayout(targetLang, converted, _, _) = detector.analyzeMidWord(keyStrokes: buffer.currentStrokes, currentLanguage: currentLang)
            {
                let strokes = buffer.currentStrokes
                let original = mapper.convert(keyStrokes: strokes, to: currentLang)
                let record = SwitchRecord(
                    originalWord: original,
                    convertedWord: converted,
                    fromLanguage: currentLang,
                    toLanguage: targetLang,
                    trailingText: ""
                )
                buffer.recordAutoSwitch(record)

                // Delete the already-typed (strokes.count - 1) characters and suppress the current keyDown
                actionQueue.async { [weak self] in
                    self?.applyReplacement(
                        deleteCount: max(0, strokes.count - 1),
                        targetLanguage: targetLang,
                        replacementText: converted,
                        trailingKeyCode: nil,
                        trailingFlags: []
                    )
                }
                return nil
            }
        } else {
            buffer.clearCurrentWord()
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleFlagsChanged(event: CGEvent, settings: PuntoSettings) {
        guard settings.doubleShiftConvertEnabled else {
            shiftIsDown = false
            return
        }
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        guard keyCode == UInt16(kVK_Shift) || keyCode == UInt16(kVK_RightShift) else {
            return
        }
        let flags = event.flags
        if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) {
            shiftIsDown = false
            lastCleanShiftTapTime = 0
            return
        }

        let isDown = flags.contains(.maskShift)
        if isDown && !shiftIsDown {
            shiftIsDown = true
            shiftUsedWithKey = false
        } else if !isDown && shiftIsDown {
            shiftIsDown = false
            if !shiftUsedWithKey {
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastCleanShiftTapTime <= 0.38 {
                    lastCleanShiftTapTime = 0
                    actionQueue.async { [weak self] in
                        self?.performManualConversion()
                    }
                } else {
                    lastCleanShiftTapTime = now
                }
            }
        }
    }

    private func matchesManualHotkey(keyCode: UInt16, flags: CGEventFlags, preset: ManualHotkeyPreset) -> Bool {
        if keyCode == UInt16(kVK_F19) { return true }
        switch preset {
        case .ctrlOptionSpace:
            return keyCode == UInt16(kVK_Space) && flags.contains(.maskControl) && flags.contains(.maskAlternate) && !flags.contains(.maskCommand)
        case .cmdShiftL:
            return keyCode == UInt16(kVK_ANSI_L) && flags.contains(.maskCommand) && flags.contains(.maskShift) && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
        case .optionZ:
            return keyCode == UInt16(kVK_ANSI_Z) && flags.contains(.maskAlternate) && !flags.contains(.maskCommand) && !flags.contains(.maskControl)
        case .f19Only:
            return false
        }
    }

    private func handleUncertainWord(
        original: String,
        candidate: String,
        fromLanguage: LayoutLanguage,
        delimiter: String,
        contextWords: [String],
        generation: UInt64,
        settings: PuntoSettings
    ) {
        ruleStore.recordUncertainWord(
            original: original,
            candidate: candidate,
            fromLanguage: fromLanguage,
            contextWords: contextWords
        )

        if settings.aiConfig.isEnabled && settings.aiConfig.liveDisambiguationEnabled {
            let apiKey = KeychainHelper.loadAPIKey(account: settings.aiConfig.provider.rawValue)
            let aiConfig = settings.aiConfig
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                do {
                    let decision = try await self.aiClient.disambiguateWord(
                        original: original,
                        candidate: candidate,
                        currentLanguage: fromLanguage,
                        contextWords: contextWords,
                        config: aiConfig,
                        apiKey: apiKey
                    )
                    let targetLang: LayoutLanguage = (decision.language.lowercased() == "ru") ? .russian : .english
                    let chosenText = (decision.action == "switch" && targetLang != fromLanguage) ? candidate : original

                    self.ruleStore.recordAIDisambiguation(
                        original: original,
                        chosenText: chosenText,
                        fromLanguage: fromLanguage,
                        targetLanguage: targetLang,
                        contextWords: contextWords,
                        teachRule: decision.teachRule
                    )

                    if decision.action == "switch",
                       targetLang != fromLanguage,
                       self.buffer.typingGeneration == generation
                    {
                        let record = SwitchRecord(
                            originalWord: original,
                            convertedWord: candidate,
                            fromLanguage: fromLanguage,
                            toLanguage: targetLang,
                            trailingText: delimiter
                        )
                        self.buffer.recordAutoSwitch(record)
                        self.actionQueue.async { [weak self] in
                            self?.applyReplacement(
                                deleteCount: original.count + delimiter.count,
                                targetLanguage: targetLang,
                                replacementText: candidate + delimiter,
                                trailingKeyCode: nil,
                                trailingFlags: []
                            )
                        }
                    }
                } catch {
                    // Fail silently during typing so UX is never disrupted
                }
            }
        }

        maybeTriggerBackgroundTraining(settings: settings)
    }

    private func maybeTriggerBackgroundTraining(settings: PuntoSettings) {
        let threshold = settings.aiConfig.autoTrainOnJournalCount
        guard settings.aiConfig.isEnabled,
              threshold > 0,
              Date().timeIntervalSince(lastAutoTrainAttempt) > 300,
              ruleStore.snapshot.journal.count >= threshold
        else { return }

        lastAutoTrainAttempt = Date()
        let snapshot = ruleStore.snapshot
        let apiKey = KeychainHelper.loadAPIKey(account: settings.aiConfig.provider.rawValue)
        let aiConfig = settings.aiConfig

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            if let batch = try? await self.aiClient.trainOnJournal(
                events: snapshot.journal,
                existingExceptions: settings.userExceptions,
                config: aiConfig,
                apiKey: apiKey
            ) {
                self.ruleStore.applyAITrainingBatch(batch, settingsStore: self.settingsStore)
                self.detector.updateExceptions(self.settingsStore.current.userExceptions)
                self.ruleStore.clearJournal()
                self.onStatusUpdate?()
            }
        }
    }

    private func applyReplacement(
        deleteCount: Int,
        targetLanguage: LayoutLanguage,
        replacementText: String,
        trailingKeyCode: UInt16?,
        trailingFlags: CGEventFlags
    ) {
        AccessibilityHelper.postBackspaces(count: deleteCount)
        inputSources.select(language: targetLanguage)
        AccessibilityHelper.postUnicodeText(replacementText)
        if let trailingKeyCode {
            AccessibilityHelper.postKey(keyCode: trailingKeyCode, flags: trailingFlags)
        }
        playSwitchSoundIfEnabled()
        onStatusUpdate?()
    }

    public func captureFeedbackContext(selectedOverride: String? = nil) -> FeedbackContext {
        let selected = selectedOverride ?? AccessibilityHelper.readSelectedTextViaAX()
        let currentLang = inputSources.currentLanguage()

        var lastWord: String?
        var lastCand: String?
        var lastLang: LayoutLanguage? = currentLang

        if !buffer.currentStrokes.isEmpty, let lang = currentLang {
            lastWord = mapper.convert(keyStrokes: buffer.currentStrokes, to: lang)
            lastCand = mapper.convert(keyStrokes: buffer.currentStrokes, to: lang.opposite)
            lastLang = lang
        } else if !buffer.lastCompletedStrokes.isEmpty, let lang = buffer.lastCompletedLanguage ?? currentLang {
            lastWord = mapper.convert(keyStrokes: buffer.lastCompletedStrokes, to: lang)
            lastCand = mapper.convert(keyStrokes: buffer.lastCompletedStrokes, to: lang.opposite)
            lastLang = lang
        } else if let rec = buffer.lastSwitchRecord {
            lastWord = rec.originalWord
            lastCand = rec.convertedWord
            lastLang = rec.fromLanguage
        }

        let (appName, bundleId): (String?, String?) = {
            let resolve: @MainActor () -> (String?, String?) = {
                let frontApp = NSWorkspace.shared.frontmostApplication
                let name = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp?.localizedName
                let id = (frontApp?.bundleIdentifier == Bundle.main.bundleIdentifier) ? nil : frontApp?.bundleIdentifier
                return (name, id)
            }
            if Thread.isMainThread {
                return MainActor.assumeIsolated { resolve() }
            }
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated { resolve() }
            }
        }()

        return FeedbackContext(
            selectedText: selected,
            lastTypedWord: lastWord,
            lastConvertedCandidate: lastCand,
            lastLanguage: lastLang,
            frontmostAppName: appName,
            frontmostBundleId: bundleId,
            contextWords: buffer.recentContextWords
        )
    }

    /// Manually converts selected text, or the last typed word if nothing is selected.
    public func performManualConversion() {
        let settings = settingsStore.current

        // 1. Accessibility selected text
        if let selected = AccessibilityHelper.readSelectedTextViaAX(), !selected.isEmpty {
            replaceSelectedText(selected)
            return
        }

        // 2. Active in-progress word
        if !buffer.currentStrokes.isEmpty {
            let strokes = buffer.currentStrokes
            buffer.clearCurrentWord()
            let currentLang = inputSources.currentLanguage() ?? .english
            let targetLang = currentLang.opposite
            let original = mapper.convert(keyStrokes: strokes, to: currentLang)
            let converted = mapper.convert(keyStrokes: strokes, to: targetLang)
            _ = ruleStore.recordManualConversion(
                original: original,
                converted: converted,
                fromLanguage: currentLang,
                contextWords: buffer.recentContextWords,
                autoPromote: settings.autoLearnManualConversions,
                threshold: settings.manualLearnThreshold
            )
            applyReplacement(
                deleteCount: strokes.count,
                targetLanguage: targetLang,
                replacementText: converted,
                trailingKeyCode: nil,
                trailingFlags: []
            )
            return
        }

        // 3. Last completed word before trailing delimiter
        if !buffer.lastCompletedStrokes.isEmpty {
            let strokes = buffer.lastCompletedStrokes
            let delimiter = buffer.lastTrailingDelimiter
            let currentLang = buffer.lastCompletedLanguage ?? inputSources.currentLanguage() ?? .english
            let targetLang = currentLang.opposite
            let original = mapper.convert(keyStrokes: strokes, to: currentLang)
            let converted = mapper.convert(keyStrokes: strokes, to: targetLang)
            let context = buffer.recentContextWords
            buffer.clearAll()

            _ = ruleStore.recordManualConversion(
                original: original,
                converted: converted,
                fromLanguage: currentLang,
                contextWords: context,
                autoPromote: settings.autoLearnManualConversions,
                threshold: settings.manualLearnThreshold
            )

            let deleteCount = strokes.count + delimiter.count
            applyReplacement(
                deleteCount: deleteCount,
                targetLanguage: targetLang,
                replacementText: converted + delimiter,
                trailingKeyCode: nil,
                trailingFlags: []
            )
            return
        }

        // 4. Clipboard fallback for browsers/Electron when text is selected by mouse
        if let selected = AccessibilityHelper.readSelectedTextViaClipboard(), !selected.isEmpty {
            replaceSelectedText(selected)
            return
        }

        // 5. Or revert last auto-switch
        if let record = buffer.consumeUndoRecord(maxAgeSeconds: 15.0) {
            revertSwitch(record)
        }
    }

    private func replaceSelectedText(_ selected: String) {
        let sourceLang = KeyMapper.dominantLanguage(in: selected) ?? inputSources.currentLanguage() ?? .english
        let targetLang = sourceLang.opposite
        let converted = mapper.convert(text: selected, to: targetLang)
        guard converted != selected else { return }

        if !selected.contains(" ") && !selected.contains("\n") && selected.count <= 32 {
            let settings = settingsStore.current
            _ = ruleStore.recordManualConversion(
                original: selected,
                converted: converted,
                fromLanguage: sourceLang,
                contextWords: [],
                autoPromote: settings.autoLearnManualConversions,
                threshold: settings.manualLearnThreshold
            )
        }

        inputSources.select(language: targetLang)
        AccessibilityHelper.postUnicodeText(converted)
        playSwitchSoundIfEnabled()
        onStatusUpdate?()
    }

    public func undoLastSwitch() {
        guard let record = buffer.consumeUndoRecord(maxAgeSeconds: 30.0) else { return }
        actionQueue.async { [weak self] in
            self?.revertSwitch(record)
        }
    }

    private func revertSwitch(_ record: SwitchRecord) {
        let deleteCount = record.convertedWord.count + record.trailingText.count
        AccessibilityHelper.postBackspaces(count: deleteCount)
        inputSources.select(language: record.fromLanguage)
        AccessibilityHelper.postUnicodeText(record.originalWord + record.trailingText)

        ruleStore.recordUndoneSwitch(
            original: record.originalWord,
            converted: record.convertedWord,
            fromLanguage: record.fromLanguage,
            contextWords: buffer.recentContextWords
        )

        if settingsStore.current.rememberUndoneExceptions {
            let wordToRemember = record.originalWord.lowercased()
            detector.addException(wordToRemember)
            settingsStore.update { settings in
                if !settings.userExceptions.contains(wordToRemember) {
                    settings.userExceptions.append(wordToRemember)
                }
            }
        }
        playSwitchSoundIfEnabled()
        onStatusUpdate?()
    }

    private func playSwitchSoundIfEnabled() {
        guard settingsStore.current.switchSoundEnabled else { return }
        DispatchQueue.main.async {
            if let sound = NSSound(named: NSSound.Name("Tink")) {
                sound.volume = 0.25
                sound.play()
            }
        }
    }

    private func isFrontmostAppExcluded(_ excluded: [String]) -> Bool {
        guard let bundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return false
        }
        return excluded.contains(bundleId)
    }

    private func extractUnicode(from event: CGEvent) -> String {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return "" }
        return String(utf16CodeUnits: chars, count: length)
    }

    private static func delimiterString(for keyCode: UInt16) -> String? {
        switch Int(keyCode) {
        case kVK_Space: return " "
        case kVK_Return, kVK_ANSI_KeypadEnter: return "\n"
        case kVK_Tab: return "\t"
        default: return nil
        }
    }

    private static let unambiguousPunctuationChars: Set<String> = ["!", "?", "(", ")", "+", "="]

    private static let navigationKeyCodes: Set<UInt16> = [
        UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow), UInt16(kVK_UpArrow), UInt16(kVK_DownArrow),
        UInt16(kVK_Home), UInt16(kVK_End), UInt16(kVK_PageUp), UInt16(kVK_PageDown),
        UInt16(kVK_ForwardDelete), UInt16(kVK_Escape),
        UInt16(kVK_F1), UInt16(kVK_F2), UInt16(kVK_F3), UInt16(kVK_F4),
        UInt16(kVK_F5), UInt16(kVK_F6), UInt16(kVK_F7), UInt16(kVK_F8),
        UInt16(kVK_F9), UInt16(kVK_F10), UInt16(kVK_F11), UInt16(kVK_F12)
    ]
}
