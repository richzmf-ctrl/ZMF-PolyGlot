import Foundation
#if canImport(whisper)
@_implementationOnly import whisper
#endif

/// whisper.cpp speech recognition (16 kHz mono float input).
/// Not thread-safe: use from one serial context.
public final class WhisperTranscriber {
    public struct Token: Sendable {
        public let text: String
        public let probability: Float
    }

    public struct Segment: Sendable {
        public let text: String
        public let start: Double
        public let end: Double
        public let tokens: [Token]
    }

    public struct Result: Sendable {
        public let text: String
        public let segments: [Segment]
        public let detectedLanguage: String?
        public let seconds: Double
    }

    public enum WhisperError: Error, LocalizedError {
        case unavailable, loadFailed(String), failed(Int32)
        public var errorDescription: String? {
            switch self {
            case .unavailable: return "whisper.cpp is not available in this build (iOS Simulator builds exclude it)."
            case .loadFailed(let p): return "Could not load the Whisper model at \(p)."
            case .failed(let c): return "Transcription failed (code \(c))."
            }
        }
    }

    public static var isAvailable: Bool {
        #if canImport(whisper)
        return true
        #else
        return false
        #endif
    }

    #if canImport(whisper)
    private var ctx: OpaquePointer?
    #endif
    public let modelPath: String

    public init(modelPath: String) throws {
        self.modelPath = modelPath
        #if canImport(whisper)
        var cp = whisper_context_default_params()
        cp.use_gpu = true
        guard let c = whisper_init_from_file_with_params(modelPath, cp) else { throw WhisperError.loadFailed(modelPath) }
        ctx = c
        #else
        throw WhisperError.unavailable
        #endif
    }

    deinit {
        #if canImport(whisper)
        if let ctx { whisper_free(ctx) }
        #endif
    }

    /// - Parameter language: ISO code such as "fr", or nil for auto-detection.
    public func transcribe(_ samples: [Float], language: String?, prompt: String? = nil) throws -> Result {
        #if canImport(whisper)
        guard let ctx else { throw WhisperError.unavailable }
        let t0 = Date()
        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        params.print_realtime = false
        params.print_progress = false
        params.print_timestamps = false
        params.print_special = false
        params.translate = false
        params.no_context = true
        params.single_segment = false
        params.n_threads = Int32(max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2)))
        let lang = language ?? "auto"
        let rc: Int32 = lang.withCString { cLang in
            (prompt ?? "").withCString { cPrompt in
                params.language = cLang
                params.detect_language = false
                if prompt != nil { params.initial_prompt = cPrompt }
                return samples.withUnsafeBufferPointer { buf in
                    whisper_full(ctx, params, buf.baseAddress, Int32(buf.count))
                }
            }
        }
        guard rc == 0 else { throw WhisperError.failed(rc) }
        var segments: [Segment] = []
        let n = whisper_full_n_segments(ctx)
        for i in 0..<n {
            let text = String(cString: whisper_full_get_segment_text(ctx, i))
            var toks: [Token] = []
            let nt = whisper_full_n_tokens(ctx, i)
            for j in 0..<nt {
                let t = String(cString: whisper_full_get_token_text(ctx, i, j))
                if t.hasPrefix("[_") || t.hasPrefix("<|") { continue }
                toks.append(Token(text: t, probability: whisper_full_get_token_p(ctx, i, j)))
            }
            segments.append(Segment(text: text,
                                    start: Double(whisper_full_get_segment_t0(ctx, i)) / 100,
                                    end: Double(whisper_full_get_segment_t1(ctx, i)) / 100,
                                    tokens: toks))
        }
        let langId = whisper_full_lang_id(ctx)
        let detected = langId >= 0 ? String(cString: whisper_lang_str(langId)) : nil
        return Result(text: segments.map(\.text).joined().trimmingCharacters(in: .whitespaces),
                      segments: segments, detectedLanguage: detected, seconds: Date().timeIntervalSince(t0))
        #else
        throw WhisperError.unavailable
        #endif
    }

    /// Languages this Whisper build recognises (ISO codes).
    public static func supportedLanguageCodes() -> [String] {
        #if canImport(whisper)
        return (0...whisper_lang_max_id()).compactMap { id in whisper_lang_str(id).map { String(cString: $0) } }
        #else
        return []
        #endif
    }
}
