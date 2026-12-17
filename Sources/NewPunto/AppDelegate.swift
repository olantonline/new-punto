import AppKit
import Foundation
import PuntoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var inputSources: InputSourceManager!
    private var mapper: KeyMapper!
    private var ruleStore: AdaptiveRuleStore!
    private var aiClient: AILearningClient!
    private var detector: LanguageDetector!
    private var buffer: TypingBuffer!
    private var settingsStore: SettingsStore!
    private var updateManager: AppUpdateManager!
    private var eventTap: EventTapController!
    private var translationHotkeys: TranslationHotkeysController!
    private var translatorPopup: TranslatorPopupController!
    private var settingsWindow: SettingsWindowController!
    private var helpWindow: HelpAssistantWindowController!
    private var feedbackWindow: QuickFeedbackWindowController!
    private var statusBar: StatusBarController!
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        settingsStore = SettingsStore()
        ruleStore = AdaptiveRuleStore()
        aiClient = AILearningClient()
        updateManager = AppUpdateManager(settingsStore: settingsStore)
        inputSources = InputSourceManager()
        mapper = KeyMapper()

        if let liveTable = inputSources.buildLiveMappingTable() {
            mapper.updateTable(liveTable)
        }

        detector = LanguageDetector(
            mapper: mapper,
            validator: SystemWordValidator(),
            ruleStore: ruleStore,
            exceptions: settingsStore.current.userExceptions
        )
        buffer = TypingBuffer()

        eventTap = EventTapController(
            mapper: mapper,
            detector: detector,
            buffer: buffer,
            inputSources: inputSources,
            settingsStore: settingsStore,
            ruleStore: ruleStore,
            aiClient: aiClient
        )

        translationHotkeys = TranslationHotkeysController()
        translatorPopup = TranslatorPopupController(
            settingsStore: settingsStore,
            onOpenSettingsTab: { [weak self] tabId in
                self?.settingsWindow.show(tabIdentifier: tabId)
            },
            onOpenHelp: { [weak self] in
                self?.helpWindow.show(topicId: "translator")
            }
        )

        translationHotkeys.onPress = { [weak self] cmd in
            self?.translatorPopup.invoke(command: cmd)
        }
        translationHotkeys.registerAll(from: settingsStore.current.translationConfig)

        settingsWindow = SettingsWindowController(
            settingsStore: settingsStore,
            detector: detector,
            ruleStore: ruleStore,
            aiClient: aiClient,
            updateManager: updateManager,
            translationHotkeys: translationHotkeys,
            onOpenHelp: { [weak self] in
                self?.helpWindow.show()
            },
            onShowTranslationExample: { [weak self] in
                self?.translatorPopup.showExample()
            },
            onChanged: { [weak self] in
                self?.statusBar.updateBadge()
            }
        )

        helpWindow = HelpAssistantWindowController(
            settingsStore: settingsStore,
            ruleStore: ruleStore,
            inputSources: inputSources,
            eventTap: eventTap,
            aiClient: aiClient,
            updateManager: updateManager
        ) { [weak self] tabId in
            self?.settingsWindow.show(tabIdentifier: tabId)
        }

        feedbackWindow = QuickFeedbackWindowController(
            mapper: mapper,
            detector: detector,
            settingsStore: settingsStore,
            ruleStore: ruleStore,
            aiClient: aiClient
        ) { [weak self] in
            self?.statusBar.updateBadge()
        }

        statusBar = StatusBarController(
            inputSources: inputSources,
            settingsStore: settingsStore,
            ruleStore: ruleStore,
            eventTap: eventTap,
            settingsWindow: settingsWindow,
            helpWindow: helpWindow,
            feedbackWindow: feedbackWindow,
            translatorPopup: translatorPopup,
            updateManager: updateManager
        )

        eventTap.onStatusUpdate = { [weak self] in
            Task { @MainActor in
                self?.statusBar.updateBadge()
            }
        }

        eventTap.onOpenQuickFeedback = { [weak self] context, point in
            Task { @MainActor in
                self?.feedbackWindow.show(context: context, near: point)
            }
        }

        updateManager.onStatusChanged = { [weak self] in
            self?.statusBar.updateBadge()
        }

        startEventTapOrWaitForPermission()
        updateManager.startWeeklyScheduler()

        let launchedOnceKey = "com.newpunto.launchedOnce"
        let hasLaunchedBefore = UserDefaults.standard.bool(forKey: launchedOnceKey)
        if !hasLaunchedBefore || !AccessibilityHelper.isTrusted(prompt: false) {
            UserDefaults.standard.set(true, forKey: launchedOnceKey)
            settingsWindow.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        translationHotkeys.clear()
    }

    /// Invoked from macOS Right-Click → Services («Службы» → «Дообучить NewPunto»).
    @objc func teachNewPuntoFromService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        let selected = pboard.string(forType: .string)
        let ctx = eventTap.captureFeedbackContext(selectedOverride: selected)
        feedbackWindow.show(context: ctx, near: NSEvent.mouseLocation)
    }

    /// Invoked from macOS Right-Click → Services («Службы» → «Перевести в NewPunto»).
    @objc func translateNewPuntoFromService(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let selected = pboard.string(forType: .string),
              !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        translatorPopup.translateDirectText(selected, near: NSEvent.mouseLocation)
    }

    private func startEventTapOrWaitForPermission() {
        if AccessibilityHelper.isTrusted(prompt: true), eventTap.start() {
            statusBar.updateBadge()
            return
        }

        statusBar.updateBadge()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if AccessibilityHelper.isTrusted(prompt: false), self.eventTap.start() {
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.statusBar.updateBadge()
                }
            }
        }
    }
}
