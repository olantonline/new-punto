import AppKit
import Carbon
import Foundation
import PuntoCore
import ScreenCaptureKit

@MainActor
private final class TranslatorFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var onEscape: (() -> Void)?
    var onReturn: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 {
                onEscape?()
                return
            }
            if (event.keyCode == 36 || event.keyCode == 76) && !event.isARepeat {
                onReturn?()
                return
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class TranslatorPopupController: NSObject, NSWindowDelegate {
    private var panel: TranslatorFloatingPanel?
    private let settingsStore: SettingsStore
    private let client = TranslationClient()
    private let regionSelector = RegionCaptureSelector()
    private let onOpenSettingsTab: (String) -> Void
    private let onOpenHelp: () -> Void

    private var activeTask: Task<Void, Never>?
    private var copyFeedbackTask: Task<Void, Never>?
    private var currentMaterial: TranslationMaterial?
    private var currentSourceCode: String?
    private var requestedTarget: TranslationDestination = .auto
    private var resolvedTarget: TranslationDestination = .ru
    private var currentStyle: TranslationStyle = .normal
    private var cameFromSelection = false
    private var isExampleMode = false
    private var latestOutput = ""
    private var generation = UUID()

    // UI elements
    private var headerTitleLabel: NSTextField!
    private var spinner: NSProgressIndicator!
    private var originalScrollView: NSScrollView!
    private var originalTextView: NSTextView!
    private var imagePreview: NSImageView!
    private var outputScrollView: NSScrollView!
    private var outputTextView: NSTextView!
    private var targetPopup: NSPopUpButton!
    private var stylePopup: NSPopUpButton!
    private var replaceButton: NSButton!
    private var copyButton: NSButton!
    private var errorActionButton: NSButton!
    private var statusLabel: NSTextField!

    private var currentError: TranslationError?
    private var isCapturingInteractive = false
    private var lastInvokeMaterialCameFromCapture = false

    init(
        settingsStore: SettingsStore,
        onOpenSettingsTab: @escaping (String) -> Void,
        onOpenHelp: @escaping () -> Void
    ) {
        self.settingsStore = settingsStore
        self.onOpenSettingsTab = onOpenSettingsTab
        self.onOpenHelp = onOpenHelp
        super.init()
    }

    func invoke(command: TranslationCommand) {
        guard !regionSelector.active, !isCapturingInteractive else { return }
        let tConfig = settingsStore.current.translationConfig
        guard tConfig.isEnabled else { return }

        let mousePoint = NSEvent.mouseLocation

        if command == .capture {
            hidePanel()
            if CGPreflightScreenCaptureAccess() {
                regionSelector.choose { [weak self] rect in
                    guard let self, let rect else { return }
                    let cursor = NSEvent.mouseLocation
                    self.activeTask?.cancel()
                    self.activeTask = Task { @MainActor [weak self] in
                        guard let self else { return }
                        do {
                            let png = try await RegionCaptureSelector.capture(rect)
                            try Task.checkCancellation()
                            self.lastInvokeMaterialCameFromCapture = true
                            self.present(
                                material: .picture(png),
                                destination: tConfig.target,
                                cameFromSelection: false,
                                near: cursor
                            )
                        } catch {
                            if Task.isCancelled { return }
                            self.prepareAndShowError(.cannotCapture, near: cursor)
                        }
                    }
                }
            } else {
                // Seamless fallback to macOS native `/usr/sbin/screencapture -i -x`
                // so area capture works immediately even without Screen Recording TCC grant.
                isCapturingInteractive = true
                activeTask?.cancel()
                activeTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    defer { self.isCapturingInteractive = false }
                    do {
                        guard let png = try await ClipboardMaterialReader.captureInteractiveWithSystemTool() else {
                            return // User cancelled with Esc
                        }
                        try Task.checkCancellation()
                        self.lastInvokeMaterialCameFromCapture = true
                        self.present(
                            material: .picture(png),
                            destination: tConfig.target,
                            cameFromSelection: false,
                            near: NSEvent.mouseLocation
                        )
                    } catch {
                        if Task.isCancelled { return }
                        self.prepareAndShowError(.cannotCapture, near: NSEvent.mouseLocation)
                    }
                }
            }
            return
        }

        let target: TranslationDestination
        switch command {
        case .russian: target = .ru
        case .english: target = .en
        case .translate, .capture: target = tConfig.target
        }

        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let captured = try await ClipboardMaterialReader.readSelectedOrClipboard()
                try Task.checkCancellation()
                if case .text(let value) = captured.material {
                    let apiKey = KeychainHelper.loadAPIKey(account: settingsStore.current.aiConfig.provider.rawValue)
                    try TranslationClient.validateOutgoingText(value, apiKey: apiKey)
                }
                self.lastInvokeMaterialCameFromCapture = false
                self.present(
                    material: captured.material,
                    destination: target,
                    cameFromSelection: captured.cameFromSelection,
                    near: mousePoint
                )
            } catch {
                if Task.isCancelled { return }
                self.prepareAndShowError(TranslationError.from(error), near: mousePoint)
            }
        }
    }

    func translateDirectText(_ text: String, near point: NSPoint? = nil) {
        let tConfig = settingsStore.current.translationConfig
        let apiKey = KeychainHelper.loadAPIKey(account: settingsStore.current.aiConfig.provider.rawValue)
        do {
            try TranslationClient.validateOutgoingText(text, apiKey: apiKey)
            present(
                material: .text(text),
                destination: tConfig.target,
                cameFromSelection: true,
                near: point ?? NSEvent.mouseLocation
            )
        } catch {
            prepareAndShowError(TranslationError.from(error), near: point ?? NSEvent.mouseLocation)
        }
    }

    func showExample() {
        let tConfig = settingsStore.current.translationConfig
        isExampleMode = true
        currentMaterial = .text("Does the quoted price include delivery to Moscow?")
        currentSourceCode = "en"
        requestedTarget = .ru
        resolvedTarget = .ru
        currentStyle = tConfig.style
        cameFromSelection = false
        currentError = nil

        ensurePanel()
        setOriginalText("Does the quoted price include delivery to Moscow?")
        originalScrollView.isHidden = false
        imagePreview.isHidden = true
        headerTitleLabel.stringValue = "Английский · Пример перевода"
        latestOutput = sampleTranslation(style: currentStyle)
        setFormattedOutput(latestOutput)
        syncControlsState()
        showPanel(near: NSEvent.mouseLocation)
    }

    private func sampleTranslation(style: TranslationStyle) -> String {
        switch style {
        case .normal: return "Входит ли доставка в Москву в указанную цену?"
        case .business: return "Уточните, пожалуйста, входит ли стоимость доставки в Москву в ваше предложение."
        case .informal: return "Подскажите, доставка в Москву уже включена в цену?"
        case .literal: return "Включает ли указанная цена доставку до Москвы?"
        }
    }

    private func present(
        material: TranslationMaterial,
        destination: TranslationDestination,
        cameFromSelection: Bool,
        near point: NSPoint
    ) {
        let tConfig = settingsStore.current.translationConfig
        isExampleMode = false
        currentMaterial = material
        self.cameFromSelection = cameFromSelection
        requestedTarget = destination
        currentStyle = tConfig.style
        currentSourceCode = material.detectedLanguage
        resolvedTarget = destination.resolved(for: currentSourceCode, fromRussian: tConfig.fromRussian)
        currentError = nil
        latestOutput = ""

        ensurePanel()
        switch material {
        case .text(let txt):
            setOriginalText(txt)
            originalScrollView.isHidden = false
            imagePreview.isHidden = true
            headerTitleLabel.stringValue = "\(TranslationDestination.languageName(currentSourceCode))\(cameFromSelection ? " (выделение)" : "")"
        case .picture(let png):
            imagePreview.image = NSImage(data: png)
            imagePreview.isHidden = false
            originalScrollView.isHidden = true
            headerTitleLabel.stringValue = lastInvokeMaterialCameFromCapture ? "Снимок экрана (OCR)" : "Изображение из буфера (OCR)"
        }

        setFormattedOutput("")
        showPanel(near: point)
        runTranslation()
    }

    private func prepareAndShowError(_ error: TranslationError, near point: NSPoint) {
        ensurePanel()
        activeTask?.cancel()
        currentMaterial = nil
        isExampleMode = false
        cameFromSelection = false
        currentError = error
        latestOutput = ""
        originalScrollView.isHidden = true
        imagePreview.isHidden = true
        headerTitleLabel.stringValue = "Переводчик NewPunto"
        setPlainOutput(error.errorDescription ?? "Ошибка")
        spinner.stopAnimation(nil)
        syncControlsState()
        showPanel(near: point)
    }

    private func runTranslation() {
        guard let material = currentMaterial else { return }
        if isExampleMode {
            latestOutput = sampleTranslation(style: currentStyle)
            setFormattedOutput(latestOutput)
            syncControlsState()
            return
        }

        activeTask?.cancel()
        generation = UUID()
        let currentGen = generation
        currentError = nil
        latestOutput = ""
        setFormattedOutput("")
        spinner.startAnimation(nil)
        statusLabel.stringValue = "Перевожу через \(settingsStore.current.aiConfig.provider.displayTitle)…"
        syncControlsState()

        let settings = settingsStore.current
        let aiCfg = settings.aiConfig
        let apiKey = KeychainHelper.loadAPIKey(account: aiCfg.provider.rawValue)
        let reqTarget = requestedTarget
        let fromRu = settings.translationConfig.fromRussian
        let style = currentStyle
        let sourceHint = currentSourceCode

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.client.translate(
                    material,
                    source: sourceHint,
                    target: reqTarget,
                    fromRussian: fromRu,
                    style: style,
                    aiConfig: aiCfg,
                    apiKey: apiKey
                ) { [weak self] partial in
                    guard let self, self.generation == currentGen else { return }
                    self.applyOutput(partial, isFinal: false)
                }

                guard self.generation == currentGen else { return }
                self.spinner.stopAnimation(nil)
                if let ocrText = result.extractedOCRText, !ocrText.isEmpty {
                    self.setOriginalText(ocrText)
                    self.originalScrollView.isHidden = false
                }
                self.applyOutput(result.output, isFinal: true)
                self.statusLabel.stringValue = "Готово (\(aiCfg.modelName))"
            } catch {
                guard self.generation == currentGen && !Task.isCancelled else { return }
                self.spinner.stopAnimation(nil)
                let tErr = TranslationError.from(error)
                self.currentError = tErr
                if self.latestOutput.isEmpty {
                    self.setPlainOutput(tErr.errorDescription ?? "Ошибка")
                }
                self.statusLabel.stringValue = tErr.errorDescription ?? ""
                self.syncControlsState()
            }
        }
    }

    private func applyOutput(_ output: TranslationOutput, isFinal: Bool) {
        if let src = output.source {
            currentSourceCode = src
            if case .picture = currentMaterial {
                headerTitleLabel.stringValue = "Снимок · \(TranslationDestination.languageName(src))"
            } else {
                headerTitleLabel.stringValue = "\(TranslationDestination.languageName(src))\(cameFromSelection ? " (выделение)" : "")"
            }
        }
        resolvedTarget = output.target
        latestOutput = output.text
        setFormattedOutput(output.text)
        if isFinal {
            syncControlsState()
        }
    }

    private func ensurePanel() {
        if panel != nil { return }

        let p = TranslatorFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        p.title = "NewPunto — Переводчик"
        p.minSize = NSSize(width: 480, height: 380)
        p.isFloatingPanel = true
        p.level = .floating
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.onEscape = { [weak self] in self?.hidePanel() }
        p.onReturn = { [weak self] in
            guard let self else { return }
            if !self.latestOutput.isEmpty && self.currentError == nil {
                self.copyOutput()
            } else if self.currentError != nil {
                self.handleErrorAction()
            }
        }

        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        p.contentView = root

        headerTitleLabel = NSTextField(labelWithString: "Переводчик")
        headerTitleLabel.font = NSFont.boldSystemFont(ofSize: 13)

        spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        let helpBtn = NSButton(title: "?", target: self, action: #selector(openHelpPressed))
        helpBtn.bezelStyle = .circular
        helpBtn.controlSize = .small
        helpBtn.toolTip = "Инструкция и ИИ-ассистент"

        let settingsBtn = NSButton(title: "⚙︎", target: self, action: #selector(openSettingsPressed))
        settingsBtn.bezelStyle = .rounded
        settingsBtn.controlSize = .small
        settingsBtn.toolTip = "Настройки переводчика"

        let headerRow = NSStackView(views: [headerTitleLabel, spinner, NSView(), helpBtn, settingsBtn])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 6

        let (oScroll, oText) = makeScrollableTextView(editable: false, fontSize: 13, backgroundColor: NSColor.controlBackgroundColor)
        originalScrollView = oScroll
        originalTextView = oText

        imagePreview = NSImageView()
        imagePreview.imageScaling = .scaleProportionallyDown
        imagePreview.isHidden = true

        let (tScroll, tText) = makeScrollableTextView(
            editable: false,
            fontSize: CGFloat(settingsStore.current.translationConfig.fontSize),
            backgroundColor: NSColor.textBackgroundColor
        )
        outputScrollView = tScroll
        outputTextView = tText

        targetPopup = NSPopUpButton()
        for lang in TranslationDestination.languages {
            targetPopup.addItem(withTitle: lang.title)
        }
        targetPopup.target = self
        targetPopup.action = #selector(targetLanguageChanged)

        stylePopup = NSPopUpButton()
        for st in TranslationStyle.allCases {
            stylePopup.addItem(withTitle: st.title)
        }
        stylePopup.target = self
        stylePopup.action = #selector(styleChanged)

        replaceButton = NSButton(title: "Заменить", target: self, action: #selector(replaceSelection))
        replaceButton.controlSize = .regular

        copyButton = NSButton(title: "Скопировать ↩", target: self, action: #selector(copyOutput))
        copyButton.bezelStyle = .rounded
        copyButton.keyEquivalent = "\r"

        errorActionButton = NSButton(title: "Повторить", target: self, action: #selector(handleErrorAction))
        errorActionButton.bezelStyle = .rounded
        errorActionButton.isHidden = true

        let bottomRow = NSStackView(views: [targetPopup, stylePopup, NSView(), replaceButton, copyButton, errorActionButton])
        bottomRow.orientation = .horizontal
        bottomRow.alignment = .centerY
        bottomRow.spacing = 6

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        for v in [headerRow, originalScrollView!, imagePreview!, outputScrollView!, bottomRow, statusLabel!] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            headerRow.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            headerRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            headerRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            originalScrollView.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 8),
            originalScrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            originalScrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            originalScrollView.heightAnchor.constraint(equalToConstant: 112),

            imagePreview.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 8),
            imagePreview.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            imagePreview.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            imagePreview.heightAnchor.constraint(equalToConstant: 110),

            outputScrollView.topAnchor.constraint(equalTo: originalScrollView.bottomAnchor, constant: 8),
            outputScrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            outputScrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            outputScrollView.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -10),

            bottomRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            bottomRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            bottomRow.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -6),

            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            statusLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)
        ])

        self.panel = p
    }

    private func makeScrollableTextView(editable: Bool, fontSize: CGFloat, backgroundColor: NSColor) -> (NSScrollView, NSTextView) {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder

        let tv = (scroll.documentView as? NSTextView) ?? NSTextView()
        tv.isEditable = editable
        tv.isSelectable = true
        tv.isRichText = true
        tv.importsGraphics = false
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = true
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.lineFragmentPadding = 4
        tv.textContainerInset = NSSize(width: 14, height: 12)
        tv.font = NSFont.systemFont(ofSize: fontSize)
        tv.textColor = .labelColor
        tv.drawsBackground = true
        tv.backgroundColor = backgroundColor
        return (scroll, tv)
    }

    private func setOriginalText(_ text: String) {
        guard let storage = originalTextView?.textStorage else { return }
        let attr = makeArticleAttributedString(from: text, baseFontSize: 13, baseColor: .secondaryLabelColor)
        storage.setAttributedString(attr)
        originalTextView?.scrollToBeginningOfDocument(nil)
    }

    private func setFormattedOutput(_ text: String) {
        guard let tv = outputTextView, let storage = tv.textStorage else { return }
        let fontSize = CGFloat(settingsStore.current.translationConfig.fontSize)
        let savedOrigin = outputScrollView?.contentView.bounds.origin ?? .zero
        let attr = makeArticleAttributedString(from: text, baseFontSize: fontSize, baseColor: .labelColor)
        storage.setAttributedString(attr)
        if !text.isEmpty {
            outputScrollView?.contentView.scroll(to: savedOrigin)
            outputScrollView?.reflectScrolledClipView(outputScrollView.contentView)
        }
    }

    private func setPlainOutput(_ text: String) {
        guard let storage = outputTextView?.textStorage else { return }
        let fontSize = CGFloat(settingsStore.current.translationConfig.fontSize)
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        p.paragraphSpacing = 8
        let attr = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: p
        ])
        storage.setAttributedString(attr)
    }

    private func makeArticleAttributedString(from raw: String, baseFontSize: CGFloat, baseColor: NSColor) -> NSAttributedString {
        let blocks = ArticleDocumentParser.parse(raw)
        if blocks.isEmpty {
            return NSAttributedString(string: "")
        }

        let result = NSMutableAttributedString()
        let bodyFont = NSFont.systemFont(ofSize: baseFontSize)
        let boldFont = NSFont.boldSystemFont(ofSize: baseFontSize)
        let italicFont = NSFontManager.shared.convert(bodyFont, toHaveTrait: .italicFontMask)
        let monoFont = NSFont.monospacedSystemFont(ofSize: max(11, baseFontSize - 1), weight: .regular)

        func appendSpans(_ spans: [ArticleInlineSpan], font: NSFont, bold: NSFont, color: NSColor, paragraphStyle: NSParagraphStyle) {
            for span in spans {
                let attrs: [NSAttributedString.Key: Any]
                switch span {
                case .plain:
                    attrs = [.font: font, .foregroundColor: color, .paragraphStyle: paragraphStyle]
                case .bold:
                    attrs = [.font: bold, .foregroundColor: color, .paragraphStyle: paragraphStyle]
                case .italic:
                    attrs = [.font: italicFont, .foregroundColor: color, .paragraphStyle: paragraphStyle]
                case .code:
                    attrs = [
                        .font: monoFont,
                        .foregroundColor: color,
                        .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.25),
                        .paragraphStyle: paragraphStyle
                    ]
                }
                result.append(NSAttributedString(string: span.text, attributes: attrs))
            }
        }

        for (idx, block) in blocks.enumerated() {
            if idx > 0 {
                result.append(NSAttributedString(string: "\n"))
            }

            switch block {
            case .heading(let level, let spans):
                let delta: CGFloat = (level <= 1) ? 4 : (level == 2 ? 2.5 : 1.2)
                let hFont = NSFont.systemFont(ofSize: baseFontSize + delta, weight: .semibold)
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 3
                p.paragraphSpacingBefore = (idx == 0) ? 0 : 8
                p.paragraphSpacing = 6
                appendSpans(spans, font: hFont, bold: hFont, color: .labelColor, paragraphStyle: p)

            case .paragraph(let spans):
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 4.5
                p.paragraphSpacing = 10
                appendSpans(spans, font: bodyFont, bold: boldFont, color: baseColor, paragraphStyle: p)

            case .bulletItem(let spans):
                let nextIsList = (idx + 1 < blocks.count) && blocks[idx + 1].isListItem
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 4
                p.firstLineHeadIndent = 6
                p.headIndent = 20
                p.paragraphSpacing = nextIsList ? 4 : 10
                let bulletAttrs: [NSAttributedString.Key: Any] = [
                    .font: boldFont,
                    .foregroundColor: NSColor.controlAccentColor,
                    .paragraphStyle: p
                ]
                result.append(NSAttributedString(string: "•  ", attributes: bulletAttrs))
                appendSpans(spans, font: bodyFont, bold: boldFont, color: baseColor, paragraphStyle: p)

            case .numberedItem(let marker, let spans):
                let nextIsList = (idx + 1 < blocks.count) && blocks[idx + 1].isListItem
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 4
                p.firstLineHeadIndent = 4
                p.headIndent = 24
                p.paragraphSpacing = nextIsList ? 4 : 10
                let markerAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: baseFontSize, weight: .semibold),
                    .foregroundColor: baseColor,
                    .paragraphStyle: p
                ]
                result.append(NSAttributedString(string: "\(marker) ", attributes: markerAttrs))
                appendSpans(spans, font: bodyFont, bold: boldFont, color: baseColor, paragraphStyle: p)

            case .quote(let spans):
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 4
                p.firstLineHeadIndent = 14
                p.headIndent = 14
                p.paragraphSpacing = 10
                let barAttrs: [NSAttributedString.Key: Any] = [
                    .font: boldFont,
                    .foregroundColor: NSColor.controlAccentColor,
                    .paragraphStyle: p
                ]
                result.append(NSAttributedString(string: "▎ ", attributes: barAttrs))
                appendSpans(spans, font: italicFont, bold: boldFont, color: .secondaryLabelColor, paragraphStyle: p)

            case .codeBlock(let lines):
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 2.5
                p.firstLineHeadIndent = 10
                p.headIndent = 10
                p.paragraphSpacing = 10
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: monoFont,
                    .foregroundColor: baseColor,
                    .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.18),
                    .paragraphStyle: p
                ]
                result.append(NSAttributedString(string: lines.joined(separator: "\n"), attributes: attrs))
            }
        }

        return result
    }

    private func syncControlsState() {
        if currentError == nil && !latestOutput.isEmpty {
            setFormattedOutput(latestOutput)
        } else {
            let fontSize = CGFloat(settingsStore.current.translationConfig.fontSize)
            outputTextView?.font = NSFont.systemFont(ofSize: fontSize)
        }

        if let tIdx = TranslationDestination.languages.firstIndex(of: resolvedTarget) {
            targetPopup?.selectItem(at: tIdx)
        }
        if let sIdx = TranslationStyle.allCases.firstIndex(of: currentStyle) {
            stylePopup?.selectItem(at: sIdx)
        }

        let hasOutput = !latestOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasErr = (currentError != nil)
        copyButton?.isHidden = hasErr
        copyButton?.isEnabled = hasOutput && !hasErr
        replaceButton?.isHidden = hasErr || !cameFromSelection
        replaceButton?.isEnabled = hasOutput && !hasErr && cameFromSelection
        errorActionButton?.isHidden = !hasErr

        if let err = currentError {
            switch err {
            case .noKey, .invalidKey: errorActionButton?.title = "Открыть настройки ИИ"
            case .permission, .cannotCapture: errorActionButton?.title = "Настройки записи экрана"
            case .accessibility: errorActionButton?.title = "Открыть настройки прав"
            case .balance: errorActionButton?.title = "Открыть DeepSeek"
            default: errorActionButton?.title = (currentMaterial != nil) ? "Повторить" : "Закрыть"
            }
        }
    }

    private func showPanel(near point: NSPoint) {
        guard let panel else { return }
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            let size = panel.frame.size
            var x = point.x + 14
            if x + size.width > vf.maxX - 10 {
                x = point.x - size.width - 14
            }
            var y = point.y - size.height - 14
            if y < vf.minY + 10 {
                y = point.y + 14
            }
            x = max(vf.minX + 10, min(vf.maxX - size.width - 10, x))
            y = max(vf.minY + 10, min(vf.maxY - size.height - 10, y))
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            panel.center()
        }

        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate(ignoringOtherApps: true)
        syncControlsState()
    }

    func hidePanel() {
        activeTask?.cancel()
        copyFeedbackTask?.cancel()
        panel?.orderOut(nil)
    }

    @objc private func targetLanguageChanged() {
        let idx = targetPopup.indexOfSelectedItem
        guard idx >= 0 && idx < TranslationDestination.languages.count else { return }
        let chosen = TranslationDestination.languages[idx]
        guard chosen != resolvedTarget else { return }
        resolvedTarget = chosen
        requestedTarget = chosen
        runTranslation()
    }

    @objc private func styleChanged() {
        let idx = stylePopup.indexOfSelectedItem
        guard idx >= 0 && idx < TranslationStyle.allCases.count else { return }
        let chosen = TranslationStyle.allCases[idx]
        guard chosen != currentStyle else { return }
        currentStyle = chosen
        runTranslation()
    }

    @objc private func copyOutput() {
        guard !latestOutput.isEmpty, currentError == nil else { return }
        let cleanText = ArticleDocumentParser.cleanPlainText(from: latestOutput)
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(cleanText, forType: .string)

        let fontSize = CGFloat(settingsStore.current.translationConfig.fontSize)
        let attr = makeArticleAttributedString(from: latestOutput, baseFontSize: fontSize, baseColor: .labelColor)
        if let rtfData = try? attr.data(
            from: NSRange(location: 0, length: attr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        ) {
            board.setData(rtfData, forType: .rtf)
        }

        copyButton.title = "✓ Скопировано"
        statusLabel.stringValue = "Перевод скопирован в буфер обмена"

        copyFeedbackTask?.cancel()
        let shouldClose = settingsStore.current.translationConfig.closeOnCopy
        copyFeedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: shouldClose ? 350_000_000 : 1_300_000_000)
            guard !Task.isCancelled, let self else { return }
            self.copyButton?.title = "Скопировать ↩"
            if shouldClose {
                self.hidePanel()
            }
        }
    }

    @objc private func replaceSelection() {
        guard !latestOutput.isEmpty, currentError == nil else { return }
        let textToInsert = ArticleDocumentParser.cleanPlainText(from: latestOutput)
        hidePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            if textToInsert.count <= 40 {
                AccessibilityHelper.postUnicodeText(textToInsert)
            } else {
                let board = NSPasteboard.general
                let saved = board.string(forType: .string)
                board.clearContents()
                board.setString(textToInsert, forType: .string)
                AccessibilityHelper.postShortcut(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    if let saved {
                        board.clearContents()
                        board.setString(saved, forType: .string)
                    }
                }
            }
        }
    }

    @objc private func handleErrorAction() {
        guard let err = currentError else { return }
        switch err {
        case .noKey, .invalidKey:
            hidePanel()
            onOpenSettingsTab("ai")
        case .permission, .cannotCapture:
            hidePanel()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .accessibility:
            hidePanel()
            AccessibilityHelper.openAccessibilitySettings()
        case .balance:
            if let url = URL(string: "https://platform.deepseek.com/usage") {
                NSWorkspace.shared.open(url)
            }
        default:
            if currentMaterial != nil {
                runTranslation()
            } else {
                hidePanel()
            }
        }
    }

    @objc private func openSettingsPressed() {
        hidePanel()
        onOpenSettingsTab("translator")
    }

    @objc private func openHelpPressed() {
        hidePanel()
        onOpenHelp()
    }
}
