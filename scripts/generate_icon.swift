import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetPath = CommandLine.arguments[1]
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let bounds = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.08
    let tileRect = bounds.insetBy(dx: inset, dy: inset)
    let radius = tileRect.width * 0.225

    // Drop shadow
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.02)
    shadow.shadowBlurRadius = s * 0.04
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.set()

    let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: radius, yRadius: radius)
    NSColor.clear.setFill()
    tilePath.fill()

    // Gradient background
    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()
    let gradient = NSGradient(
        colors: [
            NSColor(calibratedRed: 0.11, green: 0.36, blue: 0.92, alpha: 1.0),
            NSColor(calibratedRed: 0.24, green: 0.16, blue: 0.72, alpha: 1.0)
        ]
    )!
    gradient.draw(in: tileRect, angle: -45)

    // Subtle top highlight
    let highlightRect = NSRect(x: tileRect.minX, y: tileRect.midY, width: tileRect.width, height: tileRect.height * 0.5)
    let highlight = NSGradient(
        colors: [
            NSColor.white.withAlphaComponent(0.16),
            NSColor.white.withAlphaComponent(0.0)
        ]
    )!
    highlight.draw(in: highlightRect, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Inner border
    NSColor.white.withAlphaComponent(0.22).setStroke()
    tilePath.lineWidth = max(1.0, s * 0.012)
    tilePath.stroke()

    // Two overlapping keycap badges: "RU" and "EN" with switch arrows
    let cardW = tileRect.width * 0.44
    let cardH = tileRect.height * 0.34
    let cardRadius = cardW * 0.22

    // Top-left card ("RU")
    let ruRect = NSRect(
        x: tileRect.minX + tileRect.width * 0.12,
        y: tileRect.maxY - tileRect.height * 0.15 - cardH,
        width: cardW,
        height: cardH
    )
    let ruPath = NSBezierPath(roundedRect: ruRect, xRadius: cardRadius, yRadius: cardRadius)
    NSColor.white.withAlphaComponent(0.95).setFill()
    ruPath.fill()

    // Bottom-right card ("EN")
    let enRect = NSRect(
        x: tileRect.maxX - tileRect.width * 0.12 - cardW,
        y: tileRect.minY + tileRect.height * 0.15,
        width: cardW,
        height: cardH
    )
    let enPath = NSBezierPath(roundedRect: enRect, xRadius: cardRadius, yRadius: cardRadius)
    NSColor(calibratedRed: 0.94, green: 0.97, blue: 1.0, alpha: 0.95).setFill()
    enPath.fill()

    let fontSize = tileRect.width * 0.175
    let ruAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .heavy),
        .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.31, blue: 0.85, alpha: 1.0)
    ]
    let enAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .heavy),
        .foregroundColor: NSColor(calibratedRed: 0.22, green: 0.17, blue: 0.70, alpha: 1.0)
    ]

    func drawCentered(_ text: String, in rect: NSRect, attrs: [NSAttributedString.Key: Any]) {
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let sz = attrStr.size()
        let pt = NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2)
        attrStr.draw(at: pt)
    }

    drawCentered("RU", in: ruRect, attrs: ruAttrs)
    drawCentered("EN", in: enRect, attrs: enAttrs)

    // Center switch pill "⇄"
    let pillSize = tileRect.width * 0.24
    let pillRect = NSRect(
        x: tileRect.midX - pillSize / 2,
        y: tileRect.midY - pillSize / 2,
        width: pillSize,
        height: pillSize
    )
    let pillPath = NSBezierPath(ovalIn: pillRect)
    NSColor(calibratedRed: 0.10, green: 0.80, blue: 0.68, alpha: 1.0).setFill()
    pillPath.fill()
    NSColor.white.setStroke()
    pillPath.lineWidth = max(1.0, s * 0.016)
    pillPath.stroke()

    let arrowAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: tileRect.width * 0.15, weight: .bold),
        .foregroundColor: NSColor.white
    ]
    drawCentered("⇄", in: pillRect, attrs: arrowAttrs)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in specs {
    guard let data = renderIcon(size: px) else {
        fputs("Failed to render \(px)px icon\n", stderr)
        exit(1)
    }
    let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
    try data.write(to: outURL)
}
print("Generated iconset at \(iconsetPath)")
