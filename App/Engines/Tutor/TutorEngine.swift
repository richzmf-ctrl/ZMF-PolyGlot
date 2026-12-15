import Foundation
import ZMFLlamaKit

/// What the tutor is doing in a conversation.
enum TutorMode: String, Codable, CaseIterable, Identifiable {
    case conversation, correction, explanation, roleplay, lessonGenerator
    var id: String { rawValue }
}

struct TutorContext {
    var language: LanguageInfo
    var level: String
    var mode: TutorMode
    var scenario: Scenario?
    var focusUnits: [String]
    var nativeLanguageHint: String = "English"

    /// Low-resource languages where a small local model is unreliable.
    var isLowResource: Bool { language.reviewStatus.contains("strongly recommended") }
}

/// Builds grounded prompts. The model is given the curated vocabulary and grammar for the
/// focus units and is told to stay inside them and to flag anything it is unsure about.
enum TutorPrompt {
    static let uncertainTag = "[uncertain]"

    static func system(_ c: TutorContext, store: ContentStore = .shared) -> String {
        let units = c.focusUnits.isEmpty ? ["u01", "u02"] : c.focusUnits
        let vocab = units.flatMap { store.vocabulary(c.language.id, unit: $0) }.prefix(45)
        let grammar = units.compactMap { store.grammar(c.language.id, unit: $0) }.prefix(3)
        var s = """
        You are J.A.R.V.I.S., a patient \(c.language.shortName) tutor inside the ZMF Polyglot app. \
        The learner's level is about \(c.level) (CEFR). Their reference language is \(c.nativeLanguageHint).
        Rules:
        - Reply mainly in \(c.language.shortName) at the learner's level; keep replies under 80 words.
        - Prefer the reference vocabulary below. Do not invent words.
        - If you are not certain a form, spelling or usage is correct, write \(uncertainTag) right after it.
        - When the learner makes a mistake, give the corrected sentence, then one short explanation in \(c.nativeLanguageHint).
        - Never claim to be human. Never claim a phrase is regional slang unless it is in the reference list.
        """
        if c.isLowResource {
            s += "\n- \(c.language.shortName) is a low-resource language for you. Use only the reference vocabulary where possible and mark everything else \(uncertainTag)."
        }
        switch c.mode {
        case .conversation: s += "\nMode: free conversation. Ask one question at a time."
        case .correction: s += "\nMode: correction. Correct each learner message, then continue the conversation."
        case .explanation: s += "\nMode: explanation. Explain grammar clearly in \(c.nativeLanguageHint) with two short examples."
        case .roleplay:
            if let sc = c.scenario {
                s += "\nMode: role-play. You are \(sc.aiRole). The learner's goal: \(sc.userGoal). Stay in character; if the learner is stuck, offer a hint in brackets."
            }
        case .lessonGenerator:
            s += "\nMode: lesson generator. Output plain lines of the form: target phrase | English meaning. No commentary."
        }
        if !vocab.isEmpty {
            s += "\nReference vocabulary (\(c.language.shortName) = English):\n"
            s += vocab.map { "\($0.term) = \($0.english)" }.joined(separator: "; ")
        }
        for g in grammar {
            s += "\nReference grammar — \(g.title): \(g.explanation)"
        }
        return s
    }

    /// Words in a reply that are not in the curated vocabulary — shown greyed so the learner
    /// knows which parts are grounded and which are model output.
    static func ungroundedWords(in text: String, languageId: String, store: ContentStore = .shared) -> Set<String> {
        let known = Set(store.vocabulary(languageId).flatMap { TextNormalizer.termVariants($0.term) + [TextNormalizer.fold($0.term)] }
            .flatMap { $0.split(separator: " ").map(String.init) })
        let words = text.split { !$0.isLetter && $0 != "'" && $0 != "’" }.map { TextNormalizer.fold(String($0)) }
        return Set(words.filter { $0.count > 2 && !known.contains($0) })
    }
}

