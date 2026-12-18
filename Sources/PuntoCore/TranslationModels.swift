import Foundation
import NaturalLanguage

/// Supported translation target languages (42 languages + Auto).
public enum TranslationDestination: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto, ru, en, zh, ko, de, fr, es, it, tr, ja
    case ar, pt, hi, th, vi, idn = "id", he, fa, ka, hy, az, kk, uz, ky, tg
    case be, uk, pl, cs, sr, ro, bg, el, hu, nl, sv, fi, da, no, ms

    public var id: String { rawValue }
    public static var languages: [TranslationDestination] { allCases.filter { $0 != .auto } }
    public static var fromRussianOptions: [TranslationDestination] { languages.filter { $0 != .ru } }

    public var title: String {
        self == .auto ? "Авто" : Self.languageName(rawValue)
    }

    public var englishName: String {
        if self == .zh { return "Simplified Chinese" }
        return Locale(identifier: "en_US").localizedString(forLanguageCode: rawValue) ?? rawValue
    }

    public var foreign: TranslationDestination {
        (self == .auto || self == .ru) ? .en : self
    }

    public func instruction(fromRussian: TranslationDestination = .en) -> String {
        if self == .auto {
            let other = fromRussian.foreign
            return "If the original is primarily Russian (ru), translate into \(other.englishName) and use yy=\(other.rawValue). Otherwise translate into Russian and use yy=ru, regardless of the source language."
        }
        return "Translate into \(englishName) and use yy=\(rawValue). If already in \(englishName), preserve the text."
    }

    public func resolved(for source: String?, fromRussian: TranslationDestination = .en) -> TranslationDestination {
        self == .auto ? (source == "ru" ? fromRussian.foreign : .ru) : self
    }

    public static func languageName(_ code: String?) -> String {
        guard let code, code != "und",
              let local = Locale(identifier: "ru_RU").localizedString(forLanguageCode: code) else {
            return "Оригинал"
        }
        return local.prefix(1).uppercased() + local.dropFirst()
    }
}

/// Writing style options for translation.
public enum TranslationStyle: String, Identifiable, CaseIterable, Codable, Sendable {
    case normal, business, informal, literal

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .normal: return "Обычный"
        case .business: return "Деловой"
        case .informal: return "Разговорный"
        case .literal: return "Дословный"
        }
    }

    public var instruction: String {
        switch self {
        case .normal:
            return "Use idiomatic, natural wording. Match the source tone and register."
        case .business:
            return "Use concise, courteous professional business language. Do not add greetings, promises or sign-offs."
        case .informal:
            return "Use conversational, everyday phrasing suited to a personal message. Do not invent jokes, emojis or slang."
        case .literal:
            return "Translate as literally as possible while remaining grammatical. Preserve clause order and terminology, without paraphrase."
        }
    }
}

/// Carbon hotkey combination for translation commands.
public struct TranslationKeyCombo: Equatable, Codable, Hashable, Sendable {
    public let code: UInt32
    public let modifiers: UInt32

    public init(code: UInt32, modifiers: UInt32) {
        self.code = code
        self.modifiers = modifiers
    }

    public static let keys: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
        22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "−", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 49: "Пробел", 50: "`", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1"
    ]

    public var title: String {
        // Carbon modifier masks: controlKey=4096 (0x1000), optionKey=2048 (0x800), shiftKey=512 (0x200), cmdKey=256 (0x100)
        var parts = ""
        if modifiers & 4096 != 0 { parts += "⌃" }
        if modifiers & 2048 != 0 { parts += "⌥" }
        if modifiers & 512 != 0 { parts += "⇧" }
        if modifiers & 256 != 0 { parts += "⌘" }
        return parts + (Self.keys[code] ?? "?")
    }

    // Default combinations matching QuickTranslate: ⌃⌥T, ⌃⌥R, ⌃⌥E, ⌃⌥S
    // controlKey | optionKey = 4096 | 2048 = 6144
    public static let defaultTranslate = TranslationKeyCombo(code: 17, modifiers: 6144) // ⌃⌥T
    public static let defaultRussian   = TranslationKeyCombo(code: 15, modifiers: 6144) // ⌃⌥R
    public static let defaultEnglish   = TranslationKeyCombo(code: 14, modifiers: 6144) // ⌃⌥E
    public static let defaultCapture   = TranslationKeyCombo(code: 1, modifiers: 6144)  // ⌃⌥S
}

