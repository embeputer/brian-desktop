#if os(macOS)
import BrianClient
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
    private let importedRunsKey = "brian.desktop.dream.importedRuns.v1"
    private var importedRunIDs: [String] = []

    static let nightlyDreamRoutinePrompt = "Nightly dream: review recent conversations, memory, and skills in ~/.brian/agent/skills, distill durable facts into ~/.brian/memory, refine or tidy any skills worth updating, and write a concise morning briefing."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.nightlyDreamEnabled = defaults.bool(forKey: nightlyKey)
        self.dreamTime = defaults.string(forKey: dreamTimeKey) ?? "2:00 AM"
        self.pins = Self.load([HomePin].self, from: defaults, key: pinsKey) ?? []
        self.dreams = Self.load([DreamEntry].self, from: defaults, key: dreamsKey) ?? []
        self.importedRunIDs = defaults.stringArray(forKey: importedRunsKey) ?? []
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

    func recordDream(summary: String, distilledCount: Int = 1, date: Date = Date()) {
        let clean = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let entry = DreamEntry(date: date, summary: clean, distilledCount: distilledCount)
        dreams.append(entry)
        dreams.sort { $0.date > $1.date }
        if dreams.count > 14 {
            dreams = Array(dreams.prefix(14))
        }
        persistDreams()

        // Only replace the briefing pin when this dream is at least as recent as the current briefing
        let currentBriefingDate = pins.first(where: { $0.kind == .briefing })?.createdAt
        if currentBriefingDate == nil || date >= currentBriefingDate! {
            pins.removeAll { $0.kind == .briefing }
            pins.insert(
                HomePin(
                    kind: .briefing,
                    title: "Dream recap",
                    body: clean,
                    actionPrompt: "Walk me through what you consolidated in your last dream and what I should focus on today.",
                    pinned: true,
                    createdAt: date
                ),
                at: 0
            )
            persistPins()
        }
    }

    @discardableResult
    func importNightlyDreamRuns(_ runs: [RoutineRunSummary], routines: [RoutineSummary]) -> Int {
        let dreamRoutineIDs = Set(
            routines
                .filter { $0.type == "task" && $0.payload == Self.nightlyDreamRoutinePrompt }
                .map(\.id)
        )
        guard !dreamRoutineIDs.isEmpty else { return 0 }
        let seen = Set(importedRunIDs)
        let fresh = runs
            .filter {
                dreamRoutineIDs.contains($0.routineId)
                    && $0.status == "succeeded"
                    && !$0.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !seen.contains($0.id)
            }
            .sorted { $0.finishedAt < $1.finishedAt }
        guard !fresh.isEmpty else { return 0 }
        for run in fresh {
            let timestamp = run.finishedAt > 0 ? run.finishedAt : run.startedAt
            let date = timestamp > 0 ? Date(timeIntervalSince1970: timestamp / 1000.0) : Date()
            recordDream(summary: run.output, date: date)
            importedRunIDs.append(run.id)
        }
        if importedRunIDs.count > 50 {
            importedRunIDs = Array(importedRunIDs.suffix(50))
        }
        defaults.set(importedRunIDs, forKey: importedRunsKey)
        return fresh.count
    }

    static func dreamPrompt(activeGoals: [BrianGoal]) -> String {
        var prompt = """
        Run a Dream consolidation pass:
        1. Review our recent conversation and my memory vault (~/.brian/memory).
        2. Distill any new durable facts, preferences, people, or decisions into concise memory notes (avoid duplicates).
        3. Review recently created or used skills in ~/.brian/agent/skills/ — refine any that need clearer steps, merge duplicates, or create a skill for a repeated workflow worth keeping.
        4. Identify up to 3 high-signal things I should know or act on next.
        5. Reply with a short, crisp briefing (3–5 bullet points max) I can pin to my Home board.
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
