import AppKit
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_video.swift <output.mp4>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let outputURL = URL(fileURLWithPath: outputPath)
let fm = FileManager.default
try? fm.removeItem(at: outputURL)
try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let tempDir = fm.temporaryDirectory.appendingPathComponent("newpunto_video_\(UUID().uuidString)", isDirectory: true)
try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tempDir) }

struct SceneSpec {
    let id: Int
    let title: String
    let subtitle: String
    let displayCaption: String
    let spokenText: String
    let badgeText: String
    let accent: NSColor
}

let scenes: [SceneSpec] = [
    SceneSpec(
        id: 1,
        title: "Знакомство с NewPunto",
        subtitle: "Умный переключатель раскладки, переводчик и ИИ-помощник",
        displayCaption: "Здравствуйте! Это краткая видеоинструкция по NewPunto — умному переключателю раскладки, переводчику и ИИ-помощнику для macOS. Значок вверху справа показывает статус: [⇄] RU или EN — система работает.",
        spokenText: "Здравствуйте! Это краткая видеоинструкция по программе Нью Пунто — умному переключателю раскладки, переводчику и ИИ-помощнику для мак. После запуска значок программы появляется вверху экрана справа: квадрат со стрелками и буквами Эр У или И Эн показывает, что система активно работает.",
        badgeText: "Шаг 1 из 7 • Верхняя панель macOS",
        accent: NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.96, alpha: 1)
    ),
    SceneSpec(
        id: 2,
        title: "Универсальный доступ за 10 секунд",
        subtitle: "Однократная выдача прав для отслеживания ввода",
        displayCaption: "Чтобы программа исправляла текст, включите её в Системных настройках → Универсальный доступ. После обновления без сертификата Apple обновите права в Терминале командой tccutil reset Accessibility com.newpunto.app.",
        spokenText: "Чтобы программа могла исправлять текст, один раз включите её в Системных настройках, в разделе Универсальный доступ. Если после обновления значок остался с предупреждением, сбросьте старую запись одной командой в Терминале и перезапустите приложение.",
        badgeText: "Шаг 2 из 7 • Настройка прав",
        accent: NSColor(calibratedRed: 0.95, green: 0.56, blue: 0.12, alpha: 1)
    ),
    SceneSpec(
        id: 3,
        title: "Автопереключение и горячие клавиши",
        subtitle: "Мгновенное исправление раскладки без лишних усилий",
        displayCaption: "Пишите как обычно: после пробела «ghbdtn» превратится в «привет», а «руддщ» — в «hello». Нажмите Esc для отмены, ⌃⌥Space (или ⇧⇧) — для ручного исправления слова или выделения.",
        spokenText: "Пишите в любой программе как обычно. Если вы забыли сменить раскладку, после пробела программа сама исправит слово на нужном языке. Нажмите Эскейп для мгновенной отмены, или Контрол Опшн Пробел для ручного исправления слова и выделенного текста.",
        badgeText: "Шаг 3 из 7 • Автопереключение RU ↔ EN",
        accent: NSColor(calibratedRed: 0.10, green: 0.72, blue: 0.48, alpha: 1)
    ),
    SceneSpec(
        id: 4,
        title: "Дообучение голосом и правой кнопкой",
        subtitle: "Вайбкодинг-правки прямо из любого окна",
        displayCaption: "Если программа ошиблась, нажмите ⌥ Option + Правая кнопка мыши (или кликните правой кнопкой по [⇄] вверху) и надиктуйте голосом: «не переключай слово докер» — правило сохранится сразу.",
        spokenText: "Если программа ошиблась, нажмите Опшн плюс правая кнопка мыши в любом месте экрана, или кликните правой кнопкой по значку вверху. Надиктуйте голосом, например: не переключай слово докер — и правило сохранится сразу.",
        badgeText: "Шаг 4 из 7 • Голосовое обучение",
        accent: NSColor(calibratedRed: 0.88, green: 0.25, blue: 0.36, alpha: 1)
    ),
    SceneSpec(
        id: 5,
        title: "Подключение DeepSeek и обучение ИИ",
        subtitle: "Умный разбор спорных слов и пакетное дообучение",
        displayCaption: "Во вкладке «ИИ» выберите DeepSeek, Ollama, OpenAI или Gemini и сохраните API-ключ в связке ключей macOS. Нейросеть разбирает спорные слова и дообучает программу на истории исправлений.",
        spokenText: "В настройках во вкладке ИИ выберите ДипСик, Опен Эй Ай, Джемини или локальную Олламу и сохраните ваш ключ. Нейросеть поможет разбирать спорные слова по контексту, дообучаться на журнале и отвечать в чате помощника.",
        badgeText: "Шаг 5 из 7 • Нейросети и Keychain",
        accent: NSColor(calibratedRed: 0.48, green: 0.32, blue: 0.92, alpha: 1)
    ),
    SceneSpec(
        id: 6,
        title: "Переводчик текста и экрана (OCR)",
        subtitle: "42 языка, 4 стиля и мгновенный захват области экрана",
        displayCaption: "⌃⌥T — перевести выделенный текст (или буфер), ⌃⌥R / ⌃⌥E — на русский / английский, ⌃⌥S — выделить область экрана для локального распознавания (Apple Vision OCR) и мгновенного перевода.",
        spokenText: "Также в программу встроен быстрый переводчик на сорок два языка. Нажмите Контрол Опшн Ти для перевода выделенного текста, или Контрол Опшн Эс, чтобы выделить любую область экрана — программа распознает текст локально и сразу переведёт его.",
        badgeText: "Шаг 6 из 7 • Встроенный переводчик",
        accent: NSColor(calibratedRed: 0.08, green: 0.62, blue: 0.82, alpha: 1)
    ),
    SceneSpec(
        id: 7,
        title: "Ассистент и еженедельные обновления",
        subtitle: "Голосовой чат и автоматическое обновление из репозитория",
        displayCaption: "В меню всегда открыты эта инструкция и голосовой ИИ-ассистент. Раз в неделю NewPunto сам проверяет releases/latest.json на GitHub и скачивает свежую версию. Приятной работы!",
        spokenText: "В меню всегда открыта эта инструкция и голосовой ИИ-ассистент. Раз в неделю программа сама проверяет свежие релизы в репозитории и скачивает обновления. Приятной работы с Нью Пунто!",
        badgeText: "Шаг 7 из 7 • Готово к работе",
        accent: NSColor(calibratedRed: 0.16, green: 0.56, blue: 0.88, alpha: 1)
    )
]

