import BrianClient
import CryptoKit
import Foundation
import XCTest

private struct InMemoryVaultKeyProvider: VaultKeyProvider {
    let key: SymmetricKey
    func loadOrCreateKey() throws -> SymmetricKey { key }
}

final class VaultTests: XCTestCase {
    private func temporaryVaultURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("brian-vault-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("vault.enc")
    }

    func testVaultEncryptsAtRestAndRoundTripsItems() throws {
        let url = temporaryVaultURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let key = SymmetricKey(size: .bits256)
        let store = VaultStore(fileURL: url, keyProvider: InMemoryVaultKeyProvider(key: key))

        let login = VaultItem(
            kind: .login,
            title: "GitHub",
            url: "https://github.com",
            username: "em@example.com",
            password: "SuperSecretPassword!99",
            notes: "Backup codes in drawer"
        )
        let card = VaultItem(
            kind: .card,
            title: "Chase Sapphire",
            bankName: "Chase",
            cardholderName: "Em User",
            cardNumber: "4532 0151 1283 0366",
            expiryMonth: "09",
            expiryYear: "2029",
            cvv: "842",
            billingZip: "10001"
        )

        try store.saveItems([login, card])
        XCTAssertTrue(store.hasExistingVault())

        // Verify the on-disk file is encrypted and contains zero plaintext secrets.
        let rawOnDisk = try Data(contentsOf: url)
        let rawString = String(decoding: rawOnDisk, as: UTF8.self)
        XCTAssertFalse(rawString.contains("SuperSecretPassword!99"))
        XCTAssertFalse(rawString.contains("4532"))
        XCTAssertFalse(rawString.contains("0366"))
        XCTAssertFalse(rawString.contains("842"))
        XCTAssertFalse(rawString.contains("Backup codes"))

        let loaded = try store.loadItems()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].password, "SuperSecretPassword!99")
        XCTAssertEqual(loaded[1].cardNumber, "4532 0151 1283 0366")
        XCTAssertEqual(loaded[1].cvv, "842")
    }

    func testTamperedVaultOrWrongKeyFailsCleanly() throws {
        let url = temporaryVaultURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let keyA = SymmetricKey(size: .bits256)
        let keyB = SymmetricKey(size: .bits256)
        let storeA = VaultStore(fileURL: url, keyProvider: InMemoryVaultKeyProvider(key: keyA))
        let storeB = VaultStore(fileURL: url, keyProvider: InMemoryVaultKeyProvider(key: keyB))

        try storeA.saveItems([VaultItem(kind: .note, title: "Seed", notes: "twelve words")])

        XCTAssertThrowsError(try storeB.loadItems()) { error in
            XCTAssertEqual(error as? VaultStoreError, .corruptedVault)
        }

        // Flip a byte in the ciphertext.
        var tampered = try Data(contentsOf: url)
        tampered[tampered.count - 1] ^= 0xFF
        try tampered.write(to: url)

        XCTAssertThrowsError(try storeA.loadItems()) { error in
            XCTAssertEqual(error as? VaultStoreError, .corruptedVault)
        }
    }

    func testCardFormattingAndRedactedSummary() {
        let visa = VaultItem(
            kind: .card,
            title: "Everyday Visa",
            bankName: "Revolut",
            cardholderName: "Em",
            cardNumber: "4242-4242-4242-1234",
            expiryMonth: "4",
            expiryYear: "2028",
            cvv: "999"
        )
        XCTAssertEqual(visa.cardBrand, "Visa")
        XCTAssertEqual(visa.lastFour, "1234")
        XCTAssertEqual(visa.formattedCardNumber, "4242 4242 4242 1234")
        XCTAssertEqual(visa.maskedCardNumber, "•••• •••• •••• 1234")
        XCTAssertEqual(visa.formattedExpiry, "04/28")

        let amex = VaultItem(
            kind: .card,
            title: "Amex Gold",
            cardNumber: "378282246310005"
        )
        XCTAssertEqual(amex.cardBrand, "Amex")
        XCTAssertEqual(amex.formattedCardNumber, "3782 822463 10005")
        XCTAssertEqual(amex.maskedCardNumber, "•••• •••••• •0005")

        let summary = visa.redactedSummary
        XCTAssertEqual(summary.title, "Everyday Visa")
        XCTAssertEqual(summary.bankName, "Revolut")
        XCTAssertEqual(summary.cardBrand, "Visa")
        XCTAssertEqual(summary.lastFour, "1234")
        XCTAssertEqual(summary.subtitle, "Revolut · •••• 1234")
    }

    func testPasswordGeneratorMeetsLengthAndComplexity() {
        let pw = VaultPasswordGenerator.generate(length: 24, includeSymbols: true)
        XCTAssertEqual(pw.count, 24)
        XCTAssertTrue(pw.contains(where: { $0.isLowercase }))
        XCTAssertTrue(pw.contains(where: { $0.isUppercase }))
        XCTAssertTrue(pw.contains(where: { $0.isNumber }))
        XCTAssertTrue(pw.contains(where: { "!@#$%^&*-_=+?".contains($0) }))

        let noSymbols = VaultPasswordGenerator.generate(length: 16, includeSymbols: false)
        XCTAssertEqual(noSymbols.count, 16)
        XCTAssertFalse(noSymbols.contains(where: { "!@#$%^&*-_=+?".contains($0) }))
    }

    func testAutoApprovePolicyAndDomainMatching() throws {
        let login = VaultItem(
            kind: .login,
            title: "GitHub",
            url: "https://user:secret@www.github.com/login?token=abc",
            username: "em",
            password: "pw",
            autoApprove: true
        )
        XCTAssertTrue(login.effectiveAutoApprove)
        XCTAssertTrue(login.redactedSummary.autoApprove)
        XCTAssertEqual(login.redactedSummary.url, "github.com")
        XCTAssertTrue(login.matchesDomain("github.com"))
        XCTAssertTrue(login.matchesDomain("https://gist.github.com/em"))
        XCTAssertTrue(login.matchesDomain("www.github.com"))
        XCTAssertFalse(login.matchesDomain("evilgithub.com"))
        XCTAssertFalse(login.matchesDomain(""))

        let noUrlLogin = VaultItem(kind: .login, title: "No URL", autoApprove: true)
        XCTAssertFalse(noUrlLogin.matchesDomain("github.com"))

        // Bank cards and secure notes can never be auto-approved.
        let card = VaultItem(kind: .card, title: "Visa", cardNumber: "4242424242424242", autoApprove: true)
        XCTAssertFalse(card.autoApprove)
        XCTAssertFalse(card.effectiveAutoApprove)
        XCTAssertFalse(card.redactedSummary.autoApprove)

        let note = VaultItem(kind: .note, title: "Note", autoApprove: true)
        XCTAssertFalse(note.effectiveAutoApprove)

        // Legacy JSON without autoApprove decodes cleanly as false.
        let legacyJSON = """
        {
          "id": "\(UUID().uuidString)",
          "kind": "login",
          "title": "Legacy",
          "url": "https://example.com",
          "username": "u",
          "password": "p",
          "createdAt": "2026-01-01T00:00:00Z",
          "updatedAt": "2026-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(VaultItem.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decoded.autoApprove)
        XCTAssertFalse(decoded.effectiveAutoApprove)
    }
}
