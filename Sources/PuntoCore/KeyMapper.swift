import Foundation

/// Converts keystrokes and strings between English (QWERTY) and Russian (ЙЦУКЕН) layouts.
public final class KeyMapper: @unchecked Sendable {
    private let lock = NSLock()
    private var table: KeyMappingTable
    private var enToRuChar: [Character: Character] = [:]
    private var ruToEnChar: [Character: Character] = [:]

    /// Standard macOS U.S. <-> macOS Russian (ЙЦУКЕН) mapping verified via UCKeyTranslate.
    public static let macOSDefaultTable: KeyMappingTable = {
        let enUnshifted: [UInt16: Character] = [
            50: "`", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0", 27: "-", 24: "=",
            12: "q", 13: "w", 14: "e", 15: "r", 17: "t", 16: "y", 32: "u", 34: "i", 31: "o", 35: "p", 33: "[", 30: "]", 42: "\\",
            0: "a", 1: "s", 2: "d", 3: "f", 5: "g", 4: "h", 38: "j", 40: "k", 37: "l", 41: ";", 39: "'",
            6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 45: "n", 46: "m", 43: ",", 47: ".", 44: "/"
        ]
        let enShifted: [UInt16: Character] = [
            50: "~", 18: "!", 19: "@", 20: "#", 21: "$", 23: "%", 22: "^", 26: "&", 28: "*", 25: "(", 29: ")", 27: "_", 24: "+",
            12: "Q", 13: "W", 14: "E", 15: "R", 17: "T", 16: "Y", 32: "U", 34: "I", 31: "O", 35: "P", 33: "{", 30: "}", 42: "|",
            0: "A", 1: "S", 2: "D", 3: "F", 5: "G", 4: "H", 38: "J", 40: "K", 37: "L", 41: ":", 39: "\"",
            6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 45: "N", 46: "M", 43: "<", 47: ">", 44: "?"
        ]
        let ruUnshifted: [UInt16: Character] = [
            50: "]", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0", 27: "-", 24: "=",
            12: "й", 13: "ц", 14: "у", 15: "к", 17: "е", 16: "н", 32: "г", 34: "ш", 31: "щ", 35: "з", 33: "х", 30: "ъ", 42: "ё",
            0: "ф", 1: "ы", 2: "в", 3: "а", 5: "п", 4: "р", 38: "о", 40: "л", 37: "д", 41: "ж", 39: "э",
            6: "я", 7: "ч", 8: "с", 9: "м", 11: "и", 45: "т", 46: "ь", 43: "б", 47: "ю", 44: "/"
        ]
        let ruShifted: [UInt16: Character] = [
            50: "[", 18: "!", 19: "\"", 20: "№", 21: "%", 23: ":", 22: ",", 26: ".", 28: ";", 25: "(", 29: ")", 27: "_", 24: "+",
            12: "Й", 13: "Ц", 14: "У", 15: "К", 17: "Е", 16: "Н", 32: "Г", 34: "Ш", 31: "Щ", 35: "З", 33: "Х", 30: "Ъ", 42: "Ё",
            0: "Ф", 1: "Ы", 2: "В", 3: "А", 5: "П", 4: "Р", 38: "О", 40: "Л", 37: "Д", 41: "Ж", 39: "Э",
            6: "Я", 7: "Ч", 8: "С", 9: "М", 11: "И", 45: "Т", 46: "Ь", 43: "Б", 47: "Ю", 44: "?"
        ]
        return KeyMappingTable(
            enUnshifted: enUnshifted,
            enShifted: enShifted,
            ruUnshifted: ruUnshifted,
            ruShifted: ruShifted
        )
    }()

    public init(table: KeyMappingTable = KeyMapper.macOSDefaultTable) {
        self.table = table
        rebuildCharMaps()
    }

    public func updateTable(_ newTable: KeyMappingTable) {
        lock.lock()
        defer { lock.unlock() }
        self.table = newTable
        rebuildCharMapsLocked()
    }

    private func rebuildCharMaps() {
        lock.lock()
        defer { lock.unlock() }
        rebuildCharMapsLocked()
    }

