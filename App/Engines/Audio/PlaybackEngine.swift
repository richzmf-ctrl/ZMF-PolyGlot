import AVFoundation
import Foundation

/// Plays reference audio, recordings and synthesised speech with adjustable speed (pitch preserved).
@MainActor
final class PlaybackEngine: ObservableObject {
    static let shared = PlaybackEngine()

    @Published private(set) var isPlaying = false
    @Published var rate: Float = 1.0 { didSet { timePitch.rate = rate } }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var connectedFormat: AVAudioFormat?
    private var generation = 0

    init() {
        engine.attach(player)
        engine.attach(timePitch)
    }

    private func prepare(format: AVAudioFormat) throws {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        }
        try session.setActive(true)
        if connectedFormat != format {
            engine.stop()
            engine.disconnectNodeOutput(player)
            engine.disconnectNodeOutput(timePitch)
            engine.connect(player, to: timePitch, format: format)
            engine.connect(timePitch, to: engine.mainMixerNode, format: format)
            connectedFormat = format
        }
        if !engine.isRunning { try engine.start() }
    }

    func play(samples: [Float], sampleRate: Double, rate: Float? = nil) async {
        guard let buf = AudioIO.buffer(samples, sampleRate: sampleRate) else { return }
        await play(buffer: buf, rate: rate)
    }

    func play(url: URL, rate: Float? = nil) async {
        guard let file = try? AVAudioFile(forReading: url),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil else { return }
        await play(buffer: buf, rate: rate)
    }

    func play(buffer: AVAudioPCMBuffer, rate: Float? = nil) async {
        stop()
        do { try prepare(format: buffer.format) } catch { return }
        if let rate { self.rate = rate }
        generation += 1
        let gen = generation
        isPlaying = true
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in
                cont.resume()
            }
            player.play()
        }
        if gen == generation { isPlaying = false }
    }

    func stop() {
        player.stop()
        isPlaying = false
    }
}
