import SwiftUI

/// Plays text in the user's VoiceDNA clone when possible, otherwise an Apple voice —
/// and always says which one was used. Never presents a stock voice as the clone.
struct VoicePlaybackButton: View {
    let text: String
    let language: LanguageInfo
    @EnvironmentObject private var voice: VoiceDNA
    @EnvironmentObject private var settings: AppSettings
    @State private var source: VoiceSource?
    @State private var note: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if canClone {
                    Button { Task { await playClone() } } label: { Label("My voice", systemImage: "person.wave.2.fill") }
                        .buttonStyle(.secondary).disabled(busy)
                }
                Button { Task { await playSystem() } } label: { Label("Reference", systemImage: "speaker.wave.2.fill") }
                    .buttonStyle(.secondary).disabled(busy)
            }
            if busy { ProgressView().controlSize(.small) }
            if let source { SourceBadge(source: source) }
            if let note { Text(note).font(.caption2).foregroundStyle(.secondary) }
        }
    }

    private var canClone: Bool {
        !settings.lightweightMode && voice.profile != nil && voice.supports(language) && voice.isModelInstalled
    }

    private func playClone() async {
        busy = true
        defer { busy = false }
        do {
            let s = try await voice.speak(text, language: language)
            source = s.source
            note = s.watermarked ? "Experimental clone · Perth watermark applied" : "Experimental clone · watermark model unavailable, so this clip is NOT watermarked"
            await PlaybackEngine.shared.play(samples: s.samples, sampleRate: s.sampleRate, rate: Float(settings.playbackRate))
        } catch {
            note = error.localizedDescription
        }
    }

    private func playSystem() async {
        busy = true
        defer { busy = false }
        note = nil
        source = await SystemSpeech.shared.speak(text, locale: language.speechLocale, rate: Float(settings.playbackRate))
        if source == nil { note = "No \(language.shortName) voice is available on this iPhone." }
    }
}
