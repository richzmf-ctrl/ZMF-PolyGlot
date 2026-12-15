import SwiftData
import SwiftUI

/// Record → on-device recognition → AccentDNA report. Shared by lessons, the pronunciation lab,
/// Secret Speaker and the Actor's Academy. The recording is deleted when the view goes away.
struct SpeakAndCheckView: View {
    let target: String
    let language: LanguageInfo
    var onResult: ((PronunciationReport) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @StateObject private var recorder = AudioRecorder()
    @State private var report: PronunciationReport?
    @State private var error: String?
    @State private var working = false
    @State private var lastRecording: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    Task { await toggle() }
                } label: {
                    Label(recorder.isRecording ? "Stop" : "Record", systemImage: recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                }
                .buttonStyle(.gold)
                .disabled(working)
                .accessibilityIdentifier("record-button")
                if let lastRecording, !recorder.isRecording {
                    Button { Task { await PlaybackEngine.shared.play(url: lastRecording) } } label: {
                        Label("Play mine", systemImage: "play.circle")
                    }
                    .buttonStyle(.secondary)
                }
            }
            if recorder.isRecording {
                ProgressView(value: Double(recorder.level)).tint(Theme.accent)
                Text(String(format: "%.1f s", recorder.elapsed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if working { ProgressView("Analysing on this iPhone…") }
            if let error { InfoBanner(text: error, systemImage: "exclamationmark.triangle", tint: Theme.warning) }
            if let report { ReportView(report: report) }
        }
        .onDisappear {
            if recorder.isRecording { recorder.stop() }
            if let lastRecording { try? FileManager.default.removeItem(at: lastRecording) }
        }
    }

    private func toggle() async {
        error = nil
        if recorder.isRecording {
            guard let url = recorder.stop() else { return }
            lastRecording = url
            await analyse(url)
        } else {
            if let lastRecording { try? FileManager.default.removeItem(at: lastRecording) }
            report = nil
            do { try await recorder.start() } catch { self.error = error.localizedDescription }
        }
    }

    private func analyse(_ url: URL) async {
        working = true
        defer { working = false }
        do {
            let samples = try AudioIO.loadMono(url, sampleRate: 16_000)
            let transcript = try await SpeechRecognitionRouter.transcribe(fileURL: url, language: language, contextualStrings: [target])
            let ref = await SystemSpeech.shared.render(target, locale: language.speechLocale)
            let r = AccentDNA.assess(target: target, samples: samples, sampleRate: 16_000, transcript: transcript,
                                     reference: ref.map { ($0.samples, $0.sampleRate) })
            report = r
            onResult?(r)
            var wpm: Double?
            if case .measured(let v, _) = r.speakingRate { wpm = Double(v.split(separator: " ").first ?? "") }
            var corr: Double?
            if case .measured(let v, _) = r.intonation, let range = v.range(of: "r = ") {
                corr = Double(v[range.upperBound...].prefix { "-0123456789.".contains($0) })
            }
            context.insert(PronunciationAttemptRecord(languageId: language.id, target: target, transcript: r.transcript,
                                                      engine: r.engine, wordMatchRatio: r.recognitionRatio, speakingRate: wpm,
                                                      pauseCount: AudioAnalysis.pauses(samples, sampleRate: 16_000).count,
                                                      intonationSimilarity: corr))
        } catch {
            self.error = error.localizedDescription
            // Without a recogniser we can still show signal-level measurements.
            if let samples = try? AudioIO.loadMono(url, sampleRate: 16_000) {
                report = AccentDNA.assess(target: target, samples: samples, sampleRate: 16_000,
                                          transcript: Transcript(text: "", words: [], engine: "none", onDevice: true), reference: nil)
            }
        }
    }
}

struct ReportView: View {
    let report: PronunciationReport
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !report.transcript.isEmpty {
                Text("Heard: “\(report.transcript)”").font(.subheadline)
                Text("Recogniser: \(report.engine)").font(.caption2).foregroundStyle(.secondary)
                FlowWords(words: report.words)
            }
            WaveformView(values: report.waveform).frame(height: 40)
            if let ref = report.referenceWaveform {
                WaveformView(values: ref, color: .secondary).frame(height: 28)
                Text("Grey: synthetic reference voice").font(.caption2).foregroundStyle(.secondary)
            }
            if let u = report.userPitch {
                ContourView(user: u, reference: report.referencePitch).frame(height: 60)
            }
            MetricRow(title: "Words recognised", metric: report.wordsRecognized)
            MetricRow(title: "Speaking rate", metric: report.speakingRate)
            MetricRow(title: "Pauses", metric: report.pauses)
            MetricRow(title: "Intonation shape", metric: report.intonation)
            MetricRow(title: "Stress", metric: report.stress)
            MetricRow(title: "Sound-by-sound accuracy", metric: report.phonemeAccuracy)
            MetricRow(title: "Recording quality", metric: report.recordingQuality)
        }
    }
}

struct FlowWords: View {
    let words: [PronunciationReport.WordResult]
    var body: some View {
        let text = words.reduce(Text("")) { acc, w in
            let piece: Text
            switch w.status {
            case .recognized: piece = Text((w.target ?? "") + " ").foregroundColor(Theme.success)
            case .different: piece = Text("\(w.target ?? "")→\(w.heard ?? "") ").foregroundColor(Theme.warning)
            case .missing: piece = Text((w.target ?? "") + " ").foregroundColor(Theme.danger).strikethrough()
            case .extra: piece = Text("+\(w.heard ?? "") ").foregroundColor(.secondary)
            }
            return acc + piece
        }
        text.font(.body)
            .accessibilityLabel(words.map { "\($0.target ?? $0.heard ?? ""): \($0.status.rawValue)" }.joined(separator: ", "))
    }
}
