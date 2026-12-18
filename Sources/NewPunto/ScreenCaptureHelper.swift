import AppKit
import ImageIO
import PuntoCore
import ScreenCaptureKit
import UniformTypeIdentifiers

enum ClipboardMaterialReader {
    static func encodePNG(_ input: CGImage) throws -> Data {
        let source: CGImage
        let side = max(input.width, input.height)
        if side > 3600 {
            let factor = 3600.0 / Double(side)
            let w = max(1, Int(Double(input.width) * factor))
            let h = max(1, Int(Double(input.height) * factor))
            guard let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw TranslationError.badImage
            }
            ctx.interpolationQuality = .high
            ctx.draw(input, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let output = ctx.makeImage() else { throw TranslationError.badImage }
            source = output
        } else {
            source = input
        }

        let buffer = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil) else {
            throw TranslationError.badImage
        }
        CGImageDestinationAddImage(encoder, source, nil)
        guard CGImageDestinationFinalize(encoder) else { throw TranslationError.badImage }
        return buffer as Data
    }

    static func encodeFromFileData(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw TranslationError.badImage
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 3600,
            kCGImageSourceCreateThumbnailWithTransform: true
        ] as CFDictionary
        guard let img = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw TranslationError.badImage
        }
        return try encodePNG(img)
    }

    /// Reads selected text via Accessibility FIRST, then via async modifier-safe Cmd+C
    /// (for Chrome/Electron/Antigravity) without overwriting the user's clipboard,
    /// and finally falls back to existing clipboard text or image.
    @MainActor
    static func readSelectedOrClipboard() async throws -> (material: TranslationMaterial, cameFromSelection: Bool) {
        if let selected = AccessibilityHelper.readSelectedTextViaAX(),
           !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (.text(selected), true)
        }

        if let copiedSelection = await AccessibilityHelper.readSelectedTextViaClipboardAsync(),
           !copiedSelection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (.text(copiedSelection), true)
        }

        let board = NSPasteboard.general
        let types = Set(board.types?.map(\.rawValue) ?? [])
        let concealed: Set<String> = [
            "org.nspasteboard.ConcealedType",
            "com.agilebits.onepassword"
        ]
        if !types.isDisjoint(with: concealed) {
            throw TranslationError.confidential
        }
        if types.contains(NSPasteboard.PasteboardType.fileURL.rawValue) &&
           !types.contains(NSPasteboard.PasteboardType.string.rawValue) {
            throw TranslationError.clipboard
        }

        if let text = board.string(forType: .string)
            ?? board.string(forType: NSPasteboard.PasteboardType("public.utf8-plain-text")),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (.text(text), false)
        }

        // If Accessibility isn't granted, reading selected text via AX/Cmd+C was skipped;
        // don't silently grab a stale clipboard screenshot instead of telling the user.
        if !AccessibilityHelper.isTrusted(prompt: false) {
            throw TranslationError.accessibility
        }

        for type in [NSPasteboard.PasteboardType.png, .tiff, NSPasteboard.PasteboardType("public.jpeg")] {
            if let bytes = board.data(forType: type) {
                return (.picture(try encodeFromFileData(bytes)), false)
            }
        }
        throw TranslationError.clipboard
    }

    /// Fallback interactive area capture using macOS's built-in `/usr/sbin/screencapture -i -x`.
    /// Works even when Screen Recording permission hasn't been granted to NewPunto itself.
    static func captureInteractiveWithSystemTool() async throws -> Data? {
        try await Task.detached(priority: .userInitiated) {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("newpunto_cap_\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: tmp) }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-i", "-x", tmp.path]
            try proc.run()
            proc.waitUntilExit()

            // If user pressed Esc to cancel, file does not exist
            guard FileManager.default.fileExists(atPath: tmp.path),
                  let rawData = try? Data(contentsOf: tmp),
                  !rawData.isEmpty else {
                return nil
            }
            return try ClipboardMaterialReader.encodeFromFileData(rawData)
        }.value
    }
}

