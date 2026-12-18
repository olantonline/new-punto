import CoreGraphics
import Foundation
import PuntoCore

struct TestRunner {
    var passed = 0
    var failed = 0

    mutating func expect(_ condition: Bool, _ message: String, file: String = #fileID, line: Int = #line) {
        if condition {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        }
    }

    mutating func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String = "", file: String = #fileID, line: Int = #line) {
        if actual == expected {
            passed += 1
        } else {
            failed += 1
            fputs("FAIL [\(file):\(line)] \(label): expected '\(expected)', got '\(actual)'\n", stderr)
        }
    }
}

func strokes(forEnglishString text: String) -> [KeyStroke] {
    let table = KeyMapper.macOSDefaultTable
    var reverseUnshifted: [Character: UInt16] = [:]
    var reverseShifted: [Character: UInt16] = [:]
    for (code, ch) in table.enUnshifted { reverseUnshifted[ch] = code }
    for (code, ch) in table.enShifted { reverseShifted[ch] = code }

    return text.map { ch in
        if let code = reverseUnshifted[ch] {
            return KeyStroke(keyCode: code, isShift: false, unicode: String(ch))
        }
        if let code = reverseShifted[ch] {
            return KeyStroke(keyCode: code, isShift: true, unicode: String(ch))
        }
        return KeyStroke(keyCode: 0, isShift: false, unicode: String(ch))
    }
}

func strokes(forRussianString text: String) -> [KeyStroke] {
    let table = KeyMapper.macOSDefaultTable
    var reverseUnshifted: [Character: UInt16] = [:]
    var reverseShifted: [Character: UInt16] = [:]
    for (code, ch) in table.ruUnshifted { reverseUnshifted[ch] = code }
    for (code, ch) in table.ruShifted { reverseShifted[ch] = code }

    return text.map { ch in
        if let code = reverseUnshifted[ch] {
            return KeyStroke(keyCode: code, isShift: false, unicode: String(ch))
        }
        if let code = reverseShifted[ch] {
            return KeyStroke(keyCode: code, isShift: true, unicode: String(ch))
        }
        return KeyStroke(keyCode: 0, isShift: false, unicode: String(ch))
    }
}

var runner = TestRunner()
let mapper = KeyMapper()
let detector = LanguageDetector(mapper: mapper, validator: SystemWordValidator())

// 1. KeyMapper text conversion
runner.expectEqual(mapper.convert(text: "ghbdtn", to: .russian), "привет", "ghbdtn->привет")
runner.expectEqual(mapper.convert(text: "Ghbdtn", to: .russian), "Привет", "Ghbdtn->Привет")
runner.expectEqual(mapper.convert(text: "руддщ", to: .english), "hello", "руддщ->hello")
runner.expectEqual(mapper.convert(text: "Руддщ", to: .english), "Hello", "Руддщ->Hello")
runner.expectEqual(mapper.convert(text: "[kt,", to: .russian), "хлеб", "[kt,->хлеб")
runner.expectEqual(mapper.convert(text: ";bpym", to: .russian), "жизнь", ";bpym->жизнь")
runner.expectEqual(mapper.convert(text: "k.,k.", to: .russian), "люблю", "k.,k.->люблю")

// 2. English typed in Russian layout
let ruToEnCases: [(String, String)] = [
    ("руддщ", "hello"),
    ("цщкдв", "world"),
    ("ьфс", "mac"),
    ("пше", "git"),
    ("агтсешщт", "function"),
    ("зкште", "print"),
    ("нуы", "yes"),
    ("рш", "hi"),
    ("тщ", "no"),
    ("руддщб", "hello,"),
    ("цщкдвю", "world.")
]
for (typedRu, expectedEn) in ruToEnCases {
    let decision = detector.analyze(keyStrokes: strokes(forRussianString: typedRu), currentLanguage: .russian)
    if case let .switchLayout(to, converted, _, _) = decision {
        runner.expectEqual(to, .english, "target EN for \(typedRu)")
        runner.expectEqual(converted, expectedEn, "converted for \(typedRu)")
    } else {
        runner.expect(false, "Expected switch for '\(typedRu)' -> '\(expectedEn)', got \(decision)")
    }
}

