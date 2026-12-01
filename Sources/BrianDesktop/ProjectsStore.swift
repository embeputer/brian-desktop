#if os(macOS)
import Foundation

struct BrianProject: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var directoryPath: String
    var sessionFile: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        directoryPath: String,
        sessionFile: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.directoryPath = directoryPath
        self.sessionFile = sessionFile
        self.createdAt = createdAt
    }

    var folderDisplayName: String {
        URL(fileURLWithPath: directoryPath).lastPathComponent
    }
}

final class ProjectsStore {
    private let defaults: UserDefaults
    private let projectsKey = "brian.desktop.projects.v1"
    private let homeSessionKey = "brian.desktop.homeSessionFile.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadProjects() -> [BrianProject] {
        guard let data = defaults.data(forKey: projectsKey),
              let decoded = try? JSONDecoder().decode([BrianProject].self, from: data) else {
            return []
        }
        return decoded
    }

    func saveProjects(_ projects: [BrianProject]) {
        if let data = try? JSONEncoder().encode(projects) {
            defaults.set(data, forKey: projectsKey)
        }
    }

    func loadHomeSessionFile() -> String? {
        defaults.string(forKey: homeSessionKey)
    }

    func saveHomeSessionFile(_ path: String?) {
        if let path, !path.isEmpty {
            defaults.set(path, forKey: homeSessionKey)
        } else {
            defaults.removeObject(forKey: homeSessionKey)
        }
    }

    func reset() {
        defaults.removeObject(forKey: projectsKey)
        defaults.removeObject(forKey: homeSessionKey)
    }
}
#endif
