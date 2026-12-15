import Foundation

enum AppPaths {
    private static func ensure(_ url: URL, protection: FileProtectionType) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true,
                                    attributes: [.protectionKey: protection])
        }
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        try? u.setResourceValues(values)
        return url
    }

    static var appSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Learning database. completeUnlessOpen keeps it encrypted while locked but lets an open DB finish writes.
    static var dataDirectory: URL { ensure(appSupport.appendingPathComponent("Data"), protection: .completeUnlessOpen) }
    /// Encrypted voice profiles and heritage profile: complete protection.
    static var privateDirectory: URL { ensure(appSupport.appendingPathComponent("Private"), protection: .complete) }
    /// Downloaded model weights (large, not backed up).
    static var modelsDirectory: URL {
        let url = ensure(appSupport.appendingPathComponent("Models"), protection: .completeUntilFirstUserAuthentication)
        var u = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
        return url
    }
    /// Practice recordings (short-lived).
    static var recordingsDirectory: URL { ensure(appSupport.appendingPathComponent("Recordings"), protection: .complete) }
    /// Files the user drops in via the Files app (offline model import).
    static var importInbox: URL { ensure(documents.appendingPathComponent("Import"), protection: .completeUntilFirstUserAuthentication) }
    static var temporary: URL { FileManager.default.temporaryDirectory }
}
