import XCTest
@testable import ZMFPolyglot

/// Reference vectors generated with py-fsrs 6.3.4 (enable_fuzzing=False),
/// base time 2026-01-01T12:00:00Z. Offsets are seconds from the base time.
final class FSRSTests: XCTestCase {
    struct Step {
        let rating: Int, offset: Int, state: Int, step: Int?
        let stability: Double, difficulty: Double, dueOffset: Int
    }

    static let vectors: [String: [Step]] = [
  "goodPath": [
    .init(rating: 3, offset: 0, state: 1, step: 1, stability: 2.3065, difficulty: 2.118103970459016, dueOffset: 600),
    .init(rating: 3, offset: 600, state: 2, step: nil, stability: 2.3065, difficulty: 2.111214235785395, dueOffset: 173400),
    .init(rating: 3, offset: 87000, state: 2, step: nil, stability: 7.319186097840142, difficulty: 2.1043313908464483, dueOffset: 691800),
    .init(rating: 3, offset: 432600, state: 2, step: nil, stability: 23.205358071858555, difficulty: 2.0974554287524403, dueOffset: 2419800),
    .init(rating: 3, offset: 1469400, state: 2, step: nil, stability: 62.97371280758844, difficulty: 2.0905863426205262, dueOffset: 6912600),
  ],
  "mixed": [
    .init(rating: 1, offset: 0, state: 1, step: 0, stability: 0.212, difficulty: 6.4133, dueOffset: 60),
    .init(rating: 3, offset: 60, state: 1, step: 1, stability: 0.24668918777567272, difficulty: 6.402115069296838, dueOffset: 660),
    .init(rating: 3, offset: 660, state: 2, step: nil, stability: 0.2842063592758949, difficulty: 6.3909413235243795, dueOffset: 87060),
    .init(rating: 4, offset: 173460, state: 2, step: nil, stability: 5.0573801323614545, difficulty: 5.170190465277389, dueOffset: 605460),
    .init(rating: 2, offset: 605460, state: 2, step: nil, stability: 12.290432669075594, difficulty: 6.778975731023651, dueOffset: 1642260),
    .init(rating: 1, offset: 2333460, state: 3, step: 0, stability: 1.6098104310515886, difficulty: 8.92649959504934, dueOffset: 2334060),
    .init(rating: 3, offset: 2334060, state: 2, step: nil, stability: 1.6392912215783777, difficulty: 8.912801464751128, dueOffset: 2506860),
    .init(rating: 3, offset: 2420460, state: 2, step: nil, stability: 2.8088197094061074, difficulty: 8.899117032583215, dueOffset: 2679660),
  ],
  "easyFirst": [
    .init(rating: 4, offset: 0, state: 2, step: nil, stability: 8.2956, difficulty: 1.0, dueOffset: 691200),
    .init(rating: 4, offset: 1296000, state: 2, step: nil, stability: 95.50778429167745, difficulty: 1.0, dueOffset: 9590400),
    .init(rating: 3, offset: 6480000, state: 2, step: nil, stability: 265.25192561569946, difficulty: 1.0, dueOffset: 29376000),
  ],
  "hardThenGood": [
    .init(rating: 2, offset: 0, state: 1, step: 0, stability: 1.2931, difficulty: 5.112170705601056, dueOffset: 330),
    .init(rating: 2, offset: 300, state: 1, step: 0, stability: 1.2931, difficulty: 6.7404595108297, dueOffset: 630),
    .init(rating: 3, offset: 1200, state: 1, step: 1, stability: 1.3358997622047517, difficulty: 6.728947420615708, dueOffset: 1800),
    .init(rating: 3, offset: 87600, state: 2, step: nil, stability: 3.7013484831408756, difficulty: 6.717446842491931, dueOffset: 433200),
    .init(rating: 1, offset: 346800, state: 3, step: 0, stability: 0.7640069263237907, difficulty: 8.906275467785408, dueOffset: 347400),
    .init(rating: 1, offset: 347400, state: 3, step: 0, stability: 0.27610046284243295, difficulty: 9.62572855288472, dueOffset: 348000),
    .init(rating: 3, offset: 348000, state: 2, step: nil, stability: 0.3157417930975563, difficulty: 9.611331193628672, dueOffset: 434400),
  ],
  "lateReview": [
    .init(rating: 3, offset: 0, state: 1, step: 1, stability: 2.3065, difficulty: 2.118103970459016, dueOffset: 600),
    .init(rating: 3, offset: 600, state: 2, step: nil, stability: 2.3065, difficulty: 2.111214235785395, dueOffset: 173400),
    .init(rating: 3, offset: 3456600, state: 2, step: nil, stability: 40.75022071577297, difficulty: 2.1043313908464483, dueOffset: 6999000),
    .init(rating: 3, offset: 20736600, state: 2, step: nil, stability: 305.4474830209132, difficulty: 2.0974554287524403, dueOffset: 47088600),
  ],
    ]

    func testMatchesPythonReferenceImplementation() {
        let base = Date(timeIntervalSince1970: 1_767_268_800) // 2026-01-01T12:00:00Z
        let fsrs = FSRS(enableFuzzing: false)
        for (name, steps) in Self.vectors {
            var card = FSRS.Card(due: base)
            for (i, s) in steps.enumerated() {
                let now = base.addingTimeInterval(TimeInterval(s.offset))
                card = fsrs.review(card, rating: FSRS.Rating(rawValue: s.rating)!, at: now)
                let ctx = "\(name) step \(i)"
                XCTAssertEqual(card.state.rawValue, s.state, ctx)
                XCTAssertEqual(card.step, s.step, ctx)
                XCTAssertEqual(card.stability!, s.stability, accuracy: 1e-9, ctx)
                XCTAssertEqual(card.difficulty!, s.difficulty, accuracy: 1e-9, ctx)
                XCTAssertEqual(Int(card.due.timeIntervalSince(base)), s.dueOffset, ctx)
            }
        }
    }

    func testRatingOrderingOnNewCard() {
        let fsrs = FSRS(enableFuzzing: false)
        let now = Date()
        let card = FSRS.Card(due: now)
        let p = fsrs.preview(card, at: now)
        XCTAssertLessThan(p[.again]!, p[.easy]!)
        XCTAssertLessThanOrEqual(p[.hard]!, p[.good]!)
    }

    func testFuzzStaysWithinRange() {
        var r = 0.0
        let fsrs = FSRS(enableFuzzing: true, random: { r })
        for v in [0.0, 0.5, 0.999] {
            r = v
            let out = fsrs.fuzzed(30 * 86400) / 86400
            XCTAssert((27...33).contains(Int(out)), "fuzzed \(out)")
        }
        XCTAssertEqual(fsrs.fuzzed(2 * 86400), 2 * 86400, "short intervals are not fuzzed")
    }

    func testRetrievabilityDecaysOverTime() {
        let fsrs = FSRS(enableFuzzing: false)
        let base = Date()
        var card = FSRS.Card(due: base)
        card = fsrs.review(card, rating: .good, at: base)
        card = fsrs.review(card, rating: .good, at: base.addingTimeInterval(600))
        let r1 = fsrs.retrievability(of: card, at: base.addingTimeInterval(86400 * 2))
        let r2 = fsrs.retrievability(of: card, at: base.addingTimeInterval(86400 * 20))
        XCTAssertGreaterThan(r1, r2)
        XCTAssert(r1 <= 1 && r2 > 0)
    }
}
