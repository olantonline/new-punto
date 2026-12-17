import Foundation

/// Lightweight statistical and structural language model for English and Russian words.
public enum NgramModel {
    /// Common short English words & tech acronyms that must NEVER be accidentally switched to Russian.
    public static let commonEnglishWords: Set<String> = [
        "a", "an", "as", "at", "be", "by", "do", "go", "he", "hi", "if", "in", "is", "it",
        "me", "my", "no", "of", "oh", "ok", "on", "or", "so", "to", "up", "us", "we",
        "all", "and", "any", "app", "are", "ask", "bad", "big", "bit", "bot", "box", "bug",
        "but", "buy", "can", "car", "cat", "cpu", "css", "cut", "day", "dev", "did", "dir",
        "doc", "dog", "end", "env", "err", "far", "few", "fix", "for", "fun", "get", "git",
        "god", "got", "gpu", "gui", "had", "has", "her", "hey", "him", "his", "hot", "how",
        "ide", "ios", "its", "job", "jpg", "key", "kit", "let", "lib", "log", "lot", "low",
        "mac", "man", "map", "max", "may", "min", "mix", "mod", "net", "new", "not", "now",
        "npm", "off", "old", "one", "ops", "our", "out", "own", "pay", "pdf", "php", "png",
        "put", "ram", "raw", "red", "run", "say", "sdk", "see", "set", "she", "sql", "ssh",
        "ssd", "sum", "sun", "svg", "tab", "tag", "tax", "ten", "the", "top", "try", "two",
        "txt", "url", "usb", "use", "var", "via", "vpn", "way", "web", "who", "why", "win",
        "xml", "yes", "yet", "yml", "you", "zip", "dmg", "pkg", "ipa", "apk", "exe", "cli",
        "api", "jwt", "tls", "ssl", "dns", "tcp", "udp", "ftp", "ssh", "http", "https",
        "json", "yaml", "toml", "html", "sudo", "grep", "curl", "brew", "bash", "zsh",
        "git", "pull", "push", "diff", "code", "test", "main", "init", "true", "false",
        "null", "none", "void", "func", "let", "var", "int", "bool", "str", "list", "dict",
        "self", "this", "that", "with", "from", "have", "what", "when", "will", "your",
        "make", "like", "time", "just", "know", "take", "into", "year", "good", "some",
        "them", "than", "then", "look", "only", "come", "over", "also", "back", "work",
        "well", "even", "want", "give", "most", "very", "much", "need", "help", "home",
        "hello", "world", "apple", "swift", "xcode", "macos", "linux", "email", "slack",
        "zoom", "meet", "file", "open", "save", "quit", "exit", "ping", "port", "host",
        "user", "pass", "auth", "root", "sudo", "find", "read", "edit", "view", "copy",
        "paste", "undo", "redo", "next", "prev", "done", "todo", "fixme", "note", "info",
        "warn", "debug", "build", "clean", "start", "stop", "check", "start", "data",
        "name", "type", "size", "path", "line", "word", "text", "font", "icon", "menu",
        "vs", "id", "io", "ai", "ml", "ui", "ux", "pr", "mr", "os", "tv", "hr", "qa", "pm"
    ]