    private func rebuildCharMapsLocked() {
        var enToRu: [Character: Character] = [:]
        var ruToEn: [Character: Character] = [:]

        // Process letters and non-ambiguous pairs first, prioritizing letters over symbols
        let pairs: [([UInt16: Character], [UInt16: Character])] = [
            (table.enUnshifted, table.ruUnshifted),
            (table.enShifted, table.ruShifted)
        ]

        for (enMap, ruMap) in pairs {
            for (code, enChar) in enMap {
                guard let ruChar = ruMap[code] else { continue }
                if enChar == ruChar { continue }
                // Avoid overwriting letter-to-symbol mappings with symbol-to-symbol collisions
                // e.g. on macOS Russian, key 50 is ` -> ], whereas key 30 is ] -> ъ
                if enToRu[enChar] == nil || Self.isWordLetter(ruChar) {
                    enToRu[enChar] = ruChar
                }
                if ruToEn[ruChar] == nil || Self.isWordLetter(enChar) {
                    ruToEn[ruChar] = enChar
                }
            }
        }

        // Handle macOS vs Windows `ё` fallback if user pastes text typed elsewhere
        if enToRu["`"] == nil { enToRu["`"] = "ё" }
        if enToRu["~"] == nil { enToRu["~"] = "Ё" }

        self.enToRuChar = enToRu
        self.ruToEnChar = ruToEn
    }

    /// Converts captured keystrokes accurately using physical keyCode and Shift state.
    public func convert(keyStrokes: [KeyStroke], to target: LayoutLanguage) -> String {
        lock.lock()
        let currentTable = self.table
        let charMap = (target == .russian) ? self.enToRuChar : self.ruToEnChar
        lock.unlock()

        var result = ""
        result.reserveCapacity(keyStrokes.count)
        for stroke in keyStrokes {
            let map: [UInt16: Character]
            switch (target, stroke.isShift) {
            case (.english, false): map = currentTable.enUnshifted
            case (.english, true): map = currentTable.enShifted
            case (.russian, false): map = currentTable.ruUnshifted
            case (.russian, true): map = currentTable.ruShifted
            }
            if let mapped = map[stroke.keyCode] {
                result.append(mapped)
            } else {
                for ch in stroke.unicode {
                    result.append(charMap[ch] ?? ch)
                }
            }
        }
        return result
    }

    /// Converts an arbitrary string from one layout to the other character-by-character.
    public func convert(text: String, to target: LayoutLanguage) -> String {
        lock.lock()
        let map = (target == .russian) ? self.enToRuChar : self.ruToEnChar
        lock.unlock()

        var result = ""
        result.reserveCapacity(text.count)
        for ch in text {
            result.append(map[ch] ?? ch)
        }
        return result
    }

    /// Returns true if the physical keyCode can produce a letter in EITHER layout.
    /// Crucial for tracking keys like `[`, `]`, `;`, `'`, `,`, `.`, `\` which are punctuation in EN
    /// and letters (`х`, `ъ`, `ж`, `э`, `б`, `ю`, `ё`) in RU.
    public func isPotentialWordKey(keyCode: UInt16, isShift: Bool) -> Bool {
        lock.lock()
        let t = self.table
        lock.unlock()

        let enChar = isShift ? t.enShifted[keyCode] : t.enUnshifted[keyCode]
        let ruChar = isShift ? t.ruShifted[keyCode] : t.ruUnshifted[keyCode]
        if let e = enChar, Self.isWordLetter(e) { return true }
        if let r = ruChar, Self.isWordLetter(r) { return true }
        return false
    }

    /// Detects the dominant script in a string (for manual selection conversion).
    public static func dominantLanguage(in text: String) -> LayoutLanguage? {
        var latinCount = 0
        var cyrillicCount = 0
        for scalar in text.unicodeScalars {
            if (0x0041...0x005A).contains(scalar.value) || (0x0061...0x007A).contains(scalar.value) {
                latinCount += 1
            } else if (0x0400...0x04FF).contains(scalar.value) {
                cyrillicCount += 1
            }
        }
        if latinCount == 0 && cyrillicCount == 0 { return nil }
        return cyrillicCount >= latinCount ? .russian : .english
    }

    public static func isWordLetter(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { scalar in
            CharacterSet.letters.contains(scalar)
        }
    }

    public static func containsCyrillic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    public static func containsLatin(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value)
        }
    }
}
