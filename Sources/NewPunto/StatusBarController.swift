import AppKit
import Foundation
import PuntoCore

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    private let inputSources: InputSourceManager
    private let settingsStore: SettingsStore
    private let ruleStore: AdaptiveRuleStore
    private let eventTap: EventTapController
    private let settingsWindow: SettingsWindowController
    private let helpWindow: HelpAssistantWindowController
    private let feedbackWindow: QuickFeedbackWindowController
    private let translatorPopup: TranslatorPopupController
    private let updateManager: AppUpdateManager
    private var lastActiveAppBundleId: String?
    private var lastActiveAppName: String?

    init(
        inputSources: InputSourceManager,
        settingsStore: SettingsStore,
        ruleStore: AdaptiveRuleStore,
        eventTap: EventTapController,
        settingsWindow: SettingsWindowController,
        helpWindow: HelpAssistantWindowController,
        feedbackWindow: QuickFeedbackWindowController,
        translatorPopup: TranslatorPopupController,
        updateManager: AppUpdateManager
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.inputSources = inputSources
        self.settingsStore = settingsStore
        self.ruleStore = ruleStore
        self.eventTap = eventTap
        self.settingsWindow = settingsWindow
        self.helpWindow = helpWindow
        self.feedbackWindow = feedbackWindow
        self.translatorPopup = translatorPopup
        self.updateManager = updateManager
        super.init()

        menu.delegate = self
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusBarClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        NotificationCenter.default.addObserver(
            forName: InputSourceManager.layoutChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateBadge()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                app.bundleIdentifier != Bundle.main.bundleIdentifier
            else { return }
            Task { @MainActor in
                self?.lastActiveAppBundleId = app.bundleIdentifier
                self?.lastActiveAppName = app.localizedName
            }
        }

        updateBadge()
    }

    func updateBadge() {
        let trusted = AccessibilityHelper.isTrusted(prompt: false) && eventTap.isRunning
        let enabled = settingsStore.current.isAutoSwitchEnabled
        let langText = inputSources.currentLanguage()?.shortTitle ?? "RU/EN"

        guard let button = statusItem.button else { return }

        let symbolName: String
        let titleText: String
        let tooltip: String

        if !trusted {
            symbolName = "exclamationmark.triangle.fill"
            titleText = " \(langText)"
            tooltip = "NewPunto запущен, но требуется разрешение «Универсальный доступ»"
        } else if !enabled {
            symbolName = "pause.circle"
            titleText = " \(langText)"
            tooltip = "NewPunto на паузе"
        } else {
            symbolName = "arrow.left.arrow.right.square.fill"
            titleText = " \(langText)"
            tooltip = "NewPunto активен — автопереключение RU ↔ EN"
        }

        if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "NewPunto") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            let configured = img.withSymbolConfiguration(cfg) ?? img
            configured.isTemplate = true
            button.image = configured
            button.imagePosition = .imageLeading
        }
        button.title = titleText
        button.toolTip = tooltip
        button.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let settings = settingsStore.current
        let trusted = AccessibilityHelper.isTrusted(prompt: false)
        let layoutName = inputSources.currentLayoutDisplayName()
        let snap = ruleStore.snapshot

        let stateLabel = (!trusted || !eventTap.isRunning)
            ? "Ожидает «Универсальный доступ»"
            : (settings.isAutoSwitchEnabled ? "Работает" : "На паузе")

        let header = NSMenuItem(title: "NewPunto (\(stateLabel)) • \(layoutName)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let versionItem = NSMenuItem(title: updateManager.versionSummaryText, action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)

        let aiLabel = settings.aiConfig.isEnabled ? "\(settings.aiConfig.provider.displayTitle) (\(settings.aiConfig.modelName))" : "выкл."
        let statsItem = NSMenuItem(title: "Правил: \(snap.forceSwitchRules.count) • ИИ: \(aiLabel)", action: nil, keyEquivalent: "")
        statsItem.isEnabled = false
        menu.addItem(statsItem)

        if !trusted || !eventTap.isRunning {
            let warnItem = NSMenuItem(
                title: "⚠️ Разрешить «Универсальный доступ»…",
                action: #selector(requestAccessibility),
                keyEquivalent: ""
            )
            warnItem.target = self
            menu.addItem(warnItem)
        }

        menu.addItem(.separator())

        let toggleAuto = NSMenuItem(
            title: "Автопереключение (RU ↔ EN)",
            action: #selector(toggleAutoSwitch),
            keyEquivalent: ""
        )
        toggleAuto.target = self
        toggleAuto.state = settings.isAutoSwitchEnabled ? .on : .off
        menu.addItem(toggleAuto)

        let convertItem = NSMenuItem(
            title: "Переключить слово / выделение (\(settings.manualHotkeyPreset.displayTitle))",
            action: #selector(manualConvert),
            keyEquivalent: ""
        )
        convertItem.target = self
        menu.addItem(convertItem)

        let undoItem = NSMenuItem(
            title: "Отменить последнее переключение",
            action: #selector(undoLastSwitch),
            keyEquivalent: ""
        )
        undoItem.target = self
        menu.addItem(undoItem)

        let feedbackItem = NSMenuItem(
            title: "🎤 Сообщить об ошибке / Дообучить голосом…",
            action: #selector(openQuickFeedback),
            keyEquivalent: ""
        )
        feedbackItem.target = self
        menu.addItem(feedbackItem)

        if settings.translationConfig.isEnabled {
            menu.addItem(.separator())
            let translatorHeader = NSMenuItem(title: "Переводчик (DeepSeek / ИИ):", action: nil, keyEquivalent: "")
            translatorHeader.isEnabled = false
            menu.addItem(translatorHeader)

            for cmd in TranslationCommand.allCases {
                let comboTitle = settings.translationConfig.combo(for: cmd).title
                let tItem = NSMenuItem(
                    title: "\(cmd.title) (\(comboTitle))",
                    action: #selector(runTranslationCommand(_:)),
                    keyEquivalent: ""
                )
                tItem.tag = cmd.rawValue
                tItem.target = self
                menu.addItem(tItem)
            }
        }

        if let appName = lastActiveAppName, let bundleId = lastActiveAppBundleId {
            menu.addItem(.separator())
            let isExcluded = settings.excludedBundleIds.contains(bundleId)
            let excludeItem = NSMenuItem(
                title: "Не переключать в «\(appName)»",
                action: #selector(toggleExcludeLastApp),
                keyEquivalent: ""
            )
            excludeItem.target = self
            excludeItem.state = isExcluded ? .on : .off
            menu.addItem(excludeItem)
        }

        menu.addItem(.separator())

        let helpItem = NSMenuItem(
            title: "📖 Инструкция и ИИ-ассистент…",
            action: #selector(openHelpAssistant),
            keyEquivalent: "?"
        )
        helpItem.target = self
        menu.addItem(helpItem)

        let videoItem = NSMenuItem(
            title: "🎬 Видеоинструкция (1:43)…",
            action: #selector(openVideoGuide),
            keyEquivalent: ""
        )
        videoItem.target = self
        menu.addItem(videoItem)

        let aiSettingsItem = NSMenuItem(
            title: "Ключ DeepSeek и обучение ИИ…",
            action: #selector(openAISettings),
            keyEquivalent: ""
        )
        aiSettingsItem.target = self
        menu.addItem(aiSettingsItem)

        let settingsItem = NSMenuItem(
            title: "Настройки и исключения…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let updateItem = NSMenuItem(
            title: "Проверить обновления…",
            action: #selector(checkForUpdates),
            keyEquivalent: ""
        )
        updateItem.target = self
        menu.addItem(updateItem)

        let quitItem = NSMenuItem(
            title: "Выход",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            showMenu(from: sender)
            return
        }
        if event.type == .rightMouseUp {
            let ctx = eventTap.captureFeedbackContext(selectedOverride: nil)
            feedbackWindow.show(context: ctx, near: NSEvent.mouseLocation)
        } else {
            showMenu(from: sender)
        }
    }

    private func showMenu(from button: NSStatusBarButton) {
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openQuickFeedback() {
        let ctx = eventTap.captureFeedbackContext(selectedOverride: nil)
        feedbackWindow.show(context: ctx, near: nil)
    }

    @objc private func runTranslationCommand(_ sender: NSMenuItem) {
        guard let cmd = TranslationCommand(rawValue: sender.tag) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.translatorPopup.invoke(command: cmd)
        }
    }

    @objc private func toggleAutoSwitch() {
        settingsStore.update { $0.isAutoSwitchEnabled.toggle() }
        updateBadge()
    }

    @objc private func manualConvert() {
        eventTap.performManualConversion()
    }

    @objc private func undoLastSwitch() {
        eventTap.undoLastSwitch()
    }

    @objc private func toggleExcludeLastApp() {
        guard let bundleId = lastActiveAppBundleId else { return }
        settingsStore.update { settings in
            if let idx = settings.excludedBundleIds.firstIndex(of: bundleId) {
                settings.excludedBundleIds.remove(at: idx)
            } else {
                settings.excludedBundleIds.append(bundleId)
            }
        }
        updateBadge()
    }

    @objc private func requestAccessibility() {
        _ = AccessibilityHelper.isTrusted(prompt: true)
        AccessibilityHelper.openAccessibilitySettings()
    }

    @objc private func openHelpAssistant() {
        helpWindow.show()
    }

    @objc private func openVideoGuide() {
        helpWindow.show(topicId: "video")
    }

    @objc private func openAISettings() {
        settingsWindow.show(tabIdentifier: "ai")
    }

    @objc private func openSettings() {
        settingsWindow.show(tabIdentifier: nil)
    }

    @objc private func checkForUpdates() {
        Task {
            _ = await updateManager.checkForUpdates(interactive: true)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
