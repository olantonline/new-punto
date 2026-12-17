import Foundation

public struct ChatMessage: Codable, Equatable, Sendable {
    public let role: String
    public let content: String

    public init(role: String, content: String) {
        self.role = role
        self.content = content
    }
}

public struct AIDisambiguationDecision: Codable, Equatable, Sendable {
    public let action: String   // "keep" or "switch"
    public let language: String // "ru" or "en"
    public let teachRule: Bool

    enum CodingKeys: String, CodingKey {
        case action
        case language
        case teachRule = "teach_rule"
    }

    public init(action: String, language: String, teachRule: Bool = false) {
        self.action = action
        self.language = language
        self.teachRule = teachRule
    }
}

public enum AILearningError: LocalizedError, Sendable {
    case invalidEndpoint
    case missingAPIKey
    case httpError(Int, String)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Некорректный URL эндпоинта ИИ."
        case .missingAPIKey:
            return "Для выбранного провайдера требуется API-ключ."
        case let .httpError(code, body):
            return "Ошибка HTTP \(code): \(body.prefix(220))"
        case let .invalidResponse(msg):
            return "Не удалось разобрать ответ ИИ: \(msg)"
        }
    }
}

/// OpenAI-compatible LLM client supporting Ollama, OpenAI, Google Gemini, and custom local/cloud servers.
public final class AILearningClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Verifies connectivity and returns a human-readable latency + model response summary.
    public func testConnection(config: AIConfig, apiKey: String?) async throws -> String {
        let start = Date()
        let content = try await sendChat(
            systemPrompt: "Reply with exactly: OK",
            userPrompt: "ping",
            config: config,
            apiKey: apiKey,
            timeout: 12,
            maxTokens: 16
        )
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        return "Подключено (\(ms) мс): \(content.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// Conversational help assistant inside NewPunto that explains features & answers user questions.
    public func askHelpAssistant(
        messages: [ChatMessage],
        systemPrompt: String,
        config: AIConfig,
        apiKey: String?
    ) async throws -> String {
        var apiMessages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for msg in messages.suffix(12) {
            apiMessages.append(["role": msg.role, "content": msg.content])
        }
        return try await sendChatMessages(
            messages: apiMessages,
            config: config,
            apiKey: apiKey,
            timeout: 30,
            maxTokens: 900,
            temperature: 0.3
        )
    }

    /// Asks the LLM to resolve an ambiguous/uncertain word using recent context words.
    public func disambiguateWord(
        original: String,
        candidate: String,
        currentLanguage: LayoutLanguage,
        contextWords: [String],
        config: AIConfig,
        apiKey: String?
    ) async throws -> AIDisambiguationDecision {
        let systemPrompt = """
        You are a keyboard layout switcher disambiguator for Russian (ru) and English (en).
        Decide whether the typed token was intended in the current layout ("keep") or typed in the wrong layout ("switch").
        Return ONLY valid JSON: {"action":"keep"|"switch","language":"ru"|"en","teach_rule":true|false}
        Set teach_rule=true only if this word/pair is unambiguous across contexts.
        """

        let ctx = contextWords.isEmpty ? "(none)" : contextWords.joined(separator: " ")
        let userPrompt = """
        Current layout: \(currentLanguage.rawValue)
        Recent context: \(ctx)
        Typed token: "\(original)"
        Converted to \(currentLanguage.opposite.rawValue): "\(candidate)"
        """

        let raw = try await sendChat(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            config: config,
            apiKey: apiKey,
            timeout: 3.0,
            maxTokens: 80
        )

        let jsonStr = Self.extractJSONObject(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let parsed = try? JSONDecoder().decode(AIDisambiguationDecision.self, from: data) else {
            throw AILearningError.invalidResponse(raw)
        }
        return parsed
    }

    /// Analyzes accumulated user feedback & uncertain words to distill compact offline rules for NewPunto.
    public func trainOnJournal(
        events: [LearningEvent],
        existingExceptions: [String],
        config: AIConfig,
        apiKey: String?
    ) async throws -> AITrainingBatch {
        guard !events.isEmpty else {
            return AITrainingBatch(summary: "Журнал обучения пуст — пока нечего анализировать.")
        }

        // Aggregate events compactly so prompt stays small and token-efficient
        var grouped: [String: (event: LearningEvent, count: Int)] = [:]
        for ev in events {
            let k = "\(ev.outcome.rawValue)|\(ev.fromLanguage.rawValue)|\(ev.original.lowercased())|\(ev.candidate.lowercased())"
            if let existing = grouped[k] {
                grouped[k] = (existing.event, existing.count + 1)
            } else {
                grouped[k] = (ev, 1)
            }
        }

        let summaryLines = grouped.values
            .sorted { $0.count > $1.count }
            .prefix(80)
            .map { item -> String in
                let ev = item.event
                let ctx = ev.contextWords.isEmpty ? "" : " ctx=[\(ev.contextWords.joined(separator: " "))]"
                return "- \(ev.outcome.rawValue) x\(item.count): lang=\(ev.fromLanguage.rawValue) typed=\"\(ev.original)\" alt=\"\(ev.candidate)\"\(ctx)"
            }
            .joined(separator: "\n")

        let systemPrompt = """
        You tune an offline Russian<->English keyboard layout switcher (like Punto Switcher).
        Given user feedback events:
        - undoneAutoSwitch: switcher switched `typed`->`alt`, but user pressed Undo (false positive!).
        - manualConversion: switcher missed switching `typed`->`alt`, user converted it manually (false negative!).
        - uncertainSkipped: detector was unsure about `typed` vs `alt`.

        Extract compact deterministic rules. Return ONLY valid JSON matching this schema:
        {
          "addExceptions": ["words that must never auto-switch (lowercase)"],
          "addRussianWords": ["valid Russian words/slang/terms missing from dictionary (lowercase)"],
          "addEnglishWords": ["valid English words/acronyms/terms missing from dictionary (lowercase)"],
          "addForceRules": [{"source":"wrongly_typed_lowercase","target":"intended_lowercase","toLanguage":"ru"|"en"}],
          "summary": "Short 1-2 sentence Russian summary of what was learned"
        }
        Be conservative: never add force rules for words that are valid in both languages or ambiguous.
        """

        let userPrompt = """
        Existing exceptions: \(existingExceptions.prefix(50).joined(separator: ", "))
        Recent events:
        \(summaryLines)
        """

        let raw = try await sendChat(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            config: config,
            apiKey: apiKey,
            timeout: 35.0,
            maxTokens: 900
        )

        let jsonStr = Self.extractJSONObject(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let batch = try? JSONDecoder().decode(AITrainingBatch.self, from: data) else {
            throw AILearningError.invalidResponse(raw)
        }
        return batch
    }

    /// Converts free-form voice/text user feedback ("он ошибочно переключил слово докер...") into deterministic rules.
    public func interpretUserFeedback(
        feedbackText: String,
        context: FeedbackContext,
        existingExceptions: [String],
        mapper: KeyMapper = KeyMapper(),
        config: AIConfig,
        apiKey: String?
    ) async throws -> AITrainingBatch {
        let systemPrompt = """
        You configure an offline Russian<->English keyboard layout switcher (NewPunto).
        The user just dictated or typed a natural-language correction / complaint about where NewPunto made a mistake or should behave differently.
        Translate their feedback + context into deterministic local rules.

        Return ONLY valid JSON matching this schema:
        {
          "addExceptions": ["lowercase words that must NEVER auto-switch"],
          "removeExceptions": ["lowercase words to remove from exceptions if user wants them switched again"],
          "addRussianWords": ["valid lowercase Russian words/slang/terms missing from dictionary"],
          "addEnglishWords": ["valid lowercase English words/terms missing from dictionary"],
          "addForceRules": [{"source":"wrongly_typed_lowercase","target":"intended_lowercase","toLanguage":"ru"|"en"}],
          "addExcludedBundleIds": ["bundle IDs to exclude ONLY if user explicitly asked to disable switching in the active app"],
          "summary": "Short 1-sentence Russian confirmation of what rule was added"
        }

        Rules:
        - If user says "не переключай <word>" or "ошибочно переключило <word>", add <word> (and its opposite-layout form if appropriate) to addExceptions AND add <word> to addRussianWords or addEnglishWords depending on its script!
        - If user says "переключай <wrong> на <right>" or "не переключило <wrong>", add a force rule.
        - If user says "отключи в этой программе/приложении", include the provided Frontmost App Bundle ID in addExcludedBundleIds.
        - Do not invent bundle IDs that weren't provided in context.
        """

        let selText = context.selectedText ?? "(none)"
        let selConverted = context.selectedText.map {
            let dom = KeyMapper.dominantLanguage(in: $0) ?? .english
            return mapper.convert(text: $0, to: dom.opposite)
        } ?? "(none)"

        let lastWord = context.lastTypedWord ?? "(none)"
        let lastCand = context.lastConvertedCandidate ?? "(none)"
        let appInfo = [context.frontmostAppName, context.frontmostBundleId]
            .compactMap { $0 }
            .joined(separator: " / ")

        let userPrompt = """
        User feedback: "\(feedbackText)"

        Context at the moment of feedback:
        - Active app: \(appInfo.isEmpty ? "(unknown)" : appInfo)
        - Selected text: "\(selText)" (opposite layout: "\(selConverted)")
        - Last typed/switched word: "\(lastWord)" -> "\(lastCand)"
        - Recent words: \(context.contextWords.isEmpty ? "(none)" : context.contextWords.joined(separator: " "))
        - Existing exceptions sample: \(existingExceptions.prefix(40).joined(separator: ", "))
        """

        let raw = try await sendChat(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            config: config,
            apiKey: apiKey,
            timeout: 25.0,
            maxTokens: 700
        )

        let jsonStr = Self.extractJSONObject(from: raw)
        guard let data = jsonStr.data(using: .utf8),
              let batch = try? JSONDecoder().decode(AITrainingBatch.self, from: data) else {
            throw AILearningError.invalidResponse(raw)
        }
        return batch
    }

    private func sendChat(
        systemPrompt: String,
        userPrompt: String,
        config: AIConfig,
        apiKey: String?,
        timeout: TimeInterval,
        maxTokens: Int
    ) async throws -> String {
        try await sendChatMessages(
            messages: [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ],
            config: config,
            apiKey: apiKey,
            timeout: timeout,
            maxTokens: maxTokens,
            temperature: 0.0
        )
    }

    private func sendChatMessages(
        messages: [[String: String]],
        config: AIConfig,
        apiKey: String?,
        timeout: TimeInterval,
        maxTokens: Int,
        temperature: Double
    ) async throws -> String {
        guard let url = URL(string: config.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "http" || url.scheme == "https" else {
            throw AILearningError.invalidEndpoint
        }

        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if config.provider.requiresAPIKey && trimmedKey.isEmpty {
            throw AILearningError.missingAPIKey
        }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !trimmedKey.isEmpty {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }

        let payload: [String: Any] = [
            "model": config.modelName,
            "temperature": temperature,
            "max_tokens": maxTokens,
            "messages": messages
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AILearningError.invalidResponse("No HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AILearningError.httpError(http.statusCode, body)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AILearningError.invalidResponse(String(data: data, encoding: .utf8) ?? "")
        }
        return content
    }

    public static func extractJSONObject(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let firstBrace = trimmed.firstIndex(of: "{"),
           let lastBrace = trimmed.lastIndex(of: "}"),
           firstBrace <= lastBrace {
            return String(trimmed[firstBrace...lastBrace])
        }
        return trimmed
    }
}

/// Offline rule extractor for natural voice/text feedback when no cloud/local LLM is connected.
public enum LocalFeedbackInterpreter {
    private static let stopWords: Set<String> = [
        "не", "надо", "нужно", "переключай", "переключать", "переключило", "переключил",
        "ошибочно", "ошибка", "зря", "слово", "слова", "это", "тут", "здесь", "когда",
        "я", "пишу", "в", "на", "и", "или", "для", "в", "исключения", "исключение",
        "добавь", "запомни", "что", "всегда", "исправляй", "переводи", "русский", "русское",
        "английский", "английское", "словарь", "приложении", "программе", "этом", "этой",
        "пожалуйста", "почему", "он", "она", "оно", "отключи", "выключи", "убери"
    ]

    public static func interpret(
        feedbackText: String,
        context: FeedbackContext,
        mapper: KeyMapper = KeyMapper()
    ) -> AITrainingBatch {
        let lower = feedbackText.lowercased()

        // 1. Check if user asked to disable in active app
        if (lower.contains("приложени") || lower.contains("программ")) &&
           (lower.contains("отключ") || lower.contains("не переключ") || lower.contains("исключ")),
           let bundleId = context.frontmostBundleId, !bundleId.isEmpty {
            let appLabel = context.frontmostAppName ?? bundleId
            return AITrainingBatch(
                addExcludedBundleIds: [bundleId],
                summary: "Приложение «\(appLabel)» добавлено в исключения (локально)."
            )
        }

        // 2. Extract explicitly quoted tokens first («...» or "..." or '...'), else fallback to context word or meaningful tokens
        var extractedWords = extractQuotedWords(from: feedbackText)
        if extractedWords.isEmpty {
            if let sel = context.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines),
               !sel.isEmpty, !sel.contains(" ") {
                extractedWords.append(sel.lowercased())
            } else if let last = context.lastTypedWord?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !last.isEmpty {
                extractedWords.append(last.lowercased())
            }
        }
        if extractedWords.isEmpty {
            let tokens = lower
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 2 && !stopWords.contains($0) }
            if let lastToken = tokens.last {
                extractedWords.append(lastToken)
            }
        }

        guard !extractedWords.isEmpty else {
            return AITrainingBatch(summary: "Укажите конкретное слово (или выделите его перед нажатием), чтобы добавить правило.")
        }

        let wantsForceSwitch =
            (lower.contains("всегда переключ") || lower.contains("исправляй") || lower.contains("не переключил")) &&
            !lower.contains("не переключ ")

        if wantsForceSwitch {
            var rules: [LearnedForceRule] = []
            for word in extractedWords {
                let srcLang = KeyMapper.dominantLanguage(in: word) ?? context.lastLanguage ?? .english
                let dstLang = srcLang.opposite
                let converted = mapper.convert(text: word, to: dstLang)
                if converted != word {
                    rules.append(LearnedForceRule(source: word, target: converted, toLanguage: dstLang))
                }
            }
            return AITrainingBatch(
                addForceRules: rules,
                summary: "Добавлено правил автопереключения: \(rules.count) (локально)."
            )
        }

        // Default safe interpretation: protect the mentioned words from false switching + add to vocabulary
        var ruWords: [String] = []
        var enWords: [String] = []
        for word in extractedWords {
            if KeyMapper.containsCyrillic(word) { ruWords.append(word) }
            if KeyMapper.containsLatin(word) { enWords.append(word) }
        }

        return AITrainingBatch(
            addExceptions: extractedWords,
            addRussianWords: ruWords,
            addEnglishWords: enWords,
            summary: "Добавлено в исключения (не переключать): \(extractedWords.joined(separator: ", "))."
        )
    }

    private static func extractQuotedWords(from text: String) -> [String] {
        let pattern = #"[\"«']([^\"»'\n]{2,32})[\"»']"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            guard m.numberOfRanges >= 2 else { return nil }
            return ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }
}
