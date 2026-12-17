import Foundation

/// Supported keyboard layout languages.
public enum LayoutLanguage: String, Codable, Sendable, CaseIterable {
    case english = "en"
    case russian = "ru"

    public var opposite: LayoutLanguage {
        switch self {
        case .english: return .russian
        case .russian: return .english
        }
    }

    public var shortTitle: String {
        switch self {
        case .english: return "EN"
        case .russian: return "RU"
        }
    }
}

/// Physical keystroke metadata captured from CGEvent or synthesized in tests.
public struct KeyStroke: Equatable, Sendable {
    public let keyCode: UInt16
    public let isShift: Bool
    public let unicode: String

    public init(keyCode: UInt16, isShift: Bool, unicode: String) {
        self.keyCode = keyCode
        self.isShift = isShift
        self.unicode = unicode
    }
}

/// Represents a mapping table between keycodes and characters for a keyboard layout.
public struct KeyMappingTable: Sendable {
    public let enUnshifted: [UInt16: Character]
    public let enShifted: [UInt16: Character]
    public let ruUnshifted: [UInt16: Character]
    public let ruShifted: [UInt16: Character]

    public init(
        enUnshifted: [UInt16: Character],
        enShifted: [UInt16: Character],
        ruUnshifted: [UInt16: Character],
        ruShifted: [UInt16: Character]
    ) {
        self.enUnshifted = enUnshifted
        self.enShifted = enShifted
        self.ruUnshifted = ruUnshifted
        self.ruShifted = ruShifted
    }
}

/// Abstraction over dictionary spell checking so PuntoCore tests don't depend on live UI state.
public protocol WordValidator: Sendable {
    func isValidWord(_ word: String, language: LayoutLanguage) -> Bool
}

/// Result of analyzing a typed word for auto-switching.
public enum SwitchDecision: Equatable, Sendable {
    case keep(reason: String)
    case switchLayout(to: LayoutLanguage, converted: String, confidence: Double, reason: String)
}

/// Detailed analysis including whether the detector was uncertain (candidate for AI disambiguation / learning).
public struct DetectionResult: Equatable, Sendable {
    public let decision: SwitchDecision
    public let isUncertain: Bool
    public let originalText: String
    public let candidateText: String

    public init(decision: SwitchDecision, isUncertain: Bool, originalText: String, candidateText: String) {
        self.decision = decision
        self.isUncertain = isUncertain
        self.originalText = originalText
        self.candidateText = candidateText
    }
}

/// Stores last auto-switch event so the user can quickly undo it and add the word to exceptions.
public struct SwitchRecord: Equatable, Sendable {
    public let originalWord: String
    public let convertedWord: String
    public let fromLanguage: LayoutLanguage
    public let toLanguage: LayoutLanguage
    public let trailingText: String
    public let timestamp: Date

    public init(
        originalWord: String,
        convertedWord: String,
        fromLanguage: LayoutLanguage,
        toLanguage: LayoutLanguage,
        trailingText: String,
        timestamp: Date = Date()
    ) {
        self.originalWord = originalWord
        self.convertedWord = convertedWord
        self.fromLanguage = fromLanguage
        self.toLanguage = toLanguage
        self.trailingText = trailingText
        self.timestamp = timestamp
    }
}

/// Supported manual conversion hotkey presets.
public enum ManualHotkeyPreset: String, Codable, Sendable, CaseIterable {
    case ctrlOptionSpace
    case cmdShiftL
    case optionZ
    case f19Only

    public var displayTitle: String {
        switch self {
        case .ctrlOptionSpace: return "⌃⌥Space (и F19)"
        case .cmdShiftL: return "⌘⇧L (и F19)"
        case .optionZ: return "⌥Z (и F19)"
        case .f19Only: return "Только F19"
        }
    }
}

/// Supported AI LLM provider presets for adaptive training and disambiguation.
public enum AIProviderPreset: String, Codable, Sendable, CaseIterable {
    case deepSeek
    case ollama
    case openAI
    case gemini
    case custom

    public var displayTitle: String {
        switch self {
        case .deepSeek: return "DeepSeek"
        case .ollama: return "Ollama (локально)"
        case .openAI: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .custom: return "Custom OpenAI-API"
        }
    }

