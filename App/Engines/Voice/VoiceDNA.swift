import AVFoundation
import ChatterboxCoreML
import Foundation

/// ZMF VoiceDNA — on-device voice cloning with Chatterbox Multilingual (Core ML).
///
/// Rules this type enforces:
/// * A profile can only be created after an explicit consent attestation
///   (own voice, or a person who gave explicit permission).
/// * The source recording and the cloned conditioning are AES-GCM encrypted at rest
///   (Keychain key, complete file protection). Plain copies exist only briefly in a
///   protected temporary file during cloning or synthesis and are deleted afterwards.
/// * Every synthesis result reports whether the Perth watermark was applied, and the UI
///   labels the clip as AI-generated.
/// * Only languages listed in the model's capability manifest are offered. Nothing falls
///   back to a stock voice while claiming to be the clone.
@MainActor
final class VoiceDNA: ObservableObject {
    static let shared = VoiceDNA()

    enum Consent: String, Codable, CaseIterable, Identifiable {
        case ownVoice, authorizedPerson
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ownVoice: return "This is my own voice"
            case .authorizedPerson: return "Someone who gave me explicit permission"
            }
        }
    }

    struct Profile: Codable, Equatable {
        var speakerName: String
        var consent: Consent
        var consentDate: Date
        var createdAt: Date
        var sourceSeconds: Double
        var speechSeconds: Double
        var snrDB: Float
        var modelRepo: String
        var regeneratedAt: Date?
    }

    enum Phase: Equatable {
        case idle
        case loadingModel
        case cloning
        case synthesizing
        case failed(String)
    }

    enum VoiceError: LocalizedError {
        case modelMissing, noProfile, unsupportedLanguage(String), consentRequired, tooShort(Double), poorQuality([String])
        var errorDescription: String? {
            switch self {
            case .modelMissing: return "Download the Chatterbox voice model in Model Manager first."
            case .noProfile: return "Create a VoiceDNA profile first."
            case .unsupportedLanguage(let l): return "VoiceDNA cannot speak \(l): the voice model does not support it."
            case .consentRequired: return "Voice cloning requires the consent confirmation."
            case .tooShort(let s): return String(format: "Only %.1f s of speech was detected. Record at least 15 s (25–30 s recommended).", s)
            case .poorQuality(let issues): return "Recording quality is too low: " + issues.joined(separator: "; ")
            }
        }
    }

    struct Synthesis {
        let samples: [Float]
        let sampleRate: Double
        let watermarked: Bool
        let language: String
        var source: VoiceSource { .voiceDNAClone(language: language) }
    }

    /// Languages the Chatterbox multilingual model was trained on (from the model card).
    /// Quality on the Core ML port is only validated upstream on Russian, so every
    /// language is reported as experimental in the app.
    nonisolated static let modelLanguages: Set<String> = [
        "ar", "da", "de", "el", "en", "es", "fi", "fr", "he", "hi", "it", "ja", "ko",
        "ms", "nl", "no", "pl", "pt", "ru", "sv", "sw", "tr", "zh",
    ]

    @Published private(set) var profile: Profile?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var watermarkActive: Bool?

    private let runtime = Runtime()

    private var dir: URL {
        let d = AppPaths.privateDirectory.appendingPathComponent("VoiceDNA", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.complete])
        return d
    }
    private var profileURL: URL { dir.appendingPathComponent("profile.enc") }
    private var condsURL: URL { dir.appendingPathComponent("conds.enc") }
    private var sourceURL: URL { dir.appendingPathComponent("source.enc") }

    init() {
        profile = try? SecureStore.readJSON(Profile.self, from: profileURL)
    }

    var isModelInstalled: Bool { ModelManager.shared.voiceModelDirectory() != nil }

    func supports(_ language: LanguageInfo) -> Bool {
        guard let code = language.chatterboxCode else { return false }
        return Self.modelLanguages.contains(code)
    }

    // MARK: - Profile creation

    /// Validates a recording and returns its quality report without storing anything.
    nonisolated static func assess(recording url: URL) throws -> AudioAnalysis.Quality {
        let samples = try AudioIO.loadMono(url, sampleRate: 24_000)
        return AudioAnalysis.quality(samples, sampleRate: 24_000)
    }

    /// Creates (or replaces) the profile from a recording. The recording file is deleted afterwards.
    func createProfile(from recording: URL, speakerName: String, consent: Consent, attested: Bool) async throws {
        guard attested else { throw VoiceError.consentRequired }
        guard let modelDir = ModelManager.shared.voiceModelDirectory() else { throw VoiceError.modelMissing }
        defer { try? FileManager.default.removeItem(at: recording) }
        phase = .cloning
        do {
            let raw = try AudioIO.loadMono(recording, sampleRate: 24_000)
            let quality = AudioAnalysis.quality(raw, sampleRate: 24_000)
            if quality.speechDuration < 15 { throw VoiceError.tooShort(quality.speechDuration) }
            if quality.noiseGrade == .poor || quality.clippingGrade == .poor { throw VoiceError.poorQuality(quality.issues) }
            let cleaned = AudioAnalysis.normalize(AudioAnalysis.removeSilence(raw, sampleRate: 24_000), targetPeakDB: -1)
            let conds = try await runtime.clone(samples: cleaned, modelDir: modelDir)
            try SecureStore.write(SecureStore.encrypt(conds), to: condsURL)
            // Keep the cleaned source (encrypted) so the profile can be regenerated with a newer model.
            let wav = try Self.wavData(cleaned)
            try SecureStore.write(SecureStore.encrypt(wav), to: sourceURL)
            let p = Profile(speakerName: speakerName, consent: consent, consentDate: Date(), createdAt: Date(),
                            sourceSeconds: quality.duration, speechSeconds: quality.speechDuration, snrDB: quality.snrDB,
                            modelRepo: ModelRepository.defaultMultilingualRepoId, regeneratedAt: nil)
            try SecureStore.writeJSON(p, to: profileURL)
            profile = p
            phase = .idle
        } catch {
            phase = .failed(error.localizedDescription)
            throw error
        }
    }

    /// Re-runs cloning from the stored (encrypted) source recording.
    func regenerate() async throws {
        guard var p = profile else { throw VoiceError.noProfile }
        guard let modelDir = ModelManager.shared.voiceModelDirectory() else { throw VoiceError.modelMissing }
        phase = .cloning
        do {
            let wav = try SecureStore.decrypt(SecureStore.read(sourceURL))
            let tmp = try Self.protectedTemp("wav")
            defer { try? FileManager.default.removeItem(at: tmp) }
            try wav.write(to: tmp, options: .completeFileProtection)
            let samples = try AudioIO.loadMono(tmp, sampleRate: 24_000)
            let conds = try await runtime.clone(samples: samples, modelDir: modelDir)
            try SecureStore.write(SecureStore.encrypt(conds), to: condsURL)
            p.regeneratedAt = Date()
            try SecureStore.writeJSON(p, to: profileURL)
            profile = p
            phase = .idle
        } catch {
            phase = .failed(error.localizedDescription)
            throw error
        }
    }

    func deleteProfile() async {
        await runtime.unload()
        for u in [profileURL, condsURL, sourceURL] { try? FileManager.default.removeItem(at: u) }
        profile = nil
        phase = .idle
    }

    // MARK: - Synthesis

    func speak(_ text: String, language: LanguageInfo, exaggeration: Float = 0.5) async throws -> Synthesis {
        guard profile != nil, FileManager.default.fileExists(atPath: condsURL.path) else { throw VoiceError.noProfile }
        guard let code = language.chatterboxCode, Self.modelLanguages.contains(code) else {
            throw VoiceError.unsupportedLanguage(language.name)
        }
        guard let modelDir = ModelManager.shared.voiceModelDirectory() else { throw VoiceError.modelMissing }
        let conds = try SecureStore.decrypt(SecureStore.read(condsURL))
        phase = .synthesizing
        do {
            let r = try await runtime.synthesize(text: text, language: code, conds: conds, exaggeration: exaggeration,
                                                 modelDir: modelDir, perthDir: ModelManager.shared.perthDirectory(),
                                                 hfHome: ModelManager.shared.hfHome)
            watermarkActive = r.watermarked
            phase = .idle
            return Synthesis(samples: r.samples, sampleRate: 24_000, watermarked: r.watermarked, language: code)
        } catch {
            phase = .failed(error.localizedDescription)
            throw error
        }
    }

    func unloadModel() async { await runtime.unload() }

    /// Exports the cloned clip as a WAV with "AI-generated" in its name, for the Actor's Academy.
    nonisolated static func exportLabeled(_ s: Synthesis, title: String) throws -> URL {
        let safe = title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        let url = AppPaths.temporary.appendingPathComponent("AI-generated-VoiceDNA-\(s.language)-\(safe.prefix(40)).wav")
        try AudioIO.writeWAV(s.samples, sampleRate: s.sampleRate, to: url)
        return url
    }

    // MARK: - Helpers

    nonisolated static func protectedTemp(_ ext: String) throws -> URL {
        let d = AppPaths.privateDirectory.appendingPathComponent("tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        return d.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
    }

    nonisolated static func wavData(_ samples: [Float]) throws -> Data {
        let tmp = try protectedTemp("wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try AudioIO.writeWAV(samples, sampleRate: 24_000, to: tmp)
        return try Data(contentsOf: tmp)
    }

    /// Holds the loaded Core ML pipeline off the main actor.
    actor Runtime {
        private var model: ChatterboxCoreMLModel?
        private var watermarked = false

        func unload() { model = nil }

        func clone(samples: [Float], modelDir: URL) async throws -> Data {
            let wav = try VoiceDNA.protectedTemp("wav")
            let out = try VoiceDNA.protectedTemp("safetensors")
            defer {
                try? FileManager.default.removeItem(at: wav)
                try? FileManager.default.removeItem(at: out)
            }
            try AudioIO.writeWAV(samples, sampleRate: 24_000, to: wav)
            let cloner = try await VoiceCloner(modelDirectory: modelDir)
            try cloner.cloneVoice(from: wav, to: out)
            return try Data(contentsOf: out)
        }

        func synthesize(text: String, language: String, conds: Data, exaggeration: Float,
                        modelDir: URL, perthDir: URL?, hfHome: URL) async throws -> (samples: [Float], watermarked: Bool) {
            if model == nil {
                let wm = await PerthWatermark.makeOrFallback(localDirectory: perthDir, downloadHFHome: hfHome)
                watermarked = !(wm is NoWatermark)
                model = try await ChatterboxCoreMLModel.load(from: modelDir, watermarker: wm)
            }
            guard let model else { throw VoiceError.modelMissing }
            let condsFile = try VoiceDNA.protectedTemp("safetensors")
            defer { try? FileManager.default.removeItem(at: condsFile) }
            try conds.write(to: condsFile, options: .completeFileProtection)
            let buffer = try await model.generate(text, voice: condsFile,
                                                  options: .multilingual(language: language, exaggeration: exaggeration))
            return (AudioIO.samples(of: buffer), watermarked)
        }
    }
}