// 1. Render Russian neural voiceover via macOS `Yelena Neural` (quality 2)
final class SynthDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var finished = false
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finished = true
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finished = true
    }
}

let neuralVoice =
    AVSpeechSynthesisVoice(identifier: "com.apple.ttsbundle.gryphon-neural_Yelena_ru-RU_premium")
    ?? AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }.sorted { $0.quality.rawValue > $1.quality.rawValue }.first
    ?? AVSpeechSynthesisVoice(language: "ru-RU")

print("Using Russian voice: \(neuralVoice?.name ?? "default") (\(neuralVoice?.identifier ?? "?")) quality=\(neuralVoice?.quality.rawValue ?? -1)")

struct RenderedAudio {
    let url: URL
    let duration: Double
    let scene: SceneSpec
}

var audioClips: [RenderedAudio] = []
for scene in scenes {
    let cafURL = tempDir.appendingPathComponent("scene_\(scene.id).caf")
    let m4aURL = tempDir.appendingPathComponent("scene_\(scene.id).m4a")

    let synth = AVSpeechSynthesizer()
    let del = SynthDelegate()
    synth.delegate = del

    let utt = AVSpeechUtterance(string: scene.spokenText)
    utt.voice = neuralVoice
    utt.rate = 0.51
    utt.pitchMultiplier = 1.0
    utt.volume = 1.0

    var outFile: AVAudioFile?
    synth.write(utt) { buffer in
        guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return }
        if outFile == nil {
            outFile = try? AVAudioFile(
                forWriting: cafURL,
                settings: pcm.format.settings,
                commonFormat: pcm.format.commonFormat,
                interleaved: pcm.format.isInterleaved
            )
        }
        try? outFile?.write(from: pcm)
    }

    let deadline = Date().addingTimeInterval(45.0)
    while !del.finished && Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    outFile = nil

    let convProc = Process()
    convProc.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
    convProc.arguments = ["-f", "m4af", "-d", "aac", "-b", "128000", cafURL.path, m4aURL.path]
    try convProc.run()
    convProc.waitUntilExit()
    guard convProc.terminationStatus == 0 else {
        fputs("afconvert failed for scene \(scene.id)\n", stderr)
        exit(1)
    }

    let asset = AVURLAsset(url: m4aURL)
    let dur = CMTimeGetSeconds(asset.duration)
    audioClips.append(RenderedAudio(url: m4aURL, duration: dur + 0.65, scene: scene))
    print("Scene \(scene.id) audio duration: \(String(format: "%.2f", dur))s")
}

