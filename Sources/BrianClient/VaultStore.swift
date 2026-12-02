import CryptoKit
import Foundation
import Security

public enum VaultItemKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case login
    case card
    case note

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .login: return "Password"
        case .card: return "Bank Card"
        case .note: return "Secure Note"
        }
    }

    public var pluralLabel: String {
        switch self {
        case .login: return "Passwords"
        case .card: return "Cards"
        case .note: return "Notes"
        }
    }
}

public struct VaultItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: VaultItemKind
    public var title: String

    // Login fields
    public var url: String
    public var username: String
    public var password: String
    public var totpSecret: String

    // Bank card fields
    public var bankName: String
    public var cardholderName: String
    public var cardNumber: String
    public var expiryMonth: String
    public var expiryYear: String
    public var cvv: String
    public var billingZip: String

    // Shared fields
    public var notes: String
    public var tags: [String]
    /// When true on a `.login` item, Brian may grab this login automatically for matching domains
    /// without prompting. Ignored for `.card` and `.note` (payments always require manual approval).
    public var autoApprove: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        kind: VaultItemKind,
        title: String,
        url: String = "",
        username: String = "",
        password: String = "",
        totpSecret: String = "",
        bankName: String = "",
        cardholderName: String = "",
        cardNumber: String = "",
        expiryMonth: String = "",
        expiryYear: String = "",
        cvv: String = "",
        billingZip: String = "",
        notes: String = "",
        tags: [String] = [],
        autoApprove: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.url = url
        self.username = username
        self.password = password
        self.totpSecret = totpSecret
        self.bankName = bankName
        self.cardholderName = cardholderName
        self.cardNumber = cardNumber
        self.expiryMonth = expiryMonth
        self.expiryYear = expiryYear
        self.cvv = cvv
        self.billingZip = billingZip
        self.notes = notes
        self.tags = tags
        self.autoApprove = kind == .login ? autoApprove : false
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, url, username, password, totpSecret
        case bankName, cardholderName, cardNumber, expiryMonth, expiryYear, cvv, billingZip
        case notes, tags, autoApprove, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(VaultItemKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        totpSecret = try c.decodeIfPresent(String.self, forKey: .totpSecret) ?? ""
        bankName = try c.decodeIfPresent(String.self, forKey: .bankName) ?? ""
        cardholderName = try c.decodeIfPresent(String.self, forKey: .cardholderName) ?? ""
        cardNumber = try c.decodeIfPresent(String.self, forKey: .cardNumber) ?? ""
        expiryMonth = try c.decodeIfPresent(String.self, forKey: .expiryMonth) ?? ""
        expiryYear = try c.decodeIfPresent(String.self, forKey: .expiryYear) ?? ""
        cvv = try c.decodeIfPresent(String.self, forKey: .cvv) ?? ""
        billingZip = try c.decodeIfPresent(String.self, forKey: .billingZip) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        let decodedAutoApprove = try c.decodeIfPresent(Bool.self, forKey: .autoApprove) ?? false
        autoApprove = kind == .login ? decodedAutoApprove : false
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }

    /// Only logins can ever be auto-approved; bank cards and notes always require manual approval.
    public var effectiveAutoApprove: Bool {
        kind == .login && autoApprove
    }

    /// Returns true if the requested domain/URL matches this login's saved domain (exact or subdomain).
    public func matchesDomain(_ rawDomain: String) -> Bool {
        guard kind == .login else { return false }
        let savedHost = Self.normalizedHost(from: url)
        let targetHost = Self.normalizedHost(from: rawDomain)
        guard !savedHost.isEmpty, !targetHost.isEmpty else { return false }
        return targetHost == savedHost || targetHost.hasSuffix("." + savedHost)
    }

    public static func normalizedHost(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return "" }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var host = URL(string: candidate)?.host?.lowercased(), !host.isEmpty else {
            return ""
        }
        if host.hasPrefix("www.") {
            host = String(host.dropFirst(4))
        }
        return host
    }

    public var cardDigits: String {
        cardNumber.filter(\.isNumber)
    }

    public var lastFour: String {
        let digits = cardDigits
        guard digits.count >= 4 else { return digits }
        return String(digits.suffix(4))
    }

    public var cardBrand: String {
        VaultCardFormatter.brand(for: cardDigits)
    }

    public var maskedCardNumber: String {
        VaultCardFormatter.masked(cardDigits)
    }

    public var formattedCardNumber: String {
        VaultCardFormatter.grouped(cardDigits)
    }

    public var formattedExpiry: String {
        let month = expiryMonth.trimmingCharacters(in: .whitespacesAndNewlines)
        let year = expiryYear.trimmingCharacters(in: .whitespacesAndNewlines)
        if month.isEmpty && year.isEmpty { return "" }
        let paddedMonth = month.count == 1 ? "0\(month)" : month
        let shortYear = year.count == 4 ? String(year.suffix(2)) : year
        return "\(paddedMonth)/\(shortYear)"
    }

    public var safeSubtitle: String {
        switch kind {
        case .login:
            if !username.isEmpty { return username }
            return hostFromURL(url)
        case .card:
            var parts: [String] = []
            if !bankName.isEmpty { parts.append(bankName) }
            else if !cardBrand.isEmpty { parts.append(cardBrand) }
            if !lastFour.isEmpty { parts.append("•••• \(lastFour)") }
            return parts.joined(separator: " · ")
        case .note:
            return tags.isEmpty ? "Encrypted note" : tags.joined(separator: ", ")
        }
    }

    /// Non-secret summary safe to display in lists or share with an agent when listing vault labels.
    /// Never includes passwords, full card numbers, CVVs, TOTP secrets, note bodies, or URL credentials/query tokens.
    public var redactedSummary: VaultItemSummary {
        VaultItemSummary(
            id: id,
            kind: kind,
            title: title,
            subtitle: safeSubtitle,
            url: kind == .login ? Self.normalizedHost(from: url) : "",
            bankName: kind == .card ? bankName : "",
            cardBrand: kind == .card ? cardBrand : "",
            lastFour: kind == .card ? lastFour : "",
            tags: tags,
            autoApprove: effectiveAutoApprove,
            updatedAt: updatedAt
        )
    }

    public func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let fields = [
            title,
            username,
            url,
            bankName,
            cardholderName,
            lastFour,
            cardBrand,
            tags.joined(separator: " "),
        ]
        return fields.contains { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    private func hostFromURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        return URL(string: candidate)?.host ?? trimmed
    }
}

