import CryptoKit
import XCTest
@testable import ZMFPolyglot

final class ContentTests: XCTestCase {
    let store = ContentStore.shared

    func testCoreCounts() {
        XCTAssertEqual(store.languages.count, 13)
        XCTAssertEqual(store.units.count, 20)
        XCTAssertEqual(store.concepts.count, 300)
        XCTAssertEqual(store.varieties.count, 18)
        XCTAssertEqual(store.regions.count, 21)
        XCTAssertEqual(store.scenarios.count, 20)
        XCTAssertEqual(store.futureLanguages.map(\.id).sorted(), ["cs", "fy", "hr", "sl"])
    }

    func testEveryLanguageHasCompleteCourse() {
        for l in store.languages {
            let vocab = store.vocabulary(l.id)
            XCTAssertEqual(vocab.count, 300, "\(l.id) vocabulary")
            XCTAssertTrue(vocab.allSatisfy { !$0.term.isEmpty }, "\(l.id) has empty terms")
            XCTAssertEqual(store.grammar(l.id).count, 20, "\(l.id) grammar notes")
            for u in store.units {
                XCTAssertEqual(store.vocabulary(l.id, unit: u.id).count, 15, "\(l.id) \(u.id)")
                XCTAssertNotNil(store.grammar(l.id, unit: u.id), "\(l.id) grammar \(u.id)")
                XCTAssertFalse(store.sentences(l.id, set: "lesson", category: u.id).isEmpty, "\(l.id) examples \(u.id)")
            }
            XCTAssertEqual(store.sentences(l.id, set: "story").count, 6, "\(l.id) story")
        }
    }

    func testRegionsCarryNoPersonalPercentages() {
        for r in store.regions {
            XCTAssertFalse(r.history.contains("%"), r.id)
            XCTAssertFalse(r.languages.isEmpty, r.id)
            for id in r.languages { XCTAssertNotNil(store.language(id), "\(r.id) → \(id)") }
            for id in r.varieties { XCTAssertNotNil(store.variety(id), "\(r.id) → \(id)") }
        }
    }

    func testVarietiesReferenceKnownLanguages() {
        for v in store.varieties { XCTAssertNotNil(store.language(v.parent), v.id) }
    }

    func testModelCatalogIsPinned() {
        XCTAssertFalse(store.models.isEmpty)
        for m in store.models {
            if m.url != nil {
                XCTAssertEqual(m.sha256?.count, 64, m.id)
                XCTAssertNotNil(m.fileName, m.id)
            } else {
                XCTAssertNotNil(m.repoId, m.id)
            }
            XCTAssertGreaterThan(m.sizeBytes, 0)
            XCTAssertFalse(m.license.isEmpty)
        }
    }

    func testMinimalPairsUseKnownLanguages() {
        let pairs = MinimalPair.all()
        XCTAssertGreaterThanOrEqual(pairs.count, 25)
        for p in pairs {
            XCTAssertNotNil(store.language(p.language), p.id)
            XCTAssertNotEqual(p.a, p.b)
        }
    }

    func testCuratedLookupBothDirections() {
        XCTAssertTrue(store.lookup("bonjour", languageId: "fr").contains { $0.conceptId == "hello" })
        XCTAssertTrue(store.lookup("hello", languageId: "fr").contains { $0.term == "bonjour" })
    }

    func testOnlyClonableLanguagesHaveChatterboxCodes() {
        let clonable = Set(store.languages.compactMap(\.chatterboxCode))
        XCTAssertEqual(clonable, ["nl", "fr", "de", "it", "da", "en"])
        XCTAssertTrue(clonable.isSubset(of: VoiceDNA.modelLanguages))
    }
}

final class LearningTests: XCTestCase {
    func testLessonBuilderIsDeterministicAndComplete() throws {
        let b = LessonBuilder(includeListening: true, includeSpeaking: true)
        let a = try XCTUnwrap(b.build(languageId: "nl", unitId: "u03", seed: 42))
        let c = try XCTUnwrap(b.build(languageId: "nl", unitId: "u03", seed: 42))
        XCTAssertEqual(a.practice.map(\.answer), c.practice.map(\.answer))
        XCTAssertEqual(a.assessment.count, 10)
        XCTAssertEqual(a.vocabulary.count, 15)
        XCTAssertNotNil(a.grammar)
        XCTAssertTrue(a.assessment.allSatisfy(\.isAssessment))
        for e in a.practice + a.assessment where !e.options.isEmpty && e.kind != .orderWords {
            XCTAssertTrue(e.options.contains(e.answer), "answer missing from options")
            XCTAssertEqual(Set(e.options).count, e.options.count, "duplicate options")
        }
        XCTAssertTrue(a.practice.contains { $0.kind == .speak })
    }

