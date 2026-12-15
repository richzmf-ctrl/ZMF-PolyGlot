import ChatterboxCoreML
import Foundation
import UIKit

/// Downloads, verifies, imports and deletes on-device AI models.
/// Nothing is downloaded automatically; every download is user-initiated.
@MainActor
final class ModelManager: NSObject, ObservableObject {
    static let shared = ModelManager()

    enum Status: Equatable {
        case notInstalled
        case downloading(Double)
        case paused
        case verifying(Double)
        case installed(verified: String)
        case failed(String)

        var isInstalled: Bool { if case .installed = self { return true } else { return false } }
        var isBusy: Bool {
            switch self {
            case .downloading, .verifying: return true
            default: return false
            }
        }
    }

    @Published private(set) var status: [String: Status] = [:]
    @Published private(set) var thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var lastMemoryWarning: Date?

    let catalog: [ModelDescriptor]
    private var session: URLSession!
    private var taskToModel: [Int: String] = [:]
    private var tasks: [String: URLSessionDownloadTask] = [:]

    override init() {
        catalog = ContentStore.shared.models
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = true
        cfg.timeoutIntervalForResource = 60 * 60 * 6
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        refresh()
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleMemoryWarning() }
        }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.thermalState = ProcessInfo.processInfo.thermalState }
        }
    }

    // MARK: - Paths

    func directory(for m: ModelDescriptor) -> URL {
        let d = AppPaths.modelsDirectory.appendingPathComponent(m.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func fileURL(for m: ModelDescriptor) -> URL? {
        m.fileName.map { directory(for: m).appendingPathComponent($0) }
    }

    private func resumeURL(_ id: String) -> URL {
        let d = AppPaths.modelsDirectory.appendingPathComponent(".resume", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent(id)
    }

    private func markerURL(_ m: ModelDescriptor) -> URL { directory(for: m).appendingPathComponent(".verified") }

    var hfHome: URL { AppPaths.modelsDirectory.appendingPathComponent("hf", isDirectory: true) }

    func voiceModelDirectory() -> URL? {
        guard let m = catalog.first(where: { $0.kind == .voice }), let repo = m.repoId else { return nil }
        let dir = ModelRepository.downloadDirectory(hfHome: hfHome, repoId: repo)
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("default-conds.safetensors").path) ? dir : nil
    }

    func perthDirectory() -> URL? {
        let dir = ModelRepository.downloadDirectory(hfHome: hfHome, repoId: ModelRepository.perthRepoId)
        return FileManager.default.fileExists(atPath: dir.path) ? dir : nil
    }

    // MARK: - State

    func refresh() {
        for m in catalog {
            if case .downloading = status[m.id] { continue }
            if case .verifying = status[m.id] { continue }
            if m.kind == .voice {
                status[m.id] = voiceModelDirectory() != nil
                    ? .installed(verified: "Downloaded with the Hugging Face Hub client (per-file hashes are managed by the Hub; not pinned here)")
                    : .notInstalled
            } else if let url = fileURL(for: m), FileManager.default.fileExists(atPath: url.path) {
                let marker = (try? String(contentsOf: markerURL(m), encoding: .utf8)) ?? ""
                status[m.id] = marker == m.sha256 ? .installed(verified: "SHA-256 verified") : .failed("Not verified — re-verify or delete")
            } else if FileManager.default.fileExists(atPath: resumeURL(m.id).path) {
                status[m.id] = .paused
            } else {
                status[m.id] = .notInstalled
            }
        }
    }

    func installed(_ kind: ModelDescriptor.Kind) -> [ModelDescriptor] {
        catalog.filter { $0.kind == kind && (status[$0.id]?.isInstalled ?? false) }
    }

    func installedLLM(preferred: String?) -> (ModelDescriptor, URL)? {
        let list = installed(.llm)
        let pick = list.first { $0.id == preferred } ?? list.first { $0.recommended } ?? list.first
        guard let m = pick, let url = fileURL(for: m) else { return nil }
        return (m, url)
    }

    func installedASRPath(preferred: String? = nil) -> String? {
        let preferred = preferred ?? AppSettings.shared.selectedASRId
        let list = installed(.asr)
        let pick = list.first { $0.id == preferred } ?? list.first { $0.recommended } ?? list.first
        return pick.flatMap(fileURL(for:))?.path
    }

    func installedSize(_ m: ModelDescriptor) -> Int64 {
        let dir: URL = m.kind == .voice ? hfHome : directory(for: m)
        return Self.size(of: dir)
    }

    static func size(of dir: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let u as URL in e {
            total += Int64((try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    var freeDiskBytes: Int64 {
        let v = try? AppPaths.modelsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    // MARK: - Download

    func download(_ m: ModelDescriptor) {
        if m.kind == .voice { downloadVoiceModel(m); return }
        guard let s = m.url, let url = URL(string: s) else { return }
        if freeDiskBytes > 0 && freeDiskBytes < m.sizeBytes + 200_000_000 {
            status[m.id] = .failed("Not enough free storage (needs \(ByteCountFormatter.string(fromByteCount: m.sizeBytes, countStyle: .file)))")
            return
        }
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: resumeURL(m.id)) {
            task = session.downloadTask(withResumeData: data)
            try? FileManager.default.removeItem(at: resumeURL(m.id))
        } else {
            task = session.downloadTask(with: url)
        }
        taskToModel[task.taskIdentifier] = m.id
        tasks[m.id] = task
        status[m.id] = .downloading(0)
        task.resume()
    }

    /// Pauses (keeping resume data) so the download can continue later.
    func pause(_ m: ModelDescriptor) {
        guard let t = tasks[m.id] else { return }
        t.cancel { [weak self] data in
            Task { @MainActor in
                guard let self else { return }
                if let data { try? data.write(to: self.resumeURL(m.id)) }
                self.status[m.id] = data != nil ? .paused : .notInstalled
                self.tasks[m.id] = nil
            }
        }
    }

    func cancel(_ m: ModelDescriptor) {
        tasks[m.id]?.cancel()
        tasks[m.id] = nil
        try? FileManager.default.removeItem(at: resumeURL(m.id))
        voiceTask?.cancel()
        status[m.id] = .notInstalled
    }

    private var voiceTask: Task<Void, Never>?

    private func downloadVoiceModel(_ m: ModelDescriptor) {
        guard let repo = m.repoId else { return }
        status[m.id] = .downloading(0)
        let home = hfHome
        voiceTask = Task { [weak self] in
            do {
                let result = try await ModelRepository.download(
                    repoId: repo, hfHome: home,
                    matching: ModelRepository.Variant.multilingual.runtimeGlobs) { p in
                        Task { @MainActor in self?.status[m.id] = .downloading(p * 0.95) }
                    }
                _ = try await ModelRepository.download(repoId: ModelRepository.perthRepoId, hfHome: home,
                                                       matching: ModelRepository.perthGlobs)
                await MainActor.run {
                    if result.isPartiallyApplied || !result.stillStale.isEmpty {
                        self?.status[m.id] = .failed("Download incomplete — tap Download again to resume")
                    } else {
                        self?.refresh()
                    }
                }
            } catch {
                await MainActor.run { self?.status[m.id] = .failed(error.localizedDescription) }
            }
        }
    }

    private func finish(modelId: String, tempURL: URL) {
        guard let m = catalog.first(where: { $0.id == modelId }), let dest = fileURL(for: m) else { return }
        let staged = dest.appendingPathExtension("part")
        do {
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.moveItem(at: tempURL, to: staged)
        } catch {
            status[modelId] = .failed("Could not save the download: \(error.localizedDescription)")
            return
        }
        verify(m, staged: staged, dest: dest)
    }

    /// Verifies a staged file against the pinned SHA-256 and installs it on success.
    func verify(_ m: ModelDescriptor, staged: URL, dest: URL) {
        guard let expected = m.sha256 else { return }
        status[m.id] = .verifying(0)
        let id = m.id
        let marker = markerURL(m)
        Task.detached(priority: .utility) {
            let actual = try? SecureStore.sha256(fileAt: staged) { p in
                Task { @MainActor in ModelManager.shared.status[id] = .verifying(p) }
            }
            await MainActor.run {
                if actual == expected {
                    try? FileManager.default.removeItem(at: dest)
                    try? FileManager.default.moveItem(at: staged, to: dest)
                    try? expected.write(to: marker, atomically: true, encoding: .utf8)
                    ModelManager.shared.status[id] = .installed(verified: "SHA-256 verified")
                } else {
                    try? FileManager.default.removeItem(at: staged)
                    ModelManager.shared.status[id] = .failed("Checksum mismatch — the file was discarded")
                }
            }
        }
    }

    /// Re-hashes an installed file (e.g. after an offline import).
    func reverify(_ m: ModelDescriptor) {
        guard let dest = fileURL(for: m), FileManager.default.fileExists(atPath: dest.path) else { return }
        let staged = dest.appendingPathExtension("part")
        try? FileManager.default.removeItem(at: staged)
        try? FileManager.default.moveItem(at: dest, to: staged)
        verify(m, staged: staged, dest: dest)
    }

    /// Offline import: the user picks a file (e.g. copied via Finder/Files). Only accepted if its hash matches a catalogued model.
    func importFile(_ url: URL) -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let m = catalog.first(where: { $0.fileName == url.lastPathComponent }), let dest = fileURL(for: m) else {
            return "\(url.lastPathComponent) is not a recognised model file name."
        }
        let staged = dest.appendingPathExtension("part")
        do {
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.copyItem(at: url, to: staged)
        } catch {
            return "Import failed: \(error.localizedDescription)"
        }
        verify(m, staged: staged, dest: dest)
        return "Verifying \(m.name)…"
    }

    func delete(_ m: ModelDescriptor) {
        tasks[m.id]?.cancel()
        if m.kind == .voice {
            Task { await VoiceDNA.shared.unloadModel() }
            try? FileManager.default.removeItem(at: hfHome)
        } else {
            if m.kind == .llm { Task { await TutorEngine.shared.unload() } }
            if m.kind == .asr { Task { await WhisperService.shared.unload() } }
            try? FileManager.default.removeItem(at: directory(for: m))
        }
        try? FileManager.default.removeItem(at: resumeURL(m.id))
        status[m.id] = .notInstalled
    }

    // MARK: - Memory pressure

    private func handleMemoryWarning() {
        lastMemoryWarning = Date()
        Task {
            await TutorEngine.shared.unload()
            await WhisperService.shared.unload()
            await VoiceDNA.shared.unloadModel()
        }
    }
}

extension ModelManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        MainActor.assumeIsolated {
            guard let modelId = taskToModel[id] else { return }
            let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite
                : (catalog.first { $0.id == modelId }?.sizeBytes ?? 1)
            status[modelId] = .downloading(Double(totalBytesWritten) / Double(expected))
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The temp file is deleted when this method returns: move it synchronously.
        let tmp = AppPaths.modelsDirectory.appendingPathComponent("dl-\(UUID().uuidString)")
        try? FileManager.default.moveItem(at: location, to: tmp)
        let id = downloadTask.taskIdentifier
        let http = downloadTask.response as? HTTPURLResponse
        MainActor.assumeIsolated {
            guard let modelId = taskToModel[id] else { return }
            taskToModel[id] = nil
            tasks[modelId] = nil
            if let http, !(200..<300).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: tmp)
                status[modelId] = .failed("Server returned HTTP \(http.statusCode)")
                return
            }
            finish(modelId: modelId, tempURL: tmp)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let id = task.taskIdentifier
        let resume = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        MainActor.assumeIsolated {
            guard let modelId = taskToModel[id] else { return }
            taskToModel[id] = nil
            tasks[modelId] = nil
            if let resume {
                try? resume.write(to: resumeURL(modelId))
                status[modelId] = .paused
            } else if (error as NSError).code == NSURLErrorCancelled {
                if status[modelId] != .paused { status[modelId] = .notInstalled }
            } else {
                status[modelId] = .failed(error.localizedDescription)
            }
        }
    }
}
