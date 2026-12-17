import AVFoundation
import Foundation
import Speech

/// Native macOS voice-to-text controller using SFSpeechRecognizer + AVAudioEngine
/// so the user can dictate layout-correction feedback like in vibecoding.
@MainActor
final class VoiceDictationController {
    private let recognizer: SFSpeechRecognizer?
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private(set) var isListening = false

    var onPartialText: ((String) -> Void)?
    var onStateChanged: ((Bool) -> Void)?
    var onError: ((String) -> Void)?

    init(localeIdentifier: String = "ru-RU") {
        self.recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    func toggle() {
        if isListening {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isListening else { return }
        guard let recognizer, recognizer.isAvailable else {
            onError?("Распознавание речи сейчас недоступно. Проверьте настройки диктовки macOS.")
            return
        }

        requestPermissions { [weak self] granted, message in
            guard let self else { return }
            guard granted else {
                self.onError?(message ?? "Нет доступа к микрофону или распознаванию речи.")
                return
            }
            self.beginAudioSession(with: recognizer)
        }
    }

    func stop() {
        guard isListening else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isListening = false
        onStateChanged?(false)
    }

    private func beginAudioSession(with recognizer: SFSpeechRecognizer) {
        stop()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak request] buffer, _ in
            request?.append(buffer)
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            onError?("Не удалось запустить микрофон: \(error.localizedDescription)")
            return
        }

        isListening = true
        onStateChanged?(true)

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.onPartialText?(text)
                    if result.isFinal {
                        self.stop()
                    }
                }
                if let error, self.isListening {
                    let nsErr = error as NSError
                    // Ignore expected cancellation code when user manually stops
                    if nsErr.code != 216 && nsErr.code != 1110 {
                        self.onError?("Ошибка диктовки: \(error.localizedDescription)")
                    }
                    self.stop()
                }
            }
        }
    }

    private func requestPermissions(completion: @escaping @MainActor (Bool, String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            guard speechStatus == .authorized else {
                Task { @MainActor in
                    completion(false, "Разрешите «Распознавание речи» для NewPunto в Системных настройках → Конфиденциальность.")
                }
                return
            }

            AVCaptureDevice.requestAccess(for: .audio) { micGranted in
                Task { @MainActor in
                    if micGranted {
                        completion(true, nil)
                    } else {
                        completion(false, "Разрешите доступ к микрофону для NewPunto в Системных настройках → Конфиденциальность.")
                    }
                }
            }
        }
    }
}