    func testAnswerChecker() {
        XCTAssertEqual(AnswerChecker.check("bonjour", expected: "bonjour"), .correct)
        XCTAssertEqual(AnswerChecker.check("Bonjour", expected: "bonjour"), .correct)
        XCTAssertEqual(AnswerChecker.check("cafe", expected: "café"), .accentMistake(expected: "café"))
        XCTAssertEqual(AnswerChecker.check("bonjuor", expected: "bonjour"), .wrong(expected: "bonjour"))
        XCTAssertEqual(AnswerChecker.check("merc", expected: "merci"), .typo(expected: "merci"))
        XCTAssertEqual(AnswerChecker.check("", expected: "merci"), .wrong(expected: "merci"))
    }

    func testPlannerRespectsTimeAndPutsReviewsFirst() {
        let inputs: [DailyPlanner.LanguageInput] = [
            .init(languageId: "fr", role: .primary, dueReviews: 40, nextUnit: "u02", recentErrorUnits: [], accuracy: 0.9, speakingAvailable: true),
            .init(languageId: "nl", role: .heritage, dueReviews: 0, nextUnit: "u01", recentErrorUnits: [], accuracy: nil, speakingAvailable: true),
        ]
        for minutes in [5, 10, 20, 45, 90] {
            let plan = DailyPlanner.plan(minutes: minutes, languages: inputs)
            XCTAssertLessThanOrEqual(plan.map(\.minutes).reduce(0, +), minutes, "minutes \(minutes)")
            XCTAssertEqual(plan.first?.kind, .review)
        }
        XCTAssertTrue(DailyPlanner.plan(minutes: 30, languages: []).isEmpty)
    }

    func testCrossLanguageComparison() {
        let cmp = CrossLanguageComparison("nl", "de")
        XCTAssertEqual(cmp.rows.count, 300)
        XCTAssertGreaterThan(cmp.cognateShare, 0.2)
        XCTAssertFalse(cmp.falseFriends.isEmpty)
        let unrelated = CrossLanguageComparison("hu", "sk")
        XCTAssertLessThan(unrelated.cognateShare, cmp.cognateShare)
    }

    func testStreakCounting() {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let days: Set<String> = [Streak.dayKey(today, calendar: cal),
                                 Streak.dayKey(cal.date(byAdding: .day, value: -1, to: today)!, calendar: cal),
                                 Streak.dayKey(cal.date(byAdding: .day, value: -2, to: today)!, calendar: cal),
                                 Streak.dayKey(cal.date(byAdding: .day, value: -4, to: today)!, calendar: cal)]
        XCTAssertEqual(Streak.count(days: days, today: today, calendar: cal), 3)
    }
}

final class HeritageParserTests: XCTestCase {
    /// SYNTHETIC fixture — invented numbers, not anyone's real ancestry.
    static let syntheticReport = """
    Ethnicity estimate
    France
    50%
    Denmark 30%
    Quebec
    < 1%
    Southern Wales 11.5%
    Atlantis Highlands 7%
    """

    func testParsesSyntheticReport() {
        let r = HeritageParser.parse(Self.syntheticReport)
        XCTAssertEqual(r.percentages["france"], 50)
        XCTAssertEqual(r.percentages["denmark"], 30)
        XCTAssertEqual(r.percentages["south-wales"], 11.5)
        XCTAssertEqual(r.percentages["quebec"] ?? 0, 0.5, accuracy: 0.01)
        XCTAssertTrue(r.unmatchedLines.contains { $0.contains("Atlantis") })
    }

    func testProfileRankingAndLanguageWeights() {
        var p = HeritageProfile()
        p.percentages = ["france": 50, "denmark": 30, "south-wales": 20]
        XCTAssertEqual(p.ranked.first?.regionId, "france")
        XCTAssertEqual(p.total, 100)
        let w = p.languageWeights()
        XCTAssertEqual(w.first?.languageId, "fr")
    }
}

final class SecurityTests: XCTestCase {
    func testEncryptionRoundTripWithExplicitKey() throws {
        let key = SymmetricKey(size: .bits256)
        let plain = Data("synthetic secret".utf8)
        let sealed = try SecureStore.encrypt(plain, key: key)
        XCTAssertNotEqual(sealed, plain)
        XCTAssertEqual(try SecureStore.decrypt(sealed, key: key), plain)
        XCTAssertThrowsError(try SecureStore.decrypt(sealed, key: SymmetricKey(size: .bits256)))
    }

    func testStreamingSHA256MatchesKnownVector() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sha-test.txt")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try SecureStore.sha256(fileAt: url), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(SecureStore.sha256(of: Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
