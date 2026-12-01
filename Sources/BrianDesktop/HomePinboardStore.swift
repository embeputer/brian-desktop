#if os(macOS)
import Foundation

struct HomePin: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case briefing = "Briefing"
        case nudge = "Needs input"
        case followup = "Follow-up"
        case note = "Pin"
        var id: String { rawValue }
    }

    var id: UUID
    var kind: Kind
    var title: String
    var body: String
    var actionPrompt: String?
    var pinned: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        kind: Kind = .note,
        title: String,
        body: String,
        actionPrompt: String? = nil,
        pinned: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.actionPrompt = actionPrompt
        self.pinned = pinned
        self.createdAt = createdAt
    }
}

struct DreamEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var summary: String
    var distilledCount: Int

    init(id: UUID = UUID(), date: Date = Date(), summary: String, distilledCount: Int = 0) {
        self.id = id
        self.date = date
        self.summary = summary
        self.distilledCount = distilledCount
    }
}

@MainActor
final class HomePinboardStore: ObservableObject {
    @Published private(set) var pins: [HomePin] = []
    @Published private(set) var dreams: [DreamEntry] = []
    @Published var nightlyDreamEnabled: Bool {
        didSet {
            defaults.set(nightlyDreamEnabled, forKey: nightlyKey)
        }
    }
    @Published var dreamTime: String {
        didSet {
            defaults.set(dreamTime, forKey: dreamTimeKey)
        }
    }
    @Published var isDreaming = false

    private let defaults: UserDefaults
    private let pinsKey = "brian.desktop.home.pins.v1"
    private let dreamsKey = "brian.desktop.home.dreams.v1"
    private let nightlyKey = "brian.desktop.dream.nightly.v1"
    private let dreamTimeKey = "brian.desktop.dream.time.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.nightlyDreamEnabled = defaults.bool(forKey: nightlyKey)
        self.dreamTime = defaults.string(forKey: dreamTimeKey) ?? "2:00 AM"
        self.pins = Self.load([HomePin].self, from: defaults, key: pinsKey) ?? []
        self.dreams = Self.load([DreamEntry].self, from: defaults, key: dreamsKey) ?? []
    }

    var lastDream: DreamEntry? {
        dreams.first
    }

    var sortedPins: [HomePin] {
        pins.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return lhs.createdAt > rhs.createdAt
        }
    }

    @discardableResult
    func addPin(kind: HomePin.Kind, title: String, body: String, actionPrompt: String? = nil, pinned: Bool = true) -> HomePin? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty || !cleanBody.isEmpty else { return nil }
        let pin = HomePin(
            kind: kind,
            title: cleanTitle.isEmpty ? kind.rawValue : cleanTitle,
            body: cleanBody,
            actionPrompt: actionPrompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? actionPrompt : nil,
            pinned: pinned
        )
        pins.insert(pin, at: 0)
        persistPins()
        return pin
    }

    func togglePinned(_ id: UUID) {
        guard let idx = pins.firstIndex(where: { $0.id == id }) else { return }
        pins[idx].pinned.toggle()
        persistPins()
    }

    func removePin(_ id: UUID) {
        pins.removeAll { $0.id == id }
        persistPins()
    }

    func recordDream(summary: String, distilledCount: Int = 1) {
        let clean = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let entry = DreamEntry(summary: clean, distilledCount: distilledCount)
        dreams.insert(entry, at: 0)
        if dreams.count > 14 {
            dreams = Array(dreams.prefix(14))
        }
        persistDreams()

        // Replace any previous briefing pin or insert a fresh Morning Briefing pin
        pins.removeAll { $0.kind == .briefing }
        pins.insert(
            HomePin(
                kind: .briefing,
                title: "Dream recap",
                body: clean,
                actionPrompt: "Walk me through what you consolidated in your last dream and what I should focus on today.",
                pinned: true
            ),
            at: 0
        )
        persistPins()
    }

    static func dreamPrompt(activeGoals: [BrianGoal]) -> String {
        var prompt = """
        Run a Dream consolidation pass:
        1. Review our recent conversation and my memory vault (~/.brian/memory).
        2. Distill any new durable facts, preferences, people, or decisions into concise memory notes (avoid duplicates).
        3. Identify up to 3 high-signal things I should know or act on next.
        4. Reply with a short, crisp briefing (3–5 bullet points max) I can pin to my Home board.
        """
        let openGoals = activeGoals.filter { !$0.completed }
        if !openGoals.isEmpty {
            let list = openGoals.prefix(5).map { "- \($0.title)" }.joined(separator: "\n")
            prompt += "\n\nActive goals to keep in mind:\n\(list)"
        }
        return prompt
    }

    private func persistPins() {
        if let data = try? JSONEncoder().encode(pins) {
            defaults.set(data, forKey: pinsKey)
        }
    }

    private func persistDreams() {
        if let data = try? JSONEncoder().encode(dreams) {
            defaults.set(data, forKey: dreamsKey)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
#endif
