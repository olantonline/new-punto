import Foundation

/// Thread-safe buffer tracking the user's current word keystrokes, recent context, and undo history.
public final class TypingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var _currentStrokes: [KeyStroke] = []
    private var _lastCompletedStrokes: [KeyStroke] = []
    private var _lastCompletedLanguage: LayoutLanguage?
    private var _lastTrailingDelimiter: String = ""
    private var _lastSwitchRecord: SwitchRecord?
    private var _recentContextWords: [String] = []
    private var _typingGeneration: UInt64 = 0

    private let maxBufferLength = 64
    private let maxContextWords = 5

    public init() {}

    public var currentStrokes: [KeyStroke] {
        lock.lock()
        defer { lock.unlock() }
        return _currentStrokes
    }

    public var lastCompletedStrokes: [KeyStroke] {
        lock.lock()
        defer { lock.unlock() }
        return _lastCompletedStrokes
    }

    public var lastCompletedLanguage: LayoutLanguage? {
        lock.lock()
        defer { lock.unlock() }
        return _lastCompletedLanguage
    }

    public var lastTrailingDelimiter: String {
        lock.lock()
        defer { lock.unlock() }
        return _lastTrailingDelimiter
    }

    public var lastSwitchRecord: SwitchRecord? {
        lock.lock()
        defer { lock.unlock() }
        return _lastSwitchRecord
    }

    public var recentContextWords: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _recentContextWords
    }

    public var typingGeneration: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return _typingGeneration
    }

    public func append(_ stroke: KeyStroke) {
        lock.lock()
        defer { lock.unlock() }
        _typingGeneration &+= 1
        if _currentStrokes.count >= maxBufferLength {
            _currentStrokes.removeFirst()
        }
        _currentStrokes.append(stroke)
        if _currentStrokes.count > 1 {
            _lastSwitchRecord = nil
        }
    }

    public func handleBackspace() {
        lock.lock()
        defer { lock.unlock() }
        _typingGeneration &+= 1
        if !_currentStrokes.isEmpty {
            _currentStrokes.removeLast()
        } else {
            _lastCompletedStrokes.removeAll()
            _lastCompletedLanguage = nil
            _lastTrailingDelimiter = ""
        }
    }

    public func completeWord(delimiter: String, renderedWord: String? = nil, language: LayoutLanguage? = nil) -> [KeyStroke] {
        lock.lock()
        defer { lock.unlock() }
        _typingGeneration &+= 1
        let completed = _currentStrokes
        if !completed.isEmpty {
            _lastCompletedStrokes = completed
            _lastCompletedLanguage = language
            _lastTrailingDelimiter = delimiter
            if let renderedWord, !renderedWord.isEmpty {
                appendContextWordLocked(renderedWord)
            }
        } else {
            _lastCompletedStrokes.removeAll()
            _lastCompletedLanguage = nil
            _lastTrailingDelimiter = ""
        }
        _currentStrokes.removeAll()
        return completed
    }

    public func appendContextWord(_ word: String) {
        lock.lock()
        defer { lock.unlock() }
        appendContextWordLocked(word)
    }

    private func appendContextWordLocked(_ word: String) {
        let cleaned = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        _recentContextWords.append(cleaned)
        if _recentContextWords.count > maxContextWords {
            _recentContextWords.removeFirst(_recentContextWords.count - maxContextWords)
        }
    }

    public func recordAutoSwitch(_ record: SwitchRecord) {
        lock.lock()
        defer { lock.unlock() }
        _lastSwitchRecord = record
        _lastCompletedStrokes.removeAll()
        _lastCompletedLanguage = nil
        _lastTrailingDelimiter = ""
        _currentStrokes.removeAll()
        if !_recentContextWords.isEmpty {
            _recentContextWords[_recentContextWords.count - 1] = record.convertedWord
        } else {
            appendContextWordLocked(record.convertedWord)
        }
    }

    public func consumeUndoRecord(maxAgeSeconds: TimeInterval = 15) -> SwitchRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let record = _lastSwitchRecord else { return nil }
        _lastSwitchRecord = nil
        if Date().timeIntervalSince(record.timestamp) > maxAgeSeconds {
            return nil
        }
        return record
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        _typingGeneration &+= 1
        _currentStrokes.removeAll()
        _lastCompletedStrokes.removeAll()
        _lastCompletedLanguage = nil
        _lastTrailingDelimiter = ""
        _recentContextWords.removeAll()
    }

    public func clearCurrentWord() {
        lock.lock()
        defer { lock.unlock() }
        _typingGeneration &+= 1
        _currentStrokes.removeAll()
    }
}