// 3. Russian typed in English layout
let enToRuCases: [(String, String)] = [
    ("ghbdtn", "привет"),
    ("Gjrf", "Пока"),
    ("cgfcb,j", "спасибо"),
    ("gj;fkeqcnf", "пожалуйста"),
    ("[kt,", "хлеб"),
    (";bpym", "жизнь"),
    ("'nj", "это"),
    ("k.,k.", "люблю"),
    ("xnj", "что"),
    ("lf", "да"),
    ("ytn", "нет"),
    ("ghbdtn.", "привет.")
]
for (typedEn, expectedRu) in enToRuCases {
    let decision = detector.analyze(keyStrokes: strokes(forEnglishString: typedEn), currentLanguage: .english)
    if case let .switchLayout(to, converted, _, _) = decision {
        runner.expectEqual(to, .russian, "target RU for \(typedEn)")
        runner.expectEqual(converted, expectedRu, "converted for \(typedEn)")
    } else {
        runner.expect(false, "Expected switch for '\(typedEn)' -> '\(expectedRu)', got \(decision)")
    }
}

// 4. Valid words, acronyms, and code identifiers must NOT switch
for enWord in ["hello", "world", "git", "ssh", "mac", "ok", "vs", "api", "swift", "camelCase", "v2", "user_id"] {
    let decision = detector.analyze(keyStrokes: strokes(forEnglishString: enWord), currentLanguage: .english)
    if case let .switchLayout(_, converted, _, reason) = decision {
        runner.expect(false, "Should NOT switch EN word '\(enWord)', got '\(converted)' (\(reason))")
    } else {
        runner.passed += 1
    }
}

for ruWord in ["привет", "мир", "дом", "жизнь", "хлеб", "да", "нет", "ок", "хорошо", "работа"] {
    let decision = detector.analyze(keyStrokes: strokes(forRussianString: ruWord), currentLanguage: .russian)
    if case let .switchLayout(_, converted, _, reason) = decision {
        runner.expect(false, "Should NOT switch RU word '\(ruWord)', got '\(converted)' (\(reason))")
    } else {
        runner.passed += 1
    }
}

// 5. User exceptions
let detectorWithEx = LanguageDetector(mapper: mapper, validator: SystemWordValidator(), exceptions: ["ghbdtn"])
let exDecision = detectorWithEx.analyze(keyStrokes: strokes(forEnglishString: "ghbdtn"), currentLanguage: .english)
if case .switchLayout = exDecision {
    runner.expect(false, "User exception 'ghbdtn' must not switch")
} else {
    runner.passed += 1
}

// 6. TypingBuffer backspace, context, and undo
let buf = TypingBuffer()
buf.append(KeyStroke(keyCode: 5, isShift: false, unicode: "g"))
buf.append(KeyStroke(keyCode: 4, isShift: false, unicode: "h"))
buf.handleBackspace()
runner.expectEqual(buf.currentStrokes.count, 1, "backspace count")
let completed = buf.completeWord(delimiter: " ", renderedWord: "g", language: .english)
runner.expectEqual(completed.count, 1, "completed count")
runner.expectEqual(buf.lastCompletedStrokes.count, 1, "lastCompleted count")
runner.expectEqual(buf.lastTrailingDelimiter, " ", "lastTrailingDelimiter")
runner.expectEqual(buf.recentContextWords, ["g"], "context words")
let rec = SwitchRecord(originalWord: "ghbdtn", convertedWord: "привет", fromLanguage: .english, toLanguage: .russian, trailingText: " ")
buf.recordAutoSwitch(rec)
runner.expectEqual(buf.consumeUndoRecord(), rec, "undo record")
runner.expectEqual(buf.consumeUndoRecord(), nil, "undo consumed once")

// 7. AdaptiveRuleStore auto-learning & AI training batch
let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("newpunto_test_\(UUID().uuidString).json")
let ruleStore = AdaptiveRuleStore(storageURL: tempURL)
let adaptiveDetector = LanguageDetector(mapper: mapper, validator: SystemWordValidator(), ruleStore: ruleStore)