// 2. Render video frames at 1280x720 @ 30fps using CoreGraphics + AppKit
let width = 1280
let height = 720
let fps: Int32 = 30
let videoOnlyURL = tempDir.appendingPathComponent("video_only.mp4")

let writer = try AVAssetWriter(outputURL: videoOnlyURL, fileType: .mp4)
let videoSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 2_400_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
    ]
]
let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
videoInput.expectsMediaDataInRealTime = false

let pixelAttrs: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
]
let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: videoInput,
    sourcePixelBufferAttributes: pixelAttrs
)
writer.add(videoInput)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

func drawRoundedCard(_ rect: NSRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 1.5) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    fill.setFill()
    path.fill()
    if let stroke {
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }
}

func drawText(_ text: String, at point: NSPoint, font: NSFont, color: NSColor) {
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    attr.draw(at: point)
}

func drawCenteredText(_ text: String, in rect: NSRect, font: NSFont, color: NSColor) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    let sz = attr.size()
    let pt = NSPoint(x: rect.minX + (rect.width - sz.width) / 2, y: rect.minY + (rect.height - sz.height) / 2)
    attr.draw(at: pt)
}

func drawWrappedText(_ text: String, in rect: NSRect, font: NSFont, color: NSColor) {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = 3
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    attr.draw(in: rect)
}