public struct VaultItemSummary: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let kind: VaultItemKind
    public let title: String
    public let subtitle: String
    public let url: String
    public let bankName: String
    public let cardBrand: String
    public let lastFour: String
    public let tags: [String]
    public let autoApprove: Bool
    public let updatedAt: Date
}

public enum VaultCardFormatter {
    public static func brand(for rawDigits: String) -> String {
        let digits = rawDigits.filter(\.isNumber)
        if digits.hasPrefix("4") { return "Visa" }
        if digits.hasPrefix("34") || digits.hasPrefix("37") { return "Amex" }
        if digits.hasPrefix("6011") || digits.hasPrefix("65") { return "Discover" }
        if let firstTwo = Int(digits.prefix(2)), (51...55).contains(firstTwo) { return "Mastercard" }
        if let firstFour = Int(digits.prefix(4)), (2221...2720).contains(firstFour) { return "Mastercard" }
        return digits.isEmpty ? "" : "Card"
    }

    public static func grouped(_ rawDigits: String) -> String {
        let digits = rawDigits.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        if digits.hasPrefix("34") || digits.hasPrefix("37") {
            return group(digits, pattern: [4, 6, 5])
        }
        return group(digits, pattern: [4, 4, 4, 4, 3])
    }

    public static func masked(_ rawDigits: String) -> String {
        let digits = rawDigits.filter(\.isNumber)
        guard !digits.isEmpty else { return "•••• •••• •••• ••••" }
        let tail = String(digits.suffix(4))
        if digits.hasPrefix("34") || digits.hasPrefix("37") {
            return "•••• •••••• •\(tail)"
        }
        return "•••• •••• •••• \(tail)"
    }

    private static func group(_ digits: String, pattern: [Int]) -> String {
        var result: [String] = []
        var cursor = digits.startIndex
        for size in pattern {
            guard cursor < digits.endIndex else { break }
            let end = digits.index(cursor, offsetBy: size, limitedBy: digits.endIndex) ?? digits.endIndex
            result.append(String(digits[cursor..<end]))
            cursor = end
        }
        if cursor < digits.endIndex {
            result.append(String(digits[cursor...]))
        }
        return result.joined(separator: " ")
    }
}

public enum VaultPasswordGenerator {
    private static let lowercase = Array("abcdefghijkmnopqrstuvwxyz")
    private static let uppercase = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
    private static let digits = Array("23456789")
    private static let symbols = Array("!@#$%^&*-_=+?")

