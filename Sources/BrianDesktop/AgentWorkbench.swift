#if os(macOS)
import BrianClient
import Foundation

@MainActor
final class AgentWorkbench: ObservableObject {
    @Published private(set) var status: BrianStatus?
    @Published private(set) var skills: [BrianSkill] = []
    @Published private(set) var notes: [MemoryNoteSummary] = []
    @Published private(set) var folders: [MemoryFolder] = []
    @Published private(set) var routines: [RoutineSummary] = []
    @Published private(set) var routineRuns: [RoutineRunSummary] = []
    @Published private(set) var mcp = McpCatalog(servers: [], errors: [], note: nil)
    @Published private(set) var defaultModel: String?
    @Published private(set) var providers: [ProviderAuth] = []
    @Published private(set) var searchResults: [MemoryNoteSummary] = []
    @Published private(set) var selectedNotePath: String?
    @Published private(set) var selectedNoteContent: String?
    @Published private(set) var isLoadingNote = false
    @Published private(set) var notice = ""
    @Published private(set) var busy = false

    var remoteEndpoint: ServeEndpoint?
    var onCatalogLoaded: ((BrianCatalog) -> Void)?
    var onSkillsChanged: (() -> Void)?

    func reload(executablePath: String, workingDirectory: URL) {
        run([], executablePath: executablePath, workingDirectory: workingDirectory, reloadAfter: true)
    }

    func perform(_ command: BrianCliCommand, executablePath: String, workingDirectory: URL) {
        run([command], executablePath: executablePath, workingDirectory: workingDirectory, reloadAfter: true)
    }

    func performSequence(_ commands: [BrianCliCommand], executablePath: String, workingDirectory: URL) {
        guard !commands.isEmpty else { return }
        run(commands, executablePath: executablePath, workingDirectory: workingDirectory, reloadAfter: true)
    }

