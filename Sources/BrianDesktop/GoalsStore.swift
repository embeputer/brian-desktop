#if os(macOS)
import Foundation

struct BrianGoalStep: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var done: Bool

    init(id: UUID = UUID(), title: String, done: Bool = false) {
        self.id = id
        self.title = title
        self.done = done
    }
}

struct BrianGoal: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var notes: String
    var steps: [BrianGoalStep]
    var completed: Bool
    var projectName: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        steps: [BrianGoalStep] = [],
        completed: Bool = false,
        projectName: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.steps = steps
        self.completed = completed
        self.projectName = projectName
        self.createdAt = createdAt
    }

    var completedStepCount: Int {
        steps.filter(\.done).count
    }
}

@MainActor
final class GoalsStore: ObservableObject {
    @Published private(set) var goals: [BrianGoal] = []

    private let defaults: UserDefaults
    private let key = "brian.desktop.goals.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([BrianGoal].self, from: data) {
            goals = decoded
        }
    }

    func addGoal(title: String, notes: String, steps: [String], projectName: String?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let parsedSteps = steps
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { BrianGoalStep(title: $0) }
        let goal = BrianGoal(
            title: trimmed,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            steps: parsedSteps,
            projectName: projectName
        )
        goals.insert(goal, at: 0)
        persist()
    }

    func toggleCompleted(_ id: UUID) {
        guard let index = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[index].completed.toggle()
        persist()
    }

    func toggleStep(goalID: UUID, stepID: UUID) {
        guard let gIndex = goals.firstIndex(where: { $0.id == goalID }),
              let sIndex = goals[gIndex].steps.firstIndex(where: { $0.id == stepID }) else { return }
        goals[gIndex].steps[sIndex].done.toggle()
        persist()
    }

    func addStep(goalID: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let gIndex = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[gIndex].steps.append(BrianGoalStep(title: trimmed))
        persist()
    }

    func removeGoal(_ id: UUID) {
        goals.removeAll { $0.id == id }
        persist()
    }

    func reset() {
        goals = []
        defaults.removeObject(forKey: key)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(goals) {
            defaults.set(data, forKey: key)
        }
    }
}
#endif
