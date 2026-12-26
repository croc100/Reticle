import Foundation
import Security

// MARK: - Secret keys

/// Credentials that must never be written to UserDefaults.
///
/// The raw values match the UserDefaults keys that versions up to 0.1.0 used,
/// so `Secrets.migrateFromUserDefaults` can find and move them.
public enum SecretKey: String, CaseIterable, Sendable {
    case s3SecretAccessKey
    case sftpPassword

    var label: String {
        switch self {
        case .s3SecretAccessKey: return "Reticle — S3 secret access key"
        case .sftpPassword:      return "Reticle — SFTP password"
        }
    }
}

// MARK: - Store protocol

public protocol SecretStore: Sendable {
    /// Returns the stored value, or an empty string when nothing is stored.
    func read(_ key: SecretKey) -> String
    /// Stores `value`. An empty string deletes the item.
    func write(_ value: String, for key: SecretKey) throws
}

// MARK: - Keychain store

/// Generic-password items in the user's login keychain.
public struct KeychainSecretStore: SecretStore {
    public static let defaultService = "io.reticle.app.credentials"

    public let service: String

    public init(service: String = KeychainSecretStore.defaultService) {
        self.service = service
    }

    private func baseQuery(_ key: SecretKey) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }

    public func read(_ key: SecretKey) -> String {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8)
        else { return "" }
        return value
    }

    public func write(_ value: String, for key: SecretKey) throws {
        let query = baseQuery(key)
        if value.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError(status: status)
            }
            return
        }
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = key.label
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}

public struct KeychainError: Error, LocalizedError, Equatable {
    public let status: OSStatus

    public var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return "Keychain error: \(message)"
    }
}

// MARK: - Facade

public enum Secrets {
    public static let store: SecretStore = KeychainSecretStore()

    /// Reads a credential from the keychain. If the keychain has nothing but a
    /// pre-migration value is still in UserDefaults (because moving it failed),
    /// that value is returned so uploads keep working.
    public static func get(_ key: SecretKey,
                           store: SecretStore = Secrets.store,
                           defaults: UserDefaults = .standard) -> String {
        let value = store.read(key)
        if !value.isEmpty { return value }
        return defaults.string(forKey: key.rawValue) ?? ""
    }

    public static func set(_ value: String, for key: SecretKey,
                           store: SecretStore = Secrets.store,
                           defaults: UserDefaults = .standard) throws {
        try store.write(value, for: key)
        defaults.removeObject(forKey: key.rawValue)
    }

    /// Moves credentials that older versions stored in plaintext UserDefaults
    /// into the keychain, then removes the plaintext copy. A value is only
    /// removed from UserDefaults once the keychain holds it.
    public static func migrateFromUserDefaults(store: SecretStore = Secrets.store,
                                               defaults: UserDefaults = .standard) {
        for key in SecretKey.allCases {
            guard let legacy = defaults.string(forKey: key.rawValue) else { continue }
            if !legacy.isEmpty, store.read(key).isEmpty {
                do { try store.write(legacy, for: key) } catch { continue }
            }
            defaults.removeObject(forKey: key.rawValue)
        }
    }
}
