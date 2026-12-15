import CryptoKit
import Foundation
import Security

/// AES-GCM encryption for private files, with the key held in the Keychain
/// (this-device-only, available when unlocked). Files are also written with
/// iOS Complete file protection.
enum SecureStore {
    private static let service = "com.zmftechnologies.polyglot.securestore"
    private static let account = "data-key-v1"

    enum SecureStoreError: Error { case keychain(OSStatus), corrupt }

    static func key() throws -> SymmetricKey {
        if let data = try readKey() { return SymmetricKey(data: data) }
        let k = SymmetricKey(size: .bits256)
        let data = k.withUnsafeBytes { Data($0) }
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data,
        ]
        let status = SecItemAdd(attrs as CFDictionary, nil)
        guard status == errSecSuccess else { throw SecureStoreError.keychain(status) }
        return k
    }

    private static func readKey() throws -> Data? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SecureStoreError.keychain(status) }
        return out as? Data
    }

    /// Deletes the key: every file encrypted with it becomes unreadable (used by full reset).
    static func destroyKey() {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
    }

    static func encrypt(_ data: Data, key: SymmetricKey? = nil) throws -> Data {
        let sealed = try AES.GCM.seal(data, using: key ?? self.key())
        guard let combined = sealed.combined else { throw SecureStoreError.corrupt }
        return combined
    }

    static func decrypt(_ data: Data, key: SymmetricKey? = nil) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: data)
        return try AES.GCM.open(box, using: key ?? self.key())
    }

    static func write(_ data: Data, to url: URL) throws {
        try encrypt(data).write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func read(_ url: URL) throws -> Data {
        try decrypt(Data(contentsOf: url))
    }

    static func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        try write(JSONEncoder().encode(value), to: url)
    }

    static func readJSON<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(T.self, from: read(url))
    }

    static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Streams a (possibly multi-GB) file through SHA-256 without loading it into memory.
    static func sha256(fileAt url: URL, progress: ((Double) -> Void)? = nil) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let total = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.doubleValue ?? 0
        var hasher = SHA256()
        var done = 0.0
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 8 * 1024 * 1024) }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            done += Double(chunk.count)
            if total > 0 { progress?(done / total) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
