import SwiftData
import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var voice: VoiceDNA
    @EnvironmentObject private var models: ModelManager
    @State private var newInterest = ""

    var body: some View {
        Form {
            Section {
                Stepper("Daily study: \(settings.dailyMinutes) min", value: $settings.dailyMinutes, in: 5...120, step: 5)
                Toggle("Daily review reminder", isOn: $settings.reminderEnabled)
                    .onChange(of: settings.reminderEnabled) { _, on in
                        Task {
                            if on { if !(await ReviewReminder.requestAuthorization()) { settings.reminderEnabled = false } }
                            else { ReviewReminder.cancel() }
                        }
                    }
                if settings.reminderEnabled {
                    Stepper("Reminder at \(settings.reminderHour):00", value: $settings.reminderHour, in: 6...22)
                }
                Slider(value: $settings.playbackRate, in: 0.5...1.5, step: 0.1) { Text("Playback speed") }
                Text("Playback speed: \(String(format: "%.1f", settings.playbackRate))×").font(.caption)
                Toggle("Hide subtitles in practice", isOn: $settings.hideSubtitles)
                HStack {
                    TextField("Add an interest (for tutor topics)", text: $newInterest)
                    Button("Add") { settings.interests.append(newInterest); newInterest = "" }.disabled(newInterest.isEmpty)
                }
                if !settings.interests.isEmpty {
                    Text(settings.interests.joined(separator: ", ")).font(.caption)
                    Button("Clear interests") { settings.interests = [] }.font(.caption)
                }
            } header: { Text("Study") }

            Section {
                Picker("Appearance", selection: $settings.appearance) {
                    Text("System").tag(AppearanceMode.system)
                    Text("Light").tag(AppearanceMode.light)
                    Text("Dark").tag(AppearanceMode.dark)
                }
                Toggle("Lightweight mode", isOn: $settings.lightweightMode)
                Text("Lightweight mode never loads the tutor or voice-cloning models.").font(.caption).foregroundStyle(.secondary)
            } header: { Text("App") }

            Section {
                NavigationLink { VoiceDNAView() } label: {
                    LabeledContent("ZMF VoiceDNA", value: voice.profile == nil ? "Not set up" : "Profile ready")
                }
                NavigationLink { ModelManagerView() } label: {
                    LabeledContent("Model Manager", value: "\(models.catalog.filter { models.status[$0.id]?.isInstalled ?? false }.count) of \(models.catalog.count) installed")
                }
                NavigationLink("Capability report") { CapabilityMatrixView() }
            } header: { Text("On-device AI") }

            Section {
                NavigationLink("Privacy & data") { PrivacyView() }
                NavigationLink("About & licences") { AboutView() }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.backdrop)
        .navigationTitle("Profile")
    }
}

struct CapabilityMatrixView: View {
    @State private var translation: [String: Capability.Status] = [:]
    private let store = ContentStore.shared

    var body: some View {
        List {
            Section {
                Text("Computed now from this iPhone's voices, recognisers and installed models. Nothing here is assumed.").font(.caption)
            }
            ForEach(store.languages) { l in
                Section {
                    ForEach(CapabilityService.matrix(for: l, appleTranslation: translation[l.id])) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(c.feature).font(.subheadline); Spacer(); StatusPill(status: c.status) }
                            Text(c.note).font(.caption2).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: { Text("\(l.flag) \(l.shortName)") }
            }
        }
        .navigationTitle("Capabilities")
        .task {
            for l in store.languages { translation[l.id] = await CapabilityService.appleTranslationStatus(for: l) }
        }
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.1.0")
                LabeledContent("Build", value: (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1")
                Text("ZMF Polyglot — Heritage Languages · ZMF Technologies").font(.caption)
            }
            Section {
                licence("llama.cpp / ggml", "MIT", "On-device LLM runtime")
                licence("whisper.cpp", "MIT", "On-device speech recognition runtime")
                licence("chatterbox-coreml", "MIT", "Core ML port of Chatterbox (voice cloning)")
                licence("Chatterbox Multilingual (Resemble AI)", "MIT", "Voice model weights, downloaded on demand")
                licence("Perth watermarker (Resemble AI)", "MIT", "Audio watermark, downloaded on demand")
                licence("Qwen3 models (Alibaba Qwen)", "Apache-2.0", "Tutor model weights, downloaded on demand")
                licence("OpenAI Whisper weights", "MIT", "Speech recognition weights, downloaded on demand")
            } header: { Text("Third-party components") } footer: {
                Text("Model weights are not bundled in the app; each is downloaded only when you choose, from the source listed in Model Manager, and verified on-device.")
            }
            Section {
                Text("Course content is author-drafted and awaiting native-speaker review; each language shows its review status. Low-resource languages (Irish, Welsh, Scottish Gaelic, Scots, Romansh) especially need review.")
                    .font(.caption)
                Text("Performance on physical iPhone hardware has not been verified by the developer of this build. See docs/PHYSICAL_DEVICE_CHECKLIST.md.")
                    .font(.caption)
            } header: { Text("Honesty notes") }
        }
        .navigationTitle("About")
    }

    private func licence(_ name: String, _ lic: String, _ use: String) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(name).font(.subheadline); Spacer(); Text(lic).font(.caption.weight(.semibold)) }
            Text(use).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
