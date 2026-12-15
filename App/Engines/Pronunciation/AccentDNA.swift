import Foundation

/// ZMF AccentDNA — pronunciation feedback built only from measurements this app can actually make
/// on-device. Every metric is either measured (with an explanation of what it means and does not mean)
/// or explicitly unavailable. Recogniser confidence is never presented as pronunciation accuracy.
struct PronunciationReport {
    enum Metric: Equatable {
        case measured(value: String, detail: String)
        case unavailable(reason: String)
    }

    enum WordStatus: String { case recognized, different, missing, extra }

    struct WordResult: Identifiable, Hashable {
        let id = UUID()
        let target: String?
        let heard: String?
        let status: WordStatus
        /// Recogniser confidence for the heard word (not a pronunciation score).
        let recognizerConfidence: Float?
    }

    let targetText: String
    let transcript: String
    let engine: String
    let words: [WordResult]
    let wordsRecognized: Metric
    let speakingRate: Metric
    let pauses: Metric
    let intonation: Metric
    let phonemeAccuracy: Metric
    let stress: Metric
    let recordingQuality: Metric
    let waveform: [Float]
    let referenceWaveform: [Float]?
    let userPitch: [Float]?
    let referencePitch: [Float]?

    /// Number of target words recognised as said (0…1), for review scheduling only.
    let recognitionRatio: Double
}

