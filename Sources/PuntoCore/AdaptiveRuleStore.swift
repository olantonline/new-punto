import Foundation

/// Persists adaptive rules, learned vocabulary, and the user-feedback journal used for local & AI training.
public final class AdaptiveRuleStore: @unchecked Sendable {
    public struct Snapshot: Codable, Equatable, Sendable {
        public var forceSwitchRules: [String: LearnedForceRule]
        public var manualConversionCounts: [String: Int]
        public var extraRussianWords: Set<String>
        public var extraEnglishWords: Set<String>
        public var journal: [LearningEvent]
        public var lastAITrainedAt: Date?
        public var lastAISummary: String?

        public init(
            forceSwitchRules: [String: LearnedForceRule] = [:],
            manualConversionCounts: [String: Int] = [:],
            extraRussianWords: Set<String> = [],
            extraEnglishWords: Set<String> = [],
            journal: [LearningEvent] = [],
            lastAITrainedAt: Date? = nil,
            lastAISummary: String? = nil
        ) {
            self.forceSwitchRules = forceSwitchRules
            self.manualConversionCounts = manualConversionCounts
            self.extraRussianWords = extraRussianWords
            self.extraEnglishWords = extraEnglishWords
            self.journal = journal
            self.lastAITrainedAt = lastAITrainedAt
            self.lastAISummary = lastAISummary
        }
    }

    private let lock = NSLock()
    private let fileURL: URL?
    private var state: Snapshot
    private let maxJournalCount = 400