    /// Common Russian words (including 2-3 letter prepositions/particles/pronouns).
    public static let commonRussianWords: Set<String> = [
        "а", "б", "в", "г", "д", "ж", "з", "и", "к", "о", "с", "у", "я",
        "бы", "во", "вы", "да", "до", "её", "ее", "ей", "ем", "ею", "же", "за", "из",
        "им", "их", "ко", "ли", "мы", "на", "не", "ни", "но", "ну", "об", "ой", "он",
        "от", "по", "со", "та", "те", "то", "ту", "ты", "уж", "эх", "яв",
        "без", "был", "быт", "вам", "вас", "ваш", "вот", "все", "всё", "вся", "где",
        "год", "два", "две", "для", "дня", "дом", "его", "ему", "еще", "ещё", "жиз",
        "или", "ими", "как", "кем", "кто", "куда", "лет", "лиц", "май", "мне", "мог",
        "мои", "мой", "моя", "моё", "мое", "над", "нам", "нас", "наш", "нее", "неё",
        "ней", "нем", "нём", "нет", "них", "ночь", "один", "она", "они", "оно", "под",
        "при", "про", "раз", "сам", "сво", "себ", "сей", "смс", "сон", "сто", "суд",
        "так", "там", "тем", "тех", "тож", "том", "тот", "три", "тут", "уже", "хот",
        "час", "чем", "чём", "что", "чьи", "чьё", "чья", "шаг", "это", "эту", "эти",
        "был", "была", "были", "было", "быть", "будет", "буду", "будем", "будут",
        "ведь", "весь", "время", "всех", "всем", "всего", "всей", "даже", "дело",
        "дела", "день", "дома", "если", "есть", "ещё", "ждет", "ждёт", "жизнь",
        "зачем", "здесь", "знаю", "знать", "идет", "идёт", "или", "иметь", "какой",
        "какая", "какие", "какое", "когда", "кого", "кому", "конечно", "который",
        "кто", "куда", "ладно", "лучше", "люди", "люблю", "мало", "меня", "место",
        "может", "можно", "могу", "можем", "могут", "надо", "наш", "наша", "наши",
        "наше", "нельзя", "ничего", "нового", "новый", "нужно", "очень", "пока",
        "потом", "потому", "почти", "правда", "привет", "просто", "работа", "разве",
        "сразу", "сейчас", "себя", "себе", "сегодня", "сказал", "сказать", "сколько",
        "слово", "снова", "совсем", "спасибо", "стало", "стать", "такой", "такая",
        "такие", "такое", "тебя", "тебе", "теперь", "тогда", "только", "тоже",
        "хорошо", "хочу", "хочет", "хотя", "через", "человек", "чтобы", "чуть",
        "этого", "этом", "этому", "этот", "этой", "этих", "ясно"
    ]

    /// High-frequency Russian bigrams (top ~130 bigrams).
    public static let russianBigrams: Set<String> = [
        "ст", "но", "ен", "то", "на", "ов", "ни", "ра", "во", "ко", "ро", "ос", "по", "пр",
        "ал", "не", "ет", "ор", "ли", "ол", "те", "ка", "ре", "от", "ел", "ан", "ер", "та",
        "ва", "ри", "ин", "ла", "он", "од", "ес", "ом", "ль", "ть", "го", "ло", "ат", "ем",
        "ит", "ак", "за", "де", "ле", "ис", "ся", "об", "ед", "ар", "да", "ил", "ны", "ой",
        "ве", "ме", "до", "тр", "ск", "пе", "ей", "мо", "ми", "ти", "ви", "со", "че", "ди",
        "ая", "ые", "ый", "ий", "их", "ым", "ом", "ам", "ям", "ах", "ях", "ть", "ся", "сь",
        "бы", "вы", "мы", "ты", "ли", "же", "не", "ни", "да", "ну", "уж", "жи", "ши", "ча",
        "ща", "чу", "щу", "чт", "кт", "гд", "вс", "св", "тв", "дв", "зн", "мн", "сл", "сп",
        "см", "сн", "ст", "зд", "вз", "вп", "вр", "гл", "гр", "дл", "др", "жн", "зв", "кл",
        "кр", "кн", "мг", "мл", "нр", "об", "оп", "оч", "пл", "пн", "под", "при", "про", "раз",
        "ру", "са", "се", "си", "ту", "уч", "хо", "це", "чи", "ше", "эк", "эт", "ющ", "ящ",
        "бь", "вь", "дь", "жь", "зь", "ль", "мь", "нь", "пь", "рь", "сь", "ть", "фь", "чь", "шь", "щь",
        "ье", "ьё", "ьи", "ьо", "ью", "ья", "ъе", "ъё", "ъю", "ъя", "яя", "ее", "ии", "оо", "аа", "сс", "нн", "тт", "лл", "мм", "рр", "кк", "пп"
    ]