// Manual conversion promotion after 2 times
let promoted1 = ruleStore.recordManualConversion(
    original: "rfrjq",
    converted: "какой",
    fromLanguage: .english,
    contextWords: [],
    autoPromote: true,
    threshold: 2
)
runner.expectEqual(promoted1, false, "not promoted on 1st manual switch")
let promoted2 = ruleStore.recordManualConversion(
    original: "rfrjq",
    converted: "какой",
    fromLanguage: .english,
    contextWords: [],
    autoPromote: true,
    threshold: 2
)
runner.expectEqual(promoted2, true, "promoted on 2nd manual switch")

let ruleDecision = adaptiveDetector.analyze(keyStrokes: strokes(forEnglishString: "Rfrjq"), currentLanguage: .english)
if case let .switchLayout(to, converted, _, reason) = ruleDecision {
    runner.expectEqual(to, .russian, "learned rule target")
    runner.expectEqual(converted, "Какой", "learned rule preserves capitalization")
    runner.expectEqual(reason, "learned_force_rule", "uses learned force rule")
} else {
    runner.expect(false, "Expected learned_force_rule to trigger, got \(ruleDecision)")
}

// Undoing removes the force rule
ruleStore.recordUndoneSwitch(original: "rfrjq", converted: "какой", fromLanguage: .english, contextWords: [])
runner.expect(ruleStore.matchingForceRule(for: "rfrjq", fromLanguage: .english) == nil, "undo removes force rule")

// AI Training batch application
let batch = AITrainingBatch(
    addExceptions: ["habr"],
    addRussianWords: ["деплоить"],
    addEnglishWords: ["k8s"],
    addForceRules: [LearnedForceRule(source: "ptk", target: "зел", toLanguage: .russian)],
    summary: "Обучено"
)
let counts = ruleStore.applyAITrainingBatch(batch)
runner.expectEqual(counts.words, 2, "added words count")
runner.expectEqual(counts.rules, 1, "added rules count")
runner.expect(ruleStore.hasExtraWord("деплоить", language: .russian), "extra russian word stored")
runner.expect(ruleStore.hasExtraWord("k8s", language: .english), "extra english word stored")

// Export / Import roundtrip
if let exported = ruleStore.exportJSON() {
    let importedStore = AdaptiveRuleStore(storageURL: nil)
    try? importedStore.importJSON(exported)
    runner.expect(importedStore.hasExtraWord("деплоить", language: .russian), "imported russian word")
} else {
    runner.expect(false, "exportJSON returned nil")
}
try? FileManager.default.removeItem(at: tempURL)

// 8. Mid-word detection
let midSwitch1 = detector.analyzeMidWord(keyStrokes: strokes(forEnglishString: "ghbdtn"), currentLanguage: .english)
if case let .switchLayout(to, converted, _, _) = midSwitch1 {
    runner.expectEqual(to, .russian, "mid-word ghbdtn->ru")
    runner.expectEqual(converted, "привет", "mid-word ghbdtn->привет")
} else {
    runner.expect(false, "Expected mid-word switch for ghbdtn")
}

let midPrefix = detector.analyzeMidWord(keyStrokes: strokes(forEnglishString: "ghbdt"), currentLanguage: .english)
if case .switchLayout = midPrefix {
    runner.expect(false, "Should NOT mid-word switch incomplete prefix ghbdt")
} else {
    runner.passed += 1
}

// 9. AI JSON extraction from fenced response
let fenced = """
```json
{"action":"switch","language":"ru","teach_rule":true}
```
"""
let extracted = AILearningClient.extractJSONObject(from: fenced)
if let data = extracted.data(using: .utf8),
   let parsed = try? JSONDecoder().decode(AIDisambiguationDecision.self, from: data) {
    runner.expectEqual(parsed.action, "switch", "AI decision action")
    runner.expectEqual(parsed.language, "ru", "AI decision lang")
    runner.expectEqual(parsed.teachRule, true, "AI decision teachRule")
} else {
    runner.expect(false, "Failed to parse fenced AI JSON")
}

