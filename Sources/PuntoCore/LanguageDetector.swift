import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Default dictionary validator backed by macOS NSSpellChecker when available.
public final class SystemWordValidator: WordValidator, @unchecked Sendable {
    public init() {}

    public func isValidWord(_ word: String, language: LayoutLanguage) -> Bool {
        #if canImport(AppKit)
        let langCode = (language == .russian) ? "ru" : "en"
        let nsWord = word as NSString
        let range = NSSpellChecker.shared.checkSpelling(
            of: word,
            startingAt: 0,
            language: langCode,
            wrap: false,
            inSpellDocumentWithTag: 0,
            wordCount: nil
        )
        return range.location == NSNotFound && nsWord.length > 0
        #else
        return false
        #endif
    }
}

/// Analyzes typed keystrokes to determine if the user is typing in the wrong keyboard layout.
public final class LanguageDetector: @unchecked Sendable {
    private let mapper: KeyMapper
    private let validator: WordValidator
    private let ruleStore: AdaptiveRuleStore?
    private let lock = NSLock()
    private var exceptions: Set<String>

    public init(
        mapper: KeyMapper = KeyMapper(),
        validator: WordValidator = SystemWordValidator(),
        ruleStore: AdaptiveRuleStore? = nil,
        exceptions: [String] = []
    ) {
        self.mapper = mapper
        self.validator = validator
        self.ruleStore = ruleStore
        self.exceptions = Set(exceptions.map { $0.lowercased() })
    }

    public func updateExceptions(_ list: [String]) {
        lock.lock()
        defer { lock.unlock() }
        self.exceptions = Set(list.map { $0.lowercased() })
    }

    public func addException(_ word: String) {
        let cleaned = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        exceptions.insert(cleaned)
    }

    private func isException(_ word: String) -> Bool {
        let lower = word.lowercased()
        lock.lock()
        defer { lock.unlock() }
        return exceptions.contains(lower)
    }

    /// Evaluates a completed word token (sequence of keystrokes) typed in `currentLanguage`.
    public func analyze(keyStrokes: [KeyStroke], currentLanguage: LayoutLanguage) -> SwitchDecision {
        analyzeDetailed(keyStrokes: keyStrokes, currentLanguage: currentLanguage).decision
    }

    /// Full analysis including whether the result was ambiguous/uncertain (candidate for AI disambiguation / learning).
    public func analyzeDetailed(keyStrokes: [KeyStroke], currentLanguage: LayoutLanguage) -> DetectionResult {
        let originalText = mapper.convert(keyStrokes: keyStrokes, to: currentLanguage)
        let targetLanguage = currentLanguage.opposite
        let convertedText = mapper.convert(keyStrokes: keyStrokes, to: targetLanguage)

        func result(_ decision: SwitchDecision, uncertain: Bool = false) -> DetectionResult {
            DetectionResult(
                decision: decision,
                isUncertain: uncertain,
                originalText: originalText,
                candidateText: convertedText
            )
        }

        guard keyStrokes.count >= 2 else {
            return result(.keep(reason: "too_short"))
        }

        if originalText == convertedText {
            return result(.keep(reason: "identical"))
        }

        if shouldSkipToken(originalText) {
            return result(.keep(reason: "skipped_pattern"))
        }

        if isException(originalText) || isException(convertedText) {
            return result(.keep(reason: "user_exception"))
        }

        // Check learned force-switch rules from user's manual conversions / AI training
        if let forceRule = ruleStore?.matchingForceRule(for: originalText, fromLanguage: currentLanguage),
           forceRule.toLanguage == targetLanguage {
            let cased = matchCase(of: convertedText, template: forceRule.target)
            return result(.switchLayout(to: targetLanguage, converted: cased, confidence: 0.98, reason: "learned_force_rule"))
        }

        // 1. Exact/dictionary check on the full token first (`k.,k.` -> `люблю`, `[kt,` -> `хлеб`).
        if let decision = evaluatePair(
            original: originalText,
            converted: convertedText,
            currentLanguage: currentLanguage,
            targetLanguage: targetLanguage,
            allowHeuristics: false
        ) {
            return result(decision)
        }

        // 2. Check if trailing punctuation in `convertedText` (e.g. `руддщб` -> `hello,`) makes the core word valid.
        if let (convCore, convTrail) = splitTrailingPunctuation(convertedText),
           convCore.count >= 2,
           let decision = evaluatePair(
               original: originalText,
               converted: convCore,
               currentLanguage: currentLanguage,
               targetLanguage: targetLanguage,
               allowHeuristics: true
           )
        {
            if case let .switchLayout(to, _, conf, reason) = decision {
                return result(.switchLayout(to: to, converted: convCore + convTrail, confidence: conf, reason: reason + "+trail_conv"))
            }
        }

        // 3. Check if user typed trailing `.` or `,` in `originalText` (e.g. `ghbdtn.` -> `привет.`).
        if keyStrokes.count >= 3,
           let (origCore, origTrail) = splitTrailingPunctuation(originalText),
           origCore.count >= 2
        {
            let prefixStrokes = Array(keyStrokes.dropLast(origTrail.count))
            let convCore = mapper.convert(keyStrokes: prefixStrokes, to: targetLanguage)
            if let decision = evaluatePair(
                original: origCore,
                converted: convCore,
                currentLanguage: currentLanguage,
                targetLanguage: targetLanguage,
                allowHeuristics: true
            ) {
                if case let .switchLayout(to, _, conf, reason) = decision {
                    return result(.switchLayout(to: to, converted: convCore + origTrail, confidence: conf, reason: reason + "+trail_orig"))
                }
            }
        }

        // 4. Heuristic fallback (n-grams / impossible sequences) on the full token.
        if let decision = evaluatePair(
            original: originalText,
            converted: convertedText,
            currentLanguage: currentLanguage,
            targetLanguage: targetLanguage,
            allowHeuristics: true
        ) {
            return result(decision)
        }

        let isUncertain = originalText.count >= 3
        return result(.keep(reason: "no_clear_winner"), uncertain: isUncertain)
    }

