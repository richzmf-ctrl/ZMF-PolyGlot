import Foundation
import UIKit
import Vision

/// On-device OCR with the Vision framework (used for heritage screenshots, signs and menus).
enum TextRecognizer {
    static func lines(in image: UIImage, languages: [String] = ["en-US"]) async throws -> [String] {
        guard let cg = image.cgImage else { return [] }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[String], Error>) in
            let once = Once()
            let request = VNRecognizeTextRequest { req, error in
                guard once.claim() else { return }
                if let error { cont.resume(throwing: error); return }
                let obs = (req.results as? [VNRecognizedTextObservation]) ?? []
                // Top-to-bottom reading order (Vision's origin is bottom-left).
                let sorted = obs.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                cont.resume(returning: sorted.compactMap { $0.topCandidates(1).first?.string })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .init(image.imageOrientation))
            DispatchQueue.global(qos: .userInitiated).async {
                do { try handler.perform([request]) } catch { if once.claim() { cont.resume(throwing: error) } }
            }
        }
    }
}

/// Guards a continuation against being resumed twice.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
