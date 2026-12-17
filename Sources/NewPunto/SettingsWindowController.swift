import AppKit
import Foundation
import PuntoCore
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var window: NSWindow?
    private var tabView: NSTabView?
    private let settingsStore: SettingsStore
    private let detector: LanguageDetector
    private let ruleStore: AdaptiveRuleStore
    private let aiClient: AILearningClient
    private let updateManager: AppUpdateManager
    private let translationHotkeys: TranslationHotkeysController
    private let onOpenHelp: () -> Void
    private let onShowTranslationExample: () -> Void
    private let onChanged: () -> Void

    // General tab controls
    private var autoSwitchCheckbox: NSButton!
    private var midWordCheckbox: NSButton!
    private var soundCheckbox: NSButton!
    private var undoEscapeCheckbox: NSButton!
    private var rememberExceptionsCheckbox: NSButton!
    private var autoLearnManualCheckbox: NSButton!
    private var learnThresholdPopup: NSPopUpButton!
    private var hotkeyPopup: NSPopUpButton!
    private var doubleShiftCheckbox: NSButton!
    private var optionRightClickCheckbox: NSButton!
    private var launchAtLoginCheckbox: NSButton!
    private var accessibilityStatusLabel: NSTextField!
    private var generalVersionLabel: NSTextField!

    // Exceptions & Rules tab controls
    private var exceptionsTable: NSTableView!
    private var exceptionInput: NSTextField!
    private var learnedStatsLabel: NSTextField!

    // Apps tab controls
    private var appsTable: NSTableView!
    private var appInput: NSTextField!
    private var runningAppsPopup: NSPopUpButton!
    private var runningAppEntries: [(name: String, bundleId: String)] = []

    // AI tab controls
    private var aiEnabledCheckbox: NSButton!
    private var aiLiveCheckbox: NSButton!
    private var aiProviderPopup: NSPopUpButton!
    private var aiEndpointField: NSTextField!
    private var aiModelField: NSTextField!
    private var aiApiKeySecureField: NSSecureTextField!
    private var aiApiKeyPlainField: NSTextField!
    private var aiShowKeyCheckbox: NSButton!
    private var aiAutoTrainThresholdField: NSTextField!
    private var aiStatusLabel: NSTextField!
    private var aiJournalLabel: NSTextField!
    private var aiTestButton: NSButton!
    private var aiTrainButton: NSButton!

    // Updates tab controls
    private var updatesVersionLabel: NSTextField!
    private var autoCheckWeeklyCheckbox: NSButton!
    private var autoDownloadUpdateCheckbox: NSButton!
    private var manifestURLField: NSTextField!
    private var checkUpdatesNowButton: NSButton!
    private var installDownloadedButton: NSButton!
    private var updateStatusLabel: NSTextField!

    // Translator tab controls
    private var translatorEnabledCheckbox: NSButton!
    private var translatorTargetPopup: NSPopUpButton!
    private var translatorFromRuPopup: NSPopUpButton!
    private var translatorStylePopup: NSPopUpButton!
    private var translatorFontSizePopup: NSPopUpButton!
    private var translatorCloseOnCopyCheckbox: NSButton!
    private var translatorHotkeysStatusLabel: NSTextField!

    init(
        settingsStore: SettingsStore,
        detector: LanguageDetector,
        ruleStore: AdaptiveRuleStore,
        aiClient: AILearningClient,
        updateManager: AppUpdateManager,
        translationHotkeys: TranslationHotkeysController,
        onOpenHelp: @escaping () -> Void,
        onShowTranslationExample: @escaping () -> Void,
        onChanged: @escaping () -> Void
    ) {
        self.settingsStore = settingsStore
        self.detector = detector
        self.ruleStore = ruleStore
        self.aiClient = aiClient
        self.updateManager = updateManager
        self.translationHotkeys = translationHotkeys
        self.onOpenHelp = onOpenHelp
        self.onShowTranslationExample = onShowTranslationExample
        self.onChanged = onChanged
        super.init()
    }

    func show(tabIdentifier: String? = nil) {
        if window == nil {
            buildWindow()
        }
        reloadUI()
        if let tabIdentifier, let tabView {
            tabView.selectTabViewItem(withIdentifier: tabIdentifier)
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildWindow() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 540),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "NewPunto — Настройки, Переводчик и ИИ"
        win.center()
        win.isReleasedWhenClosed = false

        let tv = NSTabView(frame: NSRect(x: 16, y: 16, width: 608, height: 508))
        tv.autoresizingMask = [.width, .height]
        self.tabView = tv

        let generalItem = NSTabViewItem(identifier: "general")
        generalItem.label = "Основные"
        generalItem.view = buildGeneralTab()
        tv.addTabViewItem(generalItem)

        let translatorItem = NSTabViewItem(identifier: "translator")
        translatorItem.label = "Переводчик"
        translatorItem.view = buildTranslatorTab()
        tv.addTabViewItem(translatorItem)

        let exceptionsItem = NSTabViewItem(identifier: "exceptions")
        exceptionsItem.label = "Исключения и база"
        exceptionsItem.view = buildExceptionsTab()
        tv.addTabViewItem(exceptionsItem)

        let appsItem = NSTabViewItem(identifier: "apps")
        appsItem.label = "Приложения"
        appsItem.view = buildAppsTab()
        tv.addTabViewItem(appsItem)

        let aiItem = NSTabViewItem(identifier: "ai")
        aiItem.label = "ИИ (DeepSeek / LLM)"
        aiItem.view = buildAITab()
        tv.addTabViewItem(aiItem)

        let updatesItem = NSTabViewItem(identifier: "updates")
        updatesItem.label = "Обновления"
        updatesItem.view = buildUpdatesTab()
        tv.addTabViewItem(updatesItem)

        win.contentView?.addSubview(tv)
        self.window = win
    }

    private func buildGeneralTab() -> NSView {
        let container = NSView()

        autoSwitchCheckbox = NSButton(checkboxWithTitle: "Автоматически переключать раскладку (RU ↔ EN)", target: self, action: #selector(generalSettingChanged))
        midWordCheckbox = NSButton(checkboxWithTitle: "Переключать в середине слова при явных опечатках (от 5 букв)", target: self, action: #selector(generalSettingChanged))
        soundCheckbox = NSButton(checkboxWithTitle: "Звук при переключении раскладки", target: self, action: #selector(generalSettingChanged))
        undoEscapeCheckbox = NSButton(checkboxWithTitle: "Отменять последнее переключение клавишей Esc (в течение 5 сек)", target: self, action: #selector(generalSettingChanged))
        rememberExceptionsCheckbox = NSButton(checkboxWithTitle: "Запоминать отменённые слова в исключения", target: self, action: #selector(generalSettingChanged))
        autoLearnManualCheckbox = NSButton(checkboxWithTitle: "Автообучение на ручных исправлениях", target: self, action: #selector(generalSettingChanged))

        learnThresholdPopup = NSPopUpButton()
        learnThresholdPopup.addItems(withTitles: ["После 1 раза", "После 2 раз", "После 3 раз"])
        learnThresholdPopup.target = self
        learnThresholdPopup.action = #selector(generalSettingChanged)
        let learnRow = NSStackView(views: [autoLearnManualCheckbox, learnThresholdPopup])
        learnRow.orientation = .horizontal
        learnRow.spacing = 10

        let hotkeyTitle = NSTextField(labelWithString: "Горячие клавиши:")
        hotkeyTitle.font = NSFont.boldSystemFont(ofSize: 13)

        let hotkeyLabel = NSTextField(labelWithString: "Исправить слово / выделение:")
        hotkeyPopup = NSPopUpButton()
        for preset in ManualHotkeyPreset.allCases {
            hotkeyPopup.addItem(withTitle: preset.displayTitle)
        }
        hotkeyPopup.target = self
        hotkeyPopup.action = #selector(generalSettingChanged)
        let hotkeyRow = NSStackView(views: [hotkeyLabel, hotkeyPopup])
        hotkeyRow.orientation = .horizontal
        hotkeyRow.spacing = 10

        doubleShiftCheckbox = NSButton(checkboxWithTitle: "Также исправлять двойным нажатием клавиши ⇧ Shift", target: self, action: #selector(generalSettingChanged))
        optionRightClickCheckbox = NSButton(checkboxWithTitle: "Окно дообучения по ⌥ Option + Правая кнопка мыши", target: self, action: #selector(generalSettingChanged))
        launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Запускать автоматически при входе в macOS", target: self, action: #selector(launchAtLoginChanged))

        let accessTitle = NSTextField(labelWithString: "Системные права:")
        accessTitle.font = NSFont.boldSystemFont(ofSize: 13)

        accessibilityStatusLabel = NSTextField(labelWithString: "")
        let openAccessBtn = NSButton(title: "Открыть настройки…", target: self, action: #selector(openAccessibility))
        let refreshAccessBtn = NSButton(title: "Проверить", target: self, action: #selector(refreshAccessibility))
        let openHelpBtn = NSButton(title: "📖 Инструкция и ИИ-ассистент…", target: self, action: #selector(openHelpPressed))
        let accessButtons = NSStackView(views: [openAccessBtn, refreshAccessBtn, openHelpBtn])
        accessButtons.orientation = .horizontal
        accessButtons.spacing = 8

        generalVersionLabel = NSTextField(labelWithString: "")
        generalVersionLabel.font = NSFont.systemFont(ofSize: 11.5)
        generalVersionLabel.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            autoSwitchCheckbox,
            midWordCheckbox,
            soundCheckbox,
            undoEscapeCheckbox,
            rememberExceptionsCheckbox,
            learnRow,
            launchAtLoginCheckbox,
            makeSeparator(),
            hotkeyTitle,
            hotkeyRow,
            doubleShiftCheckbox,
            optionRightClickCheckbox,
            makeSeparator(),
            accessTitle,
            accessibilityStatusLabel,
            accessButtons,
            generalVersionLabel
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16)
        ])
        return container
    }

    private func buildExceptionsTab() -> NSView {
        let container = NSView()
        let desc = NSTextField(labelWithString: "Слова-исключения (никогда не переключаются автоматически):")
        desc.textColor = .secondaryLabelColor

        exceptionInput = NSTextField()
        exceptionInput.placeholderString = "Например: habr, nginx, punto"
        let addBtn = NSButton(title: "Добавить", target: self, action: #selector(addExceptionWord))
        let removeBtn = NSButton(title: "Удалить выбранное", target: self, action: #selector(removeExceptionWord))

        let inputRow = NSStackView(views: [exceptionInput, addBtn])
        inputRow.orientation = .horizontal
        inputRow.spacing = 8

        exceptionsTable = makeSingleColumnTable(identifier: "exceptionCol", title: "Слово")
        let scroll = NSScrollView()
        scroll.documentView = exceptionsTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        learnedStatsLabel = NSTextField(labelWithString: "")
        learnedStatsLabel.textColor = .secondaryLabelColor

        let exportBtn = NSButton(title: "Экспорт базы…", target: self, action: #selector(exportLearnedData))
        let importBtn = NSButton(title: "Импорт базы…", target: self, action: #selector(importLearnedData))
        let resetLearnedBtn = NSButton(title: "Сбросить обученные правила", target: self, action: #selector(resetLearnedData))

        let actionsRow = NSStackView(views: [removeBtn, exportBtn, importBtn, resetLearnedBtn])
        actionsRow.orientation = .horizontal
        actionsRow.spacing = 8

        let stack = NSStackView(views: [desc, inputRow, scroll, learnedStatsLabel, actionsRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
            inputRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 230)
        ])
        return container
    }

    private func buildAppsTab() -> NSView {
        let container = NSView()
        let desc = NSTextField(labelWithString: "Приложения, в которых автопереключение отключено (терминалы, менеджеры паролей, IDE):")
        desc.textColor = .secondaryLabelColor
        desc.maximumNumberOfLines = 2

        runningAppsPopup = NSPopUpButton()
        let addRunningBtn = NSButton(title: "Добавить выбранное", target: self, action: #selector(addRunningApp))
        let runningRow = NSStackView(views: [runningAppsPopup, addRunningBtn])
        runningRow.orientation = .horizontal
        runningRow.spacing = 8

        appInput = NSTextField()
        appInput.placeholderString = "Или введите Bundle ID вручную: com.example.App"
        let addBtn = NSButton(title: "Добавить", target: self, action: #selector(addExcludedApp))
        let inputRow = NSStackView(views: [appInput, addBtn])
        inputRow.orientation = .horizontal
        inputRow.spacing = 8

        appsTable = makeSingleColumnTable(identifier: "appCol", title: "Bundle ID")
        let scroll = NSScrollView()
        scroll.documentView = appsTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let removeBtn = NSButton(title: "Удалить выбранное", target: self, action: #selector(removeExcludedApp))

        let stack = NSStackView(views: [desc, runningRow, inputRow, scroll, removeBtn])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
            runningRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            inputRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 210)
        ])
        return container
    }

    private func buildAITab() -> NSView {
        let container = NSView()

        aiEnabledCheckbox = NSButton(checkboxWithTitle: "Включить ИИ (DeepSeek / OpenAI / Gemini / Ollama) для дообучения", target: self, action: #selector(aiConfigChanged))
        aiLiveCheckbox = NSButton(checkboxWithTitle: "Уточнять спорные слова через ИИ в фоне по контексту", target: self, action: #selector(aiConfigChanged))

        aiProviderPopup = NSPopUpButton()
        for preset in AIProviderPreset.allCases {
            aiProviderPopup.addItem(withTitle: preset.displayTitle)
        }
        aiProviderPopup.target = self
        aiProviderPopup.action = #selector(aiProviderChanged)

        aiEndpointField = NSTextField()
        aiEndpointField.placeholderString = "https://api.deepseek.com/v1/chat/completions"
        aiEndpointField.target = self
        aiEndpointField.action = #selector(aiConfigChanged)

        aiModelField = NSTextField()
        aiModelField.placeholderString = "deepseek-chat / qwen2.5:7b / gpt-4o-mini"
        aiModelField.target = self
        aiModelField.action = #selector(aiConfigChanged)

        aiApiKeySecureField = NSSecureTextField()
        aiApiKeySecureField.placeholderString = "sk-... (ключ DeepSeek / OpenAI / Gemini)"
        aiApiKeySecureField.target = self
        aiApiKeySecureField.action = #selector(saveAPIKeyPressed)

        aiApiKeyPlainField = NSTextField()
        aiApiKeyPlainField.placeholderString = "sk-... (ключ DeepSeek / OpenAI / Gemini)"
        aiApiKeyPlainField.isHidden = true
        aiApiKeyPlainField.target = self
        aiApiKeyPlainField.action = #selector(saveAPIKeyPressed)

        aiShowKeyCheckbox = NSButton(checkboxWithTitle: "Показать", target: self, action: #selector(toggleShowAPIKey))
        let saveKeyBtn = NSButton(title: "Сохранить ключ", target: self, action: #selector(saveAPIKeyPressed))

        let keyInputContainer = NSView()
        keyInputContainer.translatesAutoresizingMaskIntoConstraints = false
        aiApiKeySecureField.translatesAutoresizingMaskIntoConstraints = false
        aiApiKeyPlainField.translatesAutoresizingMaskIntoConstraints = false
        keyInputContainer.addSubview(aiApiKeySecureField)
        keyInputContainer.addSubview(aiApiKeyPlainField)
        NSLayoutConstraint.activate([
            aiApiKeySecureField.topAnchor.constraint(equalTo: keyInputContainer.topAnchor),
            aiApiKeySecureField.bottomAnchor.constraint(equalTo: keyInputContainer.bottomAnchor),
            aiApiKeySecureField.leadingAnchor.constraint(equalTo: keyInputContainer.leadingAnchor),
            aiApiKeySecureField.trailingAnchor.constraint(equalTo: keyInputContainer.trailingAnchor),
            aiApiKeyPlainField.topAnchor.constraint(equalTo: keyInputContainer.topAnchor),
            aiApiKeyPlainField.bottomAnchor.constraint(equalTo: keyInputContainer.bottomAnchor),
            aiApiKeyPlainField.leadingAnchor.constraint(equalTo: keyInputContainer.leadingAnchor),
            aiApiKeyPlainField.trailingAnchor.constraint(equalTo: keyInputContainer.trailingAnchor)
        ])

        let keyRow = NSStackView(views: [keyInputContainer, aiShowKeyCheckbox, saveKeyBtn])
        keyRow.orientation = .horizontal
        keyRow.spacing = 6

        aiAutoTrainThresholdField = NSTextField()
        aiAutoTrainThresholdField.placeholderString = "25"
        aiAutoTrainThresholdField.target = self
        aiAutoTrainThresholdField.action = #selector(aiConfigChanged)

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Провайдер:"), aiProviderPopup],
            [NSTextField(labelWithString: "Эндпоинт:"), aiEndpointField],
            [NSTextField(labelWithString: "Модель:"), aiModelField],
            [NSTextField(labelWithString: "API-ключ:"), keyRow],
            [NSTextField(labelWithString: "Авто-обучение (событий):"), aiAutoTrainThresholdField]
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing

        aiTestButton = NSButton(title: "Проверить подключение", target: self, action: #selector(testAIConnection))
        aiTrainButton = NSButton(title: "Дообучить на журнале сейчас", target: self, action: #selector(trainWithAINow))
        let clearJournalBtn = NSButton(title: "Очистить журнал", target: self, action: #selector(clearJournal))

        let btnRow = NSStackView(views: [aiTestButton, aiTrainButton, clearJournalBtn])
        btnRow.orientation = .horizontal
        btnRow.spacing = 8

        aiJournalLabel = NSTextField(labelWithString: "")
        aiJournalLabel.textColor = .secondaryLabelColor
        aiJournalLabel.maximumNumberOfLines = 2

        aiStatusLabel = NSTextField(wrappingLabelWithString: "")
        aiStatusLabel.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            aiEnabledCheckbox,
            aiLiveCheckbox,
            grid,
            makeSeparator(),
            aiJournalLabel,
            btnRow,
            aiStatusLabel
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            grid.widthAnchor.constraint(equalTo: stack.widthAnchor),
            keyRow.widthAnchor.constraint(greaterThanOrEqualToConstant: 320),
            aiStatusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return container
    }

    private func buildUpdatesTab() -> NSView {
        let container = NSView()

        let title = NSTextField(labelWithString: "Версия и автообновление")
        title.font = NSFont.boldSystemFont(ofSize: 14)

        updatesVersionLabel = NSTextField(wrappingLabelWithString: "")
        updatesVersionLabel.font = NSFont.systemFont(ofSize: 12.5)

        autoCheckWeeklyCheckbox = NSButton(checkboxWithTitle: "Автоматически проверять обновления раз в неделю", target: self, action: #selector(updateConfigChanged))
        autoDownloadUpdateCheckbox = NSButton(checkboxWithTitle: "Подкачивать новую версию автоматически, если вышла в репозитории", target: self, action: #selector(updateConfigChanged))

        let urlLabel = NSTextField(labelWithString: "URL манифеста (releases/latest.json):")
        urlLabel.textColor = .secondaryLabelColor
        manifestURLField = NSTextField()
        manifestURLField.placeholderString = UpdateConfig.defaultManifestURL
        manifestURLField.target = self
        manifestURLField.action = #selector(updateConfigChanged)

        checkUpdatesNowButton = NSButton(title: "Проверить обновления сейчас", target: self, action: #selector(checkUpdatesNow))
        installDownloadedButton = NSButton(title: "Установить скачанную версию", target: self, action: #selector(installDownloadedUpdate))
        let btnRow = NSStackView(views: [checkUpdatesNowButton, installDownloadedButton])
        btnRow.orientation = .horizontal
        btnRow.spacing = 8

        updateStatusLabel = NSTextField(wrappingLabelWithString: "")
        updateStatusLabel.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            title,
            updatesVersionLabel,
            makeSeparator(),
            autoCheckWeeklyCheckbox,
            autoDownloadUpdateCheckbox,
            urlLabel,
            manifestURLField,
            btnRow,
            updateStatusLabel
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            manifestURLField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            updatesVersionLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            updateStatusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return container
    }

    private func buildTranslatorTab() -> NSView {
        let container = NSView()

        translatorEnabledCheckbox = NSButton(
            checkboxWithTitle: "Включить быстрый переводчик текста и скриншотов (⌃⌥T, ⌃⌥R, ⌃⌥E, ⌃⌥S)",
            target: self,
            action: #selector(translatorConfigChanged)
        )

        translatorTargetPopup = NSPopUpButton()
        translatorTargetPopup.addItem(withTitle: TranslationDestination.auto.title)
        for lang in TranslationDestination.languages {
            translatorTargetPopup.addItem(withTitle: lang.title)
        }
        translatorTargetPopup.target = self
        translatorTargetPopup.action = #selector(translatorConfigChanged)

        translatorFromRuPopup = NSPopUpButton()
        for lang in TranslationDestination.fromRussianOptions {
            translatorFromRuPopup.addItem(withTitle: lang.title)
        }
        translatorFromRuPopup.target = self
        translatorFromRuPopup.action = #selector(translatorConfigChanged)

        translatorStylePopup = NSPopUpButton()
        for st in TranslationStyle.allCases {
            translatorStylePopup.addItem(withTitle: st.title)
        }
        translatorStylePopup.target = self
        translatorStylePopup.action = #selector(translatorConfigChanged)

        translatorFontSizePopup = NSPopUpButton()
        for sz in ["14", "15", "16", "18", "20", "22"] {
            translatorFontSizePopup.addItem(withTitle: "\(sz) pt")
        }
        translatorFontSizePopup.target = self
        translatorFontSizePopup.action = #selector(translatorConfigChanged)

        translatorCloseOnCopyCheckbox = NSButton(
            checkboxWithTitle: "Автоматически закрывать окно перевода после копирования",
            target: self,
            action: #selector(translatorConfigChanged)
        )

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Язык перевода:"), translatorTargetPopup],
            [NSTextField(labelWithString: "С русского на:"), translatorFromRuPopup],
            [NSTextField(labelWithString: "Стиль перевода:"), translatorStylePopup],
            [NSTextField(labelWithString: "Размер шрифта:"), translatorFontSizePopup]
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing

        let hkTitle = NSTextField(labelWithString: "Горячие клавиши переводчика:")
        hkTitle.font = NSFont.boldSystemFont(ofSize: 13)

        let hkList = NSTextField(wrappingLabelWithString: """
        • ⌃⌥T — Перевести выделенный текст (или из буфера обмена)
        • ⌃⌥R — Перевести на русский
        • ⌃⌥E — Перевести на английский
        • ⌃⌥S — Выделить область экрана для OCR (Apple Vision) и перевода
        """)
        hkList.textColor = .secondaryLabelColor

        translatorHotkeysStatusLabel = NSTextField(wrappingLabelWithString: "")
        translatorHotkeysStatusLabel.textColor = .secondaryLabelColor

        let exampleBtn = NSButton(title: "Показать пример перевода", target: self, action: #selector(showTranslatorExamplePressed))

        let stack = NSStackView(views: [
            translatorEnabledCheckbox,
            grid,
            translatorCloseOnCopyCheckbox,
            makeSeparator(),
            hkTitle,
            hkList,
            translatorHotkeysStatusLabel,
            exampleBtn
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            hkList.widthAnchor.constraint(equalTo: stack.widthAnchor),
            translatorHotkeysStatusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        return container
    }

    private func makeSingleColumnTable(identifier: String, title: String) -> NSTableView {
        let table = NSTableView()
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        col.title = title
        col.width = 470
        table.addTableColumn(col)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        return table
    }

    private func makeSeparator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private func reloadUI() {
        let s = settingsStore.current
        autoSwitchCheckbox?.state = s.isAutoSwitchEnabled ? .on : .off
        midWordCheckbox?.state = s.midWordSwitchEnabled ? .on : .off
        soundCheckbox?.state = s.switchSoundEnabled ? .on : .off
        undoEscapeCheckbox?.state = s.undoOnEscape ? .on : .off
        rememberExceptionsCheckbox?.state = s.rememberUndoneExceptions ? .on : .off
        autoLearnManualCheckbox?.state = s.autoLearnManualConversions ? .on : .off
        learnThresholdPopup?.selectItem(at: max(0, min(2, s.manualLearnThreshold - 1)))

        if let hkIdx = ManualHotkeyPreset.allCases.firstIndex(of: s.manualHotkeyPreset) {
            hotkeyPopup?.selectItem(at: hkIdx)
        }
        doubleShiftCheckbox?.state = s.doubleShiftConvertEnabled ? .on : .off
        optionRightClickCheckbox?.state = s.optionRightClickFeedbackEnabled ? .on : .off
        launchAtLoginCheckbox?.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        refreshAccessibilityLabel()
        refreshRunningAppsMenu()
        exceptionsTable?.reloadData()
        appsTable?.reloadData()
        refreshLearnedStats()

        // AI controls
        aiEnabledCheckbox?.state = s.aiConfig.isEnabled ? .on : .off
        aiLiveCheckbox?.state = s.aiConfig.liveDisambiguationEnabled ? .on : .off
        if let pIdx = AIProviderPreset.allCases.firstIndex(of: s.aiConfig.provider) {
            aiProviderPopup?.selectItem(at: pIdx)
        }
        aiEndpointField?.stringValue = s.aiConfig.endpointURL
        aiModelField?.stringValue = s.aiConfig.modelName
        let savedKey = KeychainHelper.loadAPIKey(account: s.aiConfig.provider.rawValue) ?? ""
        aiApiKeySecureField?.stringValue = savedKey
        aiApiKeyPlainField?.stringValue = savedKey
        aiAutoTrainThresholdField?.stringValue = String(s.aiConfig.autoTrainOnJournalCount)
        refreshJournalStats()

        // Updates controls
        generalVersionLabel?.stringValue = updateManager.versionSummaryText
        updatesVersionLabel?.stringValue = "Текущая: \(updateManager.versionSummaryText)"
        autoCheckWeeklyCheckbox?.state = s.updateConfig.autoCheckWeekly ? .on : .off
        autoDownloadUpdateCheckbox?.state = s.updateConfig.autoDownloadUpdate ? .on : .off
        manifestURLField?.stringValue = s.updateConfig.manifestURL
        refreshUpdateStatusUI()

        // Translator controls
        translatorEnabledCheckbox?.state = s.translationConfig.isEnabled ? .on : .off
        if let tIdx = ([TranslationDestination.auto] + TranslationDestination.languages).firstIndex(of: s.translationConfig.target) {
            translatorTargetPopup?.selectItem(at: tIdx)
        }
        if let fIdx = TranslationDestination.fromRussianOptions.firstIndex(of: s.translationConfig.fromRussian) {
            translatorFromRuPopup?.selectItem(at: fIdx)
        }
        if let stIdx = TranslationStyle.allCases.firstIndex(of: s.translationConfig.style) {
            translatorStylePopup?.selectItem(at: stIdx)
        }
        let sizes = [14.0, 15.0, 16.0, 18.0, 20.0, 22.0]
        if let szIdx = sizes.firstIndex(where: { abs($0 - s.translationConfig.fontSize) < 0.5 }) {
            translatorFontSizePopup?.selectItem(at: szIdx)
        }
        translatorCloseOnCopyCheckbox?.state = s.translationConfig.closeOnCopy ? .on : .off
        refreshTranslatorHotkeyStatus()
    }

    private func refreshRunningAppsMenu() {
        runningAppsPopup?.removeAllItems()
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app -> (name: String, bundleId: String)? in
                guard let id = app.bundleIdentifier else { return nil }
                return (app.localizedName ?? id, id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        runningAppEntries = apps
        if apps.isEmpty {
            runningAppsPopup?.addItem(withTitle: "Нет запущенных приложений")
            runningAppsPopup?.isEnabled = false
        } else {
            runningAppsPopup?.isEnabled = true
            for entry in apps {
                runningAppsPopup?.addItem(withTitle: "\(entry.name) (\(entry.bundleId))")
            }
        }
    }

    private func refreshLearnedStats() {
        let snap = ruleStore.snapshot
        let wordsCount = snap.extraRussianWords.count + snap.extraEnglishWords.count
        learnedStatsLabel?.stringValue = "Обученных правил автопереключения: \(snap.forceSwitchRules.count) • Дополнительных слов: \(wordsCount)"
    }

    private func refreshJournalStats() {
        let snap = ruleStore.snapshot
        let lastDateText: String
        if let date = snap.lastAITrainedAt {
            let fmt = DateFormatter()
            fmt.dateStyle = .short
            fmt.timeStyle = .short
            lastDateText = fmt.string(from: date)
        } else {
            lastDateText = "ещё не выполнялось"
        }
        aiJournalLabel?.stringValue = "Событий в журнале обучения: \(snap.journal.count) • Последнее ИИ-обучение: \(lastDateText)"
        if let summary = snap.lastAISummary, aiStatusLabel?.stringValue.isEmpty == true {
            aiStatusLabel?.stringValue = "Последний результат: \(summary)"
        }
    }

    private func refreshAccessibilityLabel() {
        let trusted = AccessibilityHelper.isTrusted(prompt: false)
        accessibilityStatusLabel?.stringValue = trusted
            ? "✅ Универсальный доступ разрешён"
            : "⚠️ Требуется разрешение «Универсальный доступ»"
    }

    @objc private func generalSettingChanged() {
        let presetIndex = max(0, hotkeyPopup.indexOfSelectedItem)
        let preset = ManualHotkeyPreset.allCases[min(presetIndex, ManualHotkeyPreset.allCases.count - 1)]
        let threshold = max(1, learnThresholdPopup.indexOfSelectedItem + 1)

        settingsStore.update { s in
            s.isAutoSwitchEnabled = autoSwitchCheckbox.state == .on
            s.midWordSwitchEnabled = midWordCheckbox.state == .on
            s.switchSoundEnabled = soundCheckbox.state == .on
            s.undoOnEscape = undoEscapeCheckbox.state == .on
            s.rememberUndoneExceptions = rememberExceptionsCheckbox.state == .on
            s.autoLearnManualConversions = autoLearnManualCheckbox.state == .on
            s.manualLearnThreshold = threshold
            s.manualHotkeyPreset = preset
            s.doubleShiftConvertEnabled = doubleShiftCheckbox.state == .on
            s.optionRightClickFeedbackEnabled = optionRightClickCheckbox.state == .on
        }
        onChanged()
    }

    @objc private func launchAtLoginChanged() {
        do {
            if launchAtLoginCheckbox.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginCheckbox.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        }
    }

    @objc private func addExceptionWord() {
        let word = exceptionInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !word.isEmpty else { return }
        settingsStore.update { s in
            if !s.userExceptions.contains(word) {
                s.userExceptions.append(word)
            }
        }
        detector.updateExceptions(settingsStore.current.userExceptions)
        exceptionInput.stringValue = ""
        exceptionsTable.reloadData()
    }

    @objc private func removeExceptionWord() {
        let row = exceptionsTable.selectedRow
        guard row >= 0 else { return }
        settingsStore.update { s in
            if row < s.userExceptions.count {
                s.userExceptions.remove(at: row)
            }
        }
        detector.updateExceptions(settingsStore.current.userExceptions)
        exceptionsTable.reloadData()
    }

    @objc private func addRunningApp() {
        let idx = runningAppsPopup.indexOfSelectedItem
        guard idx >= 0, idx < runningAppEntries.count else { return }
        let bundleId = runningAppEntries[idx].bundleId
        settingsStore.update { s in
            if !s.excludedBundleIds.contains(bundleId) {
                s.excludedBundleIds.append(bundleId)
            }
        }
        appsTable.reloadData()
    }

    @objc private func addExcludedApp() {
        let bundleId = appInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleId.isEmpty else { return }
        settingsStore.update { s in
            if !s.excludedBundleIds.contains(bundleId) {
                s.excludedBundleIds.append(bundleId)
            }
        }
        appInput.stringValue = ""
        appsTable.reloadData()
    }

    @objc private func removeExcludedApp() {
        let row = appsTable.selectedRow
        guard row >= 0 else { return }
        settingsStore.update { s in
            if row < s.excludedBundleIds.count {
                s.excludedBundleIds.remove(at: row)
            }
        }
        appsTable.reloadData()
    }

    @objc private func exportLearnedData() {
        guard let data = ruleStore.exportJSON() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "newpunto-learned-rules.json"
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
        }
    }

    @objc private func importLearnedData() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            try? ruleStore.importJSON(data)
            refreshLearnedStats()
        }
    }

    @objc private func resetLearnedData() {
        ruleStore.resetAllLearnedData()
        refreshLearnedStats()
        refreshJournalStats()
    }

    @objc private func aiProviderChanged() {
        let idx = max(0, aiProviderPopup.indexOfSelectedItem)
        let provider = AIProviderPreset.allCases[min(idx, AIProviderPreset.allCases.count - 1)]
        aiEndpointField.stringValue = provider.defaultEndpoint
        aiModelField.stringValue = provider.defaultModel
        let savedKey = KeychainHelper.loadAPIKey(account: provider.rawValue) ?? ""
        aiApiKeySecureField.stringValue = savedKey
        aiApiKeyPlainField.stringValue = savedKey
        aiConfigChanged()
    }

    private func currentTypedAPIKey() -> String {
        let showingPlain = (aiShowKeyCheckbox?.state == .on)
        let raw = showingPlain ? aiApiKeyPlainField.stringValue : aiApiKeySecureField.stringValue
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc private func toggleShowAPIKey() {
        let showPlain = (aiShowKeyCheckbox.state == .on)
        if showPlain {
            aiApiKeyPlainField.stringValue = aiApiKeySecureField.stringValue
            aiApiKeySecureField.isHidden = true
            aiApiKeyPlainField.isHidden = false
        } else {
            aiApiKeySecureField.stringValue = aiApiKeyPlainField.stringValue
            aiApiKeyPlainField.isHidden = true
            aiApiKeySecureField.isHidden = false
        }
    }

    @objc private func saveAPIKeyPressed() {
        let key = currentTypedAPIKey()
        aiApiKeySecureField.stringValue = key
        aiApiKeyPlainField.stringValue = key
        if !key.isEmpty && aiEnabledCheckbox.state == .off {
            aiEnabledCheckbox.state = .on
        }
        aiConfigChanged()
        if key.isEmpty {
            aiStatusLabel.stringValue = "API-ключ удалён из связки ключей macOS."
        } else {
            aiStatusLabel.stringValue = "✅ API-ключ сохранён в связке ключей macOS."
        }
    }

    @objc private func aiConfigChanged() {
        let idx = max(0, aiProviderPopup.indexOfSelectedItem)
        let provider = AIProviderPreset.allCases[min(idx, AIProviderPreset.allCases.count - 1)]
        let threshold = max(0, Int(aiAutoTrainThresholdField.stringValue) ?? 25)
        let endpoint = aiEndpointField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = aiModelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        let key = currentTypedAPIKey()
        aiApiKeySecureField.stringValue = key
        aiApiKeyPlainField.stringValue = key
        KeychainHelper.saveAPIKey(key, account: provider.rawValue)

        settingsStore.update { s in
            s.aiConfig.isEnabled = aiEnabledCheckbox.state == .on
            s.aiConfig.liveDisambiguationEnabled = aiLiveCheckbox.state == .on
            s.aiConfig.provider = provider
            if !endpoint.isEmpty { s.aiConfig.endpointURL = endpoint }
            if !model.isEmpty { s.aiConfig.modelName = model }
            s.aiConfig.autoTrainOnJournalCount = threshold
        }
        onChanged()
    }

    @objc private func testAIConnection() {
        aiConfigChanged()
        let cfg = settingsStore.current.aiConfig
        let apiKey = KeychainHelper.loadAPIKey(account: cfg.provider.rawValue)
        aiStatusLabel.stringValue = "Проверка подключения к \(cfg.modelName)…"
        aiTestButton.isEnabled = false

        Task {
            do {
                let result = try await aiClient.testConnection(config: cfg, apiKey: apiKey)
                self.aiStatusLabel.stringValue = "✅ \(result)"
            } catch {
                self.aiStatusLabel.stringValue = "❌ \(error.localizedDescription)"
            }
            self.aiTestButton.isEnabled = true
        }
    }

    @objc private func trainWithAINow() {
        aiConfigChanged()
        let settings = settingsStore.current
        let snap = ruleStore.snapshot
        guard !snap.journal.isEmpty else {
            aiStatusLabel.stringValue = "ℹ️ Журнал обучения пока пуст. Поработайте в обычном режиме или используйте ручное переключение."
            return
        }

        let apiKey = KeychainHelper.loadAPIKey(account: settings.aiConfig.provider.rawValue)
        aiStatusLabel.stringValue = "⏳ Анализ журнала (\(snap.journal.count) событий) через \(settings.aiConfig.modelName)…"
        aiTrainButton.isEnabled = false

        Task {
            do {
                let batch = try await aiClient.trainOnJournal(
                    events: snap.journal,
                    existingExceptions: settings.userExceptions,
                    config: settings.aiConfig,
                    apiKey: apiKey
                )
                let counts = self.ruleStore.applyAITrainingBatch(batch, settingsStore: self.settingsStore)
                self.detector.updateExceptions(self.settingsStore.current.userExceptions)
                self.ruleStore.clearJournal()
                self.exceptionsTable?.reloadData()
                self.refreshLearnedStats()
                self.refreshJournalStats()
                let summary = batch.summary ?? "Обучение завершено"
                self.aiStatusLabel.stringValue = "✅ \(summary) (+\(counts.rules) правил, +\(counts.words) слов, +\(counts.exceptions) исключений)"
            } catch {
                self.aiStatusLabel.stringValue = "❌ \(error.localizedDescription)"
            }
            self.aiTrainButton.isEnabled = true
        }
    }

    @objc private func clearJournal() {
        ruleStore.clearJournal()
        refreshJournalStats()
        aiStatusLabel.stringValue = "Журнал обучения очищен."
    }

    @objc private func openAccessibility() {
        _ = AccessibilityHelper.isTrusted(prompt: true)
        AccessibilityHelper.openAccessibilitySettings()
    }

    @objc private func refreshAccessibility() {
        refreshAccessibilityLabel()
        onChanged()
    }

    @objc private func openHelpPressed() {
        onOpenHelp()
    }

    private func refreshUpdateStatusUI() {
        let cfg = settingsStore.current.updateConfig
        let lastCheckText: String
        if let dt = cfg.lastCheckedAt {
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "ru_RU")
            fmt.dateFormat = "dd.MM.yyyy, HH:mm"
            lastCheckText = fmt.string(from: dt)
        } else {
            lastCheckText = "ещё не выполнялась"
        }

        let hasDownloaded = cfg.lastDownloadedFilePath.map { FileManager.default.fileExists(atPath: $0) } ?? false
        installDownloadedButton?.isEnabled = hasDownloaded
        let known = cfg.lastKnownRemoteVersion.map { " • Последняя версия в репозитории: \($0)" } ?? ""
        updateStatusLabel?.stringValue = "Последняя проверка: \(lastCheckText)\(known)"
    }

    @objc private func updateConfigChanged() {
        let urlText = manifestURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        settingsStore.update { s in
            s.updateConfig.autoCheckWeekly = autoCheckWeeklyCheckbox.state == .on
            s.updateConfig.autoDownloadUpdate = autoDownloadUpdateCheckbox.state == .on
            if !urlText.isEmpty {
                s.updateConfig.manifestURL = urlText
            }
        }
        onChanged()
    }

    @objc private func checkUpdatesNow() {
        updateConfigChanged()
        checkUpdatesNowButton.isEnabled = false
        updateStatusLabel.stringValue = "⏳ Проверка репозитория и загрузка обновления…"
        Task {
            let msg = await updateManager.checkForUpdates(interactive: true)
            self.refreshUpdateStatusUI()
            self.updateStatusLabel.stringValue = msg
            self.checkUpdatesNowButton.isEnabled = true
        }
    }

    @objc private func installDownloadedUpdate() {
        if !updateManager.openDownloadedInstallerIfExists() {
            updateStatusLabel.stringValue = "⚠️ Скачанный файл обновления не найден. Нажмите «Проверить обновления сейчас»."
            refreshUpdateStatusUI()
        }
    }

    private func refreshTranslatorHotkeyStatus() {
        let conflicts = translationHotkeys.conflicts
        if !settingsStore.current.translationConfig.isEnabled {
            translatorHotkeysStatusLabel?.stringValue = "Переводчик отключён."
        } else if conflicts.isEmpty {
            translatorHotkeysStatusLabel?.stringValue = "✅ Все 4 глобальные клавиши переводчика активны. Используется ключ ИИ из вкладки «ИИ (DeepSeek / LLM)»."
        } else {
            let names = conflicts.map { $0.title }.joined(separator: ", ")
            translatorHotkeysStatusLabel?.stringValue = "⚠️ Заняты системой/другой программой: \(names). Команды всегда доступны через верхнее меню."
        }
    }

    @objc private func translatorConfigChanged() {
        let allTargets = [TranslationDestination.auto] + TranslationDestination.languages
        let targetIdx = max(0, translatorTargetPopup.indexOfSelectedItem)
        let fromRuIdx = max(0, translatorFromRuPopup.indexOfSelectedItem)
        let styleIdx = max(0, translatorStylePopup.indexOfSelectedItem)
        let sizes = [14.0, 15.0, 16.0, 18.0, 20.0, 22.0]
        let sizeIdx = max(0, translatorFontSizePopup.indexOfSelectedItem)

        settingsStore.update { s in
            s.translationConfig.isEnabled = translatorEnabledCheckbox.state == .on
            s.translationConfig.target = allTargets[min(targetIdx, allTargets.count - 1)]
            s.translationConfig.fromRussian = TranslationDestination.fromRussianOptions[min(fromRuIdx, TranslationDestination.fromRussianOptions.count - 1)]
            s.translationConfig.style = TranslationStyle.allCases[min(styleIdx, TranslationStyle.allCases.count - 1)]
            s.translationConfig.fontSize = sizes[min(sizeIdx, sizes.count - 1)]
            s.translationConfig.closeOnCopy = translatorCloseOnCopyCheckbox.state == .on
        }
        translationHotkeys.registerAll(from: settingsStore.current.translationConfig)
        refreshTranslatorHotkeyStatus()
        onChanged()
    }

    @objc private func showTranslatorExamplePressed() {
        onShowTranslationExample()
    }

    // MARK: - NSTableViewDataSource & Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        if tableView === exceptionsTable {
            return settingsStore.current.userExceptions.count
        }
        if tableView === appsTable {
            return settingsStore.current.excludedBundleIds.count
        }
        return 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let text: String
        if tableView === exceptionsTable {
            text = settingsStore.current.userExceptions[row]
        } else if tableView === appsTable {
            text = settingsStore.current.excludedBundleIds[row]
        } else {
            return nil
        }

        let id = NSUserInterfaceItemIdentifier("Cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTextField) ?? NSTextField(labelWithString: "")
        cell.identifier = id
        cell.stringValue = text
        return cell
    }
}