    /// High-confidence mid-word check (opt-in): only switches when >= 5 chars are typed,
    /// original structure is impossible, and the converted text is already a known dictionary word.
    public func analyzeMidWord(keyStrokes: [KeyStroke], currentLanguage: LayoutLanguage) -> SwitchDecision {
        guard keyStrokes.count >= 5 else {
            return .keep(reason: "midword_too_short")
        }

        let originalText = mapper.convert(keyStrokes: keyStrokes, to: currentLanguage)
        let targetLanguage = currentLanguage.opposite
        let convertedText = mapper.convert(keyStrokes: keyStrokes, to: targetLanguage)

        guard originalText != convertedText,
              !shouldSkipToken(originalText),
              !isException(originalText),
              !isException(convertedText)
        else {
            return .keep(reason: "midword_skipped")
        }

        let origLower = originalText.lowercased()
        let convLower = convertedText.lowercased()

        if isKnownWord(origLower, language: currentLanguage) {
            return .keep(reason: "midword_orig_valid")
        }

        let origImpossible = hasImpossibleStructure(origLower, language: currentLanguage)
        let convImpossible = hasImpossibleStructure(convLower, language: targetLanguage)
        let convKnown = isKnownWord(convLower, language: targetLanguage)

        if origImpossible && !convImpossible && convKnown {
            return .switchLayout(to: targetLanguage, converted: convertedText, confidence: 0.96, reason: "midword_dictionary")
        }

        return .keep(reason: "midword_uncertain")
    }

