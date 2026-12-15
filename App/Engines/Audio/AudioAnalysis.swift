import Accelerate
import Foundation

/// Signal-level analysis used by VoiceDNA (recording quality) and AccentDNA (rhythm, pauses, pitch).
/// Everything here is deterministic DSP; nothing is guessed.
enum AudioAnalysis {
    static let silenceDB: Float = -90

    static func db(_ rms: Float) -> Float { rms > 0 ? 20 * log10(rms) : silenceDB }

    /// RMS per frame.
    static func frameRMS(_ x: [Float], sampleRate: Double, frameSeconds: Double = 0.02) -> [Float] {
        let n = max(1, Int(sampleRate * frameSeconds))
        guard x.count >= n else { return x.isEmpty ? [] : [rms(x)] }
        var out: [Float] = []
        out.reserveCapacity(x.count / n)
        x.withUnsafeBufferPointer { p in
            var i = 0
            while i + n <= x.count {
                var r: Float = 0
                vDSP_rmsqv(p.baseAddress! + i, 1, &r, vDSP_Length(n))
                out.append(r)
                i += n
            }
        }
        return out
    }

    static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        var r: Float = 0
        vDSP_rmsqv(x, 1, &r, vDSP_Length(x.count))
        return r
    }

    static func peak(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        var m: Float = 0
        vDSP_maxmgv(x, 1, &m, vDSP_Length(x.count))
        return m
    }

    static func percentile(_ v: [Float], _ p: Double) -> Float {
        guard !v.isEmpty else { return silenceDB }
        let s = v.sorted()
        let idx = min(s.count - 1, max(0, Int(Double(s.count - 1) * p)))
        return s[idx]
    }

    struct Quality: Equatable {
        var duration: Double
        var speechDuration: Double
        var noiseFloorDB: Float
        var speechLevelDB: Float
        var snrDB: Float
        var clippingRatio: Double
        var peakDB: Float

        enum Grade: String { case good = "Good", fair = "Fair", poor = "Poor" }
        var noiseGrade: Grade { snrDB >= 25 ? .good : (snrDB >= 15 ? .fair : .poor) }
        var clippingGrade: Grade { clippingRatio < 0.001 ? .good : (clippingRatio < 0.01 ? .fair : .poor) }
        var levelGrade: Grade { speechLevelDB > -35 ? .good : (speechLevelDB > -45 ? .fair : .poor) }
        var issues: [String] {
            var out: [String] = []
            if noiseGrade == .poor { out.append("Background noise is high (SNR \(Int(snrDB)) dB). Move somewhere quieter.") }
            if clippingGrade != .good { out.append("Some peaks are clipping. Hold the phone a little further away.") }
            if levelGrade == .poor { out.append("Your voice is quiet. Speak closer to the microphone.") }
            return out
        }
    }

    static func quality(_ x: [Float], sampleRate: Double) -> Quality {
        let frames = frameRMS(x, sampleRate: sampleRate).map(db)
        let noise = percentile(frames, 0.10)
        let speech = percentile(frames, 0.90)
        let thr = voiceThreshold(noise: noise, speech: speech)
        let voiced = frames.filter { $0 > thr }.count
        let clipped = x.reduce(0) { $0 + (abs($1) >= 0.985 ? 1 : 0) }
        return Quality(duration: Double(x.count) / sampleRate,
                       speechDuration: Double(voiced) * 0.02,
                       noiseFloorDB: noise, speechLevelDB: speech, snrDB: speech - noise,
                       clippingRatio: x.isEmpty ? 0 : Double(clipped) / Double(x.count),
                       peakDB: db(peak(x)))
    }

    static func voiceThreshold(noise: Float, speech: Float) -> Float {
        // Little dynamic range means the clip is either continuous sound (no pauses) or
        // continuous silence: gate on an absolute floor instead of the relative split.
        if speech - noise < 10 { return max(-50, speech - 10) }
        return max(noise + 6, noise + (speech - noise) * 0.35)
    }

    /// Speech segments as (start, end) seconds, merging gaps shorter than `minGap`.
    static func speechSegments(_ x: [Float], sampleRate: Double, minGap: Double = 0.25) -> [(Double, Double)] {
        let frames = frameRMS(x, sampleRate: sampleRate).map(db)
        guard !frames.isEmpty else { return [] }
        let thr = voiceThreshold(noise: percentile(frames, 0.1), speech: percentile(frames, 0.9))
        var segs: [(Double, Double)] = []
        var start: Int? = nil
        for (i, f) in frames.enumerated() {
            if f > thr { if start == nil { start = i } }
            else if let s = start { segs.append((Double(s) * 0.02, Double(i) * 0.02)); start = nil }
        }
        if let s = start { segs.append((Double(s) * 0.02, Double(frames.count) * 0.02)) }
        var merged: [(Double, Double)] = []
        for s in segs {
            if let last = merged.last, s.0 - last.1 < minGap { merged[merged.count - 1].1 = s.1 }
            else { merged.append(s) }
        }
        return merged.filter { $0.1 - $0.0 >= 0.06 }
    }

    /// Pauses between speech segments (seconds).
    static func pauses(_ x: [Float], sampleRate: Double, minPause: Double = 0.25) -> [Double] {
        let segs = speechSegments(x, sampleRate: sampleRate, minGap: minPause)
        guard segs.count > 1 else { return [] }
        return zip(segs.dropFirst(), segs).map { $0.0 - $1.1 }.filter { $0 >= minPause }
    }

    /// Removes leading/trailing silence and shortens long internal silences to `keepGap`.
    static func removeSilence(_ x: [Float], sampleRate: Double, keepGap: Double = 0.3) -> [Float] {
        let segs = speechSegments(x, sampleRate: sampleRate, minGap: keepGap)
        guard !segs.isEmpty else { return [] }
        let pad = Int(0.05 * sampleRate)
        var out: [Float] = []
        let gap = [Float](repeating: 0, count: Int(keepGap * sampleRate))
        for (i, s) in segs.enumerated() {
            let a = max(0, Int(s.0 * sampleRate) - pad)
            let b = min(x.count, Int(s.1 * sampleRate) + pad)
            if a < b { out.append(contentsOf: x[a..<b]) }
            if i < segs.count - 1 { out.append(contentsOf: gap) }
        }
        return out
    }

    /// Peak-normalises to the target level (dBFS).
    static func normalize(_ x: [Float], targetPeakDB: Float = -1) -> [Float] {
        let p = peak(x)
        guard p > 0 else { return x }
        var g = pow(10, targetPeakDB / 20) / p
        var out = [Float](repeating: 0, count: x.count)
        vDSP_vsmul(x, 1, &g, &out, 1, vDSP_Length(x.count))
        return out
    }

    /// Downsampled envelope for waveform display.
    static func envelope(_ x: [Float], points: Int) -> [Float] {
        guard !x.isEmpty, points > 0 else { return [] }
        let step = max(1, x.count / points)
        var out: [Float] = []
        var i = 0
        while i < x.count {
            let end = min(x.count, i + step)
            var m: Float = 0
            x.withUnsafeBufferPointer { p in vDSP_maxmgv(p.baseAddress! + i, 1, &m, vDSP_Length(end - i)) }
            out.append(m)
            i = end
        }
        return out
    }

    // MARK: - Pitch

    /// Fundamental frequency per 10 ms hop (0 = unvoiced), via normalised autocorrelation, 70–450 Hz.
    static func pitchContour(_ x: [Float], sampleRate: Double) -> [Float] {
        let win = Int(0.04 * sampleRate), hop = Int(0.01 * sampleRate)
        let minLag = Int(sampleRate / 450), maxLag = Int(sampleRate / 70)
        guard x.count > win + maxLag else { return [] }
        let frames = frameRMS(x, sampleRate: sampleRate).map(db)
        let gate = voiceThreshold(noise: percentile(frames, 0.1), speech: percentile(frames, 0.9))
        var out: [Float] = []
        x.withUnsafeBufferPointer { p in
            let base = p.baseAddress!
            var start = 0
            while start + win + maxLag < x.count {
                var energy: Float = 0
                vDSP_svesq(base + start, 1, &energy, vDSP_Length(win))
                let level = db(sqrt(energy / Float(win)))
                if level < gate { out.append(0); start += hop; continue }
                var best: Float = 0
                var bestLag = 0
                for lag in minLag...maxLag {
                    var dot: Float = 0, e2: Float = 0
                    vDSP_dotpr(base + start, 1, base + start + lag, 1, &dot, vDSP_Length(win))
                    vDSP_svesq(base + start + lag, 1, &e2, vDSP_Length(win))
                    let r = dot / max(sqrt(energy * e2), 1e-9)
                    if r > best { best = r; bestLag = lag }
                }
                out.append(best > 0.6 && bestLag > 0 ? Float(sampleRate) / Float(bestLag) : 0)
                start += hop
            }
        }
        return out
    }

    /// Voiced pitch in semitones relative to the speaker's median, resampled to `points`.
    static func normalisedIntonation(_ f0: [Float], points: Int = 50) -> [Float]? {
        let voiced = f0.filter { $0 > 0 }
        guard voiced.count >= 8 else { return nil }
        let median = voiced.sorted()[voiced.count / 2]
        let st = f0.compactMap { $0 > 0 ? 12 * log2($0 / median) : nil }
        return (0..<points).map { i in
            let pos = Double(i) / Double(points - 1) * Double(st.count - 1)
            let lo = Int(pos), hi = min(st.count - 1, lo + 1)
            let t = Float(pos - Double(lo))
            return st[lo] * (1 - t) + st[hi] * t
        }
    }

    /// Pearson correlation of two equally sized contours (-1…1).
    static func correlation(_ a: [Float], _ b: [Float]) -> Float? {
        guard a.count == b.count, a.count > 2 else { return nil }
        let ma = a.reduce(0, +) / Float(a.count), mb = b.reduce(0, +) / Float(b.count)
        var num: Float = 0, da: Float = 0, dbb: Float = 0
        for i in 0..<a.count {
            num += (a[i] - ma) * (b[i] - mb)
            da += (a[i] - ma) * (a[i] - ma)
            dbb += (b[i] - mb) * (b[i] - mb)
        }
        guard da > 1e-6, dbb > 1e-6 else { return nil }
        return num / sqrt(da * dbb)
    }
}
