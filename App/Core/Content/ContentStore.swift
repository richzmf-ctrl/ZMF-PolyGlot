import Foundation

enum ContentError: Error, LocalizedError {
    case missing(String)
    case malformed(String)
    var errorDescription: String? {
        switch self {
        case .missing(let f): return "Missing content file: \(f)"
        case .malformed(let f): return "Malformed content file: \(f)"
        }
    }
}

/// Loads and indexes the curated, bundled language content.
/// All data is read-only and shipped inside the app (works offline).
final class ContentStore: @unchecked Sendable {
    static let shared: ContentStore = {
        do { return try ContentStore(root: ContentStore.bundledRoot()) }
        catch { fatalError("Content pack failed to load: \(error)") }
    }()

    static func bundledRoot(bundle: Bundle = .main) throws -> URL {
        if let url = bundle.url(forResource: "Content", withExtension: nil) { return url }
        for b in Bundle.allBundles where b.url(forResource: "Content", withExtension: nil) != nil {
            return b.url(forResource: "Content", withExtension: nil)!
        }
        throw ContentError.missing("Content/")
    }

    let languages: [LanguageInfo]
    let futureLanguages: [FutureLanguage]
    let units: [CourseUnit]
    let concepts: [Concept]
    let sentenceInfos: [SentenceInfo]
    let varieties: [Variety]
    let regions: [HeritageRegion]
    let regionDisclaimer: String
    let scenarios: [Scenario]
    let falseFriends: [FalseFriend]
    let models: [ModelDescriptor]

    private let conceptById: [String: Concept]
    private var vocabCache: [String: [VocabEntry]] = [:]
    private var sentenceCache: [String: [Sentence]] = [:]
    private var grammarCache: [String: [GrammarNote]] = [:]
    private let lock = NSLock()
    let root: URL

    init(root: URL) throws {
        self.root = root
        let core = root.appendingPathComponent("core")
        func read(_ name: String) throws -> String {
            let url = core.appendingPathComponent(name)
            guard let s = try? String(contentsOf: url, encoding: .utf8) else { throw ContentError.missing(name) }
            return s
        }
        func json<T: Decodable>(_ name: String, _ type: T.Type) throws -> T {
            let data = try Data(contentsOf: core.appendingPathComponent(name))
            return try JSONDecoder().decode(T.self, from: data)
        }
        struct LangFile: Decodable { let languages: [LanguageInfo]; let futureLanguages: [FutureLanguage] }
        struct VarFile: Decodable { let varieties: [Variety] }
        struct RegFile: Decodable { let disclaimer: String; let regions: [HeritageRegion] }
        struct ScenFile: Decodable { let scenarios: [Scenario] }
        struct ModelFile: Decodable { let models: [ModelDescriptor] }

        let lf = try json("languages.json", LangFile.self)
        languages = lf.languages
        futureLanguages = lf.futureLanguages
        units = TSV.parse(try read("units.tsv")).map {
            CourseUnit(id: $0["id"]!, cefr: $0["cefr"]!, title: $0["title"]!, objective: $0["objective"]!,
                       skills: ($0["skills"] ?? "").components(separatedBy: ","))
        }
        concepts = TSV.parse(try read("concepts.tsv")).map {
            Concept(id: $0["id"]!, unit: $0["unit"]!, english: $0["english"]!, pos: $0["pos"]!)
        }
        conceptById = Dictionary(uniqueKeysWithValues: concepts.map { ($0.id, $0) })
        sentenceInfos = TSV.parse(try read("sentences.tsv")).map {
            SentenceInfo(id: $0["id"]!, set: $0["set"]!, category: $0["category"]!, english: $0["english"]!)
        }
        varieties = try json("varieties.json", VarFile.self).varieties
        let rf = try json("regions.json", RegFile.self)
        regions = rf.regions
        regionDisclaimer = rf.disclaimer
        scenarios = try json("scenarios.json", ScenFile.self).scenarios
        falseFriends = TSV.parse(try read("false_friends.tsv")).map {
            FalseFriend(langA: $0["langA"]!, termA: $0["termA"]!, meaningA: $0["meaningA"]!,
                        langB: $0["langB"]!, termB: $0["termB"]!, meaningB: $0["meaningB"]!)
        }
        models = try json("models.json", ModelFile.self).models
    }