// 10. Built-in Help & Local Assistant
runner.expect(HelpKnowledgeBase.topics.count >= 7, "Help topics populated")
let sysPrompt = HelpKnowledgeBase.buildAssistantSystemPrompt(runtimeSummary: "OK")
runner.expect(sysPrompt.contains("DeepSeek"), "Assistant prompt includes DeepSeek docs")
let localAns = HelpKnowledgeBase.answerLocally(question: "Куда ввести ключ от дипсик?", runtimeSummary: "OK")
runner.expect(localAns.contains("DeepSeek"), "Local assistant matches DeepSeek topic")
let iconAns = HelpKnowledgeBase.answerLocally(question: "Какой значок вверху экрана?", runtimeSummary: "OK")
runner.expect(iconAns.contains("[⇄]"), "Local assistant matches menubar icon topic")
let tccAns = HelpKnowledgeBase.answerLocally(question: "Какая команда в терминале сбрасывает доступ tccutil?", runtimeSummary: "OK")
runner.expect(tccAns.contains("tccutil reset Accessibility com.newpunto.app"), "Local assistant returns Terminal tccutil command")

// 11. LocalFeedbackInterpreter (voice / text right-click feedback)
let fbCtx = FeedbackContext(
    selectedText: nil,
    lastTypedWord: "докер",
    lastConvertedCandidate: "ljrth",
    lastLanguage: .russian,
    frontmostAppName: "Telegram",
    frontmostBundleId: "ru.keepcoder.Telegram"
)
let fbBatch1 = LocalFeedbackInterpreter.interpret(feedbackText: "не переключай слово «докер»", context: fbCtx)
runner.expect(fbBatch1.addExceptions.contains("докер"), "LocalFeedbackInterpreter adds exception word")
runner.expect(fbBatch1.addRussianWords.contains("докер"), "LocalFeedbackInterpreter adds Russian word")

let fbBatch2 = LocalFeedbackInterpreter.interpret(feedbackText: "отключи в этом приложении", context: fbCtx)
runner.expect(fbBatch2.addExcludedBundleIds.contains("ru.keepcoder.Telegram"), "LocalFeedbackInterpreter excludes active app")

let fbBatch3 = LocalFeedbackInterpreter.interpret(feedbackText: "всегда переключай «ghbdtn»", context: fbCtx)
runner.expectEqual(fbBatch3.addForceRules.first?.target, "привет", "LocalFeedbackInterpreter creates force switch rule")

// 12. UpdateChecker version comparison, weekly schedule, manifest & download
runner.expectEqual(UpdateChecker.isRemoteNewer(remoteVersion: "1.0.2", remoteBuild: 2, localVersion: "1.0.1", localBuild: 2), true, "1.0.2 > 1.0.1")
runner.expectEqual(UpdateChecker.isRemoteNewer(remoteVersion: "1.0.10", remoteBuild: 1, localVersion: "1.0.2", localBuild: 99), true, "1.0.10 > 1.0.2")
runner.expectEqual(UpdateChecker.isRemoteNewer(remoteVersion: "1.0.1", remoteBuild: 3, localVersion: "1.0.1", localBuild: 2), true, "same version higher build")
runner.expectEqual(UpdateChecker.isRemoteNewer(remoteVersion: "1.0.1", remoteBuild: 2, localVersion: "1.0.1", localBuild: 2), false, "equal version not newer")
runner.expectEqual(UpdateChecker.shouldRunWeeklyCheck(lastCheckedAt: nil), true, "never checked -> due")
runner.expectEqual(UpdateChecker.shouldRunWeeklyCheck(lastCheckedAt: Date().addingTimeInterval(-3 * 86400)), false, "3 days ago -> not due")
runner.expectEqual(UpdateChecker.shouldRunWeeklyCheck(lastCheckedAt: Date().addingTimeInterval(-8 * 86400)), true, "8 days ago -> due")
let formattedDate = UpdateChecker.formatReleaseDate("2026-12-17T10:58:00Z")
runner.expect(formattedDate.contains("17.12.2026"), "formatReleaseDate formats Russian date")

// 13. Translation models, stream decoder, and security checks
runner.expectEqual(TranslationDestination.auto.resolved(for: "en", fromRussian: .de), .ru, "auto resolves en->ru")
runner.expectEqual(TranslationDestination.auto.resolved(for: "ru", fromRussian: .de), .de, "auto resolves ru->de")
let parsedTr = try? TranslationOutput.parse("[[en>ru]]\nПривет, мир!", fallback: nil, requested: .auto, fromRussian: .en, final: true)
runner.expectEqual(parsedTr?.source, "en", "parsed translation source")
runner.expectEqual(parsedTr?.target, .ru, "parsed translation target")
runner.expectEqual(parsedTr?.text, "Привет, мир!", "parsed translation text")

