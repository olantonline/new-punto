import AppKit
import Foundation
import PuntoCore

@MainActor
final class AppUpdateManager {
    private let settingsStore: SettingsStore
    private let checker = UpdateChecker()
    private var periodicTimer: Timer?
    private var isChecking = false

    var onStatusChanged: (() -> Void)?

    var localVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.1"
    }

    var localBuild: Int {
        let raw = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
        return Int(raw) ?? 1
    }

    var localReleaseDateRaw: String {
        (Bundle.main.infoDictionary?["NewPuntoBuildDate"] as? String) ?? ""
    }

    var formattedReleaseDate: String {
        guard !localReleaseDateRaw.isEmpty else { return "не указано" }
        return UpdateChecker.formatReleaseDate(localReleaseDateRaw)
    }

    var versionSummaryText: String {
        "Версия \(localVersion) (сборка \(localBuild)) • от \(formattedReleaseDate)"
    }

    var updatesDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("NewPunto", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
    }

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
    }

    func startWeeklyScheduler() {
        // Initial delayed check shortly after launch if >= 7 days passed since last check
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            self?.checkIfWeeklyDue()
        }

        // Periodic wake-up every 6 hours so long-running Macs still run the weekly check automatically
        periodicTimer?.invalidate()
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkIfWeeklyDue()
            }
        }
    }

    func checkIfWeeklyDue() {
        let cfg = settingsStore.current.updateConfig
        guard cfg.autoCheckWeekly, UpdateChecker.shouldRunWeeklyCheck(lastCheckedAt: cfg.lastCheckedAt) else {
            return
        }
        Task {
            _ = await checkForUpdates(interactive: false)
        }
    }

    @discardableResult
    func checkForUpdates(interactive: Bool) async -> String {
        guard !isChecking else { return "Проверка обновлений уже выполняется…" }
        isChecking = true
        defer { isChecking = false }

        let cfg = settingsStore.current.updateConfig
        let currentVersion = localVersion
        let currentBuild = localBuild
        let destDir = updatesDirectory

        do {
            let result = try await checker.checkAndDownloadIfNeeded(
                manifestURL: cfg.manifestURL,
                localVersion: currentVersion,
                localBuild: currentBuild,
                autoDownload: cfg.autoDownloadUpdate || interactive,
                destinationDir: destDir
            )

            switch result {
            case .upToDate:
                settingsStore.update { s in
                    s.updateConfig.lastCheckedAt = Date()
                    s.updateConfig.lastKnownRemoteVersion = currentVersion
                }
                onStatusChanged?()
                let msg = "✅ Установлена актуальная версия \(currentVersion) (сборка \(currentBuild))."
                if interactive {
                    showUpToDateAlert(message: msg)
                }
                return msg

            case let .updateAvailable(manifest, downloadedURL):
                settingsStore.update { s in
                    s.updateConfig.lastCheckedAt = Date()
                    s.updateConfig.lastKnownRemoteVersion = manifest.version
                    if let downloadedURL {
                        s.updateConfig.lastDownloadedFilePath = downloadedURL.path
                    }
                }
                onStatusChanged?()

                let dateText = UpdateChecker.formatReleaseDate(manifest.releaseDate)
                let msg = "🆕 Доступна версия \(manifest.version) (от \(dateText))."
                showUpdateAvailableAlert(manifest: manifest, downloadedURL: downloadedURL)
                return msg
            }
        } catch {
            let msg = "⚠️ Ошибка проверки обновлений: \(error.localizedDescription)"
            if interactive {
                showErrorAlert(message: msg)
            }
            return msg
        }
    }

    func openDownloadedInstallerIfExists() -> Bool {
        guard let path = settingsStore.current.updateConfig.lastDownloadedFilePath,
              FileManager.default.fileExists(atPath: path) else {
            return false
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
        return true
    }

    private func showUpToDateAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "Обновления NewPunto"
        alert.informativeText = "\(message)\nДата выхода текущей сборки: \(formattedReleaseDate)."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "ОК")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showUpdateAvailableAlert(manifest: ReleaseManifest, downloadedURL: URL?) {
        let alert = NSAlert()
        alert.messageText = "Доступна новая версия NewPunto \(manifest.version)"
        let dateText = UpdateChecker.formatReleaseDate(manifest.releaseDate)
        var info = "Вышла: \(dateText) (сборка \(manifest.build)).\nУ вас установлена: \(localVersion) (от \(formattedReleaseDate))."
        if let notes = manifest.notes, !notes.isEmpty {
            info += "\n\nИзменения:\n\(notes)"
        }
        if let downloadedURL {
            info += "\n\nФайл обновления скачан:\n\(downloadedURL.lastPathComponent)"
        }
        alert.informativeText = info
        alert.alertStyle = .informational

        if let downloadedURL {
            alert.addButton(withTitle: "Установить сейчас")
            alert.addButton(withTitle: "Показать в Finder")
            alert.addButton(withTitle: "Позже")
            NSApp.activate(ignoringOtherApps: true)
            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(downloadedURL)
            } else if response == .alertSecondButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([downloadedURL])
            }
        } else {
            alert.addButton(withTitle: "Открыть ссылку")
            alert.addButton(withTitle: "Позже")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: manifest.pkgURL ?? manifest.dmgURL) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func showErrorAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "Не удалось проверить обновления"
        alert.informativeText = "\(message)\n\nПроверьте URL манифеста во вкладке «Обновления» и подключение к сети."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "ОК")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