    public static func defaultStorageURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("NewPunto", isDirectory: true)
            .appendingPathComponent("adaptive_rules.json")
    }

    public init(storageURL: URL? = AdaptiveRuleStore.defaultStorageURL()) {
        self.fileURL = storageURL
        if let url = storageURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(Snapshot.self, from: data) {
            self.state = decoded
        } else {
            self.state = Snapshot()
        }
    }

    public var snapshot: Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    public func matchingForceRule(for original: String, fromLanguage: LayoutLanguage) -> LearnedForceRule? {
        let key = ruleKey(original: original, fromLanguage: fromLanguage)
        lock.lock()
        defer { lock.unlock() }
        return state.forceSwitchRules[key]
    }

    public func hasExtraWord(_ word: String, language: LayoutLanguage) -> Bool {
        let lower = word.lowercased()
        lock.lock()
        defer { lock.unlock() }
        switch language {
        case .russian: return state.extraRussianWords.contains(lower)
        case .english: return state.extraEnglishWords.contains(lower)
        }
    }

    public func recordManualConversion(
        original: String,
        converted: String,
        fromLanguage: LayoutLanguage,
        contextWords: [String],
        autoPromote: Bool,
        threshold: Int
    ) -> Bool {
        let lowerOrig = original.lowercased()
        let lowerConv = converted.lowercased()
        guard lowerOrig.count >= 2, lowerOrig != lowerConv else { return false }

        let key = ruleKey(original: lowerOrig, fromLanguage: fromLanguage)
        var promoted = false

        lock.lock()
        let nextCount = (state.manualConversionCounts[key] ?? 0) + 1
        state.manualConversionCounts[key] = nextCount
        appendJournalLocked(LearningEvent(
            original: original,
            candidate: converted,
            fromLanguage: fromLanguage,
            outcome: .manualConversion,
            contextWords: contextWords
        ))

        if autoPromote && nextCount >= max(1, threshold) && state.forceSwitchRules[key] == nil {
            state.forceSwitchRules[key] = LearnedForceRule(
                source: lowerOrig,
                target: lowerConv,
                toLanguage: fromLanguage.opposite
            )
            promoted = true
        }
        saveLocked()
        lock.unlock()
        return promoted
    }

    public func recordUndoneSwitch(original: String, converted: String, fromLanguage: LayoutLanguage, contextWords: [String]) {
        let key = ruleKey(original: original, fromLanguage: fromLanguage)
        lock.lock()
        state.forceSwitchRules.removeValue(forKey: key)
        state.manualConversionCounts.removeValue(forKey: key)
        appendJournalLocked(LearningEvent(
            original: original,
            candidate: converted,
            fromLanguage: fromLanguage,
            outcome: .undoneAutoSwitch,
            contextWords: contextWords
        ))
        saveLocked()
        lock.unlock()
    }

    public func recordUncertainWord(original: String, candidate: String, fromLanguage: LayoutLanguage, contextWords: [String]) {
        guard original.count >= 2 else { return }
        lock.lock()
        // Avoid spamming identical consecutive uncertain entries
        if let last = state.journal.last,
           last.outcome == .uncertainSkipped,
           last.original.lowercased() == original.lowercased(),
           last.fromLanguage == fromLanguage {
            lock.unlock()
            return
        }
        appendJournalLocked(LearningEvent(
            original: original,
            candidate: candidate,
            fromLanguage: fromLanguage,
            outcome: .uncertainSkipped,
            contextWords: contextWords
        ))
        saveLocked()
        lock.unlock()
    }

    public func recordAIDisambiguation(
        original: String,
        chosenText: String,
        fromLanguage: LayoutLanguage,
        targetLanguage: LayoutLanguage,
        contextWords: [String],
        teachRule: Bool
    ) {
        lock.lock()
        appendJournalLocked(LearningEvent(
            original: original,
            candidate: chosenText,
            fromLanguage: fromLanguage,
            outcome: .aiDisambiguated,
            contextWords: contextWords
        ))
        if teachRule {
            let lower = chosenText.lowercased()
            if targetLanguage == .russian {
                state.extraRussianWords.insert(lower)
            } else {
                state.extraEnglishWords.insert(lower)
            }
            if targetLanguage != fromLanguage {
                let key = ruleKey(original: original, fromLanguage: fromLanguage)
                state.forceSwitchRules[key] = LearnedForceRule(
                    source: original.lowercased(),
                    target: lower,
                    toLanguage: targetLanguage
                )
            }
        }
        saveLocked()
        lock.unlock()
    }

    public func recordUserFeedbackEvent(note: String, targetWord: String?, fromLanguage: LayoutLanguage, contextWords: [String]) {
        lock.lock()
        appendJournalLocked(LearningEvent(
            original: targetWord ?? note,
            candidate: note,
            fromLanguage: fromLanguage,
            outcome: .userFeedback,
            contextWords: contextWords
        ))
        saveLocked()
        lock.unlock()
    }

    /// Applies rules extracted by an AI LLM training pass. Returns newly added counts.
    @discardableResult
    public func applyAITrainingBatch(_ batch: AITrainingBatch, settingsStore: SettingsStore? = nil) -> (exceptions: Int, words: Int, rules: Int) {
        var addedExceptions = 0
        var addedWords = 0
        var addedRules = 0

        if let settingsStore {
            let addNorm = batch.addExceptions
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            let removeNorm = Set(batch.removeExceptions
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty })
            let addBundles = batch.addExcludedBundleIds
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            if !addNorm.isEmpty || !removeNorm.isEmpty || !addBundles.isEmpty {
                settingsStore.update { settings in
                    if !removeNorm.isEmpty {
                        settings.userExceptions.removeAll { removeNorm.contains($0.lowercased()) }
                    }
                    for word in addNorm where !settings.userExceptions.contains(word) {
                        settings.userExceptions.append(word)
                        addedExceptions += 1
                    }
                    for bundleId in addBundles where !settings.excludedBundleIds.contains(bundleId) {
                        settings.excludedBundleIds.append(bundleId)
                    }
                }
            }
        }

        lock.lock()
        for word in batch.addRussianWords {
            let w = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !w.isEmpty && state.extraRussianWords.insert(w).inserted {
                addedWords += 1
            }
        }
        for word in batch.addEnglishWords {
            let w = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !w.isEmpty && state.extraEnglishWords.insert(w).inserted {
                addedWords += 1
            }
        }
        for rule in batch.addForceRules {
            let src = rule.source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let dst = rule.target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !src.isEmpty, !dst.isEmpty, src != dst else { continue }
            let fromLang = rule.toLanguage.opposite
            let key = ruleKey(original: src, fromLanguage: fromLang)
            if state.forceSwitchRules[key] == nil {
                state.forceSwitchRules[key] = LearnedForceRule(source: src, target: dst, toLanguage: rule.toLanguage)
                addedRules += 1
            }
        }
        state.lastAITrainedAt = Date()
        if let summary = batch.summary, !summary.isEmpty {
            state.lastAISummary = summary
        }
        saveLocked()
        lock.unlock()

        return (addedExceptions, addedWords, addedRules)
    }

    public func removeForceRule(source: String, fromLanguage: LayoutLanguage) {
        let key = ruleKey(original: source, fromLanguage: fromLanguage)
        lock.lock()
        state.forceSwitchRules.removeValue(forKey: key)
        saveLocked()
        lock.unlock()
    }

    public func clearJournal() {
        lock.lock()
        state.journal.removeAll()
        saveLocked()
        lock.unlock()
    }

    public func resetAllLearnedData() {
        lock.lock()
        state = Snapshot()
        saveLocked()
        lock.unlock()
    }

    public func exportJSON() -> Data? {
        lock.lock()
        let snap = state
        lock.unlock()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(snap)
    }

    public func importJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(Snapshot.self, from: data)
        lock.lock()
        for (k, v) in decoded.forceSwitchRules { state.forceSwitchRules[k] = v }
        state.extraRussianWords.formUnion(decoded.extraRussianWords)
        state.extraEnglishWords.formUnion(decoded.extraEnglishWords)
        saveLocked()
        lock.unlock()
    }

    private func ruleKey(original: String, fromLanguage: LayoutLanguage) -> String {
        "\(fromLanguage.rawValue):\(original.lowercased())"
    }

    private func appendJournalLocked(_ event: LearningEvent) {
        state.journal.append(event)
        if state.journal.count > maxJournalCount {
            state.journal.removeFirst(state.journal.count - maxJournalCount)
        }
    }

    private func saveLocked() {
        guard let fileURL else { return }
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
