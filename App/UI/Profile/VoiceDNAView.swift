import AVFoundation
import SwiftUI

struct VoiceDNAView: View {
    @EnvironmentObject private var voice: VoiceDNA
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var system = SystemSpeech.shared
    @StateObject private var recorder = AudioRecorder(sampleRate: 24_000)
    @State private var consent: VoiceDNA.Consent = .ownVoice
    @State private var speakerName = ""
    @State private var attested = false
    @State private var recording: URL?
    @State private var quality: AudioAnalysis.Quality?
    @State private var message: String?
    @State private var testText = ""
    @State private var testLanguage = "fr"
    @State private var confirmDelete = false
    private let store = ContentStore.shared

    static let readingPassage = """
    I am recording this sample to create my own voice profile on this iPhone. \
    The quick brown fox jumps over the lazy dog, and the five boxing wizards jump quickly. \
    I like to learn the languages of my family, one word and one story at a time. \
    Today the weather is calm, the coffee is warm, and I am speaking clearly at my normal pace.
    """

    var body: some View {
        Form {
            Section {
                Text("VoiceDNA clones a voice on this iPhone with Chatterbox Multilingual (Core ML). It can speak Dutch, French, German, Italian, Danish and English; quality in each is experimental. It cannot speak Irish, Welsh, Scottish Gaelic, Scots, Romansh, Hungarian or Slovak — those use your recordings or an Apple voice, always labelled.")
                    .font(.caption)
                if settings.lightweightMode { Text("Lightweight mode is on: the voice model will not be loaded.").font(.caption).foregroundStyle(Theme.warning) }
            }

            if let p = voice.profile {
                Section {
                    LabeledContent("Speaker", value: p.speakerName)
                    LabeledContent("Consent", value: p.consent.title)
                    LabeledContent("Created", value: p.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Speech used", value: String(format: "%.0f s", p.speechSeconds))
                    LabeledContent("Recording SNR", value: String(format: "%.0f dB", p.snrDB))
                    if let w = voice.watermarkActive { LabeledContent("Watermark", value: w ? "Perth watermark active" : "Not available — clips are NOT watermarked") }
                    Text("Stored encrypted (AES-GCM, key in Keychain, this device only).").font(.caption2).foregroundStyle(.secondary)
                } header: { Text("Your profile") }
                Section {
                    Picker("Language", selection: $testLanguage) {
                        ForEach(store.languages.filter { voice.supports($0) }) { Text($0.shortName).tag($0.id) }
                    }
                    TextField("Text to speak", text: $testText, axis: .vertical)
                    if let l = store.language(testLanguage), !testText.isEmpty { VoicePlaybackButton(text: testText, language: l) }
                } header: { Text("Try it") }
                Section {
                    Button("Regenerate from stored sample") { Task { await run { try await voice.regenerate() } } }
                        .disabled(!models.isVoiceReady)
                    Button("Delete voice profile", role: .destructive) { confirmDelete = true }
                }
            } else {
                Section {
                    Picker("Whose voice?", selection: $consent) {
                        ForEach(VoiceDNA.Consent.allCases) { Text($0.title).tag($0) }
                    }
                    TextField(consent == .ownVoice ? "Your name" : "Speaker's name", text: $speakerName)
                    Toggle(isOn: $attested) {
                        Text(consent == .ownVoice
                             ? "I confirm this is my own voice and I will not use clips to impersonate anyone."
                             : "I confirm this person gave me explicit permission to clone their voice for language practice, and I will not use clips to impersonate them.")
                            .font(.caption)
                    }
                } header: { Text("1 · Consent") }

                Section {
                    Text(Self.readingPassage).font(.callout)
                    Text("Find a quiet room, hold the phone 20–30 cm away and read for 25–30 seconds.").font(.caption).foregroundStyle(.secondary)
                    Button(recorder.isRecording ? "Stop (\(Int(recorder.elapsed)) s)" : "Record sample") { Task { await toggle() } }
                        .disabled(!attested || speakerName.trimmingCharacters(in: .whitespaces).isEmpty)
                    if recorder.isRecording { ProgressView(value: Double(recorder.level)) }
                    if let q = quality {
                        LabeledContent("Speech detected", value: String(format: "%.1f s", q.speechDuration))
                        LabeledContent("Signal-to-noise", value: "\(Int(q.snrDB)) dB · \(q.noiseGrade.rawValue)")
                        LabeledContent("Clipping", value: q.clippingGrade.rawValue)
                        LabeledContent("Level", value: q.levelGrade.rawValue)
                        ForEach(q.issues, id: \.self) { Text($0).font(.caption).foregroundStyle(Theme.warning) }
                    }
                } header: { Text("2 · Record") }

                Section {
                    if !models.isVoiceReady {
                        NavigationLink("Download the voice model first") { ModelManagerView() }
                    }
                    Button(voice.phase == .cloning ? "Creating profile…" : "Create my VoiceDNA profile") {
                        guard let recording else { return }
                        Task { await run { try await voice.createProfile(from: recording, speakerName: speakerName, consent: consent, attested: attested) }
                            self.recording = nil; quality = nil }
                    }
                    .disabled(recording == nil || !attested || !models.isVoiceReady || voice.phase == .cloning || settings.lightweightMode)
                    Text("The sample is cleaned (silence removed, level normalised), then turned into a voice embedding on-device. The raw recording is deleted; an encrypted cleaned copy is kept so you can regenerate.")
                        .font(.caption2).foregroundStyle(.secondary)
                } header: { Text("3 · Create") }
            }

            if let message { Section { Text(message).font(.caption) } }

            Section {
                Text("Apple Personal Voice (iOS Accessibility) is a separate, Apple-made clone of your voice. It speaks English only and stays on-device.")
                    .font(.caption)
                switch system.personalVoiceStatus {
                case .authorized:
                    Text(system.personalVoices.isEmpty ? "Authorised, but no Personal Voice exists yet. Create one in Settings › Accessibility › Personal Voice." : "Available: \(system.personalVoices.map(\.name).joined(separator: ", "))")
                        .font(.caption)
                    if let l = store.language("en"), !system.personalVoices.isEmpty {
                        Button("Speak an English phrase in my Personal Voice") {
                            Task { _ = await SystemSpeech.shared.speak("Welcome to the language of my ancestors.", locale: l.speechLocale, usePersonalVoice: true) }
                        }
                    }
                case .denied: Text("Access denied. You can change this in Settings.").font(.caption)
                case .unsupported: Text("Personal Voice is not supported on this device.").font(.caption)
                default: Button("Allow ZMF Polyglot to use my Personal Voice") { Task { await system.requestPersonalVoice() } }
                }
            } header: { Text("Apple Personal Voice") }
        }
        .navigationTitle("ZMF VoiceDNA")
        .confirmationDialog("Delete your voice profile and its encrypted sample?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await voice.deleteProfile() } }
        }
        .onDisappear {
            if recorder.isRecording { recorder.stop() }
            if let recording { try? FileManager.default.removeItem(at: recording) }
        }
    }

    private func toggle() async {
        message = nil
        if recorder.isRecording {
            guard let url = recorder.stop() else { return }
            recording = url
            quality = try? VoiceDNA.assess(recording: url)
        } else {
            if let recording { try? FileManager.default.removeItem(at: recording) }
            recording = nil; quality = nil
            do { try await recorder.start() } catch { message = error.localizedDescription }
        }
    }

    private func run(_ op: () async throws -> Void) async {
        do { try await op(); message = "Done." } catch { message = error.localizedDescription }
    }
}

extension ModelManager {
    var isVoiceReady: Bool { voiceModelDirectory() != nil }
}
