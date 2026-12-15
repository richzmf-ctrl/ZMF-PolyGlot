import SwiftData
import SwiftUI

struct PrivacyView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var voice: VoiceDNA
    @Environment(\.modelContext) private var context
    @State private var exportURL: URL?
    @State private var includeHeritage = false
    @State private var confirm: Action?
    @State private var message: String?

    enum Action: String, Identifiable {
        case recordings, progress, heritage, voice, everything
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recordings: return "Delete practice recordings"
            case .progress: return "Delete all learning progress"
            case .heritage: return "Delete heritage profile"
            case .voice: return "Delete VoiceDNA profile"
            case .everything: return "Reset everything"
            }
        }
    }

    var body: some View {
        Form {
            Section {
                Label("No account, no analytics, no ads, no tracking SDKs.", systemImage: "hand.raised.fill")
                Label("No text or audio is sent to any server. Network is used only for model downloads you start, and for Apple's translation language downloads if you request them.", systemImage: "network.slash")
                Label("Voice profile, heritage profile and scripts are encrypted (AES-GCM, key in the Keychain, this device only) with iOS complete file protection.", systemImage: "lock.doc.fill")
                Label("The progress database uses iOS file protection and is included in your device backups (use encrypted backups). Downloaded models are excluded from backups.", systemImage: "externaldrive.badge.icloud")
            } header: { Text("How your data is handled") }

            Section {
                Toggle("Require \(BiometricGate.biometryName) to open the app", isOn: Binding(get: { settings.appLockEnabled }, set: { on in
                    Task { if await BiometricGate.authenticate(reason: on ? "Turn on app lock" : "Turn off app lock") { settings.appLockEnabled = on } }
                }))
            } header: { Text("Lock") }

            Section {
                Toggle("Include heritage profile", isOn: $includeHeritage)
                Button("Create export file") { export() }
                if let exportURL {
                    ShareLink(item: exportURL) { Label("Share export (JSON)", systemImage: "square.and.arrow.up") }
                    Text("The file is unencrypted once you share it. Voice data is never exported.").font(.caption2).foregroundStyle(.secondary)
                }
            } header: { Text("Export") }

            Section {
                ForEach([Action.recordings, .progress, .heritage, .voice]) { a in
                    Button(a.title, role: .destructive) { confirm = a }
                }
                Button(Action.everything.title, role: .destructive) { confirm = .everything }
                    .accessibilityHint("Deletes all data, keys and settings. Downloaded models are kept.")
                if let message { Text(message).font(.caption) }
            } header: { Text("Delete") }
        }
        .navigationTitle("Privacy & data")
        .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let a = confirm { Task { await perform(a) } }; confirm = nil }
        } message: { Text("This cannot be undone.") }
    }

    private func export() {
        struct Card: Codable { let language: String; let concept: String; let due: Date; let reps: Int; let lapses: Int; let stability: Double?; let difficulty: Double? }
        struct Lesson: Codable { let language: String; let unit: String; let best: Double; let attempts: Int }
        struct Phrase: Codable { let language: String; let english: String; let target: String; let category: String; let source: String; let verified: Bool }
        struct Export: Codable { let app: String; let exportedAt: Date; let cards: [Card]; let lessons: [Lesson]; let phrases: [Phrase]; let heritage: HeritageProfile? }
        let cards = ((try? context.fetch(FetchDescriptor<CardRecord>())) ?? []).map {
            Card(language: $0.languageId, concept: $0.conceptId, due: $0.due, reps: $0.reps, lapses: $0.lapses, stability: $0.stability, difficulty: $0.difficulty)
        }
        let lessons = ((try? context.fetch(FetchDescriptor<LessonRecord>())) ?? []).map {
            Lesson(language: $0.languageId, unit: $0.unitId, best: $0.bestScore, attempts: $0.attempts)
        }
        let phrases = ((try? context.fetch(FetchDescriptor<PhraseRecord>())) ?? []).map {
            Phrase(language: $0.languageId, english: $0.english, target: $0.target, category: $0.category, source: $0.source, verified: $0.verified)
        }
        let e = Export(app: "ZMF Polyglot 0.1.0", exportedAt: Date(), cards: cards, lessons: lessons, phrases: phrases,
                       heritage: includeHeritage ? HeritageStore.load() : nil)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let url = AppPaths.temporary.appendingPathComponent("ZMFPolyglot-export.json")
        do {
            try enc.encode(e).write(to: url, options: .completeFileProtection)
            exportURL = url
        } catch {
            message = "Export failed: \(error.localizedDescription)"
        }
    }

    private func deleteProgress() {
        try? context.delete(model: CardRecord.self)
        try? context.delete(model: ReviewLogRecord.self)
        try? context.delete(model: LessonRecord.self)
        try? context.delete(model: MistakeRecord.self)
        try? context.delete(model: PronunciationAttemptRecord.self)
        try? context.delete(model: MessageRecord.self)
        try? context.delete(model: ConversationRecord.self)
        try? context.delete(model: PhraseRecord.self)
        try? context.delete(model: StudyDayRecord.self)
        try? context.delete(model: CustomLessonRecord.self)
        try? context.save()
    }

    private func perform(_ a: Action) async {
        let fm = FileManager.default
        switch a {
        case .recordings:
            try? fm.removeItem(at: AppPaths.recordingsDirectory)
            message = "Practice recordings deleted."
        case .progress:
            deleteProgress()
            message = "Learning progress deleted."
        case .heritage:
            HeritageStore.delete()
            message = "Heritage profile deleted."
        case .voice:
            await voice.deleteProfile()
            message = "Voice profile deleted."
        case .everything:
            deleteProgress()
            await voice.deleteProfile()
            HeritageStore.delete()
            try? fm.removeItem(at: AppPaths.recordingsDirectory)
            try? fm.removeItem(at: AppPaths.privateDirectory)
            if let exportURL { try? fm.removeItem(at: exportURL) }
            SecureStore.destroyKey()
            ReviewReminder.cancel()
            settings.resetAll()
            message = "Everything was reset. Downloaded models were kept (delete them in Model Manager)."
        }
    }
}