enum AccentDNA {
    /// Aligns target words with recognised words (word-level Levenshtein alignment).
    static func align(target: [String], heard: [RecognizedWord]) -> [PronunciationReport.WordResult] {
        let t = target.map(TextNormalizer.fold)
        let h = heard.map { TextNormalizer.fold($0.text) }
        let n = t.count, m = h.count
        var d = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { d[i][0] = i }
        for j in 0...m { d[0][j] = j }
        if n > 0 && m > 0 {
            for i in 1...n {
                for j in 1...m {
                    let cost = wordsMatch(t[i - 1], h[j - 1]) ? 0 : 1
                    d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                }
            }
        }
        var out: [PronunciationReport.WordResult] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0, j > 0, d[i][j] == d[i - 1][j - 1] + (wordsMatch(t[i - 1], h[j - 1]) ? 0 : 1) {
                let same = wordsMatch(t[i - 1], h[j - 1])
                out.append(.init(target: target[i - 1], heard: heard[j - 1].text, status: same ? .recognized : .different,
                                 recognizerConfidence: heard[j - 1].confidence))
                i -= 1; j -= 1
            } else if i > 0, d[i][j] == d[i - 1][j] + 1 {
                out.append(.init(target: target[i - 1], heard: nil, status: .missing, recognizerConfidence: nil))
                i -= 1
            } else {
                out.append(.init(target: nil, heard: heard[j - 1].text, status: .extra, recognizerConfidence: heard[j - 1].confidence))
                j -= 1
            }
        }
        return out.reversed()
    }

    static func wordsMatch(_ a: String, _ b: String) -> Bool {
        a == b || (a.count > 4 && Similarity.ratio(a, b) >= 0.85)
    }

    static func tokenize(_ text: String) -> [String] {
        text.split { $0.isWhitespace || ",.!?;:¡¿«»\"“”()".contains($0) }.map(String.init).filter { !$0.isEmpty }
    }

    /// Builds the report. `reference` is a synthetic rendering of the same text (optional) used only for
    /// intonation-shape comparison; it is labelled as synthetic in the UI.
    static func assess(target: String, samples: [Float], sampleRate: Double, transcript: Transcript,
                       reference: (samples: [Float], sampleRate: Double)?) -> PronunciationReport {
        let targetWords = tokenize(target)
        let aligned = align(target: targetWords, heard: transcript.words.isEmpty
                            ? tokenize(transcript.text).map { RecognizedWord(text: $0, confidence: nil) } : transcript.words)
        let ok = aligned.filter { $0.status == .recognized }.count
        let ratio = targetWords.isEmpty ? 0 : Double(ok) / Double(targetWords.count)

        let quality = AudioAnalysis.quality(samples, sampleRate: sampleRate)
        let qualityMetric: PronunciationReport.Metric = .measured(
            value: String(format: "SNR %.0f dB", quality.snrDB),
            detail: quality.issues.isEmpty ? "Clean recording." : quality.issues.joined(separator: " "))

        let segs = AudioAnalysis.speechSegments(samples, sampleRate: sampleRate)
        let speechTime = segs.reduce(0) { $0 + ($1.1 - $1.0) }
        let span = (segs.last?.1 ?? 0) - (segs.first?.0 ?? 0)
        let rate: PronunciationReport.Metric = span > 0.3 && !targetWords.isEmpty
            ? .measured(value: String(format: "%.0f words/min", Double(targetWords.count) / span * 60),
                        detail: String(format: "%.1f s from first to last sound, %.1f s of voiced speech.", span, speechTime))
            : .unavailable(reason: "Not enough speech detected.")

        let pauseList = AudioAnalysis.pauses(samples, sampleRate: sampleRate)
        let long = pauseList.filter { $0 >= 0.6 }
        let pauses: PronunciationReport.Metric = .measured(
            value: "\(pauseList.count) pause\(pauseList.count == 1 ? "" : "s")",
            detail: long.isEmpty ? "No long hesitations." : "\(long.count) pause(s) of 0.6 s or longer — aim for smoother linking.")

        let userF0 = AudioAnalysis.pitchContour(samples, sampleRate: sampleRate)
        let userShape = AudioAnalysis.normalisedIntonation(userF0)
        var refShape: [Float]?
        var refWave: [Float]?
        let intonation: PronunciationReport.Metric
        if let reference {
            let refF0 = AudioAnalysis.pitchContour(reference.samples, sampleRate: reference.sampleRate)
            refShape = AudioAnalysis.normalisedIntonation(refF0)
            refWave = AudioAnalysis.envelope(reference.samples, points: 120)
            if let u = userShape, let r = refShape, let c = AudioAnalysis.correlation(u, r) {
                let words = c > 0.6 ? "similar" : (c > 0.3 ? "partly similar" : "different")
                intonation = .measured(value: "Melody \(words) (r = \(String(format: "%.2f", c)))",
                                       detail: "Compares the shape of your pitch movement with a synthetic voice reading the same text. A synthetic voice is one possible native-like melody, not the only correct one.")
            } else {
                intonation = .unavailable(reason: "Not enough voiced speech to trace a pitch contour.")
            }
        } else {
            intonation = .unavailable(reason: "No reference voice is available for this language on this iPhone, so melody cannot be compared.")
        }

        return PronunciationReport(
            targetText: target, transcript: transcript.text, engine: transcript.engine, words: aligned,
            wordsRecognized: .measured(value: "\(ok) of \(targetWords.count) words",
                                       detail: "How many target words the on-device recogniser (\(transcript.engine)) heard. A recogniser can accept a strong accent or reject a correct regional form, so this is not a pronunciation score."),
            speakingRate: rate, pauses: pauses, intonation: intonation,
            phonemeAccuracy: .unavailable(reason: "No phoneme-level pronunciation model is available on-device, so the app does not estimate sound-by-sound accuracy."),
            stress: .unavailable(reason: "Word-stress detection is not reliable enough on-device to report. Listen and compare instead."),
            recordingQuality: qualityMetric,
            waveform: AudioAnalysis.envelope(samples, points: 120), referenceWaveform: refWave,
            userPitch: userShape, referencePitch: refShape, recognitionRatio: ratio)
    }
}

/// Minimal pairs (curated, Content/core/minimal_pairs.tsv).
struct MinimalPair: Identifiable, Hashable {
    let id: String
    let language: String
    let a: String
    let b: String
    let contrast: String
    let note: String

    static func all(root: URL = ContentStore.shared.root) -> [MinimalPair] {
        guard let text = try? String(contentsOf: root.appendingPathComponent("core/minimal_pairs.tsv"), encoding: .utf8) else { return [] }
        return TSV.parse(text).enumerated().compactMap { i, r in
            guard let l = r["lang"], let a = r["a"], let b = r["b"] else { return nil }
            return MinimalPair(id: "\(l)-\(i)", language: l, a: a, b: b, contrast: r["contrast"] ?? "", note: r["note"] ?? "")
        }
    }
}
