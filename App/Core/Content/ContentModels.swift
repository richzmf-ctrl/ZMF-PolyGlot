import Foundation

struct LanguageInfo: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let nativeName: String
    let family: String
    let speechLocale: String
    let altSpeechLocales: [String]
    let whisperCode: String?
    let chatterboxCode: String?
    let translationCode: String
    let reviewStatus: String
    let flag: String

    var shortName: String { name.components(separatedBy: " — ").first ?? name }
}

struct FutureLanguage: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let nativeName: String
}

struct CourseUnit: Identifiable, Hashable {
    let id: String
    let cefr: String
    let title: String
    let objective: String
    let skills: [String]
    var number: Int { Int(id.dropFirst()) ?? 0 }
}

struct Concept: Identifiable, Hashable {
    let id: String
    let unit: String
    let english: String
    let pos: String
}

struct VocabEntry: Identifiable, Hashable {
    let languageId: String
    let conceptId: String
    let term: String
    let note: String
    let english: String
    let unit: String
    let pos: String
    var id: String { "\(languageId):\(conceptId)" }
}

struct SentenceInfo: Identifiable, Hashable {
    let id: String
    let set: String       // lesson | secret | story
    let category: String  // unit id or phrase category
    let english: String
}

struct Sentence: Identifiable, Hashable {
    let id: String
    let languageId: String
    let text: String
    let english: String
    let set: String
    let category: String
}

struct GrammarNote: Hashable {
    let unit: String
    let title: String
    let explanation: String
}

struct VarietySample: Codable, Hashable {
    let standard: String
    let variety: String
    let english: String
}

struct Variety: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let parent: String
    let kind: String
    let region: String
    let speechLocale: String
    let description: String
    let features: [String]
    let samples: [VarietySample]
}

struct RegionVocab: Codable, Hashable {
    let term: String
    let lang: String
    let english: String
}

struct HeritageRegion: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let group: String
    let lat: Double
    let lon: Double
    let languages: [String]
    let varieties: [String]
    let history: String
    let culture: [String]
    let dialects: String
    let vocabulary: [RegionVocab]
}

struct Scenario: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let icon: String
    let defaultLanguage: String?
    let aiRole: String
    let userGoal: String
    let units: [String]
    let opening: String?
}

struct FalseFriend: Hashable {
    let langA: String, termA: String, meaningA: String
    let langB: String, termB: String, meaningB: String
}

struct ModelDescriptor: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case llm, asr, voice }
    let id: String
    let kind: Kind
    let name: String
    let version: String
    let source: String
    let url: String?
    let repoId: String?
    let fileName: String?
    let sha256: String?
    let sizeBytes: Int64
    let license: String
    let commercialUseAllowed: Bool
    let languages: String
    let hardware: String
    let capabilities: [String]
    let chatTemplate: String?
    let multiFile: Bool?
    let recommended: Bool
}