func drawSceneVisual(scene: SceneSpec, progress t: Double) {
    let w = CGFloat(width)
    let cardRect = NSRect(x: 72, y: 126, width: w - 144, height: 382)
    drawRoundedCard(
        cardRect,
        radius: 22,
        fill: NSColor(calibratedWhite: 0.13, alpha: 0.94),
        stroke: scene.accent.withAlphaComponent(0.55),
        lineWidth: 2
    )

    switch scene.id {
    case 1:
        let bar = NSRect(x: 110, y: 410, width: w - 220, height: 52)
        drawRoundedCard(bar, radius: 12, fill: NSColor(calibratedWhite: 0.22, alpha: 1), stroke: NSColor.white.withAlphaComponent(0.15))
        drawText("   Finder   Файл   Правка   Вид", at: NSPoint(x: 136, y: 426), font: .systemFont(ofSize: 16, weight: .medium), color: .white.withAlphaComponent(0.85))
        let pill = NSRect(x: w - 340, y: 418, width: 115, height: 36)
        let pulse = 0.85 + 0.15 * sin(t * .pi * 4)
        drawRoundedCard(pill, radius: 10, fill: scene.accent.withAlphaComponent(pulse), stroke: .white.withAlphaComponent(0.7))
        drawCenteredText("⇄  RU", in: pill, font: .monospacedSystemFont(ofSize: 17, weight: .bold), color: .white)
        drawText("14:55", at: NSPoint(x: w - 205, y: 426), font: .systemFont(ofSize: 16, weight: .semibold), color: .white.withAlphaComponent(0.85))

        let statuses: [(String, String, NSColor)] = [
            ("⇄  RU / EN", "Активно: автопереключение работает", NSColor(calibratedRed: 0.12, green: 0.72, blue: 0.45, alpha: 1)),
            ("⏸  RU / EN", "Пауза: переключение временно остановлено", NSColor(calibratedWhite: 0.45, alpha: 1)),
            ("⚠️  RU / EN", "Ожидает выдачи «Универсального доступа»", NSColor(calibratedRed: 0.92, green: 0.56, blue: 0.14, alpha: 1))
        ]
        for (idx, item) in statuses.enumerated() {
            let y = 325 - CGFloat(idx) * 76
            let row = NSRect(x: 130, y: y, width: w - 260, height: 58)
            drawRoundedCard(row, radius: 12, fill: NSColor(calibratedWhite: 0.18, alpha: 1), stroke: item.2.withAlphaComponent(0.6))
            let badge = NSRect(x: row.minX + 14, y: row.minY + 11, width: 135, height: 36)
            drawRoundedCard(badge, radius: 8, fill: item.2.withAlphaComponent(0.24), stroke: item.2)
            drawCenteredText(item.0, in: badge, font: .monospacedSystemFont(ofSize: 16, weight: .bold), color: .white)
            drawText(item.1, at: NSPoint(x: badge.maxX + 24, y: row.minY + 18), font: .systemFont(ofSize: 18, weight: .medium), color: .white)
        }

    case 2:
        let granted = t > 0.45
        let box = NSRect(x: 140, y: 270, width: w - 280, height: 180)
        drawRoundedCard(box, radius: 16, fill: NSColor(calibratedWhite: 0.18, alpha: 1), stroke: NSColor.white.withAlphaComponent(0.14))
        drawText("Системные настройки → Конфиденциальность → Универсальный доступ", at: NSPoint(x: 170, y: 412), font: .systemFont(ofSize: 17, weight: .semibold), color: .white.withAlphaComponent(0.75))

        let row = NSRect(x: 170, y: 315, width: w - 340, height: 68)
        drawRoundedCard(row, radius: 12, fill: NSColor(calibratedWhite: 0.23, alpha: 1))
        drawText("RU⇄EN   NewPunto.app", at: NSPoint(x: 196, y: 338), font: .systemFont(ofSize: 20, weight: .bold), color: .white)

        let toggleRect = NSRect(x: row.maxX - 96, y: row.minY + 17, width: 70, height: 34)
        let toggleColor = granted ? NSColor(calibratedRed: 0.15, green: 0.78, blue: 0.44, alpha: 1) : NSColor(calibratedWhite: 0.42, alpha: 1)
        drawRoundedCard(toggleRect, radius: 17, fill: toggleColor)
        let knobX = granted ? toggleRect.maxX - 31 : toggleRect.minX + 3
        drawRoundedCard(NSRect(x: knobX, y: toggleRect.minY + 3, width: 28, height: 28), radius: 14, fill: .white)

        let cmdBox = NSRect(x: 140, y: 155, width: w - 280, height: 82)
        drawRoundedCard(cmdBox, radius: 14, fill: NSColor(calibratedWhite: 0.08, alpha: 1), stroke: scene.accent.withAlphaComponent(0.6))
        drawText("Сброс устаревшей подписи после обновления через Терминал:", at: NSPoint(x: 165, y: 206), font: .systemFont(ofSize: 14, weight: .medium), color: .white.withAlphaComponent(0.7))
        drawText("tccutil reset Accessibility com.newpunto.app", at: NSPoint(x: 165, y: 173), font: .monospacedSystemFont(ofSize: 17, weight: .semibold), color: NSColor(calibratedRed: 0.45, green: 0.92, blue: 0.65, alpha: 1))

    case 3:
        let editor = NSRect(x: 130, y: 230, width: w - 260, height: 235)
        drawRoundedCard(editor, radius: 16, fill: NSColor(calibratedWhite: 0.17, alpha: 1), stroke: NSColor.white.withAlphaComponent(0.14))
        drawText("Любое окно macOS (Заметки, Telegram, Браузер, Word…)", at: NSPoint(x: 160, y: 428), font: .systemFont(ofSize: 15, weight: .medium), color: .white.withAlphaComponent(0.65))

        let line1Text: String
        let line1Color: NSColor
        if t < 0.28 {
            let count = max(1, Int((t / 0.28) * 6.0))
            line1Text = String("ghbdtn".prefix(count)) + " |"
            line1Color = NSColor(calibratedRed: 0.98, green: 0.52, blue: 0.42, alpha: 1)
        } else {
            line1Text = "ghbdtn  →  привет ✓"
            line1Color = NSColor(calibratedRed: 0.35, green: 0.92, blue: 0.60, alpha: 1)
        }
        drawText(line1Text, at: NSPoint(x: 170, y: 350), font: .monospacedSystemFont(ofSize: 32, weight: .bold), color: line1Color)

        if t > 0.42 {
            let line2Text: String
            let line2Color: NSColor
            if t < 0.68 {
                let count = max(1, Int(((t - 0.42) / 0.26) * 5.0))
                line2Text = String("руддщ".prefix(count)) + " |"
                line2Color = NSColor(calibratedRed: 0.98, green: 0.52, blue: 0.42, alpha: 1)
            } else {
                line2Text = "руддщ  →  hello ✓"
                line2Color = NSColor(calibratedRed: 0.35, green: 0.92, blue: 0.60, alpha: 1)
            }
            drawText(line2Text, at: NSPoint(x: 170, y: 278), font: .monospacedSystemFont(ofSize: 32, weight: .bold), color: line2Color)
        }

        let chips = ["⌃⌥Space — исправить вручную", "Esc — отмена + в исключения", "⇧⇧ — двойной Shift"]
        for (i, label) in chips.enumerated() {
            let chip = NSRect(x: 130 + CGFloat(i) * 345, y: 152, width: 325, height: 50)
            drawRoundedCard(chip, radius: 12, fill: scene.accent.withAlphaComponent(0.22), stroke: scene.accent)
            drawCenteredText(label, in: chip, font: .systemFont(ofSize: 15, weight: .semibold), color: .white)
        }

    case 4:
        let hud = NSRect(x: 160, y: 160, width: w - 320, height: 310)
        drawRoundedCard(hud, radius: 18, fill: NSColor(calibratedWhite: 0.18, alpha: 1), stroke: scene.accent)
        drawText("⌥ Option + Правая кнопка мыши  (или правый клик по [⇄] вверху)", at: NSPoint(x: 190, y: 428), font: .systemFont(ofSize: 16, weight: .semibold), color: .white.withAlphaComponent(0.85))

        let waveBox = NSRect(x: 190, y: 310, width: w - 380, height: 88)
        drawRoundedCard(waveBox, radius: 12, fill: NSColor(calibratedWhite: 0.11, alpha: 1), stroke: NSColor.white.withAlphaComponent(0.15))
        drawText("🎤  «Не переключай слово докер — это русское слово»", at: NSPoint(x: 215, y: 344), font: .systemFont(ofSize: 21, weight: .semibold), color: .white)

        if t > 0.50 {
            let okBox = NSRect(x: 190, y: 200, width: w - 380, height: 76)
            drawRoundedCard(okBox, radius: 12, fill: NSColor(calibratedRed: 0.10, green: 0.45, blue: 0.28, alpha: 1), stroke: NSColor(calibratedRed: 0.25, green: 0.85, blue: 0.55, alpha: 1))
            drawText("✅  Добавлено в исключения: докер (+1 слово в словарь)", at: NSPoint(x: 215, y: 228), font: .systemFont(ofSize: 19, weight: .bold), color: .white)
        }

    case 5:
        let providers = ["DeepSeek", "Ollama (локально)", "OpenAI", "Google Gemini"]
        for (i, p) in providers.enumerated() {
            let pill = NSRect(x: 125 + CGFloat(i) * 260, y: 400, width: 240, height: 56)
            let isFirst = (i == 0)
            drawRoundedCard(pill, radius: 12, fill: isFirst ? scene.accent.withAlphaComponent(0.35) : NSColor(calibratedWhite: 0.20, alpha: 1), stroke: isFirst ? scene.accent : NSColor.white.withAlphaComponent(0.15))
            drawCenteredText(p, in: pill, font: .systemFont(ofSize: 17, weight: .bold), color: .white)
        }

        let keyBox = NSRect(x: 125, y: 292, width: w - 250, height: 74)
        drawRoundedCard(keyBox, radius: 12, fill: NSColor(calibratedWhite: 0.18, alpha: 1))
        drawText("API-ключ в связке ключей macOS Keychain:   sk-••••••••••••••••••••••••", at: NSPoint(x: 155, y: 320), font: .monospacedSystemFont(ofSize: 18, weight: .medium), color: .white)

        let flow = ["1. Журнал правок и отмен", "→", "2. Анализ через DeepSeek", "→", "3. Новые быстрые правила"]
        var xPos: CGFloat = 125
        for (i, item) in flow.enumerated() {
            let isArrow = (i % 2 == 1)
            let bw: CGFloat = isArrow ? 42 : 300
            let r = NSRect(x: xPos, y: 175, width: bw, height: 76)
            if !isArrow {
                drawRoundedCard(r, radius: 12, fill: scene.accent.withAlphaComponent(0.22), stroke: scene.accent)
            }
            drawCenteredText(item, in: r, font: .systemFont(ofSize: isArrow ? 26 : 16, weight: .bold), color: .white)
            xPos += bw + 14
        }

    case 6:
        let leftBox = NSRect(x: 115, y: 175, width: 470, height: 295)
        drawRoundedCard(leftBox, radius: 14, fill: NSColor(calibratedWhite: 0.18, alpha: 1), stroke: NSColor.white.withAlphaComponent(0.25))
        drawText("Область экрана (⌃⌥S) + Apple Vision OCR", at: NSPoint(x: 140, y: 432), font: .systemFont(ofSize: 15, weight: .bold), color: scene.accent)
        let cropRect = NSRect(x: 140, y: 270, width: 420, height: 130)
        drawRoundedCard(cropRect, radius: 8, fill: NSColor(calibratedWhite: 0.10, alpha: 1), stroke: .white, lineWidth: 2)
        drawWrappedText("Does the quoted price include\ndelivery to Moscow?", in: NSRect(x: 162, y: 295, width: 380, height: 85), font: .systemFont(ofSize: 21, weight: .medium), color: .white)
        drawText("⌃⌥T — выделение/буфер  ·  ⌃⌥R / ⌃⌥E — RU / EN", at: NSPoint(x: 140, y: 205), font: .systemFont(ofSize: 14, weight: .medium), color: .white.withAlphaComponent(0.7))

        let rightBox = NSRect(x: 625, y: 175, width: 540, height: 295)
        drawRoundedCard(rightBox, radius: 14, fill: NSColor(calibratedWhite: 0.21, alpha: 1), stroke: scene.accent, lineWidth: 2)
        drawText("Переводчик NewPunto · 42 языка · 4 стиля", at: NSPoint(x: 650, y: 432), font: .systemFont(ofSize: 15, weight: .bold), color: .white.withAlphaComponent(0.85))
        drawWrappedText("Входит ли доставка в Москву\nв указанную цену?", in: NSRect(x: 650, y: 290, width: 490, height: 100), font: .systemFont(ofSize: 25, weight: .bold), color: NSColor(calibratedRed: 0.45, green: 0.92, blue: 0.72, alpha: 1))

        let btn1 = NSRect(x: 650, y: 196, width: 170, height: 42)
        let btn2 = NSRect(x: 840, y: 196, width: 220, height: 42)
        drawRoundedCard(btn1, radius: 10, fill: NSColor(calibratedWhite: 0.30, alpha: 1))
        drawCenteredText("Заменить", in: btn1, font: .systemFont(ofSize: 16, weight: .semibold), color: .white)
        drawRoundedCard(btn2, radius: 10, fill: scene.accent)
        drawCenteredText("Скопировать ↩", in: btn2, font: .systemFont(ofSize: 16, weight: .semibold), color: .white)

    default:
        let cards: [(String, String)] = [
            ("📖 Инструкция и ИИ-ассистент", "Все разделы и голосовой чат 🎤 в одном окне"),
            ("🔄 Автообновление раз в неделю", "Проверка releases/latest.json и скачивание .pkg с SHA-256"),
            ("🚀 Универсальное приложение", "Работает на Apple Silicon (M1–M4) и Intel Mac")
        ]
        for (i, c) in cards.enumerated() {
            let y = 365 - CGFloat(i) * 102
            let r = NSRect(x: 135, y: y, width: w - 270, height: 82)
            drawRoundedCard(r, radius: 14, fill: NSColor(calibratedWhite: 0.18, alpha: 1), stroke: scene.accent.withAlphaComponent(0.6))
            drawText(c.0, at: NSPoint(x: 165, y: y + 44), font: .systemFont(ofSize: 20, weight: .bold), color: .white)
            drawText(c.1, at: NSPoint(x: 165, y: y + 16), font: .systemFont(ofSize: 16, weight: .regular), color: .white.withAlphaComponent(0.8))
        }
    }
}

