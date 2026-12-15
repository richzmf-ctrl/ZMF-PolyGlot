import SwiftData
import XCTest
@testable import ZMFPolyglot

final class AudioAnalysisTests: XCTestCase {
    static func tone(_ hz: Float, seconds: Double, sr: Double = 16_000, amp: Float = 0.5) -> [Float] {
        (0..<Int(seconds * sr)).map { amp * sin(2 * .pi * hz * Float($0) / Float(sr)) }
    }

    func testPitchOfSyntheticTone() {
        let x = Self.tone(200, seconds: 1)
        let f0 = AudioAnalysis.pitchContour(x, sampleRate: 16_000).filter { $0 > 0 }
        guard !f0.isEmpty else { return XCTFail("no voiced frames detected") }
        let median = f0.sorted()[f0.count / 2]
        XCTAssertEqual(median, 200, accuracy: 6)
    }

    func testSilenceRemovalAndPauses() {
        let silence = [Float](repeating: 0.0005, count: 8_000)
        let x = Self.tone(180, seconds: 0.6) + silence + silence + Self.tone(220, seconds: 0.6)
        let segs = AudioAnalysis.speechSegments(x, sampleRate: 16_000)
        XCTAssertEqual(segs.count, 2)
        let pauses = AudioAnalysis.pauses(x, sampleRate: 16_000)
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses[0], 1.0, accuracy: 0.1)
        let trimmed = AudioAnalysis.removeSilence(x, sampleRate: 16_000)
        XCTAssertLessThan(trimmed.count, x.count)
    }

    func testQualityFlagsClippingAndNoise() {
        let clean = [Float](repeating: 0.0003, count: 4_000) + Self.tone(200, seconds: 1, amp: 0.3)
        let q = AudioAnalysis.quality(clean, sampleRate: 16_000)
        XCTAssertGreaterThan(q.snrDB, 25)
        XCTAssertEqual(q.clippingGrade, .good)
        let clipped = Self.tone(200, seconds: 1, amp: 2).map { max(-1, min(1, $0)) }
        XCTAssertEqual(AudioAnalysis.quality(clipped, sampleRate: 16_000).clippingGrade, .poor)
    }

    func testContinuousSilenceHasNoSpeech() {
        let x = [Float](repeating: 0, count: 16_000)
        XCTAssertTrue(AudioAnalysis.speechSegments(x, sampleRate: 16_000).isEmpty)
        XCTAssertTrue(AudioAnalysis.pitchContour(x, sampleRate: 16_000).allSatisfy { $0 == 0 })
    }

    func testIntonationCorrelation() {
        let rising = (0..<50).map { Float($0) / 10 }
        XCTAssertEqual(AudioAnalysis.correlation(rising, rising) ?? 0, 1, accuracy: 1e-4)
        XCTAssertEqual(AudioAnalysis.correlation(rising, rising.reversed()) ?? 0, -1, accuracy: 1e-4)
    }

    func testWAVRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rt.wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let x = Self.tone(300, seconds: 0.5, sr: 24_000)
        try AudioIO.writeWAV(x, sampleRate: 24_000, to: url)
        let y = try AudioIO.loadMono(url, sampleRate: 24_000)
        XCTAssertEqual(y.count, x.count, accuracy: 2)
        XCTAssertEqual(AudioAnalysis.rms(y), AudioAnalysis.rms(x), accuracy: 0.01)
    }
}

final class AccentDNATests: XCTestCase {
    func testAlignmentClassifiesWords() {
        let heard = ["bonjour", "comment", "vous"].map { RecognizedWord(text: $0, confidence: 0.9) }
        let r = AccentDNA.align(target: ["Bonjour,", "comment", "allez-vous"], heard: heard)
        XCTAssertEqual(r.first?.status, .recognized)
        XCTAssertEqual(r.filter { $0.status == .recognized }.count, 2)
        XCTAssertTrue(r.contains { $0.status == .different || $0.status == .missing })
    }

    func testReportNeverInventsPhonemeScores() {
        let x = AudioAnalysisTests.tone(200, seconds: 1)
        let t = Transcript(text: "merci", words: [RecognizedWord(text: "merci", confidence: 0.8)], engine: "test", onDevice: true)
        let r = AccentDNA.assess(target: "merci", samples: x, sampleRate: 16_000, transcript: t, reference: nil)
        if case .measured = r.phonemeAccuracy { XCTFail("phoneme accuracy must not be reported") }
        if case .measured = r.intonation { XCTFail("intonation needs a reference") }
        XCTAssertEqual(r.recognitionRatio, 1)
    }
}

@MainActor
final class PersistenceTests: XCTestCase {
    func testProgressSurvivesContainerRecreation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("persist-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let c = try PersistenceSchema.makeContainer(url: url)
            let study = StudyService(context: c.mainContext)
            _ = study.record("fr", "hello", rating: .good, exercise: "test")
            study.recordLesson("fr", "u01", score: 0.9)
            try c.mainContext.save()
        }
        let c2 = try PersistenceSchema.makeContainer(url: url)
        let study2 = StudyService(context: c2.mainContext)
        let card = try XCTUnwrap(study2.card("fr", "hello"))
        XCTAssertEqual(card.reps, 1)
        XCTAssertNotNil(card.stability)
        XCTAssertTrue(study2.lessonRecord("fr", "u01").passed)
        XCTAssertEqual(study2.progress("fr").lessonsPassed, 1)
    }

    func testLessonCompletionAloneIsNotMastery() throws {
        let c = try PersistenceSchema.makeContainer(inMemory: true)
        let study = StudyService(context: c.mainContext)
        study.recordLesson("de", "u01", score: 1.0)
        XCTAssertEqual(study.progress("de").mastered, 0)
        XCTAssertTrue(study.progress("de").estimatedLevel.hasPrefix("A0"))
    }
}

final class TutorAndBabelTests: XCTestCase {
    func testSystemPromptIsGrounded() throws {
        let store = ContentStore.shared
        let l = try XCTUnwrap(store.language("ga"))
        let ctx = TutorContext(language: l, level: "A1", mode: .roleplay, scenario: store.scenarios.first, focusUnits: ["u01"])
        let p = TutorPrompt.system(ctx)
        XCTAssertTrue(p.contains(TutorPrompt.uncertainTag))
        XCTAssertTrue(p.contains("low-resource"))
        let firstTerm = try XCTUnwrap(store.vocabulary("ga", unit: "u01").first?.term)
        XCTAssertTrue(p.contains(firstTerm))
    }

    func testCuratedTranslation() {
        let fr = Babel.curated("hello", from: "en", to: "fr")
        XCTAssertTrue(fr.contains { $0.text == "bonjour" && $0.tier == .curated })
        let sentence = Babel.curated("Thank you, I am fine.", from: "en", to: "fr")
        XCTAssertEqual(sentence.first?.text, "Merci, je vais bien.")
        let back = Babel.curated("Merci, je vais bien.", from: "fr", to: "en")
        XCTAssertEqual(back.first?.text, "Thank you, I am fine.")
        XCTAssertTrue(Babel.curated("xyzzy", from: "en", to: "fr").isEmpty)
    }

    func testScriptParsing() {
        let s = ActorScript(title: "t", languageId: "fr", text: "ANNA: Bonjour !\nnot a line\nOLD MAN: Bienvenue.\nANNA: Merci.")
        XCTAssertEqual(s.lines.count, 3)
        XCTAssertEqual(s.characters, ["ANNA", "OLD MAN"])
    }
}