    // MARK: - Lookups

    func language(_ id: String) -> LanguageInfo? { languages.first { $0.id == id } }
    func unit(_ id: String) -> CourseUnit? { units.first { $0.id == id } }
    func concept(_ id: String) -> Concept? { conceptById[id] }
    func region(_ id: String) -> HeritageRegion? { regions.first { $0.id == id } }
    func variety(_ id: String) -> Variety? { varieties.first { $0.id == id } }
    func varieties(for languageId: String) -> [Variety] { varieties.filter { $0.parent == languageId } }
    func scenario(_ id: String) -> Scenario? { scenarios.first { $0.id == id } }

    func vocabulary(_ languageId: String) -> [VocabEntry] {
        lock.lock(); defer { lock.unlock() }
        if let c = vocabCache[languageId] { return c }
        let url = root.appendingPathComponent("languages/\(languageId)/vocab.tsv")
        let rows = (try? String(contentsOf: url, encoding: .utf8)).map(TSV.parse) ?? []
        let entries: [VocabEntry] = rows.compactMap { r in
            guard let cid = r["id"], let c = conceptById[cid] else { return nil }
            return VocabEntry(languageId: languageId, conceptId: cid, term: r["term"] ?? "", note: r["note"] ?? "",
                              english: c.english, unit: c.unit, pos: c.pos)
        }
        vocabCache[languageId] = entries
        return entries
    }

    func vocabulary(_ languageId: String, unit: String) -> [VocabEntry] {
        vocabulary(languageId).filter { $0.unit == unit }
    }

    func entry(_ languageId: String, concept: String) -> VocabEntry? {
        vocabulary(languageId).first { $0.conceptId == concept }
    }

    func sentences(_ languageId: String) -> [Sentence] {
        lock.lock(); defer { lock.unlock() }
        if let c = sentenceCache[languageId] { return c }
        let url = root.appendingPathComponent("languages/\(languageId)/sentences.tsv")
        let rows = (try? String(contentsOf: url, encoding: .utf8)).map(TSV.parse) ?? []
        let texts = Dictionary(rows.compactMap { r in r["id"].map { ($0, r["text"] ?? "") } }, uniquingKeysWith: { a, _ in a })
        let out = sentenceInfos.compactMap { info -> Sentence? in
            guard let t = texts[info.id], !t.isEmpty else { return nil }
            return Sentence(id: info.id, languageId: languageId, text: t, english: info.english, set: info.set, category: info.category)
        }
        sentenceCache[languageId] = out
        return out
    }

    func sentences(_ languageId: String, set: String, category: String? = nil) -> [Sentence] {
        sentences(languageId).filter { $0.set == set && (category == nil || $0.category == category) }
    }

    func grammar(_ languageId: String) -> [GrammarNote] {
        lock.lock(); defer { lock.unlock() }
        if let c = grammarCache[languageId] { return c }
        let url = root.appendingPathComponent("languages/\(languageId)/grammar.tsv")
        let rows = (try? String(contentsOf: url, encoding: .utf8)).map(TSV.parse) ?? []
        let notes = rows.map { GrammarNote(unit: $0["unit"] ?? "", title: $0["title"] ?? "", explanation: $0["explanation"] ?? "") }
        grammarCache[languageId] = notes
        return notes
    }

    func grammar(_ languageId: String, unit: String) -> GrammarNote? {
        grammar(languageId).first { $0.unit == unit }
    }

    /// Curated dictionary lookup in either direction (exact / normalised match).
    func lookup(_ text: String, languageId: String) -> [VocabEntry] {
        let q = TextNormalizer.fold(text)
        guard !q.isEmpty else { return [] }
        return vocabulary(languageId).filter { e in
            TextNormalizer.fold(e.english) == q
                || TextNormalizer.fold(e.term) == q
                || TextNormalizer.termVariants(e.term).contains(q)
                || TextNormalizer.termVariants(e.english).contains(q)
        }
    }
}