    /// High-frequency English bigrams (top ~130 bigrams).
    public static let englishBigrams: Set<String> = [
        "th", "he", "in", "er", "an", "re", "on", "at", "en", "nd", "ti", "es", "or", "te",
        "of", "ed", "is", "it", "al", "ar", "st", "to", "nt", "ng", "se", "ha", "as", "ou",
        "io", "le", "ve", "co", "me", "de", "hi", "ri", "ro", "ic", "ne", "ea", "ra", "ce",
        "li", "ch", "ll", "be", "ma", "si", "om", "ur", "ca", "el", "ta", "la", "ns", "di",
        "fo", "ho", "pe", "ec", "pr", "no", "ct", "us", "ac", "ot", "il", "tr", "ly", "nc",
        "et", "ut", "ss", "so", "rs", "un", "lo", "wa", "ge", "ie", "wh", "ee", "wi", "em",
        "ad", "ol", "rt", "po", "we", "na", "ul", "ni", "ts", "ow", "ew", "ay", "ey", "oy",
        "ai", "ei", "oi", "au", "ou", "sh", "ph", "gh", "ck", "qu", "oo", "pp", "tt", "ff",
        "rr", "nn", "mm", "dd", "gg", "bb", "pl", "bl", "cl", "fl", "gl", "sl", "br", "cr",
        "dr", "fr", "gr", "sp", "sw", "sk", "sm", "sn", "tw", "kn", "wr", "sc", "my", "by", "up", "if", "do", "go", "ok"
    ]