@MainActor
private final class ShadePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var cancelSelection: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 53 {
            cancelSelection?()
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
private final class ShadeView: NSView {
    var chosen: ((NSRect?) -> Void)?
    var start: NSPoint?
    var area: NSRect?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        area = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let p = event.locationInWindow
        area = NSRect(
            x: min(start.x, p.x),
            y: min(start.y, p.y),
            width: abs(p.x - start.x),
            height: abs(p.y - start.y)
        ).integral.intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard let area, area.width >= 5, area.height >= 5, let window else {
            chosen?(nil)
            return
        }
        chosen?(window.convertToScreen(area))
    }

    override func rightMouseDown(with event: NSEvent) { chosen?(nil) }
    override func cancelOperation(_ sender: Any?) { chosen?(nil) }

    override func draw(_ dirtyRect: NSRect) {
        let shade = NSBezierPath(rect: bounds)
        shade.windingRule = .evenOdd
        if let area { shade.append(NSBezierPath(rect: area)) }
        NSColor.black.withAlphaComponent(0.28).setFill()
        shade.fill()

        if let area {
            NSColor.white.setStroke()
            let edge = NSBezierPath(rect: area.insetBy(dx: -1, dy: -1))
            edge.lineWidth = 1.5
            edge.stroke()
        } else if start == nil {
            let tip = NSAttributedString(
                string: "Выделите область экрана для OCR и перевода  ·  Esc — отмена",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 14, weight: .medium),
                    .foregroundColor: NSColor.white
                ]
            )
            let size = tip.size()
            let badge = NSRect(
                x: bounds.midX - size.width / 2 - 18,
                y: bounds.maxY - 106,
                width: size.width + 36,
                height: size.height + 22
            )
            NSColor.black.withAlphaComponent(0.76).setFill()
            NSBezierPath(roundedRect: badge, xRadius: 14, yRadius: 14).fill()
            tip.draw(at: NSPoint(x: badge.minX + 18, y: badge.minY + 11))
        }
    }
}

@MainActor
final class RegionCaptureSelector {
    private var panels: [ShadePanel] = []
    private var response: ((NSRect?) -> Void)?

    var active: Bool { !panels.isEmpty }

    func choose(_ completion: @escaping (NSRect?) -> Void) {
        guard !active else { return }
        response = completion
        let point = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let window = ShadePanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            window.setFrame(screen.frame, display: false)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.level = .screenSaver
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]

            let shade = ShadeView(frame: NSRect(origin: .zero, size: screen.frame.size))
            shade.chosen = { [weak self] rect in self?.finish(rect) }
            window.cancelSelection = { [weak self] in self?.finish(nil) }
            window.contentView = shade

            panels.append(window)
            window.orderFrontRegardless()
            if screen.frame.contains(point) {
                window.makeKey()
                window.makeFirstResponder(shade)
            }
        }
        if panels.isEmpty { finish(nil) }
    }

    func finish(_ rect: NSRect?) {
        for window in panels { window.orderOut(nil) }
        panels.removeAll()
        let done = response
        response = nil
        done?(rect)
    }

    static func capture(_ rect: NSRect) async throws -> Data {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
        try await Task.sleep(nanoseconds: 140_000_000)
        if #available(macOS 15.2, *) {
            let raw = try await SCScreenshotManager.captureImage(in: frame)
            try Task.checkCancellation()
            return try await Task.detached(priority: .userInitiated) {
                try ClipboardMaterialReader.encodePNG(raw)
            }.value
        } else {
            return try await captureWithScreencaptureTool(frame)
        }
    }

    private static func captureWithScreencaptureTool(_ frame: CGRect) async throws -> Data {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("newpunto_cap_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        proc.arguments = ["-x", "-R", "\(Int(frame.origin.x)),\(Int(frame.origin.y)),\(Int(frame.width)),\(Int(frame.height))", tmp.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0, let data = try? Data(contentsOf: tmp), !data.isEmpty else {
            throw TranslationError.cannotCapture
        }
        return try ClipboardMaterialReader.encodeFromFileData(data)
    }
}