func makeFrameBuffer(scene: SceneSpec, progress: Double, pool: CVPixelBufferPool) -> CVPixelBuffer? {
    var pixelBuffer: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
          let pb = pixelBuffer else {
        return nil
    }

    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }

    guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
    let cs = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    guard let cg = CGContext(
        data: base,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: cs,
        bitmapInfo: bitmapInfo
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)

    let bgRect = NSRect(x: 0, y: 0, width: width, height: height)
    let bgGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.14, alpha: 1),
        NSColor(calibratedRed: 0.09, green: 0.12, blue: 0.21, alpha: 1)
    ])!
    bgGrad.draw(in: bgRect, angle: -35)

    let badgeRect = NSRect(x: 72, y: CGFloat(height) - 72, width: 350, height: 34)
    drawRoundedCard(badgeRect, radius: 17, fill: scene.accent.withAlphaComponent(0.22), stroke: scene.accent)
    drawCenteredText(scene.badgeText, in: badgeRect, font: .systemFont(ofSize: 14, weight: .semibold), color: .white)

    drawText(scene.title, at: NSPoint(x: 72, y: CGFloat(height) - 126), font: .systemFont(ofSize: 34, weight: .bold), color: .white)
    drawText(scene.subtitle, at: NSPoint(x: 72, y: CGFloat(height) - 158), font: .systemFont(ofSize: 17, weight: .regular), color: .white.withAlphaComponent(0.72))

    drawSceneVisual(scene: scene, progress: progress)

    let subBox = NSRect(x: 72, y: 18, width: CGFloat(width) - 144, height: 90)
    drawRoundedCard(subBox, radius: 12, fill: NSColor.black.withAlphaComponent(0.45), stroke: NSColor.white.withAlphaComponent(0.12))
    drawWrappedText(scene.displayCaption, in: subBox.insetBy(dx: 16, dy: 10), font: .systemFont(ofSize: 13.5, weight: .medium), color: .white.withAlphaComponent(0.92))

    NSGraphicsContext.restoreGraphicsState()
    return pb
}

