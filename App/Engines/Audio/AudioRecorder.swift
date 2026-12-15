import AVFoundation
import Foundation

/// Microphone recorder (mono 16-bit PCM WAV) with live metering.
@MainActor
final class AudioRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var level: Float = 0          // 0…1 for UI
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var lastURL: URL?
    @Published var permissionDenied = false

    let sampleRate: Double
    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    init(sampleRate: Double = 24_000) {
        self.sampleRate = sampleRate
    }

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start(to url: URL? = nil) async throws {
        guard await AudioRecorder.requestPermission() else {
            permissionDenied = true
            throw NSError(domain: "ZMF", code: 1, userInfo: [NSLocalizedDescriptionKey: "Microphone access is off. Enable it in Settings › ZMF Polyglot."])
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        try session.setActive(true)
        let target = url ?? AppPaths.recordingsDirectory.appendingPathComponent("rec-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let r = try AVAudioRecorder(url: target, settings: settings)
        r.delegate = self
        r.isMeteringEnabled = true
        guard r.record() else { throw AudioIOError.unreadable }
        recorder = r
        lastURL = target
        isRecording = true
        elapsed = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard let r = recorder, r.isRecording else { return }
        r.updateMeters()
        let dB = r.averagePower(forChannel: 0)
        level = max(0, min(1, (dB + 60) / 60))
        elapsed = r.currentTime
    }

    @discardableResult
    func stop() -> URL? {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        return lastURL
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in self.stop() }
    }
}
