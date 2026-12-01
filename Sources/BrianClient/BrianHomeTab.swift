import Foundation

/// Persists the user's preferred Brian home tab (`board` vs `chat`) across launches
/// and returns to `board` whenever Brian hasn't been opened for `inactivityInterval`
/// (default: 2 hours).
public enum BrianHomeTab: String, CaseIterable, Identifiable, Sendable {
    case board = "Board"
    case chat = "Chat"
    public var id: String { rawValue }
}

public struct BrianHomeTabPersistence {
    public static let tabKey = "brian.homeTab.preferred"
    public static let lastOpenedKey = "brian.homeTab.lastOpenedAt"
    public static let defaultInactivityInterval: TimeInterval = 2 * 60 * 60

    public static func resolveInitialTab(
        defaults: UserDefaults = .standard,
        now: Date = Date(),
        inactivityInterval: TimeInterval = defaultInactivityInterval
    ) -> BrianHomeTab {
        guard let raw = defaults.string(forKey: tabKey),
              let saved = BrianHomeTab(rawValue: raw) else {
            return .board
        }
        guard saved == .chat else { return .board }
        let lastOpened = defaults.double(forKey: lastOpenedKey)
        guard lastOpened > 0 else { return .board }
        let elapsed = now.timeIntervalSince1970 - lastOpened
        if elapsed >= inactivityInterval {
            defaults.set(BrianHomeTab.board.rawValue, forKey: tabKey)
            return .board
        }
        return .chat
    }

    public static func recordSelection(
        _ tab: BrianHomeTab,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        defaults.set(tab.rawValue, forKey: tabKey)
        defaults.set(now.timeIntervalSince1970, forKey: lastOpenedKey)
    }

    public static func recordActivity(
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        defaults.set(now.timeIntervalSince1970, forKey: lastOpenedKey)
    }

    public static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: tabKey)
        defaults.removeObject(forKey: lastOpenedKey)
    }
}