public enum TranslationCommand: Int, CaseIterable, Identifiable, Sendable {
    case translate = 1
    case russian = 2
    case english = 3
    case capture = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .translate: return "Перевести выделение / буфер"
        case .russian: return "Перевести на русский"
        case .english: return "Перевести на английский"
        case .capture: return "Перевести область экрана (OCR)"
        }
    }

    public var defaultCombo: TranslationKeyCombo {
        switch self {
        case .translate: return .defaultTranslate
        case .russian: return .defaultRussian
        case .english: return .defaultEnglish
        case .capture: return .defaultCapture
        }
    }
}

/// Persisted translator preferences stored inside PuntoSettings.
public struct TranslationConfig: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var target: TranslationDestination
    public var fromRussian: TranslationDestination
    public var style: TranslationStyle
    public var closeOnCopy: Bool
    public var fontSize: Double
    public var comboTranslate: TranslationKeyCombo
    public var comboRussian: TranslationKeyCombo
    public var comboEnglish: TranslationKeyCombo
    public var comboCapture: TranslationKeyCombo

    public init(
        isEnabled: Bool = true,
        target: TranslationDestination = .auto,
        fromRussian: TranslationDestination = .en,
        style: TranslationStyle = .normal,
        closeOnCopy: Bool = true,
        fontSize: Double = 16.0,
        comboTranslate: TranslationKeyCombo = .defaultTranslate,
        comboRussian: TranslationKeyCombo = .defaultRussian,
        comboEnglish: TranslationKeyCombo = .defaultEnglish,
        comboCapture: TranslationKeyCombo = .defaultCapture
    ) {
        self.isEnabled = isEnabled
        self.target = target
        self.fromRussian = fromRussian
        self.style = style
        self.closeOnCopy = closeOnCopy
        self.fontSize = fontSize
        self.comboTranslate = comboTranslate
        self.comboRussian = comboRussian
        self.comboEnglish = comboEnglish
        self.comboCapture = comboCapture
    }

    public func combo(for command: TranslationCommand) -> TranslationKeyCombo {
        switch command {
        case .translate: return comboTranslate
        case .russian: return comboRussian
        case .english: return comboEnglish
        case .capture: return comboCapture
        }
    }

    public mutating func setCombo(_ combo: TranslationKeyCombo, for command: TranslationCommand) {
        switch command {
        case .translate: comboTranslate = combo
        case .russian: comboRussian = combo
        case .english: comboEnglish = combo
        case .capture: comboCapture = combo
        }
    }
}

/// Input material to translate (text or screenshot PNG).
public enum TranslationMaterial: Sendable {
    case text(String)
    case picture(Data)

    public var detectedLanguage: String? {
        guard case .text(let text) = self else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2000)))
        return recognizer.dominantLanguage?.rawValue.components(separatedBy: "-").first
    }

    public var bytesAllowed: Bool {
        switch self {
        case .text(let text): return text.utf8.count <= 100_000
        case .picture(let data): return data.count <= 24 * 1024 * 1024
        }
    }
}

/// Parsed translation response with [[source>target]] envelope stripped.
public struct TranslationOutput: Equatable, Sendable {
    public var source: String?
    public var target: TranslationDestination
    public var text: String

    public init(source: String?, target: TranslationDestination, text: String) {
        self.source = source
        self.target = target
        self.text = text
    }

    public static func parse(
        _ raw: String,
        fallback: String?,
        requested: TranslationDestination,
        fromRussian: TranslationDestination = .en,
        final: Bool
    ) throws -> TranslationOutput {
        var result = TranslationOutput(
            source: fallback,
            target: requested.resolved(for: fallback, fromRussian: fromRussian),
            text: ""
        )
        let string = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if string == "[[empty]]" {
            if final { throw TranslationError.emptyImage }
            return result
        }
        if !final && string.hasPrefix("[") && !string.contains("]]") && string.count < 26 {
            return result
        }
        if string.hasPrefix("[["),
           let end = string.range(of: "]]"),
           string.distance(from: string.startIndex, to: end.lowerBound) < 21
        {
            let fields = string[..<end.lowerBound].dropFirst(2).lowercased().split(separator: ">")
            if fields.count == 2,
               let target = TranslationDestination(rawValue: String(fields[1])),
               target != .auto,
               (2...3).contains(fields[0].count),
               fields[0].allSatisfy({ $0.isASCII && $0.isLetter })
            {
                result.source = (fields[0] == "und") ? fallback : String(fields[0])
                result.target = target
                result.text = string[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                result.text = string
            }
        } else {
            result.text = string
        }

        if final && result.text.isEmpty {
            throw TranslationError.invalidResponse
        }
        return result
    }
}

public enum TranslationError: Error, LocalizedError, Equatable, Sendable {
    case noKey
    case invalidKey
    case balance
    case server
    case busy
    case format
    case partial
    case emptyImage
    case connection
    case tooLong
    case badImage
    case clipboard
    case confidential
    case cannotCapture
    case permission
    case accessibility
    case invalidResponse
    case rejected

