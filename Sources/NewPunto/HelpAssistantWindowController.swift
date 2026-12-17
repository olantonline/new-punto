import AppKit
import AVFoundation
import AVKit
import Foundation
import PuntoCore

@MainActor
final class HelpAssistantWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private let settingsStore: SettingsStore
    private let ruleStore: AdaptiveRuleStore
    private let inputSources: InputSourceManager
    private let eventTap: EventTapController
    private let aiClient: AILearningClient
    private let updateManager: AppUpdateManager
    private let onOpenSettingsTab: (String) -> Void

    private let topics = HelpKnowledgeBase.topics
    private var selectedTopicIndex = 0
    private var chatHistory: [ChatMessage] = []
    private var isAskingAI = false

    private let voiceController = VoiceDictationController(localeIdentifier: "ru-RU")
    private var baseQuestionBeforeVoice = ""

    // UI elements
    private var topicsTable: NSTableView!
    private var topicTitleLabel: NSTextField!
    private var topicSubtitleLabel: NSTextField!
    private var topicTextView: NSTextView!
    private var topicScrollView: NSScrollView!
    private var videoContainer: NSView!
    private var playerView: AVPlayerView!
    private var videoPlayer: AVPlayer?
    private var quickActionButton: NSButton!

    private var aiModeLabel: NSTextField!
    private var configureKeyButton: NSButton!
    private var chatTextView: NSTextView!
    private var chatScrollView: NSScrollView!
    private var questionInput: NSTextField!
    private var micButton: NSButton!
    private var askButton: NSButton!

    init(
        settingsStore: SettingsStore,
        ruleStore: AdaptiveRuleStore,
        inputSources: InputSourceManager,
        eventTap: EventTapController,
        aiClient: AILearningClient,
        updateManager: AppUpdateManager,
        onOpenSettingsTab: @escaping (String) -> Void
    ) {
        self.settingsStore = settingsStore
        self.ruleStore = ruleStore
        self.inputSources = inputSources
        self.eventTap = eventTap
        self.aiClient = aiClient
        self.updateManager = updateManager
        self.onOpenSettingsTab = onOpenSettingsTab
        super.init()

        voiceController.onPartialText = { [weak self] spoken in
            guard let self else { return }
            let prefix = self.baseQuestionBeforeVoice.trimmingCharacters(in: .whitespacesAndNewlines)
            self.questionInput?.stringValue = prefix.isEmpty ? spoken : "\(prefix) \(spoken)"
        }

        voiceController.onStateChanged = { [weak self] listening in
            guard let self else { return }
            self.micButton?.title = listening ? "⏹" : "🎤"
            self.micButton?.bezelColor = listening ? .systemRed : nil
            self.micButton?.toolTip = listening ? "Остановить запись" : "Задать вопрос голосом"
            self.questionInput?.placeholderString = listening
                ? "🎙️ Говорите… затем нажмите ⏹ или Спросить"
                : "Спросите про любую функцию…"
        }

        voiceController.onError = { [weak self] err in
            self?.appendChat(sender: "Система", text: "⚠️ \(err)")
        }
    }

    func show(topicId: String? = nil) {
        if window == nil {
            buildWindow()
            appendInitialGreeting()
        }
        if let topicId, let idx = topics.firstIndex(where: { $0.id == topicId }) {
            selectedTopicIndex = idx
        }
        topicsTable?.selectRowIndexes(IndexSet(integer: selectedTopicIndex), byExtendingSelection: false)
        displaySelectedTopic()
        refreshAIModeBanner()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [weak self] in
            self?.syncTextViewWidths()
        }
    }

    private func syncTextViewWidths() {
        if let scroll = topicScrollView {
            let w = max(240, scroll.contentSize.width)
            topicTextView.setFrameSize(NSSize(width: w, height: topicTextView.frame.height))
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        if let scroll = chatScrollView {
            let w = max(240, scroll.contentSize.width)
            chatTextView.setFrameSize(NSSize(width: w, height: chatTextView.frame.height))
            scroll.contentView.scroll(to: NSPoint(x: 0, y: scroll.contentView.bounds.origin.y))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    private func buildWindow() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1060, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 900, height: 540)
        win.title = "NewPunto \(updateManager.localVersion) — Инструкция и ИИ-ассистент"
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self

        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        win.contentView = root

        let sidebar = buildSidebar()
        let reader = buildTopicReader()
        let assistant = buildAssistantPane()

        let sep1 = makeVerticalSeparator()
        let sep2 = makeVerticalSeparator()

        for v in [sidebar, sep1, reader, sep2, assistant] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 275),

            sep1.topAnchor.constraint(equalTo: root.topAnchor),
            sep1.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sep1.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sep1.widthAnchor.constraint(equalToConstant: 1),

            reader.topAnchor.constraint(equalTo: root.topAnchor),
            reader.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            reader.leadingAnchor.constraint(equalTo: sep1.trailingAnchor),
            reader.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),

            sep2.topAnchor.constraint(equalTo: root.topAnchor),
            sep2.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sep2.leadingAnchor.constraint(equalTo: reader.trailingAnchor),
            sep2.widthAnchor.constraint(equalToConstant: 1),

            assistant.topAnchor.constraint(equalTo: root.topAnchor),
            assistant.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            assistant.leadingAnchor.constraint(equalTo: sep2.trailingAnchor),
            assistant.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            assistant.widthAnchor.constraint(equalToConstant: 390)
        ])

        self.window = win
    }

    private func buildSidebar() -> NSView {
        let container = NSView()
        let header = NSTextField(labelWithString: "Разделы инструкции")
        header.font = NSFont.boldSystemFont(ofSize: 13)
        header.translatesAutoresizingMaskIntoConstraints = false

        topicsTable = NSTableView()
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("topicCol"))
        col.width = 255
        topicsTable.addTableColumn(col)
        topicsTable.headerView = nil
        topicsTable.rowHeight = 36
        topicsTable.dataSource = self
        topicsTable.delegate = self

        let scroll = NSScrollView()
        scroll.documentView = topicsTable
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(header)
        container.addSubview(scroll)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10)
        ])
        return container
    }

    private func makeScrollableTextView(editable: Bool, backgroundColor: NSColor?, borderType: NSBorderType) -> (NSScrollView, NSTextView) {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = borderType

        let tv = (scroll.documentView as? NSTextView) ?? NSTextView()
        tv.isEditable = editable
        tv.isSelectable = true
        tv.isRichText = false
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = true
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 4
        tv.textContainerInset = NSSize(width: 10, height: 10)
        tv.textColor = .labelColor
        if let backgroundColor {
            scroll.drawsBackground = true
            tv.drawsBackground = true
            tv.backgroundColor = backgroundColor
        } else {
            scroll.drawsBackground = false
            tv.drawsBackground = false
        }
        return (scroll, tv)
    }

    private func buildTopicReader() -> NSView {
        let container = NSView()

        topicTitleLabel = NSTextField(labelWithString: "")
        topicTitleLabel.font = NSFont.systemFont(ofSize: 18, weight: .bold)

        topicSubtitleLabel = NSTextField(labelWithString: "")
        topicSubtitleLabel.font = NSFont.systemFont(ofSize: 12)
        topicSubtitleLabel.textColor = .secondaryLabelColor

        let (scroll, tv) = makeScrollableTextView(editable: false, backgroundColor: nil, borderType: .noBorder)
        topicScrollView = scroll
        topicTextView = tv
        topicTextView.font = NSFont.systemFont(ofSize: 13.5)

        videoContainer = buildVideoPlayerPane()
        videoContainer.isHidden = true

        quickActionButton = NSButton(title: "", target: self, action: #selector(triggerQuickAction))
        quickActionButton.bezelStyle = .rounded

        for v in [topicTitleLabel!, topicSubtitleLabel!, topicScrollView!, videoContainer!, quickActionButton!] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }

        NSLayoutConstraint.activate([
            topicTitleLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            topicTitleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            topicTitleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),

            topicSubtitleLabel.topAnchor.constraint(equalTo: topicTitleLabel.bottomAnchor, constant: 2),
            topicSubtitleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            topicSubtitleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),

            topicScrollView.topAnchor.constraint(equalTo: topicSubtitleLabel.bottomAnchor, constant: 10),
            topicScrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            topicScrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            topicScrollView.bottomAnchor.constraint(equalTo: quickActionButton.topAnchor, constant: -10),

            videoContainer.topAnchor.constraint(equalTo: topicSubtitleLabel.bottomAnchor, constant: 10),
            videoContainer.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            videoContainer.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            videoContainer.bottomAnchor.constraint(equalTo: quickActionButton.topAnchor, constant: -10),

            quickActionButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            quickActionButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14)
        ])
        return container
    }

    private func buildVideoPlayerPane() -> NSView {
        let box = NSView()

        playerView = AVPlayerView()
        playerView.controlsStyle = .inline
        playerView.showsFullScreenToggleButton = true

        let chapters: [(title: String, seconds: Double)] = [
            ("1. Панель", 0.0),
            ("2. Доступ", 18.9),
            ("3. Авто", 33.9),
            ("4. Голос", 49.4),
            ("5. DeepSeek", 63.7),
            ("6. Переводчик", 77.3),
            ("7. Обновления", 91.8)
        ]

        let row1 = NSStackView()
        row1.orientation = .horizontal
        row1.spacing = 6
        for (idx, ch) in chapters.prefix(4).enumerated() {
            let btn = NSButton(title: ch.title, target: self, action: #selector(seekToChapter(_:)))
            btn.tag = idx
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            row1.addArrangedSubview(btn)
        }

        let row2 = NSStackView()
        row2.orientation = .horizontal
        row2.spacing = 6
        for (idx, ch) in chapters.dropFirst(4).enumerated() {
            let btn = NSButton(title: ch.title, target: self, action: #selector(seekToChapter(_:)))
            btn.tag = idx + 4
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            row2.addArrangedSubview(btn)
        }
        let openExtBtn = NSButton(title: "Открыть в плеере", target: self, action: #selector(openVideoExternally))
        openExtBtn.bezelStyle = .rounded
        openExtBtn.controlSize = .small
        row2.addArrangedSubview(openExtBtn)

        let chaptersHeader = NSTextField(labelWithString: "Главы видеоинструкции (нажмите для перехода):")
        chaptersHeader.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        chaptersHeader.textColor = .secondaryLabelColor

        for v in [playerView!, chaptersHeader, row1, row2] {
            v.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(v)
        }

        NSLayoutConstraint.activate([
            playerView.topAnchor.constraint(equalTo: box.topAnchor),
            playerView.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            playerView.bottomAnchor.constraint(equalTo: chaptersHeader.topAnchor, constant: -10),

            chaptersHeader.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
            chaptersHeader.bottomAnchor.constraint(equalTo: row1.topAnchor, constant: -6),

            row1.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
            row1.bottomAnchor.constraint(equalTo: row2.topAnchor, constant: -6),

            row2.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
            row2.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -4)
        ])

        return box
    }

    private func buildAssistantPane() -> NSView {
        let container = NSView()

        let titleLabel = NSTextField(labelWithString: "ИИ-ассистент NewPunto")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 14)

        aiModeLabel = NSTextField(wrappingLabelWithString: "")
        aiModeLabel.font = NSFont.systemFont(ofSize: 11.5)
        aiModeLabel.textColor = .secondaryLabelColor

        configureKeyButton = NSButton(title: "Ключ ИИ…", target: self, action: #selector(openAISettings))
        configureKeyButton.controlSize = .small

        let modeRow = NSStackView(views: [aiModeLabel, configureKeyButton])
        modeRow.orientation = .horizontal
        modeRow.alignment = .centerY
        modeRow.spacing = 6

        let quickPrompts: [(title: String, prompt: String)] = [
            ("Как понять, что работает?", "Какой значок вверху экрана показывает, что система работает?"),
            ("Куда ввести ключ DeepSeek?", "Куда ввести ключ от DeepSeek и как настроить обучение ИИ?"),
            ("Горячие клавиши и отмена", "Какие горячие клавиши есть для ручного переключения и отмены?"),
            ("Установка на другой Mac", "Как установить NewPunto на другой компьютер Mac?")
        ]

        let quickStack = NSStackView()
        quickStack.orientation = .vertical
        quickStack.alignment = .leading
        quickStack.spacing = 4
        for (index, item) in quickPrompts.enumerated() {
            let btn = NSButton(title: "💬 \(item.title)", target: self, action: #selector(quickQuestionClicked(_:)))
            btn.tag = index
            btn.bezelStyle = .recessed
            btn.controlSize = .small
            btn.toolTip = item.prompt
            quickStack.addArrangedSubview(btn)
        }

        let (cScroll, cText) = makeScrollableTextView(
            editable: false,
            backgroundColor: NSColor.textBackgroundColor,
            borderType: .bezelBorder
        )
        chatScrollView = cScroll
        chatTextView = cText
        chatTextView.font = NSFont.systemFont(ofSize: 12.5)

        questionInput = NSTextField()
        questionInput.placeholderString = "Спросите про любую функцию…"
        questionInput.target = self
        questionInput.action = #selector(sendQuestion)

        micButton = NSButton(title: "🎤", target: self, action: #selector(toggleVoice))
        micButton.bezelStyle = .rounded
        micButton.toolTip = "Задать вопрос голосом"

        askButton = NSButton(title: "Спросить", target: self, action: #selector(sendQuestion))
        askButton.keyEquivalent = "\r"

        let inputRow = NSStackView(views: [questionInput, micButton, askButton])
        inputRow.orientation = .horizontal
        inputRow.spacing = 6

        for v in [titleLabel, modeRow, quickStack, chatScrollView!, inputRow] {
            v.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(v)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),

            modeRow.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            modeRow.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            modeRow.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),

            quickStack.topAnchor.constraint(equalTo: modeRow.bottomAnchor, constant: 8),
            quickStack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            quickStack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),

            chatScrollView.topAnchor.constraint(equalTo: quickStack.bottomAnchor, constant: 8),
            chatScrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            chatScrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            chatScrollView.bottomAnchor.constraint(equalTo: inputRow.topAnchor, constant: -8),

            inputRow.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            inputRow.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            inputRow.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
            micButton.widthAnchor.constraint(equalToConstant: 38)
        ])

        return container
    }

    private func makeVerticalSeparator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func displaySelectedTopic() {
        guard selectedTopicIndex >= 0 && selectedTopicIndex < topics.count else { return }
        let topic = topics[selectedTopicIndex]
        topicTitleLabel.stringValue = topic.title
        topicSubtitleLabel.stringValue = topic.subtitle

        if topic.id == "video" {
            topicScrollView.isHidden = true
            videoContainer.isHidden = false
            quickActionButton.isHidden = true
            ensureVideoLoaded()
            return
        }

        videoPlayer?.pause()
        videoContainer.isHidden = true
        topicScrollView.isHidden = false

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5),
            .foregroundColor: NSColor.labelColor
        ]
        topicTextView.textStorage?.setAttributedString(NSAttributedString(string: topic.body, attributes: attrs))
        topicTextView.setFrameSize(NSSize(width: max(240, topicScrollView.contentSize.width), height: topicTextView.frame.height))
        topicTextView.scrollToBeginningOfDocument(nil)
        topicScrollView.contentView.scroll(to: .zero)
        topicScrollView.reflectScrolledClipView(topicScrollView.contentView)

        if let actionTitle = topic.quickActionTitle, topic.quickActionId != nil {
            quickActionButton.title = actionTitle
            quickActionButton.isHidden = false
        } else {
            quickActionButton.isHidden = true
        }
    }

    private func refreshAIModeBanner() {
        let cfg = settingsStore.current.aiConfig
        let apiKey = KeychainHelper.loadAPIKey(account: cfg.provider.rawValue) ?? ""
        let ready = cfg.isEnabled && (!cfg.provider.requiresAPIKey || !apiKey.isEmpty)

        if ready {
            aiModeLabel.stringValue = "🟢 ИИ подключён: \(cfg.provider.displayTitle) (\(cfg.modelName))"
        } else if !apiKey.isEmpty {
            aiModeLabel.stringValue = "🟡 Ключ сохранён, но ИИ выкл. (включите во вкладке ИИ)"
        } else {
            aiModeLabel.stringValue = "🟡 Встроенный помощник (введите ключ DeepSeek для ИИ)"
        }
    }

    private func runtimeSummary() -> String {
        let s = settingsStore.current
        let snap = ruleStore.snapshot
        let trusted = AccessibilityHelper.isTrusted(prompt: false) && eventTap.isRunning
        let layout = inputSources.currentLayoutDisplayName()
        return """
        • \(updateManager.versionSummaryText)
        • Универсальный доступ: \(trusted ? "разрешён (работает)" : "НЕ выдан (ожидает включения)")
        • Автопереключение: \(s.isAutoSwitchEnabled ? "включено" : "на паузе")
        • Текущая раскладка: \(layout)
        • Горячая клавиша: \(s.manualHotkeyPreset.displayTitle)
        • Двойной Shift: \(s.doubleShiftConvertEnabled ? "включён" : "выключен")
        • Переключение в середине слова: \(s.midWordSwitchEnabled ? "включено" : "выключено")
        • Исключений слов: \(s.userExceptions.count), исключённых приложений: \(s.excludedBundleIds.count)
        • Выученных правил: \(snap.forceSwitchRules.count), событий в журнале: \(snap.journal.count)
        • Провайдер ИИ: \(s.aiConfig.provider.displayTitle) (\(s.aiConfig.modelName)), статус: \(s.aiConfig.isEnabled ? "вкл." : "выкл.")
        """
    }

    private func appendInitialGreeting() {
        appendChat(
            sender: "Ассистент",
            text: "Здравствуйте! Я подскажу по любой настройке NewPunto — от значков в панели и горячих клавиш до подключения ключа DeepSeek и установки на другой Mac. Нажмите на любой быстрый вопрос выше, напишите свой вопрос или нажмите 🎤, чтобы спросить голосом."
        )
    }

    private func appendChat(sender: String, text: String) {
        guard let storage = chatTextView.textStorage else { return }
        if storage.length > 0 {
            storage.append(NSAttributedString(string: "\n\n"))
        }
        let senderColor: NSColor = (sender == "Вы") ? .systemBlue : (sender == "Система" ? .systemOrange : .systemGreen)
        let senderAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 12.5),
            .foregroundColor: senderColor
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: NSColor.labelColor
        ]
        storage.append(NSAttributedString(string: "\(sender):\n", attributes: senderAttrs))
        storage.append(NSAttributedString(string: text, attributes: bodyAttrs))
        chatTextView.setFrameSize(NSSize(width: max(240, chatScrollView.contentSize.width), height: chatTextView.frame.height))
        chatScrollView.contentView.scroll(to: NSPoint(x: 0, y: chatScrollView.contentView.bounds.origin.y))
        chatScrollView.reflectScrolledClipView(chatScrollView.contentView)
        chatTextView.scrollToEndOfDocument(nil)
    }

    @objc private func toggleVoice() {
        if !voiceController.isListening {
            baseQuestionBeforeVoice = questionInput.stringValue
        }
        voiceController.toggle()
    }

    @objc private func quickQuestionClicked(_ sender: NSButton) {
        let prompt = sender.toolTip ?? sender.title
        submitQuestion(prompt)
    }

    @objc private func sendQuestion() {
        if voiceController.isListening {
            voiceController.stop()
        }
        let text = questionInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        questionInput.stringValue = ""
        baseQuestionBeforeVoice = ""
        submitQuestion(text)
    }

    private func submitQuestion(_ text: String) {
        guard !isAskingAI else { return }
        appendChat(sender: "Вы", text: text)
        chatHistory.append(ChatMessage(role: "user", content: text))

        let cfg = settingsStore.current.aiConfig
        let apiKey = KeychainHelper.loadAPIKey(account: cfg.provider.rawValue)
        let hasKey = !(apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let summary = runtimeSummary()

        if cfg.isEnabled && (!cfg.provider.requiresAPIKey || hasKey) {
            isAskingAI = true
            askButton.isEnabled = false
            askButton.title = "…"
            let historySnapshot = chatHistory
            let systemPrompt = HelpKnowledgeBase.buildAssistantSystemPrompt(runtimeSummary: summary)

            Task {
                do {
                    let reply = try await aiClient.askHelpAssistant(
                        messages: historySnapshot,
                        systemPrompt: systemPrompt,
                        config: cfg,
                        apiKey: apiKey
                    )
                    let cleaned = reply.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.chatHistory.append(ChatMessage(role: "assistant", content: cleaned))
                    self.appendChat(sender: "Ассистент (\(cfg.provider.displayTitle))", text: cleaned)
                } catch {
                    let fallback = HelpKnowledgeBase.answerLocally(question: text, runtimeSummary: summary)
                    self.chatHistory.append(ChatMessage(role: "assistant", content: fallback))
                    self.appendChat(
                        sender: "Ассистент (офлайн)",
                        text: "⚠️ Не удалось обратиться к \(cfg.provider.displayTitle): \(error.localizedDescription)\n\n\(fallback)"
                    )
                }
                self.isAskingAI = false
                self.askButton.isEnabled = true
                self.askButton.title = "Спросить"
                self.refreshAIModeBanner()
            }
        } else {
            let reply = HelpKnowledgeBase.answerLocally(question: text, runtimeSummary: summary)
            chatHistory.append(ChatMessage(role: "assistant", content: reply))
            appendChat(sender: "Ассистент", text: reply)
        }
    }

    @objc private func triggerQuickAction() {
        guard selectedTopicIndex >= 0 && selectedTopicIndex < topics.count else { return }
        guard let actionId = topics[selectedTopicIndex].quickActionId else { return }
        switch actionId {
        case "open_accessibility":
            _ = AccessibilityHelper.isTrusted(prompt: true)
            AccessibilityHelper.openAccessibilitySettings()
        case "open_general":
            onOpenSettingsTab("general")
        case "open_apps":
            onOpenSettingsTab("apps")
        case "open_ai":
            onOpenSettingsTab("ai")
        case "open_translator":
            onOpenSettingsTab("translator")
        case "open_updates":
            onOpenSettingsTab("updates")
        default:
            break
        }
    }

    @objc private func openAISettings() {
        onOpenSettingsTab("ai")
    }

    private func ensureVideoLoaded() {
        if videoPlayer != nil { return }
        guard let url = Bundle.main.url(forResource: "NewPunto-Guide", withExtension: "mp4") else {
            return
        }
        let player = AVPlayer(url: url)
        self.videoPlayer = player
        self.playerView.player = player
    }

    @objc private func seekToChapter(_ sender: NSButton) {
        let offsets = [0.0, 18.9, 33.9, 49.4, 63.7, 77.3, 91.8]
        guard sender.tag >= 0 && sender.tag < offsets.count else { return }
        ensureVideoLoaded()
        let time = CMTime(seconds: offsets[sender.tag], preferredTimescale: 600)
        videoPlayer?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        videoPlayer?.play()
    }

    @objc private func openVideoExternally() {
        videoPlayer?.pause()
        if let url = Bundle.main.url(forResource: "NewPunto-Guide", withExtension: "mp4") {
            NSWorkspace.shared.open(url)
        }
    }

    func windowWillClose(_ notification: Notification) {
        voiceController.stop()
        videoPlayer?.pause()
    }

    func windowDidResize(_ notification: Notification) {
        syncTextViewWidths()
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        topics.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let topic = topics[row]
        let cellId = NSUserInterfaceItemIdentifier("TopicCell")
        let cell = (tableView.makeView(withIdentifier: cellId, owner: nil) as? NSTableCellView) ?? {
            let v = NSTableCellView()
            v.identifier = cellId
            let imgView = NSImageView()
            imgView.translatesAutoresizingMaskIntoConstraints = false
            let tf = NSTextField(labelWithString: "")
            tf.translatesAutoresizingMaskIntoConstraints = false
            tf.lineBreakMode = .byTruncatingTail
            v.addSubview(imgView)
            v.addSubview(tf)
            v.imageView = imgView
            v.textField = tf
            NSLayoutConstraint.activate([
                imgView.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 6),
                imgView.centerYAnchor.constraint(equalTo: v.centerYAnchor),
                imgView.widthAnchor.constraint(equalToConstant: 18),
                imgView.heightAnchor.constraint(equalToConstant: 18),
                tf.leadingAnchor.constraint(equalTo: imgView.trailingAnchor, constant: 8),
                tf.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -6),
                tf.centerYAnchor.constraint(equalTo: v.centerYAnchor)
            ])
            return v
        }()

        cell.textField?.stringValue = topic.title
        if let sym = NSImage(systemSymbolName: topic.symbolName, accessibilityDescription: topic.title) {
            sym.isTemplate = true
            cell.imageView?.image = sym
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = topicsTable.selectedRow
        guard row >= 0 && row < topics.count else { return }
        selectedTopicIndex = row
        displaySelectedTopic()
    }
}
