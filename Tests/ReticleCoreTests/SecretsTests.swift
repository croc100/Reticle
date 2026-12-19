import AppKit
@testable import ReticleCore
import XCTest

private final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    var accounts: [String: String] = [:]
    var failWrites = false

    subscript(key: SecretKey) -> String? {
        get { accounts[key.rawValue] }
        set { accounts[key.rawValue] = newValue }
    }

    func read(account: String) -> String { accounts[account] ?? "" }

    func write(_ value: String, account: String, label: String) throws {
        if failWrites { throw KeychainError(status: -25_300) }
        accounts[account] = value.isEmpty ? nil : value
    }
}

final class SecretsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() {
        super.setUp()
        suiteName = "SecretsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testMigrationMovesPlaintextIntoStore() {
        let store = InMemorySecretStore()
        defaults.set("s3-secret", forKey: "s3SecretAccessKey")
        defaults.set("sftp-pass", forKey: "sftpPassword")

        Secrets.migrateFromUserDefaults(store: store, defaults: defaults)

        XCTAssertEqual(store.read(.s3SecretAccessKey), "s3-secret")
        XCTAssertEqual(store.read(.sftpPassword), "sftp-pass")
        XCTAssertNil(defaults.string(forKey: "s3SecretAccessKey"))
        XCTAssertNil(defaults.string(forKey: "sftpPassword"))
    }

    func testMigrationKeepsExistingKeychainValue() {
        let store = InMemorySecretStore()
        store[.sftpPassword] = "newer"
        defaults.set("older", forKey: "sftpPassword")

        Secrets.migrateFromUserDefaults(store: store, defaults: defaults)

        XCTAssertEqual(store.read(.sftpPassword), "newer")
        XCTAssertNil(defaults.string(forKey: "sftpPassword"))
    }

    func testFailedMigrationKeepsPlaintextSoUploadsStillWork() {
        let store = InMemorySecretStore()
        store.failWrites = true
        defaults.set("s3-secret", forKey: "s3SecretAccessKey")

        Secrets.migrateFromUserDefaults(store: store, defaults: defaults)

        XCTAssertEqual(defaults.string(forKey: "s3SecretAccessKey"), "s3-secret")
        XCTAssertEqual(Secrets.get(.s3SecretAccessKey, store: store, defaults: defaults), "s3-secret")
    }

    func testSetWritesStoreAndClearsPlaintext() throws {
        let store = InMemorySecretStore()
        defaults.set("old", forKey: "sftpPassword")

        try Secrets.set("new", for: .sftpPassword, store: store, defaults: defaults)

        XCTAssertEqual(store.read(.sftpPassword), "new")
        XCTAssertNil(defaults.string(forKey: "sftpPassword"))
        XCTAssertEqual(Secrets.get(.sftpPassword, store: store, defaults: defaults), "new")
    }

    func testEmptyValueDeletes() throws {
        let store = InMemorySecretStore()
        store[.s3SecretAccessKey] = "x"

        try Secrets.set("", for: .s3SecretAccessKey, store: store, defaults: defaults)

        XCTAssertEqual(store.read(.s3SecretAccessKey), "")
    }
}

final class CustomUploaderSecretsTests: XCTestCase {
    private let sxcu = #"{"Name":"Mine","RequestURL":"https://up.example","Headers":{"Authorization":"Bearer abc"}}"#

    func testHeadersRawMigratesUnderItsOldKey() {
        let defaults = UserDefaults(suiteName: "SecretsTests-headers-\(UUID().uuidString)")
        let store = InMemorySecretStore()
        defaults?.set("Authorization: Bearer abc", forKey: "customHTTPHeadersRaw")

        if let defaults { Secrets.migrateFromUserDefaults(store: store, defaults: defaults) }

        XCTAssertEqual(store.read(.customHTTPHeaders), "Authorization: Bearer abc")
        XCTAssertNil(defaults?.string(forKey: "customHTTPHeadersRaw"))
    }

    func testStoredUploaderKeepsNoJSONInPreferences() throws {
        let store = InMemorySecretStore()
        let stored = try Secrets.storeUploader(name: "Mine", json: sxcu, store: store)

        XCTAssertEqual(stored.json, "")
        XCTAssertEqual(Secrets.uploaderJSON(for: stored, store: store), sxcu)

        Secrets.removeUploader(id: stored.id, store: store)
        XCTAssertEqual(Secrets.uploaderJSON(for: stored, store: store), "")
    }

    func testMigrationMovesUploaderJSON() {
        let store = InMemorySecretStore()
        let legacy = StoredCustomUploader(name: "Mine", json: sxcu)

        let migrated = Secrets.migrateUploaders([legacy], store: store)

        XCTAssertEqual(migrated.first?.id, legacy.id)
        XCTAssertEqual(migrated.first?.json, "")
        XCTAssertEqual(migrated.first.map { Secrets.uploaderJSON(for: $0, store: store) }, sxcu)
    }

    func testFailedUploaderMigrationKeepsJSON() {
        let store = InMemorySecretStore()
        store.failWrites = true
        let legacy = StoredCustomUploader(name: "Mine", json: sxcu)

        let migrated = Secrets.migrateUploaders([legacy], store: store)

        XCTAssertEqual(migrated.first?.json, sxcu)
        XCTAssertEqual(migrated.first.map { Secrets.uploaderJSON(for: $0, store: store) }, sxcu)
    }
}

final class ClipboardPrivacyTests: XCTestCase {
    func testConcealedContentsAreIgnored() {
        let types: [NSPasteboard.PasteboardType] = [
            .string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        ]
        XCTAssertTrue(ClipboardPrivacy.shouldIgnore(types: types))
    }

    func testOnePasswordMarkerIsIgnored() {
        let marker = NSPasteboard.PasteboardType("com.agilebits.onepassword")
        XCTAssertTrue(ClipboardPrivacy.shouldIgnore(types: [.string, marker]))
    }

    func testOrdinaryTextIsKept() {
        XCTAssertFalse(ClipboardPrivacy.shouldIgnore(types: [.string]))
        XCTAssertFalse(ClipboardPrivacy.shouldIgnore(types: nil))
    }
}
