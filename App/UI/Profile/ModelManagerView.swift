import SwiftUI
import UniformTypeIdentifiers

struct ModelManagerView: View {
    @EnvironmentObject private var models: ModelManager
    @EnvironmentObject private var settings: AppSettings
    @State private var importing = false
    @State private var importMessage: String?
    @State private var confirmDelete: ModelDescriptor?
    @State private var tokensPerSecond: Double?

    var body: some View {
        List {
            Section {
                LabeledContent("Free storage", value: ByteCountFormatter.string(fromByteCount: models.freeDiskBytes, countStyle: .file))
                LabeledContent("Device memory", value: ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
                LabeledContent("Thermal state", value: thermal)
                if let w = models.lastMemoryWarning { LabeledContent("Last memory warning", value: w.formatted(date: .omitted, time: .shortened)) }
                if let t = tokensPerSecond { LabeledContent("Tutor speed (last reply)", value: String(format: "%.1f tokens/s", t)) }
                LabeledContent("LLM runtime in this build", value: TutorEngine.runtimeAvailable ? "llama.cpp (Metal)" : "Not included")
                Text("Models download only when you tap Download. They are verified on-device and then work offline. On a memory warning, loaded models are released automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Diagnostics") }

            ForEach([ModelDescriptor.Kind.llm, .asr, .voice], id: \.self) { kind in
                Section {
                    ForEach(models.catalog.filter { $0.kind == kind }) { m in row(m) }
                } header: { Text(title(kind)) }
            }

            Section {
                Button("Import a model file…") { importing = true }
                Button("Scan Files › ZMF Polyglot › Import") { scanInbox() }
                if let importMessage { Text(importMessage).font(.caption) }
                Text("For offline installation: copy a .gguf or ggml .bin file with the exact catalogue file name. It is accepted only if its SHA-256 matches the catalogue.")
                    .font(.caption2).foregroundStyle(.secondary)
            } header: { Text("Offline import") }
        }
        .navigationTitle("Model Manager")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { importMessage = models.importFile(url) }
        }
        .confirmationDialog("Delete \(confirmDelete?.name ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let m = confirmDelete { models.delete(m) }; confirmDelete = nil }
        }
        .task { tokensPerSecond = await TutorEngine.shared.lastStats?.tokensPerSecond }
        .onAppear { models.refresh() }
    }

    private var thermal: String {
        switch models.thermalState {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot — AI features slowed"
        case .critical: return "Critical — AI paused"
        @unknown default: return "Unknown"
        }
    }

    private func title(_ k: ModelDescriptor.Kind) -> String {
        switch k {
        case .llm: return "J.A.R.V.I.S. tutor (LLM)"
        case .asr: return "Speech recognition (Whisper)"
        case .voice: return "VoiceDNA (voice cloning)"
        }
    }

    @ViewBuilder
    private func row(_ m: ModelDescriptor) -> some View {
        let status = models.status[m.id] ?? .notInstalled
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.name).font(.headline)
                if m.recommended { Text("Recommended").font(.caption2.weight(.bold)).foregroundStyle(Theme.accent) }
            }
            Text("\(ByteCountFormatter.string(fromByteCount: m.sizeBytes, countStyle: .file)) · v\(m.version)").font(.caption)
            Text("Licence: \(m.license)\(m.commercialUseAllowed ? "" : " · NON-COMMERCIAL")").font(.caption2)
            Text("Languages: \(m.languages)").font(.caption2).foregroundStyle(.secondary)
            Text("Hardware: \(m.hardware)").font(.caption2).foregroundStyle(.secondary)
            Link("Source", destination: URL(string: m.source) ?? URL(string: "https://huggingface.co")!).font(.caption2)
            switch status {
            case .notInstalled:
                Button("Download") { models.download(m) }.buttonStyle(.secondary).disabled(settings.lightweightMode && m.kind != .asr)
                if settings.lightweightMode && m.kind != .asr { Text("Turn off lightweight mode to download.").font(.caption2) }
            case .downloading(let p):
                ProgressView(value: p) { Text("Downloading \(Int(p * 100))%").font(.caption) }
                HStack {
                    if m.kind != .voice { Button("Pause") { models.pause(m) }.buttonStyle(.secondary) }
                    Button("Cancel", role: .destructive) { models.cancel(m) }.buttonStyle(.secondary)
                }
            case .paused:
                Text("Paused — progress kept").font(.caption)
                HStack {
                    Button("Resume") { models.download(m) }.buttonStyle(.secondary)
                    Button("Discard", role: .destructive) { models.cancel(m) }.buttonStyle(.secondary)
                }
            case .verifying(let p):
                ProgressView(value: p) { Text("Verifying SHA-256…").font(.caption) }
            case .installed(let v):
                Label(v, systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(Theme.success)
                LabeledContent("On disk", value: ByteCountFormatter.string(fromByteCount: models.installedSize(m), countStyle: .file)).font(.caption)
                HStack {
                    if m.kind == .llm {
                        Button(settings.selectedLLMId == m.id ? "In use" : "Use") { settings.selectedLLMId = m.id }.buttonStyle(.secondary)
                    }
                    if m.kind == .asr {
                        Button(settings.selectedASRId == m.id ? "In use" : "Use") { settings.selectedASRId = m.id }.buttonStyle(.secondary)
                    }
                    if m.kind != .voice { Button("Re-verify") { models.reverify(m) }.buttonStyle(.secondary) }
                    Button("Delete", role: .destructive) { confirmDelete = m }.buttonStyle(.secondary)
                }
            case .failed(let e):
                Text(e).font(.caption).foregroundStyle(Theme.danger)
                HStack {
                    Button("Retry") { models.download(m) }.buttonStyle(.secondary)
                    Button("Delete", role: .destructive) { models.delete(m) }.buttonStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func scanInbox() {
        let files = (try? FileManager.default.contentsOfDirectory(at: AppPaths.importInbox, includingPropertiesForKeys: nil)) ?? []
        if files.isEmpty { importMessage = "The Import folder is empty."; return }
        importMessage = files.map { models.importFile($0) }.joined(separator: "\n")
    }
}