/// Local LLM tutor running llama.cpp on-device. No network, no external inference.
actor TutorEngine {
    static let shared = TutorEngine()

    enum TutorError: LocalizedError {
        case noModel, unavailableOnThisBuild, thermal
        var errorDescription: String? {
            switch self {
            case .noModel: return "No tutor model is installed. Download one in Profile → Model Manager, or use scripted practice."
            case .unavailableOnThisBuild: return "The on-device LLM runtime is not available in this build (simulator builds have no llama.cpp)."
            case .thermal: return "The device is too hot to run the tutor model right now. Try again in a few minutes."
            }
        }
    }

    private var session: LlamaSession?
    private var loadedPath: String?
    private(set) var lastStats: LlamaSession.Stats?

    nonisolated static var runtimeAvailable: Bool { LlamaSession.isAvailable }

    func unload() {
        session = nil
        loadedPath = nil
    }

    var loadedModelPath: String? { loadedPath }

    private func ensureLoaded(path: String, template: String?) throws -> LlamaSession {
        guard LlamaSession.isAvailable else { throw TutorError.unavailableOnThisBuild }
        if let session, loadedPath == path { return session }
        session = nil
        let t = LlamaSession.ChatTemplate(rawValue: template ?? "chatml") ?? .chatml
        let ram = ProcessInfo.processInfo.physicalMemory
        let ctx = ram >= 7_500_000_000 ? 4096 : 2048
        let s = try LlamaSession(config: .init(modelPath: path, contextLength: ctx, template: t))
        session = s
        loadedPath = path
        return s
    }

    /// Streams a reply token by token. Cancelling the consuming task stops generation.
    nonisolated func reply(history: [(role: String, content: String)], context: TutorContext, modelPath: String,
               template: String?, maxTokens: Int = 320) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.run(history: history, context: context, modelPath: modelPath, template: template,
                                       maxTokens: maxTokens) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(history: [(role: String, content: String)], context: TutorContext, modelPath: String,
                     template: String?, maxTokens: Int, yield: @Sendable (String) -> Void) throws {
        if ProcessInfo.processInfo.thermalState == .critical { throw TutorError.thermal }
        let s = try ensureLoaded(path: modelPath, template: template)
        var msgs = [LlamaSession.Message(role: "system", content: TutorPrompt.system(context))]
        msgs += history.suffix(12).map { LlamaSession.Message(role: $0.role, content: $0.content) }
        lastStats = try s.generate(msgs, maxTokens: maxTokens, temperature: 0.6) { piece in
            yield(piece)
            return !Task.isCancelled
        }
    }

    /// One-shot completion (used by the custom lesson generator and experimental translation).
    func complete(system: String, user: String, modelPath: String, template: String?, maxTokens: Int = 400) throws -> String {
        let s = try ensureLoaded(path: modelPath, template: template)
        var out = ""
        let stats = try s.generate([.init(role: "system", content: system), .init(role: "user", content: user)],
                                   maxTokens: maxTokens, temperature: 0.3) { piece in
            out += piece
            return !Task.isCancelled
        }
        lastStats = stats
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Model-free practice used in lightweight mode or when no LLM is installed.
/// Every line comes from curated content, and the UI labels it "Scripted practice".
struct ScriptedPartner {
    let language: LanguageInfo
    let scenario: Scenario?
    private(set) var queue: [Sentence]

    init(language: LanguageInfo, scenario: Scenario?, store: ContentStore = .shared) {
        self.language = language
        self.scenario = scenario
        let units = scenario?.units ?? ["u01", "u02"]
        var lines = units.flatMap { store.sentences(language.id, set: "lesson", category: $0) }
        if lines.isEmpty { lines = store.sentences(language.id, set: "lesson") }
        queue = lines
    }

    var opening: String? {
        if let o = scenario?.opening, scenario?.defaultLanguage == language.id { return o }
        return queue.first?.text
    }

    /// Next prompt line plus the English gloss, cycling through the curated set.
    mutating func next() -> Sentence? {
        guard !queue.isEmpty else { return nil }
        let s = queue.removeFirst()
        queue.append(s)
        return s
    }
}