    private static let russianVowels: Set<Character> = ["а", "е", "ё", "и", "о", "у", "ы", "э", "ю", "я"]
    private static let englishVowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]

    /// Checks whether a word contains characters/sequences that are structurally impossible in Russian.
    public static func hasImpossibleRussianStructure(_ word: String) -> Bool {
        let lower = word.lowercased()
        let chars = Array(lower)
        guard !chars.isEmpty else { return false }

        // Words containing non-Cyrillic letters/punctuation inside (other than hyphen/apostrophe)
        for ch in chars {
            if !isCyrillicLetter(ch) && ch != "-" {
                return true
            }
        }

        // Cannot start with ь, ъ, ы (for normal words)
        if chars[0] == "ь" || chars[0] == "ъ" || chars[0] == "ы" {
            return true
        }

        // ь or ъ cannot follow a vowel or another ь/ъ
        for i in 1..<chars.count {
            let prev = chars[i - 1]
            let curr = chars[i]
            if (curr == "ь" || curr == "ъ") && (russianVowels.contains(prev) || prev == "ь" || prev == "ъ") {
                return true
            }
            if curr == "ы" && (prev == "ж" || prev == "ш" || prev == "ч" || prev == "щ" || prev == "й") {
                return true
            }
            // Impossible pairs in Russian words
            let pair = String([prev, curr])
            if impossibleRussianPairs.contains(pair) {
                return true
            }
        }

        // 5+ consonants in a row (very rare in Russian, e.g. контрвстреча has 5 at boundary, but 6+ is almost always wrong layout)
        var consRun = 0
        var vowelRun = 0
        for ch in chars where isCyrillicLetter(ch) {
            if russianVowels.contains(ch) {
                vowelRun += 1
                consRun = 0
                if vowelRun >= 4 { return true }
            } else {
                consRun += 1
                vowelRun = 0
                if consRun >= 5 { return true }
            }
        }

        return false
    }

    /// Checks whether a word contains characters/sequences that are structurally impossible in English.
    public static func hasImpossibleEnglishStructure(_ word: String) -> Bool {
        let lower = word.lowercased()
        let chars = Array(lower)
        guard !chars.isEmpty else { return false }

        // Punctuation inside an English word (like `[kt,` or `gj;fkeqcnf` or `k.,k.`)
        // Apostrophe ' is valid inside English (don't, it's), but NOT at position 0 (`'nj` -> `это`)
        if chars[0] == "'" || chars[0] == "," || chars[0] == "." || chars[0] == ";" || chars[0] == "[" || chars[0] == "]" {
            return true
        }
        for i in 0..<chars.count {
            let ch = chars[i]
            if ch == "," || ch == ";" || ch == "[" || ch == "]" {
                return true
            }
            if ch == "." && i < chars.count - 1 {
                // Period inside a word without digits (like `k.,k.`) — note URLs/domains are filtered before calling detector
                return true
            }
            if !isAsciiLetter(ch) && ch != "'" && ch != "-" && ch != "." {
                return true
            }
        }

        // 5+ consonants in a row without vowels (e.g. `ghbdt` in `ghbdtn`, `gjrf` is 4 + checked via dictionary/bigrams)
        let strictConsonants: Set<Character> = Set("bcdfghjklmnpqrstvwxz")
        var consRun = 0
        for ch in chars {
            if strictConsonants.contains(ch) {
                consRun += 1
                if consRun >= 5 { return true }
            } else {
                consRun = 0
            }
        }

        // Check impossible English bigrams
        for i in 1..<chars.count {
            let pair = String([chars[i - 1], chars[i]])
            if impossibleEnglishPairs.contains(pair) {
                return true
            }
        }

        return false
    }

    /// Computes a normalized plausibility score in [0.0, 1.0] for Russian.
    public static func russianScore(_ word: String) -> Double {
        let lower = word.lowercased()
        if commonRussianWords.contains(lower) { return 1.0 }
        if hasImpossibleRussianStructure(lower) { return 0.0 }

        let letters = lower.filter { isCyrillicLetter($0) }
        guard letters.count >= 2 else { return 0.2 }

        let chars = Array(letters)
        var hits = 0
        for i in 0..<(chars.count - 1) {
            let bg = String([chars[i], chars[i + 1]])
            if russianBigrams.contains(bg) { hits += 1 }
        }
        let bigramRatio = Double(hits) / Double(chars.count - 1)
        let hasVowel = chars.contains { russianVowels.contains($0) }
        let vowelBonus = hasVowel ? 0.2 : -0.3
        return max(0.0, min(1.0, bigramRatio * 0.8 + vowelBonus))
    }

    /// Computes a normalized plausibility score in [0.0, 1.0] for English.
    public static func englishScore(_ word: String) -> Double {
        let lower = word.lowercased()
        if commonEnglishWords.contains(lower) { return 1.0 }
        if hasImpossibleEnglishStructure(lower) { return 0.0 }

        let letters = lower.filter { isAsciiLetter($0) }
        guard letters.count >= 2 else { return 0.2 }

        let chars = Array(letters)
        var hits = 0
        for i in 0..<(chars.count - 1) {
            let bg = String([chars[i], chars[i + 1]])
            if englishBigrams.contains(bg) { hits += 1 }
        }
        let bigramRatio = Double(hits) / Double(chars.count - 1)
        let hasVowel = chars.contains { englishVowels.contains($0) }
        let vowelBonus = hasVowel ? 0.2 : -0.3
        return max(0.0, min(1.0, bigramRatio * 0.8 + vowelBonus))
    }

    private static let impossibleRussianPairs: Set<String> = [
        "йй", "йь", "йъ", "йы", "ьь", "ъъ", "ыы", "щщ", "чч", "цц", "эь", "эъ",
        "жщ", "шщ", "щж", "щш", "цщ", "щц", "чщ", "щч", "хъ", "ъа", "ъо", "ъу", "ъы", "ъи", "ъэ"
    ]

    private static let impossibleEnglishPairs: Set<String> = [
        "qx", "qz", "qj", "qk", "qb", "qc", "qd", "qf", "qg", "qh", "ql", "qm", "qn", "qp", "qr", "qs", "qt", "qv",
        "jq", "jx", "jz", "zx", "zq", "xj", "xq", "xz", "jj", "qq", "yy"
    ]

    private static func isCyrillicLetter(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { (0x0400...0x04FF).contains($0.value) }
    }

    private static func isAsciiLetter(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy {
            (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value)
        }
    }
}
