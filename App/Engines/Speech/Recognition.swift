import Foundation
import Speech
import ZMFWhisperKit

struct RecognizedWord: Hashable {
    let text: String
    /// Engine confidence. This is recognition confidence, NOT a pronunciation score.
    let confidence: Float?
}

struct Transcript {
    let text: String
    let words: [RecognizedWord]
    let engine: String
    let onDevice: Bool
}

enum RecognitionError: Error, LocalizedError {
    case notAuthorized, unsupportedLanguage(String), noModel, failed(String)
    var errorDescription: String? {
        switch self {
        case .notAuthorized: return "Speech recognition permission is off. Enable it in Settings › ZMF Polyglot."
        case .unsupportedLanguage(let l): return "No on-device speech recogniser is available for \(l)."
        case .noModel: return "Install a Whisper model in Profile › Model Manager to recognise this language."
        case .failed(let m): return m
        }
    }
}

/// Apple's on-device speech recogniser (only used when the locale supports on-device recognition,
/// so audio never leaves the phone).
enum AppleRecognizer {
    static func supportsOnDevice(_ locale: String) -> Bool {
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: locale)) else { return false }
        return r.supportsOnDeviceRecognition
    }

    static func authorize() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
    }

    static func transcribe(_ url: URL, locale: String, contextualStrings: [String] = []) async throws -> Transcript {
        guard await authorize() else { throw RecognitionError.notAuthorized }
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: locale)), r.supportsOnDeviceRecognition else {
            throw RecognitionError.unsupportedLanguage(locale)
        }
        let req = SFSpeechURLRecognitionRequest(url: url)
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = false
        req.contextualStrings = contextualStrings
        return try await withCheckedThrowingContinuation { cont in
            let once = Once()
            r.recognitionTask(with: req) { result, error in
                if let error {
                    if once.claim() { cont.resume(throwing: RecognitionError.failed(error.localizedDescription)) }
                    return
                }
                guard let result, result.isFinal, once.claim() else { return }
                let best = result.bestTranscription
                let words = best.segments.map { RecognizedWord(text: $0.substring, confidence: $0.confidence) }
                cont.resume(returning: Transcript(text: best.formattedString, words: words, engine: "Apple Speech (on-device)", onDevice: true))
            }
        }
    }
}

/// whisper.cpp recogniser, loaded lazily and kept on a serial queue.
actor WhisperService {
    static let shared = WhisperService()
    private var transcriber: WhisperTranscriber?
    private var loadedPath: String?

    func unload() { transcriber = nil; loadedPath = nil }

    var isLoaded: Bool { transcriber != nil }

    func transcribe(_ samples16k: [Float], language: String?, modelPath: String) throws -> Transcript {
        if loadedPath != modelPath || transcriber == nil {
            transcriber = nil
            transcriber = try WhisperTranscriber(modelPath: modelPath)
            loadedPath = modelPath
        }
        let r = try transcriber!.transcribe(samples16k, language: language)
        var words: [RecognizedWord] = []
        // Merge sub-word tokens into words; word confidence = minimum token probability.
        var cur = "", conf: Float = 1
        for seg in r.segments {
            for t in seg.tokens {
                if t.text.hasPrefix(" ") && !cur.isEmpty {
                    words.append(RecognizedWord(text: cur, confidence: conf)); cur = ""; conf = 1
                }
                cur += t.text.trimmingCharacters(in: .whitespaces)
                conf = min(conf, t.probability)
            }
        }
        if !cur.isEmpty { words.append(RecognizedWord(text: cur, confidence: conf)) }
        return Transcript(text: r.text, words: words, engine: "Whisper (whisper.cpp, on-device)", onDevice: true)
    }
}

/// Chooses the best available on-device recogniser for a language.
@MainActor
enum SpeechRecognitionRouter {
    static func transcribe(fileURL: URL, language: LanguageInfo, contextualStrings: [String] = []) async throws -> Transcript {
        if AppleRecognizer.supportsOnDevice(language.speechLocale) {
            return try await AppleRecognizer.transcribe(fileURL, locale: language.speechLocale, contextualStrings: contextualStrings)
        }
        if let code = language.whisperCode, let model = ModelManager.shared.installedASRPath() {
            let samples = try AudioIO.loadMono(fileURL, sampleRate: 16_000)
            return try await WhisperService.shared.transcribe(samples, language: code, modelPath: model)
        }
        if language.whisperCode != nil { throw RecognitionError.noModel }
        throw RecognitionError.unsupportedLanguage(language.name)
    }
}