var stream = TranslationStreamDecoder()
let c1 = try? stream.accept(#"data: {"choices":[{"delta":{"content":"[[en>ru]]\nПри"}}]}"#)
let c2 = try? stream.accept(#"data: {"choices":[{"delta":{"content":"вет"},"finish_reason":"stop"}]}"#)
let _ = try? stream.accept("data: [DONE]")
runner.expectEqual(c1, true, "stream delta 1")
runner.expectEqual(c2, true, "stream delta 2")
runner.expectEqual(try? stream.finish(), "[[en>ru]]\nПривет", "stream finish output")

var blockedKey = false
do {
    try TranslationClient.validateOutgoingText("my key sk-1234567890abcdef1234567890abcd", apiKey: nil)
} catch let err as TranslationError {
    blockedKey = (err == .confidential)
} catch {}
runner.expect(blockedKey, "blocks sk- secret leakage")

var allowedNormalText = true
do {
    try TranslationClient.validateOutgoingText("Привет, это обычный текст для перевода (task-123, sk-short).", apiKey: "sk-realkey00000000000000000000")
} catch {
    allowedNormalText = false
}
runner.expect(allowedNormalText, "allows normal text without false-positive confidential block")

let trHelp = HelpKnowledgeBase.answerLocally(question: "Как перевести область экрана скриншотом?", runtimeSummary: "OK")
runner.expect(trHelp.contains("⌃⌥S"), "Help matches translator screenshot topic")

let articleRaw = """
## Заголовок статьи

Первый **важный** абзац с `кодом`.

- Первый пункт
- Второй *выделенный* пункт
1. Нумерованный шаг

> Цитата из текста
"""
let parsedArticle = ArticleDocumentParser.parse(articleRaw)
runner.expectEqual(parsedArticle.count, 6, "parses heading, paragraph, bullets, numbered item, and quote")
if case .heading(let lvl, let hSpans) = parsedArticle.first {
    runner.expectEqual(lvl, 2, "heading level 2")
    runner.expectEqual(hSpans.map(\.text).joined(), "Заголовок статьи", "heading text")
} else {
    runner.expect(false, "expected heading block")
}
let cleanArticle = ArticleDocumentParser.cleanPlainText(from: articleRaw)
runner.expect(cleanArticle.contains("Заголовок статьи\n\nПервый важный абзац"), "cleanPlainText strips markdown markers and keeps paragraph spacing")
runner.expect(cleanArticle.contains("• Первый пункт\n• Второй выделенный пункт"), "cleanPlainText formats bullets cleanly")

let ocrBlocks: [LocalVisionOCR.ObservedTextBlock] = [
    .init(text: "Main Article Title", boundingBox: CGRect(x: 0.1, y: 0.88, width: 0.45, height: 0.045)),
    .init(text: "First wrapped sentence that continues", boundingBox: CGRect(x: 0.1, y: 0.78, width: 0.75, height: 0.025)),
    .init(text: "onto the second line cleanly.", boundingBox: CGRect(x: 0.1, y: 0.748, width: 0.42, height: 0.025)),
    .init(text: "Second paragraph after gap.", boundingBox: CGRect(x: 0.1, y: 0.65, width: 0.50, height: 0.025)),
    .init(text: "• First item", boundingBox: CGRect(x: 0.1, y: 0.57, width: 0.25, height: 0.025)),
    .init(text: "• Second item", boundingBox: CGRect(x: 0.1, y: 0.535, width: 0.28, height: 0.025))
]
let reconstructedOCR = LocalVisionOCR.reconstructLayout(ocrBlocks)
runner.expect(reconstructedOCR.contains("Main Article Title\n\nFirst wrapped sentence that continues onto the second line cleanly.\n\nSecond paragraph after gap."), "OCR layout merges soft wraps and separates heading & paragraphs")
runner.expect(reconstructedOCR.contains("• First item\n• Second item"), "OCR layout keeps list items on separate lines")
runner.expect((TranslationError.accessibility.errorDescription ?? "").contains("Обход защиты"), "Accessibility error mentions new macOS permission pane")

print("PuntoCoreTestRunner: \(runner.passed) passed, \(runner.failed) failed")
if runner.failed > 0 {
    exit(1)
}