    public var defaultEndpoint: String {
        switch self {
        case .deepSeek: return "https://api.deepseek.com/v1/chat/completions"
        case .ollama: return "http://localhost:11434/v1/chat/completions"
        case .openAI: return "https://api.openai.com/v1/chat/completions"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
        case .custom: return "http://localhost:1234/v1/chat/completions"
        }
    }

    public var defaultModel: String {
        switch self {
        case .deepSeek: return "deepseek-chat"
        case .ollama: return "qwen2.5:7b"
        case .openAI: return "gpt-4o-mini"
        case .gemini: return "gemini-2.5-flash"
        case .custom: return "local-model"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .custom: return false
        case .deepSeek, .openAI, .gemini: return true
        }
    }
}

/// AI connection & learning configuration (API key is stored separately in macOS Keychain).
public struct AIConfig: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var liveDisambiguationEnabled: Bool
    public var provider: AIProviderPreset
    public var endpointURL: String
    public var modelName: String
    public var autoTrainOnJournalCount: Int

    public init(
        isEnabled: Bool = false,
        liveDisambiguationEnabled: Bool = false,
        provider: AIProviderPreset = .deepSeek,
        endpointURL: String = AIProviderPreset.deepSeek.defaultEndpoint,
        modelName: String = AIProviderPreset.deepSeek.defaultModel,
        autoTrainOnJournalCount: Int = 25
    ) {
        self.isEnabled = isEnabled
        self.liveDisambiguationEnabled = liveDisambiguationEnabled
        self.provider = provider
        self.endpointURL = endpointURL
        self.modelName = modelName
        self.autoTrainOnJournalCount = autoTrainOnJournalCount
    }
}

/// A deterministic learned rule that maps a specific typed source word to target layout.
public struct LearnedForceRule: Codable, Equatable, Sendable {
    public let source: String
    public let target: String
    public let toLanguage: LayoutLanguage

    public init(source: String, target: String, toLanguage: LayoutLanguage) {
        self.source = source
        self.target = target
        self.toLanguage = toLanguage
    }
}

public enum LearningOutcome: String, Codable, Sendable {
    case undoneAutoSwitch
    case manualConversion
    case uncertainSkipped
    case aiDisambiguated
    case userFeedback
}

public struct LearningEvent: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let original: String
    public let candidate: String
    public let fromLanguage: LayoutLanguage
    public let outcome: LearningOutcome
    public let contextWords: [String]

    public init(
        timestamp: Date = Date(),
        original: String,
        candidate: String,
        fromLanguage: LayoutLanguage,
        outcome: LearningOutcome,
        contextWords: [String] = []
    ) {
        self.timestamp = timestamp
        self.original = original
        self.candidate = candidate
        self.fromLanguage = fromLanguage
        self.outcome = outcome
        self.contextWords = contextWords
    }
}

/// Captured typing context when the user opens Quick Feedback (right-click / hotkey / menu).
public struct FeedbackContext: Equatable, Sendable {
    public let selectedText: String?
    public let lastTypedWord: String?
    public let lastConvertedCandidate: String?
    public let lastLanguage: LayoutLanguage?
    public let frontmostAppName: String?
    public let frontmostBundleId: String?
    public let contextWords: [String]

    public init(
        selectedText: String? = nil,
        lastTypedWord: String? = nil,
        lastConvertedCandidate: String? = nil,
        lastLanguage: LayoutLanguage? = nil,
        frontmostAppName: String? = nil,
        frontmostBundleId: String? = nil,
        contextWords: [String] = []
    ) {
        self.selectedText = selectedText
        self.lastTypedWord = lastTypedWord
        self.lastConvertedCandidate = lastConvertedCandidate
        self.lastLanguage = lastLanguage
        self.frontmostAppName = frontmostAppName
        self.frontmostBundleId = frontmostBundleId
        self.contextWords = contextWords
    }
}

/// Output produced by the AI trainer to enrich NewPunto's local offline rules and dictionary.
public struct AITrainingBatch: Codable, Equatable, Sendable {
    public let addExceptions: [String]
    public let removeExceptions: [String]
    public let addRussianWords: [String]
    public let addEnglishWords: [String]
    public let addForceRules: [LearnedForceRule]
    public let addExcludedBundleIds: [String]
    public let summary: String?