    public static func generate(length: Int = 20, includeSymbols: Bool = true) -> String {
        let clamped = max(8, min(64, length))
        var pools: [[Character]] = [lowercase, uppercase, digits]
        if includeSymbols {
            pools.append(symbols)
        }
        let all = pools.flatMap { $0 }

        var chars: [Character] = pools.map { pool in
            pool[randomIndex(upperBound: pool.count)]
        }
        while chars.count < clamped {
            chars.append(all[randomIndex(upperBound: all.count)])
        }

        // Fisher-Yates shuffle using SecRandomCopyBytes.
        for i in stride(from: chars.count - 1, through: 1, by: -1) {
            let j = randomIndex(upperBound: i + 1)
            chars.swapAt(i, j)
        }
        return String(chars)
    }

    private static func randomIndex(upperBound: Int) -> Int {
        guard upperBound > 1 else { return 0 }
        let bound = UInt32(upperBound)
        let limit = UInt32.max - (UInt32.max % bound)
        while true {
            var value: UInt32 = 0
            let status = SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, &value)
            if status != errSecSuccess {
                return Int.random(in: 0..<upperBound)
            }
            if value < limit {
                return Int(value % bound)
            }
        }
    }
}

public protocol VaultKeyProvider: Sendable {
    func loadOrCreateKey() throws -> SymmetricKey
}

public enum VaultStoreError: Error, LocalizedError, Equatable {
    case keychainFailure(OSStatus)
    case corruptedVault
    case unsupportedVersion(UInt8)

    public var errorDescription: String? {
        switch self {
        case .keychainFailure(let status):
            return "Couldn't access the macOS Keychain for the vault key (status \(status))."
        case .corruptedVault:
            return "The encrypted vault file couldn't be decrypted. It may be corrupted or encrypted with a different key."
        case .unsupportedVersion(let version):
            return "This vault file uses unsupported format version \(version)."
        }
    }
}

/// Stores the 256-bit AES-GCM vault master key in the user's macOS Keychain.
public struct KeychainVaultKeyProvider: VaultKeyProvider {
    public let service: String
    public let account: String

    public init(service: String = "dev.brian.desktop.vault", account: String = "master-key") {
        self.service = service
        self.account = account
    }

    public func loadOrCreateKey() throws -> SymmetricKey {
        if let existing = try loadExistingKey() {
            return existing
        }
        let key = SymmetricKey(size: .bits256)
        let raw = key.withUnsafeBytes { Data($0) }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: raw,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = try loadExistingKey() {
            return existing
        }
        guard status == errSecSuccess else {
            throw VaultStoreError.keychainFailure(status)
        }
        return key
    }

    private func loadExistingKey() throws -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = result as? Data, data.count == 32 else {
            throw VaultStoreError.keychainFailure(status)
        }
        return SymmetricKey(data: data)
    }
}

/// Encrypted-at-rest local vault store using AES-256-GCM.
/// File format: [1-byte version = 1][AES.GCM.SealedBox combined bytes].
public final class VaultStore: @unchecked Sendable {
    private static let formatVersion: UInt8 = 1

    public let fileURL: URL
    private let keyProvider: VaultKeyProvider
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(
        fileURL: URL = VaultStore.defaultFileURL(),
        keyProvider: VaultKeyProvider = KeychainVaultKeyProvider()
    ) {
        self.fileURL = fileURL
        self.keyProvider = keyProvider
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("BrianDesktop", isDirectory: true)
            .appendingPathComponent("vault.enc")
    }

    public func hasExistingVault() -> Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    public func loadItems() throws -> [VaultItem] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let blob = try Data(contentsOf: fileURL)
        guard let version = blob.first else {
            throw VaultStoreError.corruptedVault
        }
        guard version == Self.formatVersion else {
            throw VaultStoreError.unsupportedVersion(version)
        }
        let combined = blob.dropFirst()
        let key = try keyProvider.loadOrCreateKey()
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            let plaintext = try AES.GCM.open(box, using: key)
            return try decoder.decode([VaultItem].self, from: plaintext)
        } catch {
            throw VaultStoreError.corruptedVault
        }
    }

    public func saveItems(_ items: [VaultItem]) throws {
        let key = try keyProvider.loadOrCreateKey()
        let plaintext = try encoder.encode(items)
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw VaultStoreError.corruptedVault
        }
        var payload = Data([Self.formatVersion])
        payload.append(combined)

        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try payload.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
