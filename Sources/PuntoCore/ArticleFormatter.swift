import Foundation

/// Structured representation of a translated (or source) article for clean rich rendering
/// and clean structured plain-text / RTF copying.
public enum ArticleInlineSpan: Equatable, Sendable {
    case plain(String)
    case bold(String)
    case italic(String)
    case code(String)

    public var text: String {
        switch self {
        case .plain(let s), .bold(let s), .italic(let s), .code(let s):
            return s
        }
    }
}

public enum ArticleBlock: Equatable, Sendable {
    case heading(level: Int, spans: [ArticleInlineSpan])
    case paragraph(spans: [ArticleInlineSpan])
    case bulletItem(spans: [ArticleInlineSpan])
    case numberedItem(marker: String, spans: [ArticleInlineSpan])
    case quote(spans: [ArticleInlineSpan])
    case codeBlock(lines: [String])

    public var isListItem: Bool {
        switch self {
        case .bulletItem, .numberedItem:
            return true
        default:
            return false
        }
    }
}

public enum ArticleDocumentParser {
    /// Parses Markdown-lite and plain structured prose into typed article blocks.
    /// Tolerates partial/unfinished streaming chunks gracefully.
    public static func parse(_ raw: String) -> [ArticleBlock] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [ArticleBlock] = []
        var paragraphBuffer: [String] = []
        var inCodeFence = false
        var codeLines: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n")
            paragraphBuffer.removeAll(keepingCapacity: true)
            let trimmed = joined.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            // Standalone bold line like "**Key Takeaways**" -> treat as clean subheading
            if !trimmed.contains("\n"),
               trimmed.count <= 90,
               let innerBold = standaloneBoldHeading(trimmed) {
                blocks.append(.heading(level: 3, spans: [.plain(innerBold)]))
            } else {
                blocks.append(.paragraph(spans: parseInline(trimmed)))
            }
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if inCodeFence {
                    blocks.append(.codeBlock(lines: codeLines))
                    codeLines.removeAll(keepingCapacity: true)
                    inCodeFence = false
                } else {
                    flushParagraph()
                    inCodeFence = true
                }
                continue
            }

            if inCodeFence {
                codeLines.append(rawLine)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            // Horizontal rules (---, ***, ___) are skipped cleanly as visual paragraph breaks
            if isHorizontalRule(trimmed) {
                flushParagraph()
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, spans: parseInline(heading.text)))
                continue
            }

            if let bullet = parseBulletItem(trimmed) {
                flushParagraph()
                blocks.append(.bulletItem(spans: parseInline(bullet)))
                continue
            }

            if let numbered = parseNumberedItem(trimmed) {
                flushParagraph()
                blocks.append(.numberedItem(marker: numbered.marker, spans: parseInline(numbered.text)))
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                let quoteBody = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                if !quoteBody.isEmpty {
                    blocks.append(.quote(spans: parseInline(quoteBody)))
                }
                continue
            }

            paragraphBuffer.append(trimmed)
        }

        if inCodeFence && !codeLines.isEmpty {
            blocks.append(.codeBlock(lines: codeLines))
        }
        flushParagraph()

        return blocks
    }

    /// Formats parsed blocks back into clean, readable plain text (with `•` bullets,
    /// `1.` numbering, blank lines between sections/paragraphs, and no raw `**`/`###` markers).
    public static func cleanPlainText(from raw: String) -> String {
        let blocks = parse(raw)
        guard !blocks.isEmpty else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var parts: [String] = []
        for (idx, block) in blocks.enumerated() {
            let rendered: String
            switch block {
            case .heading(_, let spans):
                rendered = spans.map(\.text).joined()
            case .paragraph(let spans):
                rendered = spans.map(\.text).joined()
            case .bulletItem(let spans):
                rendered = "• " + spans.map(\.text).joined()
            case .numberedItem(let marker, let spans):
                rendered = "\(marker) " + spans.map(\.text).joined()
            case .quote(let spans):
                rendered = "> " + spans.map(\.text).joined()
            case .codeBlock(let lines):
                rendered = lines.joined(separator: "\n")
            }

            if idx > 0 {
                let prevIsList = blocks[idx - 1].isListItem
                let currIsList = block.isListItem
                parts.append((prevIsList && currIsList) ? "\n" : "\n\n")
            }
            parts.append(rendered)
        }
        return parts.joined()
    }

    public static func parseInline(_ input: String) -> [ArticleInlineSpan] {
        var result: [ArticleInlineSpan] = []
        var buffer = ""
        let chars = Array(input)
        var i = 0

        func flushPlain() {
            if !buffer.isEmpty {
                result.append(.plain(buffer))
                buffer.removeAll(keepingCapacity: true)
            }
        }

        while i < chars.count {
            let c = chars[i]

            // Inline code: `...`
            if c == "`" {
                if let close = findClosingSingle(chars, marker: "`", from: i + 1) {
                    flushPlain()
                    result.append(.code(String(chars[(i + 1)..<close])))
                    i = close + 1
                    continue
                }
            }

            // Bold: **...** or __...__
            if (c == "*" || c == "_"), i + 1 < chars.count, chars[i + 1] == c {
                if let close = findClosingDouble(chars, marker: c, from: i + 2) {
                    let inner = String(chars[(i + 2)..<close])
                    if !inner.trimmingCharacters(in: .whitespaces).isEmpty {
                        flushPlain()
                        result.append(.bold(inner))
                        i = close + 2
                        continue
                    }
                }
            }

            // Italic: *...* (require non-whitespace adjacent inside)
            if c == "*", i + 1 < chars.count, !chars[i + 1].isWhitespace {
                if let close = findClosingSingle(chars, marker: "*", from: i + 1),
                   close > i + 1,
                   !chars[close - 1].isWhitespace {
                    flushPlain()
                    result.append(.italic(String(chars[(i + 1)..<close])))
                    i = close + 1
                    continue
                }
            }

            buffer.append(c)
            i += 1
        }

        flushPlain()
        return result.isEmpty ? [.plain(input)] : result
    }

    private static func findClosingDouble(_ chars: [Character], marker: Character, from start: Int) -> Int? {
        var j = start
        while j + 1 < chars.count {
            if chars[j] == "\n" { return nil }
            if chars[j] == marker && chars[j + 1] == marker {
                return j
            }
            j += 1
        }
        return nil
    }

    private static func findClosingSingle(_ chars: [Character], marker: Character, from start: Int) -> Int? {
        var j = start
        while j < chars.count {
            if chars[j] == "\n" { return nil }
            if chars[j] == marker {
                return j
            }
            j += 1
        }
        return nil
    }

    private static func standaloneBoldHeading(_ line: String) -> String? {
        guard line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4 else { return nil }
        let inner = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
        guard !inner.isEmpty, !inner.contains("**") else { return nil }
        if let last = inner.last, [".", "!", "?", ";", ","].contains(last) {
            return nil
        }
        return inner
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == "-" } || stripped.allSatisfy { $0 == "*" } || stripped.allSatisfy { $0 == "_" }
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var count = 0
        for ch in line {
            if ch == "#" { count += 1 } else { break }
        }
        guard (1...6).contains(count) else { return nil }
        let after = line.dropFirst(count)
        guard after.first == " " else { return nil }
        let body = after.trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty else { return nil }
        return (min(count, 4), body)
    }

    private static func parseBulletItem(_ line: String) -> String? {
        let prefixes = ["- ", "* ", "+ ", "• ", "· ", "▪ ", "◦ ", "— "]
        for prefix in prefixes where line.hasPrefix(prefix) {
            let body = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return body.isEmpty ? nil : body
        }
        return nil
    }

    private static func parseNumberedItem(_ line: String) -> (marker: String, text: String)? {
        var digitsEnd = line.startIndex
        while digitsEnd < line.endIndex, line[digitsEnd].isNumber {
            digitsEnd = line.index(after: digitsEnd)
        }
        guard digitsEnd > line.startIndex, digitsEnd < line.endIndex else { return nil }
        let numCount = line.distance(from: line.startIndex, to: digitsEnd)
        guard numCount <= 3 else { return nil }

        let punct = line[digitsEnd]
        guard punct == "." || punct == ")" else { return nil }
        let afterPunct = line.index(after: digitsEnd)
        guard afterPunct < line.endIndex, line[afterPunct] == " " else { return nil }

        let marker = String(line[...digitsEnd])
        let body = String(line[line.index(after: afterPunct)...]).trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty else { return nil }
        return (marker, body)
    }
}