    private func evaluatePair(
        original: String,
        converted: String,
        currentLanguage: LayoutLanguage,
        targetLanguage: LayoutLanguage,
        allowHeuristics: Bool
    ) -> SwitchDecision? {
        let origLower = original.lowercased()
        let convLower = converted.lowercased()

        let origKnown = isKnownWord(origLower, language: currentLanguage)
        if origKnown {
            return .keep(reason: "original_is_valid")
        }

        let convKnown = isKnownWord(convLower, language: targetLanguage)
        let origScore = languageScore(origLower, language: currentLanguage)
        let convScore = languageScore(convLower, language: targetLanguage)
        let origImpossible = hasImpossibleStructure(origLower, language: currentLanguage)
        let convImpossible = hasImpossibleStructure(convLower, language: targetLanguage)

        // Conservative handling for 2-letter words to avoid false positives on abbreviations (`jr`, `vs`, `ds`).
        if original.count == 2 {
            let isCommonTarget = (targetLanguage == .russian)
                ? NgramModel.commonRussianWords.contains(convLower)
                : NgramModel.commonEnglishWords.contains(convLower)
            if convKnown && isCommonTarget && (origImpossible || origScore <= 0.15) {
                return .switchLayout(
                    to: targetLanguage,
                    converted: converted,
                    confidence: 0.90,
                    reason: "short_common_word"
                )
            }
            return nil
        }

        // Dictionary match in target language while original is unknown
        if convKnown && !convImpossible {
            return .switchLayout(
                to: targetLanguage,
                converted: converted,
                confidence: 0.95,
                reason: "dictionary_match"
            )
        }

        guard allowHeuristics else { return nil }

        // Strong structural impossibility in original + plausible target
        if origImpossible && !convImpossible && convScore >= 0.35 {
            return .switchLayout(
                to: targetLanguage,
                converted: converted,
                confidence: 0.85,
                reason: "impossible_original"
            )
        }

        // Clear n-gram score margin for longer words (>= 4 chars)
        if original.count >= 4 && !convImpossible && convScore >= 0.55 && origScore <= 0.15 {
            return .switchLayout(
                to: targetLanguage,
                converted: converted,
                confidence: 0.80,
                reason: "ngram_margin"
            )
        }

        return nil
    }

    private func isKnownWord(_ lowerWord: String, language: LayoutLanguage) -> Bool {
        switch language {
        case .english:
            if NgramModel.commonEnglishWords.contains(lowerWord) { return true }
            if ruleStore?.hasExtraWord(lowerWord, language: .english) == true { return true }
            if hasNonWordEnglishPunctuation(lowerWord) { return false }
        case .russian:
            if NgramModel.commonRussianWords.contains(lowerWord) { return true }
            if ruleStore?.hasExtraWord(lowerWord, language: .russian) == true { return true }
            if !lowerWord.allSatisfy({ isCyrillic($0) || $0 == "-" }) { return false }
        }
        return validator.isValidWord(lowerWord, language: language)
    }

    private func hasNonWordEnglishPunctuation(_ word: String) -> Bool {
        let chars = Array(word)
        for (i, ch) in chars.enumerated() {
            if (0x0061...0x007A).contains(ch.unicodeScalars.first?.value ?? 0) {
                continue
            }
            if ch == "-" && i > 0 && i < chars.count - 1 {
                continue
            }
            if ch == "'" && i > 0 && i < chars.count - 1 {
                continue
            }
            return true
        }
        return false
    }

    private func isCyrillic(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { (0x0400...0x04FF).contains($0.value) }
    }

    private func languageScore(_ lowerWord: String, language: LayoutLanguage) -> Double {
        switch language {
        case .english: return NgramModel.englishScore(lowerWord)
        case .russian: return NgramModel.russianScore(lowerWord)
        }
    }

    private func hasImpossibleStructure(_ lowerWord: String, language: LayoutLanguage) -> Bool {
        switch language {
        case .english: return NgramModel.hasImpossibleEnglishStructure(lowerWord)
        case .russian: return NgramModel.hasImpossibleRussianStructure(lowerWord)
        }
    }

    private func shouldSkipToken(_ token: String) -> Bool {
        if token.contains(where: { $0.isNumber }) { return true }
        if token.contains("@") || token.contains("://") || token.contains("/") || token.contains("_") || token.contains("=") {
            return true
        }
        let chars = Array(token)
        for i in 1..<chars.count {
            if chars[i - 1].isLowercase && chars[i].isUppercase {
                return true
            }
        }
        return false
    }

    private func splitTrailingPunctuation(_ text: String) -> (String, String)? {
        let punct: Set<Character> = [".", ",", ";", ":", "!", "?"]
        guard let last = text.last, punct.contains(last) else { return nil }
        return (String(text.dropLast()), String(last))
    }

    private func matchCase(of reference: String, template: String) -> String {
        guard !reference.isEmpty else { return template }
        if reference == reference.uppercased() && reference != reference.lowercased() {
            return template.uppercased()
        }
        if let first = reference.first, first.isUppercase, let tFirst = template.first {
            return String(tFirst).uppercased() + template.dropFirst()
        }
        return template
    }
}
