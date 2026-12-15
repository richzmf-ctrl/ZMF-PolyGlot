import Foundation

/// The user's ancestry estimate. Stored encrypted on-device only — never bundled or uploaded.
struct HeritageProfile: Codable, Equatable {
    var percentages: [String: Double] = [:]   // region id → percent
    var source: String = "manual"
    var updatedAt: Date = Date()
    var notes: String = ""

    var total: Double { percentages.values.reduce(0, +) }
    var isEmpty: Bool { percentages.values.allSatisfy { $0 == 0 } }

    func percent(_ regionId: String) -> Double { percentages[regionId] ?? 0 }

    /// Regions with a non-zero share, largest first.
    var ranked: [(regionId: String, percent: Double)] {
        percentages.filter { $0.value > 0 }.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }

    /// Language weights implied by regional shares (for suggesting heritage languages — not proof of language use).
    func languageWeights(store: ContentStore = .shared) -> [(languageId: String, weight: Double)] {
        var w: [String: Double] = [:]
        for (rid, pct) in percentages where pct > 0 {
            guard let r = store.region(rid), !r.languages.isEmpty else { continue }
            for l in r.languages { w[l, default: 0] += pct / Double(r.languages.count) }
        }
        return w.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
}

/// Parses ancestry text (typed, pasted, or recognised from a screenshot with Vision).
enum HeritageParser {
    /// Name variants as they appear in common ancestry reports.
    static let aliases: [String: [String]] = [
        "belgium": ["belgium"],
        "switzerland": ["switzerland"],
        "france": ["france"],
        "bavaria-austria": ["bavaria & western austria", "bavaria and western austria", "bavaria", "western austria"],
        "netherlands": ["the netherlands", "netherlands"],
        "nw-germany": ["northwestern germany", "northwest germany", "north western germany"],
        "ne-germany": ["northeastern germany", "northeast germany", "north eastern germany"],
        "se-england": ["southeastern england", "southeast england", "south eastern england"],
        "east-midlands-yorkshire": ["east midlands & yorkshire", "east midlands and yorkshire", "yorkshire"],
        "northern-england": ["northern england"],
        "west-midlands": ["west midlands"],
        "denmark": ["denmark"],
        "south-wales": ["southern wales", "south wales"],
        "scottish-lowlands": ["scottish lowlands & central belt", "scottish lowlands and central belt", "scottish lowlands"],
        "connacht": ["connacht"],
        "leinster": ["leinster"],
        "ulster": ["ulster"],
        "carpathian": ["western carpathian basin", "carpathian basin"],
        "central-italy": ["central italy"],
        "acadia": ["acadia"],
        "quebec": ["quebec", "québec"],
    ]

    struct Result: Equatable {
        var percentages: [String: Double]
        var unmatchedLines: [String]
    }

    static func parse(_ text: String) -> Result {
        var out: [String: Double] = [:]
        var unmatched: [String] = []
        // Join lines so "Region\nNN%" (common in screenshots) is handled.
        let lines = text.replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var merged: [String] = []
        var i = 0
        while i < lines.count {
            let l = lines[i]
            if percent(in: l) == nil, i + 1 < lines.count, let _ = percent(in: lines[i + 1]),
               lines[i + 1].trimmingCharacters(in: CharacterSet(charactersIn: "0123456789.,% <>")).isEmpty {
                merged.append(l + " " + lines[i + 1]); i += 2
            } else { merged.append(l); i += 1 }
        }
        // Longest alias first so "Northern England" doesn't match "England".
        let flat = aliases.flatMap { id, names in names.map { (id, $0) } }.sorted { $0.1.count > $1.1.count }
        for line in merged {
            guard let pct = percent(in: line) else { continue }
            let low = line.lowercased()
                .replacingOccurrences(of: "–", with: "-")
            if let match = flat.first(where: { low.contains($0.1) }) {
                if out[match.0] == nil { out[match.0] = pct }
            } else {
                unmatched.append(line)
            }
        }
        return Result(percentages: out, unmatchedLines: unmatched)
    }

    static func percent(in line: String) -> Double? {
        guard let r = line.range(of: #"(<\s*)?\d{1,3}([.,]\d+)?\s*%"#, options: .regularExpression) else { return nil }
        var s = String(line[r])
        let lessThan = s.contains("<")
        s = s.replacingOccurrences(of: "<", with: "").replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(s) else { return nil }
        return lessThan ? v / 2 : v
    }
}

/// Encrypted on-device persistence for the heritage profile.
enum HeritageStore {
    static var url: URL { AppPaths.privateDirectory.appendingPathComponent("heritage.enc") }

    static func load() -> HeritageProfile {
        (try? SecureStore.readJSON(HeritageProfile.self, from: url)) ?? HeritageProfile()
    }

    static func save(_ p: HeritageProfile) throws {
        try SecureStore.writeJSON(p, to: url)
    }

    static func delete() {
        try? FileManager.default.removeItem(at: url)
    }
}