    public init(
        addExceptions: [String] = [],
        removeExceptions: [String] = [],
        addRussianWords: [String] = [],
        addEnglishWords: [String] = [],
        addForceRules: [LearnedForceRule] = [],
        addExcludedBundleIds: [String] = [],
        summary: String? = nil
    ) {
        self.addExceptions = addExceptions
        self.removeExceptions = removeExceptions
        self.addRussianWords = addRussianWords
        self.addEnglishWords = addEnglishWords
        self.addForceRules = addForceRules
        self.addExcludedBundleIds = addExcludedBundleIds
        self.summary = summary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.addExceptions = try c.decodeIfPresent([String].self, forKey: .addExceptions) ?? []
        self.removeExceptions = try c.decodeIfPresent([String].self, forKey: .removeExceptions) ?? []
        self.addRussianWords = try c.decodeIfPresent([String].self, forKey: .addRussianWords) ?? []
        self.addEnglishWords = try c.decodeIfPresent([String].self, forKey: .addEnglishWords) ?? []
        self.addForceRules = try c.decodeIfPresent([LearnedForceRule].self, forKey: .addForceRules) ?? []
        self.addExcludedBundleIds = try c.decodeIfPresent([String].self, forKey: .addExcludedBundleIds) ?? []
        self.summary = try c.decodeIfPresent(String.self, forKey: .summary)
    }
}

/// Release manifest JSON stored in `releases/latest.json` inside the repository.
public struct ReleaseManifest: Codable, Equatable, Sendable {
    public let version: String
    public let build: Int
    public let releaseDate: String
    public let dmgURL: String
    public let pkgURL: String?
    public let sha256: String?
    public let pkgSHA256: String?
    public let dmgSHA256: String?
    public let notes: String?

    public init(
        version: String,
        build: Int,
        releaseDate: String,
        dmgURL: String,
        pkgURL: String? = nil,
        sha256: String? = nil,
        pkgSHA256: String? = nil,
        dmgSHA256: String? = nil,
        notes: String? = nil
    ) {
        self.version = version
        self.build = build
        self.releaseDate = releaseDate
        self.dmgURL = dmgURL
        self.pkgURL = pkgURL
        self.sha256 = sha256
        self.pkgSHA256 = pkgSHA256
        self.dmgSHA256 = dmgSHA256
        self.notes = notes
    }
}

/// Auto-update configuration & persisted state.
public struct UpdateConfig: Codable, Equatable, Sendable {
    public static let defaultManifestURL = "https://raw.githubusercontent.com/olantonline/new-punto/main/releases/latest.json"

    public var autoCheckWeekly: Bool
    public var autoDownloadUpdate: Bool
    public var manifestURL: String
    public var lastCheckedAt: Date?
    public var lastKnownRemoteVersion: String?
    public var lastDownloadedFilePath: String?

    public init(
        autoCheckWeekly: Bool = true,
        autoDownloadUpdate: Bool = true,
        manifestURL: String = UpdateConfig.defaultManifestURL,
        lastCheckedAt: Date? = nil,
        lastKnownRemoteVersion: String? = nil,
        lastDownloadedFilePath: String? = nil
    ) {
        self.autoCheckWeekly = autoCheckWeekly
        self.autoDownloadUpdate = autoDownloadUpdate
        self.manifestURL = manifestURL
        self.lastCheckedAt = lastCheckedAt
        self.lastKnownRemoteVersion = lastKnownRemoteVersion
        self.lastDownloadedFilePath = lastDownloadedFilePath
    }
}

/// Default settings keys & persisted preferences model.
public struct PuntoSettings: Codable, Equatable, Sendable {
    public var isAutoSwitchEnabled: Bool
    public var midWordSwitchEnabled: Bool
    public var switchSoundEnabled: Bool
    public var undoOnEscape: Bool
    public var rememberUndoneExceptions: Bool
    public var autoLearnManualConversions: Bool
    public var manualLearnThreshold: Int
    public var manualHotkeyPreset: ManualHotkeyPreset
    public var doubleShiftConvertEnabled: Bool
    public var optionRightClickFeedbackEnabled: Bool
    public var excludedBundleIds: [String]
    public var userExceptions: [String]
    public var aiConfig: AIConfig
    public var updateConfig: UpdateConfig
    public var translationConfig: TranslationConfig

