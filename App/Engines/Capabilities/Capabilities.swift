import AVFoundation
import Foundation
import Speech
import Translation

/// What each language can actually do on THIS iPhone right now. Computed at runtime from
/// installed models, system voices and recognisers — never from a hard-coded promise.
struct Capability: Identifiable, Hashable {
    enum Status: String {
        case available = "Available"
        case experimental = "Experimental"
        case needsDownload = "Needs download"
        case needsSetup = "Needs setup"
        case unavailable = "Not available"
    }
    let id: String
    let feature: String
    let status: Status
    let note: String
}

@MainActor
enum CapabilityService {
    static let features = ["Lessons & review", "Native-voice audio", "VoiceDNA (your voice)", "Speech recognition",
                           "Sound-level pronunciation scoring", "AI tutor", "Translation"]

    static func matrix(for l: LanguageInfo, appleTranslation: Capability.Status? = nil) -> [Capability] {
        var out: [Capability] = []
        func add(_ f: String, _ s: Capability.Status, _ n: String) { out.append(.init(id: "\(l.id)-\(f)", feature: f, status: s, note: n)) }

        add("Lessons & review", .available, "20 units, 300 words. Content status: \(l.reviewStatus).")

        let locales = [l.speechLocale] + l.altSpeechLocales
        if let v = locales.lazy.compactMap({ SystemSpeech.bestVoice(for: $0) }).first {
            add("Native-voice audio", .available, "Apple synthetic voice “\(v.name)” (\(v.language)). Labelled as synthetic.")
        } else {
            add("Native-voice audio", .unavailable, "iOS has no \(l.shortName) voice. Audio is limited to your own recordings; no other language's voice is substituted.")
        }

        let vd = VoiceDNA.shared
        if !vd.supports(l) {
            add("VoiceDNA (your voice)", .unavailable, "The on-device voice-cloning model does not support \(l.shortName).")
        } else if !vd.isModelInstalled {
            add("VoiceDNA (your voice)", .needsDownload, "Download the Chatterbox voice model (≈1.1 GB) in Model Manager.")
        } else if vd.profile == nil {
            add("VoiceDNA (your voice)", .needsSetup, "Record a 30-second voice sample in Profile › VoiceDNA.")
        } else {
            add("VoiceDNA (your voice)", .experimental, "Cloned on-device. The Core ML port is validated upstream on Russian only; accent quality in \(l.shortName) is unverified.")
        }

        if AppleRecognizer.supportsOnDevice(l.speechLocale) {
            add("Speech recognition", .available, "Apple on-device recogniser (\(l.speechLocale)).")
        } else if l.whisperCode != nil {
            if ModelManager.shared.installedASRPath() != nil {
                add("Speech recognition", .available, "Whisper on-device (\(l.whisperCode!)).")
            } else {
                add("Speech recognition", .needsDownload, "Download a Whisper model in Model Manager.")
            }
        } else {
            add("Speech recognition", .unavailable, "No on-device recogniser supports \(l.shortName). Practise by listening back to your recordings.")
        }

        add("Sound-level pronunciation scoring", .unavailable, "No on-device phoneme model is available. Rate, pauses and melody are measured instead.")

        if !TutorEngine.runtimeAvailable {
            add("AI tutor", .unavailable, "This build has no llama.cpp runtime (simulator build). Scripted practice is available.")
        } else if ModelManager.shared.installed(.llm).isEmpty {
            add("AI tutor", .needsDownload, "Download a tutor model in Model Manager. Scripted practice works without one.")
        } else if l.reviewStatus.contains("strongly recommended") {
            add("AI tutor", .experimental, "Small local models are weak in \(l.shortName); uncertain output is flagged.")
        } else {
            add("AI tutor", .available, "Runs on this iPhone with llama.cpp; grounded in the curated course.")
        }

        switch appleTranslation {
        case .available?: add("Translation", .available, "Curated phrasebook + Apple on-device translation.")
        case .needsDownload?: add("Translation", .needsDownload, "Curated phrasebook now; Apple translation after downloading the language in iOS Settings.")
        default: add("Translation", .experimental, "Curated phrasebook only; Apple Translation does not support \(l.shortName). Local-AI translation is experimental.")
        }
        return out
    }

    /// Asks the system whether English ↔ language is supported by Apple's on-device translation.
    static func appleTranslationStatus(for l: LanguageInfo) async -> Capability.Status {
        guard l.id != "en" else { return .available }
        let availability = LanguageAvailability()
        let status = await availability.status(from: Locale.Language(identifier: "en"), to: Locale.Language(identifier: l.translationCode))
        switch status {
        case .installed: return .available
        case .supported: return .needsDownload
        case .unsupported: return .unavailable
        @unknown default: return .unavailable
        }
    }
}
