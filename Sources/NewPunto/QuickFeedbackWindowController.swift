import AppKit
import Foundation
import PuntoCore

@MainActor
final class QuickFeedbackWindowController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private let mapper: KeyMapper
    private let detector: LanguageDetector
    private let settingsStore: SettingsStore
    private let ruleStore: AdaptiveRuleStore
    private let aiClient: AILearningClient
    private let onChanged: () -> Void

    private let voiceController = VoiceDictationController(localeIdentifier: "ru-RU")
    private var currentContext = FeedbackContext()
    private var baseTextBeforeVoice = ""
    private var isApplying = false

    // UI elements
    private var contextLabel: NSTextField!
    private var quickKeepButton: NSButton!
    private var quickSwitchButton: NSButton!
    private var quickAppButton: NSButton!
    private var feedbackTextView: NSTextView!
    private var micButton: NSButton!
    private var applyButton: NSButton!
    private var statusLabel: NSTextField!

    init(
        mapper: KeyMapper,
        detector: LanguageDetector,
        settingsStore: SettingsStore,
        ruleStore: AdaptiveRuleStore,
        aiClient: AILearningClient,
        onChanged: @escaping () -> Void
    ) {
        self.mapper = mapper
        self.detector = detector
        self.settingsStore = settingsStore
        self.ruleStore = ruleStore
        self.aiClient = aiClient
        self.onChanged = onChanged
        super.init()

        voiceController.onPartialText = { [weak self] spoken in
            guard let self else { return }
            let prefix = self.baseTextBeforeVoice.trimmingCharacters(in: .whitespacesAndNewlines)
            let combined = prefix.isEmpty ? spoken : "\(prefix) \(spoken)"
            self.feedbackTextView?.string = combined
        }

        voiceController.onStateChanged = { [weak self] listening in
            guard let self else { return }
            self.micButton?.title = listening ? "⏹ Остановить запись" : "🎤 Надиктовать голосом"
            self.micButton?.bezelColor = listening ? .systemRed : nil
            if listening {
                self.statusLabel?.stringValue = "🎙️ Слушаю… говорите, где программа ошиблась"
            }
        }

        voiceController.onError = { [weak self] err in
            self?.statusLabel?.stringValue = "⚠️ \(err)"
        }
    }

    func show(context: FeedbackContext, near screenPoint: NSPoint? = nil, startVoiceImmediately: Bool = false) {
        self.currentContext = context
        if panel == nil {
            buildPanel()
        }

        populateContextUI()
        feedbackTextView.string = ""
        baseTextBeforeVoice = ""
        statusLabel.stringValue = defaultStatusText()

        positionPanel(near: screenPoint)
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeFirstResponder(feedbackTextView)

        if startVoiceImmediately {
            toggleVoice()
        }
    }

    private func buildPanel() {
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 470, height: 370),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        p.title = "NewPunto — Быстрое дообучение"
        p.isFloatingPanel = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.delegate = self

        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        p.contentView = root

        let titleLabel = NSTextField(labelWithString: "Расскажите текстом или голосом, где NewPunto ошибся:")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 13)

        contextLabel = NSTextField(wrappingLabelWithString: "")
        contextLabel.font = NSFont.systemFont(ofSize: 11.5)
        contextLabel.textColor = .secondaryLabelColor

        quickKeepButton = NSButton(title: "", target: self, action: #selector(quickKeepClicked))
        quickKeepButton.controlSize = .small

        quickSwitchButton = NSButton(title: "", target: self, action: #selector(quickSwitchClicked))
        quickSwitchButton.controlSize = .small

        quickAppButton = NSButton(title: "", target: self, action: #selector(quickExcludeAppClicked))
        quickAppButton.controlSize = .small

        let quickRow = NSStackView(views: [quickKeepButton, quickSwitchButton, quickAppButton])
        quickRow.orientation = .horizontal
        quickRow.spacing = 6

        feedbackTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: 430, height: 120))
        feedbackTextView.minSize = NSSize(width: 0, height: 0)
        feedbackTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        feedbackTextView.isVerticallyResizable = true
        feedbackTextView.isHorizontallyResizable = false
        feedbackTextView.autoresizingMask = [.width]
        feedbackTextView.textContainer?.containerSize = NSSize(width: 430, height: CGFloat.greatestFiniteMagnitude)
        feedbackTextView.textContainer?.widthTracksTextView = true
        feedbackTextView.textColor = .labelColor
        feedbackTextView.font = NSFont.systemFont(ofSize: 13)
        feedbackTextView.textContainerInset = NSSize(width: 8, height: 8)
        feedbackTextView.isRichText = false

        let scroll = NSScrollView()
        scroll.documentView = feedbackTextView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let hintLabel = NSTextField(labelWithString: "Примеры: «не переключай слово докер», «исправляй ghbdtn на привет», «отключи в этом приложении»")
        hintLabel.font = NSFont.systemFont(ofSize: 11)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail

        micButton = NSButton(title: "🎤 Надиктовать голосом", target: self, action: #selector(toggleVoice))
        applyButton = NSButton(title: "✨ Дообучить", target: self, action: #selector(applyFeedback))
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"

        let closeButton = NSButton(title: "Закрыть", target: self, action: #selector(closePanel))
        closeButton.keyEquivalent = "\u{1b}"

        let actionRow = NSStackView(views: [micButton, NSView(), closeButton, applyButton])
        actionRow.orientation = .horizontal
        actionRow.spacing = 8

        statusLabel = NSTextField(wrappingLabelWithString: "")
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor

        for v in [titleLabel, contextLabel!, quickRow, scroll, hintLabel, actionRow, statusLabel!] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            contextLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            contextLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            contextLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            quickRow.topAnchor.constraint(equalTo: contextLabel.bottomAnchor, constant: 8),
            quickRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            quickRow.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -14),

            scroll.topAnchor.constraint(equalTo: quickRow.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),

            hintLabel.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            hintLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            hintLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            actionRow.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 10),
            actionRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            actionRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            statusLabel.topAnchor.constraint(equalTo: actionRow.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            statusLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])

        self.panel = p
    }

    private func populateContextUI() {
        let appPart = currentContext.frontmostAppName.map { "Приложение: \($0)" } ?? "Активное приложение: не определено"
        let activeWord = primaryContextWord()
        if let word = activeWord {
            let lang = KeyMapper.dominantLanguage(in: word) ?? currentContext.lastLanguage ?? .english
            let converted = mapper.convert(text: word, to: lang.opposite)
            contextLabel.stringValue = "\(appPart) • Слово: «\(word)» (⇄ «\(converted)»)"
            quickKeepButton.title = "🚫 Не переключать «\(word)»"
            quickKeepButton.isHidden = false
            quickSwitchButton.title = "🔄 Переключать → «\(converted)»"
            quickSwitchButton.isHidden = (converted == word)
        } else {
            contextLabel.stringValue = appPart
            quickKeepButton.isHidden = true
            quickSwitchButton.isHidden = true
        }

        if let appName = currentContext.frontmostAppName, currentContext.frontmostBundleId != nil {
            quickAppButton.title = "⛔ Откл. в «\(appName)»"
            quickAppButton.isHidden = false
        } else {
            quickAppButton.isHidden = true
        }
    }

    private func primaryContextWord() -> String? {
        if let sel = currentContext.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sel.isEmpty, sel.count <= 32, !sel.contains("\n") {
            return sel
        }
        if let last = currentContext.lastTypedWord?.trimmingCharacters(in: .whitespacesAndNewlines),
           !last.isEmpty {
            return last
        }
        return nil
    }

    private func defaultStatusText() -> String {
        let cfg = settingsStore.current.aiConfig
        let key = KeychainHelper.loadAPIKey(account: cfg.provider.rawValue) ?? ""
        if cfg.isEnabled && (!cfg.provider.requiresAPIKey || !key.isEmpty) {
            return "🧠 Разбор через ИИ: \(cfg.provider.displayTitle) (\(cfg.modelName))"
        }
        return "⚡ Локальный разбор (введите ключ DeepSeek для свободного понимания фраз)"
    }

    private func positionPanel(near screenPoint: NSPoint?) {
        guard let panel else { return }
        guard let point = screenPoint,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main
        else {
            panel.center()
            return
        }

        let vf = screen.visibleFrame
        let size = panel.frame.size
        var x = point.x - size.width / 2
        var y = point.y - size.height - 14
        if y < vf.minY + 12 {
            y = min(vf.maxY - size.height - 12, point.y + 14)
        }
        x = max(vf.minX + 12, min(vf.maxX - size.width - 12, x))
        y = max(vf.minY + 12, min(vf.maxY - size.height - 12, y))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    @objc private func toggleVoice() {
        if !voiceController.isListening {
            baseTextBeforeVoice = feedbackTextView.string
        }
        voiceController.toggle()
    }

    @objc private func quickKeepClicked() {
        guard let word = primaryContextWord()?.lowercased() else { return }
        var ruWords: [String] = []
        var enWords: [String] = []
        if KeyMapper.containsCyrillic(word) { ruWords.append(word) }
        if KeyMapper.containsLatin(word) { enWords.append(word) }

        let batch = AITrainingBatch(
            addExceptions: [word],
            addRussianWords: ruWords,
            addEnglishWords: enWords,
            summary: "Слово «\(word)» добавлено в исключения (больше не переключится)."
        )
        applyBatchAndShowSummary(batch, note: "quick_keep:\(word)")
    }

    @objc private func quickSwitchClicked() {
        guard let word = primaryContextWord()?.lowercased() else { return }
        let srcLang = KeyMapper.dominantLanguage(in: word) ?? currentContext.lastLanguage ?? .english
        let dstLang = srcLang.opposite
        let converted = mapper.convert(text: word, to: dstLang)
        let batch = AITrainingBatch(
            removeExceptions: [word],
            addForceRules: [LearnedForceRule(source: word, target: converted, toLanguage: dstLang)],
            summary: "Правило добавлено: «\(word)» → «\(converted)»."
        )
        applyBatchAndShowSummary(batch, note: "quick_force:\(word)->\(converted)")
    }

    @objc private func quickExcludeAppClicked() {
        guard let bundleId = currentContext.frontmostBundleId else { return }
        let appName = currentContext.frontmostAppName ?? bundleId
        let batch = AITrainingBatch(
            addExcludedBundleIds: [bundleId],
            summary: "Автопереключение отключено для «\(appName)»."
        )
        applyBatchAndShowSummary(batch, note: "quick_exclude_app:\(bundleId)")
    }

    @objc private func applyFeedback() {
        if voiceController.isListening {
            voiceController.stop()
        }
        let text = feedbackTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            statusLabel.stringValue = "⚠️ Напишите или надиктуйте голосом, что нужно исправить."
            return
        }
        guard !isApplying else { return }

        let settings = settingsStore.current
        let cfg = settings.aiConfig
        let apiKey = KeychainHelper.loadAPIKey(account: cfg.provider.rawValue)
        let hasKey = !(apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        if cfg.isEnabled && (!cfg.provider.requiresAPIKey || hasKey) {
            isApplying = true
            applyButton.isEnabled = false
            statusLabel.stringValue = "⏳ ИИ (\(cfg.modelName)) анализирует и создаёт правило…"
            let ctx = currentContext

            Task {
                do {
                    let batch = try await aiClient.interpretUserFeedback(
                        feedbackText: text,
                        context: ctx,
                        existingExceptions: settings.userExceptions,
                        mapper: self.mapper,
                        config: cfg,
                        apiKey: apiKey
                    )
                    self.applyBatchAndShowSummary(batch, note: text)
                } catch {
                    let fallback = LocalFeedbackInterpreter.interpret(feedbackText: text, context: ctx, mapper: self.mapper)
                    self.applyBatchAndShowSummary(fallback, note: text, prefixWarning: "ИИ недоступен (\(error.localizedDescription)); применено локально: ")
                }
                self.isApplying = false
                self.applyButton.isEnabled = true
            }
        } else {
            let localBatch = LocalFeedbackInterpreter.interpret(feedbackText: text, context: currentContext, mapper: mapper)
            applyBatchAndShowSummary(localBatch, note: text)
        }
    }

    private func applyBatchAndShowSummary(_ batch: AITrainingBatch, note: String, prefixWarning: String = "") {
        let counts = ruleStore.applyAITrainingBatch(batch, settingsStore: settingsStore)
        detector.updateExceptions(settingsStore.current.userExceptions)
        ruleStore.recordUserFeedbackEvent(
            note: note,
            targetWord: primaryContextWord(),
            fromLanguage: currentContext.lastLanguage ?? .english,
            contextWords: currentContext.contextWords
        )
        onChanged()

        let summary = batch.summary ?? "Правило применено"
        statusLabel.stringValue = "✅ \(prefixWarning)\(summary) (+\(counts.rules) правил, +\(counts.words) слов, +\(counts.exceptions) исключ.)"
    }

    @objc private func closePanel() {
        voiceController.stop()
        panel?.close()
    }

    func windowWillClose(_ notification: Notification) {
        voiceController.stop()
    }
}