    public static let defaultExcludedBundleIds: [String] = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "io.alacritty",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop"
    ]

    public init(
        isAutoSwitchEnabled: Bool = true,
        midWordSwitchEnabled: Bool = false,
        switchSoundEnabled: Bool = true,
        undoOnEscape: Bool = true,
        rememberUndoneExceptions: Bool = true,
        autoLearnManualConversions: Bool = true,
        manualLearnThreshold: Int = 2,
        manualHotkeyPreset: ManualHotkeyPreset = .ctrlOptionSpace,
        doubleShiftConvertEnabled: Bool = false,
        optionRightClickFeedbackEnabled: Bool = true,
        excludedBundleIds: [String] = PuntoSettings.defaultExcludedBundleIds,
        userExceptions: [String] = [],
        aiConfig: AIConfig = AIConfig(),
        updateConfig: UpdateConfig = UpdateConfig(),
        translationConfig: TranslationConfig = TranslationConfig()
    ) {
        self.isAutoSwitchEnabled = isAutoSwitchEnabled
        self.midWordSwitchEnabled = midWordSwitchEnabled
        self.switchSoundEnabled = switchSoundEnabled
        self.undoOnEscape = undoOnEscape
        self.rememberUndoneExceptions = rememberUndoneExceptions
        self.autoLearnManualConversions = autoLearnManualConversions
        self.manualLearnThreshold = manualLearnThreshold
        self.manualHotkeyPreset = manualHotkeyPreset
        self.doubleShiftConvertEnabled = doubleShiftConvertEnabled
        self.optionRightClickFeedbackEnabled = optionRightClickFeedbackEnabled
        self.excludedBundleIds = excludedBundleIds
        self.userExceptions = userExceptions
        self.aiConfig = aiConfig
        self.updateConfig = updateConfig
        self.translationConfig = translationConfig
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isAutoSwitchEnabled = try c.decodeIfPresent(Bool.self, forKey: .isAutoSwitchEnabled) ?? true
        self.midWordSwitchEnabled = try c.decodeIfPresent(Bool.self, forKey: .midWordSwitchEnabled) ?? false
        self.switchSoundEnabled = try c.decodeIfPresent(Bool.self, forKey: .switchSoundEnabled) ?? true
        self.undoOnEscape = try c.decodeIfPresent(Bool.self, forKey: .undoOnEscape) ?? true
        self.rememberUndoneExceptions = try c.decodeIfPresent(Bool.self, forKey: .rememberUndoneExceptions) ?? true
        self.autoLearnManualConversions = try c.decodeIfPresent(Bool.self, forKey: .autoLearnManualConversions) ?? true
        self.manualLearnThreshold = try c.decodeIfPresent(Int.self, forKey: .manualLearnThreshold) ?? 2
        self.manualHotkeyPreset = try c.decodeIfPresent(ManualHotkeyPreset.self, forKey: .manualHotkeyPreset) ?? .ctrlOptionSpace
        self.doubleShiftConvertEnabled = try c.decodeIfPresent(Bool.self, forKey: .doubleShiftConvertEnabled) ?? false
        self.optionRightClickFeedbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .optionRightClickFeedbackEnabled) ?? true
        self.excludedBundleIds = try c.decodeIfPresent([String].self, forKey: .excludedBundleIds) ?? PuntoSettings.defaultExcludedBundleIds
        self.userExceptions = try c.decodeIfPresent([String].self, forKey: .userExceptions) ?? []
        self.aiConfig = try c.decodeIfPresent(AIConfig.self, forKey: .aiConfig) ?? AIConfig()
        self.updateConfig = try c.decodeIfPresent(UpdateConfig.self, forKey: .updateConfig) ?? UpdateConfig()
        self.translationConfig = try c.decodeIfPresent(TranslationConfig.self, forKey: .translationConfig) ?? TranslationConfig()
    }
}
