import AVFoundation
import Foundation

/// Where an audio clip came from. Shown next to every playback control so synthetic
/// audio is never mistaken for a recording or for the user's own voice.
enum VoiceSource: Equatable {
    case systemVoice(name: String, locale: String)
    case personalVoice(name: String)
    case voiceDNAClone(language: String)
    case userRecording

    var label: String {
        switch self {
        case .systemVoice(let name, let locale): return "Apple synthetic voice · \(name) (\(locale))"
        case .personalVoice(let name): return "Your Apple Personal Voice · \(name) (AI-generated)"
        case .voiceDNAClone(let l): return "Your VoiceDNA clone · \(l) (AI-generated, watermarked)"
        case .userRecording: return "Your recording"
        }
    }
    var isSynthetic: Bool { self != .userRecording }
}

/// Apple on-device text-to-speech (standard voices and, if authorised, the user's Personal Voice).
@MainActor
final class SystemSpeech: ObservableObject {
    static let shared = SystemSpeech()
    @Published private(set) var personalVoiceStatus: AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus = .notDetermined

    private let synthesizer = AVSpeechSynthesizer()

    init() {
        personalVoiceStatus = AVSpeechSynthesizer.personalVoiceAuthorizationStatus
    }

    // MARK: Voices

    nonisolated static func bestVoice(for locale: String) -> AVSpeechSynthesisVoice? {
        let all = AVSpeechSynthesisVoice.speechVoices().filter { !$0.voiceTraits.contains(.isPersonalVoice) && !$0.voiceTraits.contains(.isNoveltyVoice) }
        let exact = all.filter { $0.language.caseInsensitiveCompare(locale) == .orderedSame }
        let lang = String(locale.split(separator: "-").first ?? "")
        // Only same-language voices: never read Irish with an English voice and call it Irish.
        let family = exact.isEmpty ? all.filter { $0.language.hasPrefix(lang + "-") || $0.language == lang } : exact
        return family.max { $0.quality.rawValue < $1.quality.rawValue }
    }

    nonisolated static func hasVoice(for locale: String) -> Bool { bestVoice(for: locale) != nil }

    func requestPersonalVoice() async {
        personalVoiceStatus = await AVSpeechSynthesizer.requestPersonalVoiceAuthorization()
    }

    var personalVoices: [AVSpeechSynthesisVoice] {
        guard personalVoiceStatus == .authorized else { return [] }
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.voiceTraits.contains(.isPersonalVoice) }
    }

    func personalVoice(for locale: String) -> AVSpeechSynthesisVoice? {
        let lang = String(locale.prefix(2))
        return personalVoices.first { $0.language.hasPrefix(lang) }
    }

    // MARK: Rendering

    struct Rendered {
        let samples: [Float]
        let sampleRate: Double
        let source: VoiceSource
    }

    /// Renders speech offline into a buffer (used for playback, speed control and intonation comparison).
    func render(_ text: String, locale: String, usePersonalVoice: Bool = false, slow: Bool = false) async -> Rendered? {
        let voice: AVSpeechSynthesisVoice
        let source: VoiceSource
        if usePersonalVoice, let pv = personalVoice(for: locale) {
            voice = pv
            source = .personalVoice(name: pv.name)
        } else if let v = SystemSpeech.bestVoice(for: locale) {
            voice = v
            source = .systemVoice(name: v.name, locale: v.language)
        } else {
            return nil
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = slow ? AVSpeechUtteranceDefaultSpeechRate * 0.7 : AVSpeechUtteranceDefaultSpeechRate
        let session = WriteSession()
        synthesizer.delegate = session
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            session.continuation = cont
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 { session.finish(); return }
                session.append(pcm)
            }
            // Safety net: never hang the UI if the synthesizer reports nothing.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { session.finish() }
        }
        synthesizer.delegate = nil
        let (samples, sampleRate) = session.result()
        guard !samples.isEmpty else { return nil }
        return Rendered(samples: samples, sampleRate: sampleRate, source: source)
    }

    /// Renders and plays. Returns the voice source so the UI can label it.
    @discardableResult
    func speak(_ text: String, locale: String, rate: Float = 1.0, usePersonalVoice: Bool = false) async -> VoiceSource? {
        guard let r = await render(text, locale: locale, usePersonalVoice: usePersonalVoice) else { return nil }
        await PlaybackEngine.shared.play(samples: r.samples, sampleRate: r.sampleRate, rate: rate)
        return r.source
    }
}

/// Collects buffers from AVSpeechSynthesizer.write and resumes exactly once.
private final class WriteSession: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var continuation: CheckedContinuation<Void, Never>?
    private var samples: [Float] = []
    private var sampleRate: Double = 22_050
    private let lock = NSLock()

    func append(_ pcm: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        sampleRate = pcm.format.sampleRate
        let n = Int(pcm.frameLength)
        if let f = pcm.floatChannelData?[0] {
            samples.append(contentsOf: UnsafeBufferPointer(start: f, count: n))
        } else if let i = pcm.int16ChannelData?[0] {
            samples.append(contentsOf: UnsafeBufferPointer(start: i, count: n).map { Float($0) / 32768 })
        } else if let i = pcm.int32ChannelData?[0] {
            samples.append(contentsOf: UnsafeBufferPointer(start: i, count: n).map { Float($0) / 2_147_483_648 })
        }
    }

    func finish() {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume()
    }

    func result() -> ([Float], Double) {
        lock.lock(); defer { lock.unlock() }
        return (samples, sampleRate)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // Give the final buffers a moment to arrive.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.finish() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { finish() }
}
