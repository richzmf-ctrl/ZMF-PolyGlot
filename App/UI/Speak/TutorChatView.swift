import SwiftData
import SwiftUI

struct ChatLine: Identifiable, Equatable {
    let id = UUID()
    var role: String
    var text: String
    var gloss: String? = nil
    var scripted = false
}

/// Conversation with the on-device tutor (or scripted practice when no model is available).
struct TutorChatView: View {
    let language: LanguageInfo
    let scenario: Scenario?

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var models: ModelManager
    @Environment(\.modelContext) private var context
    @State private var mode: TutorMode = .conversation
    @State private var lines: [ChatLine] = []
    @State private var input = ""
    @State private var generating = false
    @State private var task: Task<Void, Never>?
    @State private var scripted: ScriptedPartner?
    @State private var conversation: ConversationRecord?
    @State private var errorText: String?
    @State private var voiceCaptions = true

    private var llm: (ModelDescriptor, URL)? {
        guard !settings.lightweightMode, TutorEngine.runtimeAvailable else { return nil }
        return models.installedLLM(preferred: settings.selectedLLMId)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(lines) { l in bubble(l).id(l.id) }
                        if let errorText { InfoBanner(text: errorText, systemImage: "exclamationmark.triangle", tint: Theme.warning) }
                    }
                    .padding()
                }
                .onChange(of: lines) { _, _ in if let last = lines.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } } }
            }
            composer
        }
        .background(Theme.backdrop)
        .navigationTitle(scenario?.title ?? "J.A.R.V.I.S.")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: start)
        .onDisappear { task?.cancel() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let llm {
                Label("\(llm.0.name) · on this iPhone", systemImage: "cpu").font(.caption).foregroundStyle(.secondary)
            } else {
                Label("Scripted practice (no tutor model in use)", systemImage: "text.book.closed").font(.caption).foregroundStyle(.secondary)
            }
            if language.reviewStatus.contains("strongly recommended") && llm != nil {
                Text("\(language.shortName) is low-resource for local AI: words marked [uncertain] need checking.").font(.caption2).foregroundStyle(Theme.warning)
            }
            if scenario == nil && llm != nil {
                Picker("Mode", selection: $mode) {
                    Text("Chat").tag(TutorMode.conversation)
                    Text("Correct me").tag(TutorMode.correction)
                    Text("Explain").tag(TutorMode.explanation)
                }
                .pickerStyle(.segmented)
            }
            if let sc = scenario { Text("Goal: \(sc.userGoal)").font(.caption) }
        }
        .padding(.horizontal).padding(.top, 8)
    }

    private func bubble(_ l: ChatLine) -> some View {
        let mine = l.role == "user"
        return HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(l.text).font(.body)
                if let g = l.gloss, voiceCaptions { Text(g).font(.caption).foregroundStyle(.secondary) }
                if !mine {
                    HStack(spacing: 12) {
                        SpeakButton(text: l.text.replacingOccurrences(of: TutorPrompt.uncertainTag, with: ""), language: language, compact: true)
                        if l.scripted { Text("Curated line").font(.caption2).foregroundStyle(.secondary) }
                        else { Text("AI-generated").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
            }
            .padding(12)
            .background(mine ? Theme.royal.opacity(0.25) : Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.stroke))
            if !mine { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(mine ? "You" : "Tutor"): \(l.text)")
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Write in \(language.shortName)…", text: $input, axis: .vertical)
                .lineLimit(1...4)
                .padding(10).background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("chat-input")
            if generating {
                Button { task?.cancel(); generating = false } label: { Image(systemName: "stop.circle.fill").font(.title) }
                    .accessibilityLabel("Stop generating")
            } else {
                Button { send() } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty && llm != nil)
                    .accessibilityLabel(llm == nil ? "Next line" : "Send")
            }
        }
        .padding()
        .background(.ultraThinMaterial)
    }

    private func start() {
        guard lines.isEmpty else { return }
        let conv = ConversationRecord(title: scenario?.title ?? "Tutor · \(language.shortName)", languageId: language.id, scenarioId: scenario?.id)
        context.insert(conv)
        conversation = conv
        if llm == nil {
            var s = ScriptedPartner(language: language, scenario: scenario)
            if let o = s.opening {
                lines.append(ChatLine(role: "assistant", text: o, scripted: true))
                _ = s.next()
            }
            scripted = s
        } else if let o = scenario?.opening, scenario?.defaultLanguage == language.id {
            lines.append(ChatLine(role: "assistant", text: o, scripted: true))
        } else {
            lines.append(ChatLine(role: "assistant", text: ContentStore.shared.sentences(language.id, set: "lesson", category: "u01").first?.text ?? "Hello!", scripted: true))
        }
        if mode == .conversation, scenario != nil { mode = .roleplay }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        input = ""
        errorText = nil
        if !text.isEmpty {
            lines.append(ChatLine(role: "user", text: text))
            conversation?.messages.append(MessageRecord(role: "user", text: text))
        }
        if let llm {
            generate(with: llm)
        } else if var s = scripted {
            if let next = s.next() {
                lines.append(ChatLine(role: "assistant", text: next.text, gloss: next.english, scripted: true))
            }
            scripted = s
        }
    }

    private func generate(with llm: (ModelDescriptor, URL)) {
        let units = scenario?.units ?? []
        let ctx = TutorContext(language: language, level: StudyService(context: context).progress(language.id).estimatedLevel,
                               mode: scenario != nil ? .roleplay : mode, scenario: scenario, focusUnits: units)
        let history = lines.map { (role: $0.role, content: $0.text) }
        lines.append(ChatLine(role: "assistant", text: ""))
        let idx = lines.count - 1
        generating = true
        task = Task {
            do {
                for try await piece in TutorEngine.shared.reply(history: history, context: ctx, modelPath: llm.1.path, template: llm.0.chatTemplate) {
                    lines[idx].text += piece
                }
                conversation?.messages.append(MessageRecord(role: "assistant", text: lines[idx].text))
                conversation?.updatedAt = Date()
            } catch {
                errorText = error.localizedDescription
                if lines[idx].text.isEmpty { lines.remove(at: idx) }
            }
            generating = false
        }
    }
}