var currentFrameIndex: Int64 = 0
for clip in audioClips {
    let frameCount = max(1, Int(ceil(clip.duration * Double(fps))))
    for f in 0..<frameCount {
        while !videoInput.isReadyForMoreMediaData {
            usleep(2_000)
        }
        guard let pool = adaptor.pixelBufferPool else { continue }
        let progress = Double(f) / Double(max(1, frameCount - 1))
        if let pb = makeFrameBuffer(scene: clip.scene, progress: progress, pool: pool) {
            let pts = CMTime(value: currentFrameIndex, timescale: fps)
            adaptor.append(pb, withPresentationTime: pts)
        }
        currentFrameIndex += 1
    }
}

videoInput.markAsFinished()
let finishGroup = DispatchGroup()
finishGroup.enter()
writer.finishWriting {
    finishGroup.leave()
}
finishGroup.wait()

// 3. Mux video track + sequential Russian neural voiceover tracks into final MP4
let comp = AVMutableComposition()
let videoAsset = AVURLAsset(url: videoOnlyURL)

guard let compVideoTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
      let srcVideoTrack = videoAsset.tracks(withMediaType: .video).first else {
    fputs("Failed to read video track\n", stderr)
    exit(1)
}
try compVideoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: videoAsset.duration), of: srcVideoTrack, at: .zero)

let compAudioTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
var cursor = CMTime.zero
for clip in audioClips {
    let audioAsset = AVURLAsset(url: clip.url)
    if let srcAudio = audioAsset.tracks(withMediaType: .audio).first {
        try? compAudioTrack?.insertTimeRange(
            CMTimeRange(start: .zero, duration: audioAsset.duration),
            of: srcAudio,
            at: cursor
        )
    }
    cursor = CMTimeAdd(cursor, CMTime(seconds: clip.duration, preferredTimescale: 600))
}

guard let exporter = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1280x720) else {
    fputs("Failed to create AVAssetExportSession\n", stderr)
    exit(1)
}
exporter.outputURL = outputURL
exporter.outputFileType = .mp4
exporter.shouldOptimizeForNetworkUse = true

let exportGroup = DispatchGroup()
exportGroup.enter()
exporter.exportAsynchronously {
    exportGroup.leave()
}
exportGroup.wait()

if exporter.status == .completed {
    print("Generated video tutorial: \(outputURL.path)")
} else {
    fputs("Export failed: \(exporter.error?.localizedDescription ?? "unknown")\n", stderr)
    exit(1)
}
