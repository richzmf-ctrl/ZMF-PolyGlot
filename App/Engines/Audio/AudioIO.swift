import AVFoundation
import Foundation

enum AudioIOError: Error, LocalizedError {
    case unreadable, conversionFailed, empty
    var errorDescription: String? {
        switch self {
        case .unreadable: return "The audio file could not be read."
        case .conversionFailed: return "The audio could not be converted."
        case .empty: return "The recording is empty."
        }
    }
}

enum AudioIO {
    /// Decodes any AVFoundation-readable file to mono Float32 at the requested sample rate.
    static func loadMono(_ url: URL, sampleRate: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let inFormat = file.processingFormat
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inFormat, to: outFormat) else { throw AudioIOError.conversionFailed }
        let inCapacity = AVAudioFrameCount(file.length)
        guard inCapacity > 0, let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: inCapacity) else { throw AudioIOError.empty }
        try file.read(into: inBuf)
        let ratio = sampleRate / inFormat.sampleRate
        let outCapacity = AVAudioFrameCount(Double(inBuf.frameLength) * ratio + 1024)
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: outCapacity) else { throw AudioIOError.conversionFailed }
        var fed = false
        var err: NSError?
        let status = converter.convert(to: outBuf, error: &err) { _, outStatus in
            if fed { outStatus.pointee = .endOfStream; return nil }
            fed = true
            outStatus.pointee = .haveData
            return inBuf
        }
        if status == .error || err != nil { throw err ?? AudioIOError.conversionFailed }
        guard let ch = outBuf.floatChannelData?[0] else { throw AudioIOError.conversionFailed }
        return Array(UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
    }

    static func resample(_ samples: [Float], from: Double, to: Double) throws -> [Float] {
        guard from != to else { return samples }
        let tmp = AppPaths.temporary.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try writeWAV(samples, sampleRate: from, to: tmp)
        return try loadMono(tmp, sampleRate: to)
    }

    /// Writes 16-bit PCM WAV.
    static func writeWAV(_ samples: [Float], sampleRate: Double, to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(samples.count, 1))) else {
            throw AudioIOError.conversionFailed
        }
        guard !samples.isEmpty else { throw AudioIOError.empty }
        buf.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            buf.floatChannelData![0].update(from: src.baseAddress!, count: samples.count)
        }
        try file.write(from: buf)
    }

    static func buffer(_ samples: [Float], sampleRate: Double) -> AVAudioPCMBuffer? {
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(samples.count, 1))) else { return nil }
        buf.frameLength = AVAudioFrameCount(samples.count)
        if !samples.isEmpty {
            samples.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        }
        return buf
    }

    static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let ch = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: ch, count: Int(buffer.frameLength)))
    }
}