    public var errorDescription: String? {
        switch self {
        case .noKey:
            return "Добавьте API-ключ (DeepSeek / OpenAI / Gemini) или включите Ollama во вкладке «ИИ»."
        case .invalidKey:
            return "Провайдер отклонил API-ключ. Проверьте ключ во вкладке «ИИ»."
        case .balance:
            return "Недостаточно средств на балансе API."
        case .server:
            return "Сервис перевода временно недоступен. Повторите попытку позже."
        case .busy:
            return "Слишком много запросов. Повторите через минуту."
        case .format:
            return "Запрос отклонён сервером. Попробуйте перевести фрагмент поменьше."
        case .partial:
            return "Перевод прервался. Повторите запрос или переведите текст частями."
        case .emptyImage:
            return "На снимке не удалось найти текст. Выберите более чёткую область."
        case .connection:
            return "Нет связи с сервером ИИ. Проверьте интернет и настройки во вкладке «ИИ»."
        case .tooLong:
            return "Слишком большой фрагмент. Выберите часть текста или изображения."
        case .badImage:
            return "Не удалось обработать изображение."
        case .clipboard:
            return "Выделите текст или скопируйте текст/снимок в буфер, затем повторите сочетание."
        case .confidential:
            return "Похоже, это API-ключ или конфиденциальные данные. Отправка отменена."
        case .cannotCapture:
            return "Снимок не получен. Проверьте разрешение на запись экрана в macOS."
        case .permission:
            return "Разрешите NewPunto «Запись экрана» в Системных настройках (или скопируйте снимок через ⇧⌃⌘4 в буфер)."
        case .accessibility:
            return "Нет прав на чтение выделенного текста («Обход защиты системы и приложений» / «Универсальный доступ»). Выдайте права или сначала скопируйте текст через ⌘C."
        case .invalidResponse:
            return "Сервис не вернул перевод. Попробуйте ещё раз."
        case .rejected:
            return "Сервис отклонил перевод этого фрагмента."
        }
    }

    public static func forStatus(_ code: Int) -> TranslationError {
        switch code {
        case 401, 403: return .invalidKey
        case 402: return .balance
        case 413: return .tooLong
        case 429: return .busy
        case 400, 422: return .format
        default: return .server
        }
    }

    public static func from(_ error: Error) -> TranslationError {
        (error as? TranslationError) ?? .connection
    }
}

/// SSE stream line decoder for OpenAI-compatible Chat Completions.
public struct TranslationStreamDecoder: Sendable {
    public private(set) var text = ""
    public private(set) var endSeen = false
    public private(set) var done = false

    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta?
            let finish_reason: String?
        }
        let choices: [Choice]?
    }

    public init() {}

    public mutating func accept(_ line: String) throws -> Bool {
        guard line.hasPrefix("data:") else { return false }
        let item = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
        if item == "[DONE]" {
            done = true
            return false
        }
        if item.isEmpty { return false }

        guard let event = try? JSONDecoder().decode(Chunk.self, from: Data(item.utf8)),
              let choices = event.choices else {
            throw TranslationError.invalidResponse
        }
        guard let first = choices.first else { return false }

        if let finish = first.finish_reason {
            switch finish {
            case "stop":
                endSeen = true
            case "content_filter":
                throw TranslationError.rejected
            default:
                throw TranslationError.partial
            }
        }
        if let part = first.delta?.content, !part.isEmpty {
            text.append(part)
            return true
        }
        return false
    }

    public func finish() throws -> String {
        guard done || endSeen else { throw TranslationError.partial }
        guard !text.isEmpty else { throw TranslationError.invalidResponse }
        return text
    }
}
