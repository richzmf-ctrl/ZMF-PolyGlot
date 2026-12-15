import SwiftUI

struct ActorScript: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var languageId: String
    var text: String

    struct Line: Hashable { let character: String; let text: String }

    var lines: [Line] {
        text.split(separator: "\n").compactMap { raw in
            let l = raw.trimmingCharacters(in: .whitespaces)
            guard let c = l.firstIndex(of: ":") else { return nil }
            let name = l[..<c].trimmingCharacters(in: .whitespaces)
            let line = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !line.isEmpty, name.count <= 30 else { return nil }
            return Line(character: name, text: line)
        }
    }
    var characters: [String] {
        var seen = Set<String>()
        return lines.map(\.character).filter { seen.insert($0).inserted }
    }

    /// Scripts are private (encrypted on-device).
    static var url: URL { AppPaths.privateDirectory.appendingPathComponent("scripts.enc") }
    static func load() -> [ActorScript] { (try? SecureStore.readJSON([ActorScript].self, from: url)) ?? [] }
    static func save(_ s: [ActorScript]) { try? SecureStore.writeJSON(s, to: url) }

    /// A short original sample scene built from the curated story lines.
    static func sample(_ languageId: String, store: ContentStore = .shared) -> ActorScript {
        let st = store.sentences(languageId, set: "story")
        let pick = { (id: String) in st.first { $0.id == id }?.text ?? "" }
        let text = """
        NARRATOR: \(pick("st01"))
        NARRATOR: \(pick("st02"))
        OLD MAN: \(pick("st04").replacingOccurrences(of: "\"", with: ""))
        ANNA: \(pick("st05").replacingOccurrences(of: "\"", with: ""))
        OLD MAN: \(pick("st06").replacingOccurrences(of: "\"", with: ""))
        """
        return ActorScript(title: "Sample: The Village", languageId: languageId, text: text)
    }
}

struct ActorAcademyView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var scripts: [ActorScript] = ActorScript.load()
    @State private var editing: ActorScript?
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            InfoBanner(text: "Practise lines in another language or accent. This is a rehearsal aid; it does not replace a dialect coach, and feedback is limited to what AccentDNA can measure.", systemImage: "theatermasks")
            NavigationLink { SceneRehearsalView(script: ActorScript.sample(settings.primaryLanguageId)) } label: {
                GlassCard { Text("Sample scene").font(.headline); Text("Original short scene in your primary language").font(.caption).foregroundStyle(.secondary) }
            }
            .buttonStyle(.plain)
            SectionTitle(title: "Your scripts", subtitle: "Encrypted on this iPhone. Format: NAME: line")
            ForEach(scripts) { s in
                NavigationLink { SceneRehearsalView(script: s) } label: {
                    GlassCard {
                        Text(s.title).font(.headline)
                        Text("\(store.language(s.languageId)?.shortName ?? s.languageId) · \(s.lines.count) lines · \(s.characters.joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Edit") { editing = s }
                    Button("Delete", role: .destructive) { scripts.removeAll { $0.id == s.id }; ActorScript.save(scripts) }
                }
            }
            Button("New script") { editing = ActorScript(title: "Untitled scene", languageId: settings.primaryLanguageId, text: "") }
                .buttonStyle(.gold)
        }
        .navigationTitle("Actor's Academy")
        .sheet(item: $editing) { s in
            ScriptEditor(script: s) { updated in
                if let i = scripts.firstIndex(where: { $0.id == updated.id }) { scripts[i] = updated } else { scripts.append(updated) }
                ActorScript.save(scripts)
            }
        }
    }
}

struct ScriptEditor: View {
    @State var script: ActorScript
    let save: (ActorScript) -> Void
    @Environment(\.dismiss) private var dismiss
    private let store = ContentStore.shared

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $script.title)
                Picker("Language", selection: $script.languageId) { ForEach(store.languages) { Text($0.shortName).tag($0.id) } }
                Section {
                    TextEditor(text: $script.text).frame(minHeight: 240).font(.body.monospaced())
                } header: { Text("Script") } footer: { Text("One line per row: CHARACTER: text. Only paste scripts you have the right to use.") }
            }
            .navigationTitle("Script")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(script); dismiss() } }
            }
        }
    }
}

struct SceneRehearsalView: View {
    let script: ActorScript
    @State private var role: String?
    @State private var index = 0
    @State private var cueOnly = false
    @EnvironmentObject private var settings: AppSettings
    private let store = ContentStore.shared

    var body: some View {
        let lang = store.language(script.languageId) ?? store.languages[0]
        let lines = script.lines
        ScreenScroll {
            Picker("Your role", selection: $role) {
                Text("Choose…").tag(String?.none)
                ForEach(script.characters, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .pickerStyle(.menu)
            Toggle("Cue mode (hide my lines)", isOn: $cueOnly)
            if lines.isEmpty {
                Text("This script has no lines in NAME: text format.")
            } else if index < lines.count {
                let line = lines[index]
                let mine = line.character == role
                GlassCard {
                    Text(line.character).font(.caption.weight(.bold)).foregroundStyle(mine ? Theme.accent : .secondary)
                    if mine && cueOnly {
                        Text("Your line — say it from memory").font(.title3).foregroundStyle(.secondary)
                    } else {
                        Text(line.text).font(.title3.weight(.semibold))
                    }
                    if mine {
                        SpeakAndCheckView(target: line.text, language: lang).id(index)
                    } else {
                        Text("Scene partner").font(.caption2).foregroundStyle(.secondary)
                        VoicePlaybackButton(text: line.text, language: lang)
                    }
                    Button("Next line") { index += 1 }.buttonStyle(.gold)
                }
                Text("Line \(index + 1) of \(lines.count)").font(.caption).foregroundStyle(.secondary)
            } else {
                GlassCard {
                    Text("Scene complete").font(.title2.weight(.bold))
                    Button("Run it again") { index = 0 }.buttonStyle(.gold)
                }
            }
        }
        .navigationTitle(script.title)
    }
}
