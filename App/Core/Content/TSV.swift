import Foundation

/// Minimal tab-separated-values reader for the bundled content packs.
enum TSV {
    static func parse(_ text: String) -> [[String: String]] {
        var lines = text.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\r", with: "") }
        lines.removeAll { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let header = lines.first?.components(separatedBy: "\t") else { return [] }
        return lines.dropFirst().map { line in
            let parts = line.components(separatedBy: "\t")
            var row: [String: String] = [:]
            for (i, key) in header.enumerated() {
                row[key] = i < parts.count ? parts[i] : ""
            }
            return row
        }
    }
}