    func installStarterSkill(
        id: String,
        title: String,
        description: String,
        instructions: String,
        executablePath: String,
        workingDirectory: URL
    ) {
        let path = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = remoteEndpoint
        guard endpoint != nil || !path.isEmpty else {
            notice = "Brian is not running on this Mac."
            return
        }
        guard !busy else { return }
        busy = true
        let environment = ProcessInfo.processInfo.environment
        DispatchQueue.global(qos: .userInitiated).async {
            let client = Self.client(path: path, workingDirectory: workingDirectory, environment: environment, remoteEndpoint: endpoint)
            var commandNotice: String?
            do {
                let output = try client.run(.skillNew(name: id, description: description, instructions: instructions))
                commandNotice = Self.describe(output)
            } catch {
                commandNotice = error.localizedDescription
            }
            var catalog = client.loadCatalog()
            if endpoint == nil,
               let skill = catalog.skills.first(where: { $0.name.lowercased() == id.lowercased() }),
               !skill.filePath.isEmpty
            {
                let escapedDescription = description
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                let markdown = """
                ---
                name: \(id)
                description: "\(escapedDescription)"
                ---

                # \(title)

                \(instructions)
                """
                do {
                    try markdown.write(to: URL(fileURLWithPath: skill.filePath), atomically: true, encoding: .utf8)
                    catalog = client.loadCatalog()
                } catch {
                    commandNotice = error.localizedDescription
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.apply(catalog: catalog, commandNotice: commandNotice, skillsChanged: true)
            }
        }
    }

    func capture(_ command: BrianCliCommand, executablePath: String, workingDirectory: URL) {
        run([command], executablePath: executablePath, workingDirectory: workingDirectory, reloadAfter: false)
    }

    func clearSearch() {
        searchResults = []
    }

    func clearSelectedNote() {
        selectedNotePath = nil
        selectedNoteContent = nil
        isLoadingNote = false
    }

    func loadNoteContent(note relativePath: String, executablePath: String, workingDirectory: URL) {
        let path = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = remoteEndpoint
        guard endpoint != nil || !path.isEmpty else {
            notice = "Brian is not running on this Mac."
            return
        }
        selectedNotePath = relativePath
        selectedNoteContent = nil
        isLoadingNote = true
        let environment = ProcessInfo.processInfo.environment
        DispatchQueue.global(qos: .userInitiated).async {
            let client = Self.client(path: path, workingDirectory: workingDirectory, environment: environment, remoteEndpoint: endpoint)
            let result = Result { try client.run(.memoryShow(note: relativePath)) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.selectedNotePath == relativePath else { return }
                self.isLoadingNote = false
                switch result {
                case .failure(let error):
                    self.selectedNoteContent = "Could not load note: \(error.localizedDescription)"
                case .success(let output):
                    let body = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    if output.status == 0 {
                        self.selectedNoteContent = body.isEmpty ? "_This note is empty._" : body
                    } else {
                        let err = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                        self.selectedNoteContent = err.isEmpty ? "Could not load note." : err
                    }
                }
            }
        }
    }

    func searchMemory(text: String, executablePath: String, workingDirectory: URL) {
        let path = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = remoteEndpoint
        guard endpoint != nil || !path.isEmpty else {
            notice = "Brian is not running on this Mac."
            return
        }
        guard !busy else { return }
        busy = true
        let environment = ProcessInfo.processInfo.environment
        DispatchQueue.global(qos: .userInitiated).async {
            let client = Self.client(path: path, workingDirectory: workingDirectory, environment: environment, remoteEndpoint: endpoint)
            let result = Result { try client.run(.memorySearch(text: text)) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                switch result {
                case .failure(let error):
                    self.notice = error.localizedDescription
                case .success(let output):
                    let notes = BrianCli.notes(from: output.stdout) ?? []
                    self.searchResults = notes
                    if notes.isEmpty {
                        self.notice = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "No matching notes."
                            : output.stderr
                    } else {
                        self.notice = "\(notes.count) matching notes."
                    }
                }
            }
        }
    }

    private func run(
        _ commands: [BrianCliCommand],
        executablePath: String,
        workingDirectory: URL,
        reloadAfter: Bool
    ) {
        let path = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = remoteEndpoint
        guard endpoint != nil || !path.isEmpty else {
            notice = "Brian is not running on this Mac."
            return
        }
        guard !busy else { return }
        busy = true
        let environment = ProcessInfo.processInfo.environment
        let mutatesSkills = commands.contains { command in
            switch command {
            case .skillNew, .skillAdd, .skillRemove:
                return true
            default:
                return false
            }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let client = Self.client(path: path, workingDirectory: workingDirectory, environment: environment, remoteEndpoint: endpoint)
            var commandNotice: String?
            for command in commands {
                do {
                    commandNotice = Self.describe(try client.run(command))
                } catch {
                    commandNotice = error.localizedDescription
                }
            }
            let catalog = reloadAfter ? client.loadCatalog() : nil
            DispatchQueue.main.async { [weak self] in
                self?.apply(catalog: catalog, commandNotice: commandNotice, skillsChanged: mutatesSkills)
            }
        }
    }

    private func apply(catalog: BrianCatalog?, commandNotice: String?, skillsChanged: Bool = false) {
        busy = false
        if let catalog {
            status = catalog.status
            skills = catalog.skills
            notes = catalog.notes
            folders = catalog.folders
            routines = catalog.routines
            routineRuns = catalog.routineRuns
            mcp = catalog.mcp
            defaultModel = catalog.defaultModel
            providers = catalog.providers
            onCatalogLoaded?(catalog)
        }
        if skillsChanged {
            onSkillsChanged?()
        }
        var lines: [String] = []
        if let commandNotice, !commandNotice.isEmpty {
            lines.append(commandNotice)
        }
        if let catalog {
            let filtered = catalog.problems.filter { !$0.contains("is not allowed over /v1/cli") }
            lines.append(contentsOf: filtered)
        }
        notice = lines.joined(separator: "\n")
    }

    private static func client(
        path: String,
        workingDirectory: URL,
        environment: [String: String],
        remoteEndpoint: ServeEndpoint?
    ) -> BrianCliClient {
        if let remoteEndpoint {
            return BrianCliClient(
                executable: URL(fileURLWithPath: "/usr/bin/env"),
                workingDirectory: workingDirectory,
                environment: environment,
                runner: RemoteServeCommandRunner(endpoint: remoteEndpoint)
            )
        }
        return BrianCliClient(
            executable: URL(fileURLWithPath: path),
            workingDirectory: workingDirectory,
            environment: environment,
            runner: ProcessCommandRunner()
        )
    }

    private static func describe(_ output: CommandOutput) -> String {
        let out = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let err = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String
        if output.status == 0 {
            text = out.isEmpty ? "Done." : out
        } else if !err.isEmpty {
            text = err
        } else if !out.isEmpty {
            text = out
        } else {
            text = "brian exited \(output.status)."
        }
        if text.count > 4_000 {
            return String(text.suffix(4_000))
        }
        return text
    }
}
#endif
