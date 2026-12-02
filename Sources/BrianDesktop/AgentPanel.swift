#if os(macOS)
import BrianClient
import SwiftUI

enum AgentSection: String, CaseIterable, Identifiable {
    case session
    case model
    case commands
    case skills
    case memory
    case routines
    case mcp
    case signIn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .session:
            return "Session"
        case .model:
            return "Model"
        case .commands:
            return "Commands"
        case .skills:
            return "Skills"
        case .memory:
            return "Memory"
        case .routines:
            return "Routines"
        case .mcp:
            return "MCP"
        case .signIn:
            return "Sign-in"
        }
    }
}

struct GoalsPage: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var goals: GoalsStore
    let onWorkOnGoal: (BrianGoal) -> Void

    enum GoalTab: String, CaseIterable, Identifiable {
        case active = "Active"
        case completed = "Completed"
        var id: String { rawValue }
    }

    @State private var tab: GoalTab = .active
    @State private var showsNewGoal = false

    private var visibleGoals: [BrianGoal] {
        goals.goals.filter { tab == .completed ? $0.completed : !$0.completed }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Text("Goals")
                    .font(NewSpiritFont.font(size: 26))
                    .foregroundStyle(BrianTheme.ink)

                BrianSegmentedControl(
                    options: GoalTab.allCases,
                    label: { $0.rawValue },
                    selection: $tab
                )

                Spacer()

                BrianPrimaryButton(title: "New goal") {
                    showsNewGoal = true
                }
            }
            .frame(maxWidth: 740)
            .padding(.horizontal, 32)
            .padding(.top, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(BrianTheme.border)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if visibleGoals.isEmpty {
                        VStack(spacing: 10) {
                            BrianIcon(kind: .goals, size: 26, strokeWidth: 1.4)
                                .foregroundStyle(BrianTheme.secondaryInk.opacity(0.6))
                            Text(tab == .active ? "No active goals" : "No completed goals")
                                .font(BrianFont.ui(14, weight: .medium))
                                .foregroundStyle(BrianTheme.ink)
                            Text(tab == .active ? "Track outcomes you want Brian to push forward with you." : "Completed goals will appear here.")
                                .font(BrianFont.ui(12.5))
                                .foregroundStyle(BrianTheme.secondaryInk)
                            if tab == .active {
                                BrianSecondaryButton(title: "Create a goal", icon: .plus) {
                                    showsNewGoal = true
                                }
                                .padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                    } else {
                        ForEach(Array(visibleGoals.enumerated()), id: \.element.id) { index, goal in
                            GoalRow(
                                goal: goal,
                                onToggleStep: { stepID in
                                    goals.toggleStep(goalID: goal.id, stepID: stepID)
                                },
                                onAddStep: { stepTitle in
                                    goals.addStep(goalID: goal.id, title: stepTitle)
                                },
                                onWorkOn: { onWorkOnGoal(goal) },
                                onToggleCompleted: { goals.toggleCompleted(goal.id) },
                                onRemove: { goals.removeGoal(goal.id) }
                            )
                            if index < visibleGoals.count - 1 {
                                Rectangle()
                                    .fill(BrianTheme.border)
                                    .frame(height: 1)
                            }
                        }
                    }
                }
                .frame(maxWidth: 740, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 16)
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .background(BrianTheme.canvas)
        .sheet(isPresented: $showsNewGoal) {
            NewGoalSheet(defaultProjectName: model.activeProject?.name) { title, notes, steps, projectName in
                goals.addGoal(title: title, notes: notes, steps: steps, projectName: projectName)
            }
        }
    }
}

private struct GoalRow: View {
    let goal: BrianGoal
    let onToggleStep: (UUID) -> Void
    let onAddStep: (String) -> Void
    let onWorkOn: () -> Void
    let onToggleCompleted: () -> Void
    let onRemove: () -> Void

    @State private var hovering = false
    @State private var showsMenu = false
    @State private var isAddingStep = false
    @State private var newStep = ""
    @FocusState private var stepFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(goal.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(goal.completed ? BrianTheme.secondaryInk : BrianTheme.ink)
                    .strikethrough(goal.completed, color: BrianTheme.secondaryInk)

                if !goal.steps.isEmpty {
                    Text("\(goal.completedStepCount)/\(goal.steps.count)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(BrianTheme.surface, in: Capsule())
                }

                if let projectName = goal.projectName, !projectName.isEmpty {
                    Text(projectName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(BrianTheme.surface, in: Capsule())
                }

                Spacer()

                HStack(spacing: 4) {
                    if !goal.completed {
                        BrianSecondaryButton(title: "Work on", action: onWorkOn)
                    }

                    Button {
                        showsMenu.toggle()
                    } label: {
                        BrianIcon(kind: .ellipsis, size: 15, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .frame(width: 28, height: 28)
                            .background(
                                showsMenu ? BrianTheme.hoverFill : .clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Goal actions")
                    .accessibilityLabel("Goal actions")
                    .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            if !goal.completed {
                                Button {
                                    showsMenu = false
                                    isAddingStep = true
                                    DispatchQueue.main.async { stepFocused = true }
                                } label: {
                                    HStack(spacing: 8) {
                                        BrianIcon(kind: .plus, size: 13, strokeWidth: 1.7)
                                        Text("Add step")
                                            .font(.system(size: 13))
                                    }
                                    .foregroundStyle(BrianTheme.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                showsMenu = false
                                onToggleCompleted()
                            } label: {
                                HStack(spacing: 8) {
                                    BrianIcon(kind: .check, size: 13, strokeWidth: 1.7)
                                    Text(goal.completed ? "Reopen" : "Mark complete")
                                        .font(.system(size: 13))
                                }
                                .foregroundStyle(BrianTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider().padding(.vertical, 2)

                            Button {
                                showsMenu = false
                                onRemove()
                            } label: {
                                HStack(spacing: 8) {
                                    BrianIcon(kind: .close, size: 13, strokeWidth: 1.7)
                                    Text("Delete")
                                        .font(.system(size: 13))
                                }
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(6)
                        .frame(width: 154)
                    }
                }
                .opacity(hovering || showsMenu ? 1 : 0.72)
            }

            if !goal.notes.isEmpty {
                Text(goal.notes)
                    .font(.system(size: 13))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !goal.steps.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(goal.steps) { step in
                        Button {
                            onToggleStep(step.id)
                        } label: {
                            HStack(spacing: 9) {
                                ZStack {
                                    Circle()
                                        .fill(step.done ? BrianTheme.accent : .clear)
                                        .frame(width: 15, height: 15)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(step.done ? BrianTheme.accent : BrianTheme.borderStrong, lineWidth: 1.2)
                                        )
                                    if step.done {
                                        BrianIcon(kind: .check, size: 9, strokeWidth: 2.2)
                                            .foregroundStyle(BrianTheme.onAccent)
                                    }
                                }
                                Text(step.title)
                                    .font(.system(size: 13))
                                    .foregroundStyle(step.done ? BrianTheme.secondaryInk : BrianTheme.ink)
                                    .strikethrough(step.done, color: BrianTheme.secondaryInk)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }

            if isAddingStep {
                HStack(spacing: 8) {
                    TextField("Step title…", text: $newStep)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(BrianTheme.ink)
                        .focused($stepFocused)
                        .onSubmit { commitStep() }
                        .onExitCommand { isAddingStep = false; newStep = "" }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(BrianTheme.borderStrong, lineWidth: 1)
                        )
                    BrianPrimaryButton(title: "Add", disabled: newStep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                        commitStep()
                    }
                    BrianSecondaryButton(title: "Cancel") {
                        isAddingStep = false
                        newStep = ""
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 18)
        .onHover { hovering = $0 }
    }

    private func commitStep() {
        let trimmed = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onAddStep(trimmed)
        newStep = ""
        isAddingStep = false
    }
}

private struct NewGoalSheet: View {
    let defaultProjectName: String?
    let onCreate: (String, String, [String], String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var notes = ""
    @State private var stepsText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New goal")
                .font(NewSpiritFont.font(size: 22))
                .foregroundStyle(BrianTheme.ink)

            VStack(alignment: .leading, spacing: 6) {
                Text("Title")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "What do you want to get done?", text: $title)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Notes")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "Context or target outcome (optional)", text: $notes, axis: .vertical, lineLimit: 2...4)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Steps")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "One step per line (optional)", text: $stepsText, axis: .vertical, lineLimit: 2...5)
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(title: "Create goal", disabled: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    let lines = stepsText.components(separatedBy: .newlines)
                    onCreate(title, notes, lines, defaultProjectName)
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 440)
        .background(BrianTheme.canvas)
    }
}

struct IntegrationsPage: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    @State private var tab: IntegrationTab = .mcp
    @State private var showsAddServer = false
    @State private var showsAddSkill = false

    enum IntegrationTab: String, CaseIterable, Identifiable {
        case mcp = "MCP"
        case skills = "Skills"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Text("Integrations")
                    .font(NewSpiritFont.font(size: 26))
                    .foregroundStyle(BrianTheme.ink)
                BrianSegmentedControl(
                    options: IntegrationTab.allCases,
                    label: { $0.rawValue },
                    selection: $tab
                )
                Spacer()
                if workbench.busy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    SubtleIconButton(icon: .refresh, label: "Reload") {
                        reload()
                    }
                }
                if tab == .mcp {
                    BrianPrimaryButton(title: "Add server") {
                        showsAddServer = true
                    }
                } else {
                    BrianPrimaryButton(title: "Add skill") {
                        showsAddSkill = true
                    }
                }
            }
            .frame(maxWidth: 740)
            .padding(.horizontal, 32)
            .padding(.top, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(BrianTheme.border)
                .frame(height: 1)

            ScrollView {
                Group {
                    switch tab {
                    case .mcp:
                        McpSection(model: model, workbench: workbench)
                    case .skills:
                        SkillsSection(model: model, workbench: workbench, onAddSkill: { showsAddSkill = true })
                    }
                }
                .frame(maxWidth: 740, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity, alignment: .center)
            }

            if !workbench.notice.isEmpty {
                Rectangle()
                    .fill(BrianTheme.border)
                    .frame(height: 1)
                Text(workbench.notice)
                    .font(.caption)
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 12)
            }
        }
        .onAppear { reload() }
        .sheet(isPresented: $showsAddServer) {
            AddMcpServerSheet { command in
                workbench.perform(
                    command,
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
        }
        .sheet(isPresented: $showsAddSkill) {
            AddSkillSheet { command in
                workbench.perform(
                    command,
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
        }
    }

    private func reload() {
        model.refreshSurface()
        workbench.reload(executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }
}

struct AgentSectionPage: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    let section: AgentSection
    @State private var showsAddNote = false
    @State private var showsAddRoutine = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(section.title)
                    .font(NewSpiritFont.font(size: 26))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
                if workbench.busy {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    SubtleIconButton(icon: .refresh, label: "Reload") {
                        reload()
                    }
                }
                if section == .memory {
                    BrianPrimaryButton(title: "New note") {
                        showsAddNote = true
                    }
                } else if section == .routines {
                    BrianSecondaryButton(title: "History") {
                        workbench.capture(
                            .routinesHistory(id: nil),
                            executablePath: model.executablePath,
                            workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                        )
                    }
                    BrianPrimaryButton(title: "New routine") {
                        showsAddRoutine = true
                    }
                }
            }
            .frame(maxWidth: 740)
            .padding(.horizontal, 32)
            .padding(.top, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(BrianTheme.border)
                .frame(height: 1)

            ScrollView {
                sectionBody
                    .frame(maxWidth: 740, alignment: .leading)
                    .padding(.horizontal, 32)
                    .padding(.top, 24)
                    .padding(.bottom, 96)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if !workbench.notice.isEmpty && section != .memory {
                Rectangle()
                    .fill(BrianTheme.border)
                    .frame(height: 1)
                Text(workbench.notice)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .textSelection(.enabled)
                    .frame(maxWidth: 740, alignment: .leading)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear { reload() }
        .onChange(of: section) { _, _ in reload() }
        .sheet(isPresented: $showsAddNote) {
            AddMemoryNoteSheet { target, content in
                workbench.perform(
                    .memoryAdd(target: target, content: content),
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
        }
        .sheet(isPresented: $showsAddRoutine) {
            AddRoutineSheet { text, when, every, task in
                workbench.perform(
                    .routinesAdd(text: text, when: when, every: every, task: task),
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
        }
    }

    @ViewBuilder
    private var sectionBody: some View {
        switch section {
        case .session:
            SessionSection(model: model)
        case .model:
            ModelSection(model: model, workbench: workbench)
        case .commands:
            CommandsSection(model: model)
        case .skills:
            SkillsSection(model: model, workbench: workbench)
        case .memory:
            MemorySection(model: model, workbench: workbench)
        case .routines:
            RoutinesSection(model: model, workbench: workbench)
        case .mcp:
            McpSection(model: model, workbench: workbench)
        case .signIn:
            SignInSection(model: model, workbench: workbench)
        }
    }

    private func reload() {
        model.refreshSurface()
        workbench.reload(executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }
}

struct AgentPanel: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    @State private var section: AgentSection = .session

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker("Section", selection: $section) {
                    ForEach(AgentSection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
                if workbench.busy {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Reload") { reload() }
                    .disabled(workbench.busy)
            }
            .padding(12)
            Divider()
            ScrollView {
                sectionBody
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            if !workbench.notice.isEmpty {
                Divider()
                Text(workbench.notice)
                    .font(.caption)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        }
        .frame(width: 320)
        .onAppear { reload() }
    }

    @ViewBuilder
    private var sectionBody: some View {
        switch section {
        case .session:
            SessionSection(model: model)
        case .model:
            ModelSection(model: model, workbench: workbench)
        case .commands:
            CommandsSection(model: model)
        case .skills:
            SkillsSection(model: model, workbench: workbench)
        case .memory:
            MemorySection(model: model, workbench: workbench)
        case .routines:
            RoutinesSection(model: model, workbench: workbench)
        case .mcp:
            McpSection(model: model, workbench: workbench)
        case .signIn:
            SignInSection(model: model, workbench: workbench)
        }
    }

    private func reload() {
        model.refreshSurface()
        workbench.reload(executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }
}

struct RemoteTools: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remote Brian")
                .font(.headline)
            Text("This connection is brian serve. It can send a prompt and read GET /v1/status. MCP servers, skills, memory, models, and sessions are not on that API.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let summary = model.snapshot.remoteSummary, !summary.isEmpty {
                Text(summary)
                    .font(.callout)
                    .textSelection(.enabled)
            }
            Button("Refresh status") { model.refreshRemoteStatus() }
            Spacer()
        }
        .padding(12)
        .frame(width: 320, alignment: .topLeading)
        .onAppear { model.refreshRemoteStatus() }
    }
}

private func labeled(_ title: String, _ value: String?) -> some View {
    let shown = value?.trimmingCharacters(in: .whitespacesAndNewlines)
    let text = (shown?.isEmpty == false ? shown : nil) ?? "—"
    return VStack(alignment: .leading, spacing: 2) {
        Text(title)
            .font(.caption)
            .foregroundStyle(.secondary)
        Text(text)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .lineLimit(2)
    }
}

private struct SessionSection: View {
    @ObservedObject var model: DesktopModel
    @State private var name = ""
    @State private var path = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.snapshot.sessionName ?? "Untitled session")
                .font(.headline)
            labeled("Id", model.snapshot.sessionID)
            labeled("File", model.snapshot.sessionFile)
            Text("RPC can start, rename, and open a session file. It does not list saved sessions. brian status only counts them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Session name", text: $name)
                .textFieldStyle(.roundedBorder)
            Button("Rename") { model.renameSession(name) }
                .disabled(!model.snapshot.canSend || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            HStack {
                Button("New session") { model.startNewSession() }
                Button("Clone") { model.cloneSession() }
            }
            .disabled(!model.snapshot.canSend)
            TextField("Session file path", text: $path)
                .textFieldStyle(.roundedBorder)
            Button("Open file") { model.openSessionFile(path) }
                .disabled(!model.snapshot.canSend || path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !model.snapshot.forkPoints.isEmpty {
                Text("Fork from")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(model.snapshot.forkPoints) { point in
                    Button(point.text.isEmpty ? point.entryID : point.text) {
                        model.forkSession(entryID: point.entryID)
                    }
                    .disabled(!model.snapshot.canSend)
                    .lineLimit(2)
                }
            }
        }
        .onAppear { name = model.snapshot.sessionName ?? "" }
    }
}

private struct ModelSection: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    @State private var provider = ""
    @State private var modelID = ""
    @State private var level = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.snapshot.modelLabel ?? "No model selected")
                .font(.headline)
            if let saved = workbench.defaultModel {
                Text("Saved default \(saved)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("The fields below call RPC set_model for this session. Save default runs brian model provider/id.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.snapshot.models.isEmpty {
                Text("Brian has not listed models yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.snapshot.models) { choice in
                    Button(choice.name == choice.modelID ? choice.id : "\(choice.name) · \(choice.id)") {
                        provider = choice.provider
                        modelID = choice.modelID
                    }
                    .buttonStyle(.plain)
                    .lineLimit(2)
                }
            }
            TextField("Provider", text: $provider)
                .textFieldStyle(.roundedBorder)
            TextField("Model id", text: $modelID)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Use") { model.useModel(provider: provider, modelID: modelID) }
                    .disabled(!model.snapshot.canSend)
                Button("Save default") {
                    workbench.perform(
                        .modelSet(provider: provider, modelID: modelID),
                        executablePath: model.executablePath,
                        workingDirectory: directory
                    )
                }
                .disabled(workbench.busy)
            }
            TextField("Thinking level", text: $level)
                .textFieldStyle(.roundedBorder)
            if !model.snapshot.thinkingLevels.isEmpty {
                Text(model.snapshot.thinkingLevels.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Set thinking") { model.useThinkingLevel(level.isEmpty ? (model.snapshot.thinkingLevel ?? "") : level) }
                .disabled(!model.snapshot.canSend)
            if let current = model.snapshot.thinkingLevel {
                Text("Current thinking \(current)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            level = model.snapshot.thinkingLevel ?? ""
            if let current = model.snapshot.models.first(where: { model.snapshot.modelLabel?.contains($0.modelID) == true }) {
                provider = current.provider
                modelID = current.modelID
            }
        }
    }

    private var directory: URL { URL(fileURLWithPath: model.workingDirectoryPath) }
}

private struct CommandsSection: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Type / in the message box, or pick a command. Brian runs it with the prompt command.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.snapshot.commands.isEmpty {
                Text("No slash commands reported.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.snapshot.commands) { command in
                Button {
                    model.insertCommand(command.name)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("/\(command.name)")
                        if !command.detail.isEmpty {
                            Text(command.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct SkillPreset: Identifiable {
    let id: String
    let name: String
    let monogram: String
    let tagline: String
    let description: String
    let instructions: String

    static let starter: [SkillPreset] = [
        SkillPreset(
            id: "morning-briefing",
            name: "Morning Briefing",
            monogram: "MB",
            tagline: "Daily digest of memory & goals",
            description: "Review recent memory notes, active goals, and upcoming routines, then produce a crisp morning briefing.",
            instructions: """
            1. Search recent notes in `~/.brian/memory` (especially `Agent/`, `Work/`, and `Life/`) for open commitments and upcoming deadlines.
            2. Review any active goals and scheduled routines for today.
            3. Reply with a short, scannable morning briefing (3-5 bullets max): top priorities, upcoming events/deadlines, and one suggested first action.
            """
        ),
        SkillPreset(
            id: "meeting-notes",
            name: "Meeting Notes",
            monogram: "MN",
            tagline: "Structured summaries & action items",
            description: "Turn raw meeting notes or transcripts into structured summaries, decisions, and follow-up action items.",
            instructions: """
            1. Read the raw notes or transcript provided by the user.
            2. Summarize into three concise sections: **Summary** (2-3 sentences), **Decisions**, and **Action items** (owner + due date if mentioned).
            3. Save any durable facts about attendees or decisions to `~/.brian/memory` (`People/` or the relevant project folder) without duplicating existing notes.
            """
        ),
        SkillPreset(
            id: "weekly-review",
            name: "Weekly Review",
            monogram: "WR",
            tagline: "Reflect & prune stale memory",
            description: "Review the past week's progress, update or prune stale memory notes, and propose next week's top priorities.",
            instructions: """
            1. Inspect recent conversations, active goals, and memory notes updated this week.
            2. Highlight key wins, unfinished commitments, and any memory notes that look stale or duplicated.
            3. Propose 3 concrete priorities for the coming week and ask the user to confirm before pruning any notes.
            """
        ),
        SkillPreset(
            id: "deep-research",
            name: "Deep Research",
            monogram: "DR",
            tagline: "Investigate & save cited notes",
            description: "Research a topic thoroughly, synthesize key findings with sources, and save a concise note to memory.",
            instructions: """
            1. Break the user's question into 2-4 concrete sub-questions and gather primary sources or authoritative references.
            2. Synthesize the findings clearly, separating verified facts from open questions or trade-offs, with inline source links.
            3. Offer to save a concise reference note in `~/.brian/memory` with relevant tags and sources.
            """
        ),
        SkillPreset(
            id: "draft-reply",
            name: "Draft Reply",
            monogram: "RE",
            tagline: "Write replies in your voice",
            description: "Draft concise, natural replies in the user's voice using relevant context from People/ memory notes.",
            instructions: """
            1. Check `Agent/Personality.md` and any matching `People/` note for context and tone with the recipient.
            2. Draft a concise, natural reply that directly addresses the message without filler.
            3. Present the draft for review and never send it externally without explicit confirmation.
            """
        ),
        SkillPreset(
            id: "code-review",
            name: "Code Review",
            monogram: "CR",
            tagline: "Check diffs for bugs & edge cases",
            description: "Review a git diff or pull request for correctness bugs, edge cases, security issues, and clarity.",
            instructions: """
            1. Inspect the full diff and surrounding context of changed files before commenting.
            2. Prioritize correctness bugs, regressions, race conditions, and security issues over style nits.
            3. Report each finding with file/line reference, concrete failure scenario, and a minimal suggested fix.
            """
        ),
    ]
}

private struct SkillsSection: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    var onAddSkill: (() -> Void)? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Invoke any installed skill in chat with /skill:name.")
                .font(.system(size: 13))
                .foregroundStyle(BrianTheme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            if !workbench.skills.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Installed")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    VStack(spacing: 0) {
                        ForEach(Array(workbench.skills.enumerated()), id: \.element.id) { index, skill in
                            SkillRow(
                                skill: skill,
                                onUse: { model.insertCommand("skill:\(skill.name)") },
                                onShow: { capture(.skillShow(name: skill.name)) },
                                onRemove: { perform(.skillRemove(name: skill.name)) }
                            )
                            if index < workbench.skills.count - 1 {
                                Rectangle().fill(BrianTheme.border).frame(height: 1)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Starter skills")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(BrianTheme.secondaryInk)

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(SkillPreset.starter) { preset in
                        let installed = isInstalled(preset)
                        HStack(spacing: 10) {
                            Text(preset.monogram)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(BrianTheme.ink)
                                .frame(width: 30, height: 30)
                                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                                )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(preset.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(BrianTheme.ink)
                                Text(preset.tagline)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if installed {
                                Text("Added")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(BrianTheme.surface, in: Capsule())
                            } else {
                                BrianSecondaryButton(title: "Add", disabled: workbench.busy) {
                                    workbench.installStarterSkill(
                                        id: preset.id,
                                        title: preset.name,
                                        description: preset.description,
                                        instructions: preset.instructions,
                                        executablePath: model.executablePath,
                                        workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                                    )
                                }
                            }
                        }
                        .padding(11)
                        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                        )
                    }
                }
            }
        }
    }

    private func isInstalled(_ preset: SkillPreset) -> Bool {
        workbench.skills.contains { $0.name.lowercased() == preset.id.lowercased() }
    }

    private func perform(_ command: BrianCliCommand) {
        workbench.perform(command, executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }

    private func capture(_ command: BrianCliCommand) {
        workbench.capture(command, executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }
}

private struct SkillRow: View {
    let skill: BrianSkill
    let onUse: () -> Void
    let onShow: () -> Void
    let onRemove: () -> Void
    @State private var showsMenu = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(skill.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrianTheme.ink)
                if !skill.description.isEmpty {
                    Text(skill.description)
                        .font(.system(size: 12.5))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .lineLimit(2)
                }
            }
            Spacer()
            BrianSecondaryButton(title: "Use", action: onUse)
            Button {
                showsMenu.toggle()
            } label: {
                BrianIcon(kind: .ellipsis, size: 15, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        showsMenu = false
                        onShow()
                    } label: {
                        Text("Inspect")
                            .font(.system(size: 13))
                            .foregroundStyle(BrianTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().padding(.vertical, 2)

                    Button {
                        showsMenu = false
                        onRemove()
                    } label: {
                        Text("Remove")
                            .font(.system(size: 13))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(6)
                .frame(width: 130)
            }
        }
        .padding(.vertical, 14)
    }
}

private struct MemorySection: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    @State private var query = ""

    private var displayedNotes: [MemoryNoteSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty {
            return workbench.notes
        }
        if !workbench.searchResults.isEmpty {
            return workbench.searchResults
        }
        return workbench.notes.filter {
            $0.relativePath.lowercased().contains(trimmed)
                || $0.name.lowercased().contains(trimmed)
                || $0.folder.lowercased().contains(trimmed)
                || $0.tags.contains { $0.lowercased().contains(trimmed) }
        }
    }

    private var groupedNotes: [(folder: String, notes: [MemoryNoteSummary])] {
        let grouped = Dictionary(grouping: displayedNotes) { note -> String in
            let folder = note.folder.trimmingCharacters(in: .whitespacesAndNewlines)
            if !folder.isEmpty { return folder }
            let components = note.relativePath.split(separator: "/")
            return components.count > 1 ? String(components[0]) : "General"
        }
        return grouped
            .map { (folder: $0.key, notes: $0.value.sorted { $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending }) }
            .sorted { $0.folder.localizedCaseInsensitiveCompare($1.folder) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let openPath = workbench.selectedNotePath {
                noteReaderCard(path: openPath)
            } else {
                searchHeader

                if displayedNotes.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(groupedNotes, id: \.folder) { group in
                            folderSection(folder: group.folder, notes: group.notes)
                        }
                    }
                }
            }
        }
        .onChange(of: query) { _, _ in
            if !workbench.searchResults.isEmpty {
                workbench.clearSearch()
            }
        }
        .onAppear {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !workbench.searchResults.isEmpty {
                workbench.clearSearch()
            }
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                BrianIcon(kind: .memory, size: 14, strokeWidth: 1.65)
                    .foregroundStyle(BrianTheme.secondaryInk)
                TextField("Search memory vault…", text: $query)
                    .textFieldStyle(.plain)
                    .font(BrianFont.ui(13.5))
                    .foregroundStyle(BrianTheme.ink)
                    .onSubmit { runSearch() }
                if !query.isEmpty || !workbench.searchResults.isEmpty {
                    Button {
                        query = ""
                        workbench.clearSearch()
                    } label: {
                        BrianIcon(kind: .close, size: 11, strokeWidth: 1.8)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(BrianTheme.elevated, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(BrianTheme.border, lineWidth: 1)
            )

            BrianSecondaryButton(title: "Search", disabled: workbench.busy) {
                runSearch()
            }

            if let count = workbench.status?.memoryNotes ?? (workbench.notes.isEmpty ? nil : workbench.notes.count) {
                Text("\(count) \(count == 1 ? "note" : "notes")")
                    .font(BrianFont.ui(11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(BrianTheme.surface, in: Capsule())
            }
        }
    }

    private func folderSection(folder: String, notes: [MemoryNoteSummary]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                BrianIcon(kind: .folder, size: 12.5, strokeWidth: 1.65)
                    .foregroundStyle(BrianTheme.secondaryInk)
                Text(folder)
                    .font(BrianFont.ui(12, weight: .semibold))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Text("\(notes.count)")
                    .font(BrianFont.ui(11))
                    .foregroundStyle(BrianTheme.secondaryInk.opacity(0.75))
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                    MemoryNoteRow(note: note) {
                        workbench.loadNoteContent(
                            note: note.relativePath,
                            executablePath: model.executablePath,
                            workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                        )
                    }
                    if index < notes.count - 1 {
                        Rectangle()
                            .fill(BrianTheme.border)
                            .frame(height: 1)
                            .padding(.leading, 14)
                    }
                }
            }
            .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(BrianTheme.border, lineWidth: 1)
            )
        }
    }

    private func noteReaderCard(path: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button {
                    workbench.clearSelectedNote()
                } label: {
                    HStack(spacing: 5) {
                        BrianIcon(kind: .arrowLeft, size: 12.5, strokeWidth: 1.8)
                        Text("All notes")
                            .font(BrianFont.ui(12.5, weight: .medium))
                    }
                    .foregroundStyle(BrianTheme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(BrianTheme.surface, in: Capsule())
                }
                .buttonStyle(.plain)

                Text(path)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                if let body = workbench.selectedNoteContent, !body.isEmpty {
                    SubtleIconButton(icon: .copy, label: "Copy note") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(body, forType: .string)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                if workbench.isLoadingNote {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Loading note…")
                            .font(BrianFont.ui(13))
                            .foregroundStyle(BrianTheme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 24)
                } else if let content = workbench.selectedNoteContent {
                    MarkdownText(text: content)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(BrianTheme.border, lineWidth: 1)
            )
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            BrianIcon(kind: .memory, size: 24, strokeWidth: 1.4)
                .foregroundStyle(BrianTheme.secondaryInk.opacity(0.6))
            Text(query.isEmpty ? "No memory notes yet" : "No matching notes")
                .font(BrianFont.ui(14, weight: .medium))
                .foregroundStyle(BrianTheme.ink)
            Text(query.isEmpty
                ? "Notes you add or Brian remembers will appear here."
                : "Try a different keyword or clear the search.")
                .font(BrianFont.ui(12.5))
                .foregroundStyle(BrianTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private func runSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            workbench.clearSearch()
            return
        }
        workbench.searchMemory(
            text: trimmed,
            executablePath: model.executablePath,
            workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
        )
    }
}

private struct MemoryNoteRow: View {
    let note: MemoryNoteSummary
    let onOpen: () -> Void
    @State private var hovering = false

    private var displayTitle: String {
        let base = note.name.isEmpty
            ? URL(fileURLWithPath: note.relativePath).deletingPathExtension().lastPathComponent
            : note.name
        return base.hasSuffix(".md") ? String(base.dropLast(3)) : base
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayTitle)
                        .font(BrianFont.ui(13.5, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(note.relativePath)
                            .font(BrianFont.ui(11.5))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .lineLimit(1)
                        ForEach(note.tags.prefix(3), id: \.self) { tag in
                            Text("#\(tag)")
                                .font(BrianFont.ui(10.5, weight: .medium))
                                .foregroundStyle(BrianTheme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(BrianTheme.accent.opacity(0.1), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 8)
                BrianIcon(kind: .arrowRight, size: 12, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.secondaryInk.opacity(hovering ? 0.9 : 0.4))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(hovering ? BrianTheme.hoverFill : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct RoutinesSection: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Scheduled reminders and recurring prompts run in the background daemon.")
                .font(.system(size: 13))
                .foregroundStyle(BrianTheme.secondaryInk)

            if workbench.routines.isEmpty {
                VStack(spacing: 8) {
                    BrianIcon(kind: .routines, size: 24, strokeWidth: 1.4)
                        .foregroundStyle(BrianTheme.secondaryInk.opacity(0.6))
                    Text("No routines scheduled")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Text("Create a routine to have Brian check in or run a prompt on a schedule.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(workbench.routines.enumerated()), id: \.element.id) { index, routine in
                        RoutineRow(
                            routine: routine,
                            onRun: { perform(.routinesRun(id: routine.id)) },
                            onTogglePause: {
                                perform(routine.enabled ? .routinesPause(id: routine.id) : .routinesResume(id: routine.id))
                            },
                            onRemove: { perform(.routinesRemove(id: routine.id)) }
                        )
                        if index < workbench.routines.count - 1 {
                            Rectangle().fill(BrianTheme.border).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func perform(_ command: BrianCliCommand) {
        workbench.perform(command, executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }
}

private struct RoutineRow: View {
    let routine: RoutineSummary
    let onRun: () -> Void
    let onTogglePause: () -> Void
    let onRemove: () -> Void
    @State private var showsMenu = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(routine.payload)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(routine.enabled ? BrianTheme.ink : BrianTheme.secondaryInk)
                    .lineLimit(2)
                Text("\(routine.type) · \(routine.when)\(routine.enabled ? "" : " · paused")")
                    .font(.system(size: 12))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }
            Spacer()
            BrianSecondaryButton(title: "Run", action: onRun)
            Button {
                showsMenu.toggle()
            } label: {
                BrianIcon(kind: .ellipsis, size: 15, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        showsMenu = false
                        onTogglePause()
                    } label: {
                        Text(routine.enabled ? "Pause" : "Resume")
                            .font(.system(size: 13))
                            .foregroundStyle(BrianTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().padding(.vertical, 2)

                    Button {
                        showsMenu = false
                        onRemove()
                    } label: {
                        Text("Remove")
                            .font(.system(size: 13))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(6)
                .frame(width: 130)
            }
        }
        .padding(.vertical, 14)
    }
}

private enum McpCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case productivity = "Productivity"
    case engineering = "Engineering"
    case dataAndSearch = "Data & Search"
    case designAndBusiness = "Design & Business"

    var id: String { rawValue }
}

private struct McpPreset: Identifiable {
    let id: String
    let name: String
    let tagline: String
    let url: String
    let monogram: String
    let category: McpCategory

    static let popular: [McpPreset] = [
        // Productivity & Communication
        McpPreset(id: "granola", name: "Granola", tagline: "Meeting notes & transcripts", url: "https://mcp.granola.ai/mcp", monogram: "Gr", category: .productivity),
        McpPreset(id: "notion", name: "Notion", tagline: "Pages, docs & databases", url: "https://mcp.notion.com/mcp", monogram: "N", category: .productivity),
        McpPreset(id: "linear", name: "Linear", tagline: "Issues, cycles & roadmaps", url: "https://mcp.linear.app/mcp", monogram: "Li", category: .productivity),
        McpPreset(id: "atlassian", name: "Atlassian", tagline: "Jira issues & Confluence docs", url: "https://mcp.atlassian.com/v1/mcp", monogram: "At", category: .productivity),
        McpPreset(id: "todoist", name: "Todoist", tagline: "Personal tasks & schedules", url: "https://ai.todoist.net/mcp", monogram: "Td", category: .productivity),
        McpPreset(id: "monday", name: "Monday", tagline: "Boards, items & workflows", url: "https://mcp.monday.com/mcp", monogram: "Mo", category: .productivity),
        McpPreset(id: "intercom", name: "Intercom", tagline: "Conversations & help center", url: "https://mcp.intercom.com/mcp", monogram: "Ic", category: .productivity),

        // Engineering & Infrastructure
        McpPreset(id: "github", name: "GitHub", tagline: "Repos, PRs & code search", url: "https://api.githubcopilot.com/mcp/", monogram: "GH", category: .engineering),
        McpPreset(id: "vercel", name: "Vercel", tagline: "Deployments, logs & projects", url: "https://mcp.vercel.com", monogram: "Vc", category: .engineering),
        McpPreset(id: "sentry", name: "Sentry", tagline: "Errors & performance traces", url: "https://mcp.sentry.dev/mcp", monogram: "Se", category: .engineering),
        McpPreset(id: "supabase", name: "Supabase", tagline: "Postgres, auth & edge functions", url: "https://mcp.supabase.com/mcp", monogram: "Sb", category: .engineering),
        McpPreset(id: "neon", name: "Neon", tagline: "Serverless Postgres & branches", url: "https://mcp.neon.tech/mcp", monogram: "Ne", category: .engineering),
        McpPreset(id: "posthog", name: "PostHog", tagline: "Analytics, flags & funnels", url: "https://mcp.posthog.com/mcp", monogram: "PH", category: .engineering),
        McpPreset(id: "cloudflare-docs", name: "Cloudflare Docs", tagline: "Workers, Pages & R2 docs", url: "https://docs.mcp.cloudflare.com/mcp", monogram: "CF", category: .engineering),

        // Data, Docs & AI Search
        McpPreset(id: "exa", name: "Exa", tagline: "Neural web & code search", url: "https://mcp.exa.ai/mcp", monogram: "Ex", category: .dataAndSearch),
        McpPreset(id: "context7", name: "Context7", tagline: "Live library & framework docs", url: "https://mcp.context7.com/mcp", monogram: "C7", category: .dataAndSearch),
        McpPreset(id: "deepwiki", name: "DeepWiki", tagline: "Architecture docs for GitHub repos", url: "https://mcp.deepwiki.com/mcp", monogram: "DW", category: .dataAndSearch),
        McpPreset(id: "huggingface", name: "Hugging Face", tagline: "Models, datasets & Spaces", url: "https://huggingface.co/mcp", monogram: "HF", category: .dataAndSearch),

        // Design & Business
        McpPreset(id: "figma", name: "Figma", tagline: "Design files & components", url: "https://mcp.figma.com/mcp", monogram: "Fg", category: .designAndBusiness),
        McpPreset(id: "canva", name: "Canva", tagline: "Decks, assets & brand designs", url: "https://mcp.canva.com/mcp", monogram: "Cv", category: .designAndBusiness),
        McpPreset(id: "webflow", name: "Webflow", tagline: "Sites, CMS & publishing", url: "https://mcp.webflow.com/mcp", monogram: "Wf", category: .designAndBusiness),
        McpPreset(id: "stripe", name: "Stripe", tagline: "Payments, customers & invoices", url: "https://mcp.stripe.com", monogram: "St", category: .designAndBusiness),
        McpPreset(id: "paypal", name: "PayPal", tagline: "Orders, invoices & payouts", url: "https://mcp.paypal.com/mcp", monogram: "PP", category: .designAndBusiness),
    ]
}

private struct McpSection: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    @State private var selectedCategory: McpCategory = .all
    @State private var searchQuery = ""

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    private var filteredPresets: [McpPreset] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return McpPreset.popular.filter { preset in
            let matchesCategory = selectedCategory == .all || preset.category == selectedCategory
            guard matchesCategory else { return false }
            if query.isEmpty { return true }
            return preset.name.lowercased().contains(query)
                || preset.tagline.lowercased().contains(query)
                || preset.category.rawValue.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let note = workbench.mcp.note, !note.isEmpty {
                Text(note)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }
            ForEach(workbench.mcp.errors, id: \.self) { error in
                Text(error)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.red)
            }

            if !workbench.mcp.servers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Connected")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    VStack(spacing: 0) {
                        ForEach(Array(workbench.mcp.servers.enumerated()), id: \.element.id) { index, server in
                            McpServerRow(
                                server: server,
                                disabled: workbench.busy,
                                onToggleEnabled: { enabled in
                                    perform(enabled ? .mcpEnable(name: server.name) : .mcpDisable(name: server.name))
                                },
                                onSignIn: { perform(.mcpLogin(name: server.name)) },
                                onSignOut: { perform(.mcpLogout(name: server.name)) },
                                onRemove: { perform(.mcpRemove(name: server.name)) }
                            )
                            if index < workbench.mcp.servers.count - 1 {
                                Rectangle().fill(BrianTheme.border).frame(height: 1)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    Text("Catalog (\(filteredPresets.count))")
                        .font(BrianFont.ui(11.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    Spacer()
                    BrianField(placeholder: "Search MCPs…", text: $searchQuery)
                        .frame(maxWidth: 200)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(McpCategory.allCases) { category in
                            let active = category == selectedCategory
                            Button {
                                withAnimation(.easeInOut(duration: 0.14)) {
                                    selectedCategory = category
                                }
                            } label: {
                                Text(category.rawValue)
                                    .font(BrianFont.ui(11.5, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? BrianTheme.ink : BrianTheme.secondaryInk)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        active ? BrianTheme.elevated : BrianTheme.surface,
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(active ? BrianTheme.ink.opacity(0.25) : BrianTheme.border, lineWidth: 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(filteredPresets) { preset in
                        let installed = isInstalled(preset)
                        HStack(spacing: 10) {
                            Text(preset.monogram)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(BrianTheme.ink)
                                .frame(width: 30, height: 30)
                                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                                )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(preset.name)
                                    .font(BrianFont.ui(13, weight: .semibold))
                                    .foregroundStyle(BrianTheme.ink)
                                Text(preset.tagline)
                                    .font(BrianFont.ui(11.5))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if installed {
                                Text("Added")
                                    .font(BrianFont.ui(11, weight: .medium))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(BrianTheme.surface, in: Capsule())
                            } else {
                                BrianSecondaryButton(title: "Connect", disabled: workbench.busy) {
                                    perform(.mcpAddURL(name: preset.id, url: preset.url))
                                }
                            }
                        }
                        .padding(11)
                        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(BrianTheme.border, lineWidth: 1)
                        )
                    }
                }
            }
        }
    }

    private func isInstalled(_ preset: McpPreset) -> Bool {
        workbench.mcp.servers.contains { $0.name.lowercased() == preset.id.lowercased() }
    }

    private func perform(_ command: BrianCliCommand) {
        workbench.perform(command, executablePath: model.executablePath, workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath))
    }
}

private struct McpServerRow: View {
    let server: McpServerSummary
    let disabled: Bool
    let onToggleEnabled: (Bool) -> Void
    let onSignIn: () -> Void
    let onSignOut: () -> Void
    let onRemove: () -> Void
    @State private var showsMenu = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(server.name)
                        .font(BrianFont.ui(13.5, weight: .semibold))
                        .foregroundStyle(server.enabled ? BrianTheme.ink : BrianTheme.secondaryInk)
                    Text(server.enabled ? server.state : "disabled")
                        .font(BrianFont.ui(11, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(BrianTheme.surface, in: Capsule())
                }
                Text(server.transport)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .lineLimit(1)
                if let error = server.error, !error.isEmpty {
                    Text(error)
                        .font(BrianFont.ui(12))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }
            Spacer()
            Toggle(
                "",
                isOn: Binding(
                    get: { server.enabled },
                    set: { onToggleEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(disabled)
            .help(server.enabled ? "Disable connector without disconnecting" : "Enable connector")
            BrianSecondaryButton(title: "Sign in", action: onSignIn)
            Button {
                showsMenu.toggle()
            } label: {
                BrianIcon(kind: .ellipsis, size: 15, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        showsMenu = false
                        onSignOut()
                    } label: {
                        Text("Sign out")
                            .font(.system(size: 13))
                            .foregroundStyle(BrianTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().padding(.vertical, 2)

                    Button {
                        showsMenu = false
                        onRemove()
                    } label: {
                        Text("Remove")
                            .font(.system(size: 13))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(6)
                .frame(width: 130)
            }
        }
        .padding(.vertical, 12)
    }
}

private struct AddMcpServerSheet: View {
    let onAdd: (BrianCliCommand) -> Void
    @Environment(\.dismiss) private var dismiss

    enum TransportMode: String, CaseIterable, Identifiable {
        case http = "HTTP URL"
        case command = "Command"
        var id: String { rawValue }
    }

    @State private var mode: TransportMode = .http
    @State private var name = ""
    @State private var endpoint = ""

    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Add MCP server")
                    .font(NewSpiritFont.font(size: 22))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
                BrianSegmentedControl(options: TransportMode.allCases, label: { $0.rawValue }, selection: $mode)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Name")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "e.g. linear, internal-docs", text: $name)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(mode == .http ? "Server URL" : "Command")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(
                    placeholder: mode == .http ? "https://mcp.example.com/mcp" : "npx -y @modelcontextprotocol/server",
                    text: $endpoint
                )
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(title: "Add server", disabled: !canSubmit) {
                    if mode == .http {
                        onAdd(.mcpAddURL(name: name, url: endpoint))
                    } else {
                        let tokens = endpoint.split(whereSeparator: \.isWhitespace).map(String.init)
                        onAdd(.mcpAddCommand(name: name, command: tokens))
                    }
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 440)
        .background(BrianTheme.canvas)
    }
}

private struct AddSkillSheet: View {
    let onSubmit: (BrianCliCommand) -> Void
    @Environment(\.dismiss) private var dismiss

    enum SkillMode: String, CaseIterable, Identifiable {
        case create = "Create"
        case install = "Install"
        var id: String { rawValue }
    }

    @State private var mode: SkillMode = .create
    @State private var name = ""
    @State private var description = ""
    @State private var source = ""

    private var canSubmit: Bool {
        mode == .create
            ? !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            : !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Add skill")
                    .font(NewSpiritFont.font(size: 22))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
                BrianSegmentedControl(options: SkillMode.allCases, label: { $0.rawValue }, selection: $mode)
            }

            if mode == .create {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    BrianField(placeholder: "e.g. release-notes", text: $name)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Description")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    BrianField(placeholder: "What this skill does", text: $description)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Path")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    BrianField(placeholder: "Path to SKILL.md or directory", text: $source)
                }
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(title: mode == .create ? "Create skill" : "Install skill", disabled: !canSubmit) {
                    if mode == .create {
                        onSubmit(.skillNew(name: name, description: description))
                    } else {
                        onSubmit(.skillAdd(source: source, force: false))
                    }
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 440)
        .background(BrianTheme.canvas)
    }
}

private struct AddMemoryNoteSheet: View {
    let onCreate: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var target = ""
    @State private var content = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New memory note")
                .font(NewSpiritFont.font(size: 22))
                .foregroundStyle(BrianTheme.ink)

            VStack(alignment: .leading, spacing: 6) {
                Text("Path")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "Folder/Name", text: $target)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Content")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "Write a note…", text: $content, axis: .vertical, lineLimit: 4...8)
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(
                    title: "Save note",
                    disabled: target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    onCreate(target, content)
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 440)
        .background(BrianTheme.canvas)
    }
}

private struct AddRoutineSheet: View {
    let onCreate: (String, String, String?, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var when = ""
    @State private var every = ""
    @State private var task = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New routine")
                .font(NewSpiritFont.font(size: 22))
                .foregroundStyle(BrianTheme.ink)

            VStack(alignment: .leading, spacing: 6) {
                Text("Reminder or prompt")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "What should Brian do or remind you about?", text: $text)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("When")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    BrianField(placeholder: "30m or tomorrow 9am", text: $when)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Repeat")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    BrianField(placeholder: "Optional (e.g. daily)", text: $every)
                }
            }

            Toggle("Run as an agent prompt", isOn: $task)
                .font(.system(size: 12.5))
                .foregroundStyle(BrianTheme.ink)

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(
                    title: "Create routine",
                    disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || when.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    onCreate(text, when, every.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : every, task)
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 440)
        .background(BrianTheme.canvas)
    }
}

private struct SignInSection: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench
    @StateObject private var authState = ConversationalSetupState()
    @State private var token = ""
    @State private var url = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sign in with an AI provider (OAuth device code, browser OAuth, or API key). Credentials are saved on your Brian host.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("Sign in with Grok") {
                    authState.startProviderSignIn("xai", method: "oauth", model: model)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button("Sign in with ChatGPT Codex") {
                    authState.startProviderSignIn("openai-codex", method: "oauth", model: model)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Other provider / API key") {
                    authState.startProviderSignIn(nil, model: model)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if authState.isStartingRemoteLogin {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Starting sign-in…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let err = authState.providerError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if authState.showingRemoteProviderPicker && !authState.remoteProviders.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(authState.remoteProviders) { provider in
                        HStack(spacing: 8) {
                            Text(provider.name)
                                .font(.caption.weight(.medium))
                            if provider.connected {
                                Text("connected")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if provider.methods.contains("oauth") {
                                Button("Sign in") {
                                    authState.startProviderSignIn(provider.id, method: "oauth", model: model)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                            if provider.methods.contains("api_key") {
                                Button("API key") {
                                    authState.startProviderSignIn(provider.id, method: "api_key", model: model)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }
                }
                .padding(8)
                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            }
            if let login = authState.activeRemoteLogin {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(login.events.enumerated()), id: \.offset) { _, event in
                        if event.type == "device_code", let code = event.userCode {
                            HStack(spacing: 8) {
                                Text(code)
                                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                                    .textSelection(.enabled)
                                Button("Copy") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(code, forType: .string)
                                }
                                .controlSize(.small)
                                if let uri = event.verificationUri, let openURL = URL(string: uri) {
                                    Button("Open browser") { NSWorkspace.shared.open(openURL) }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                }
                            }
                        } else if event.type == "auth_url", let raw = event.url, let openURL = URL(string: raw) {
                            Button("Open sign-in link") { NSWorkspace.shared.open(openURL) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        } else if let msg = event.message, !msg.isEmpty {
                            Text(msg).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let prompt = login.pendingPrompt {
                        Text(prompt.message).font(.caption.weight(.medium))
                        if prompt.type == "select", let options = prompt.options {
                            HStack(spacing: 6) {
                                ForEach(options) { option in
                                    Button(option.label) {
                                        authState.submitRemotePromptAnswer(option.id, model: model)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        } else {
                            HStack(spacing: 6) {
                                if prompt.type == "secret" {
                                    SecureField(prompt.placeholder ?? "Paste secret…", text: $authState.promptAnswerDraft)
                                        .textFieldStyle(.roundedBorder)
                                } else {
                                    TextField(prompt.placeholder ?? "Enter value…", text: $authState.promptAnswerDraft)
                                        .textFieldStyle(.roundedBorder)
                                }
                                Button("Submit") {
                                    let val = authState.promptAnswerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if !val.isEmpty { authState.submitRemotePromptAnswer(val, model: model) }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for sign-in…").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel") { authState.cancelRemoteLogin(model: model) }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            if workbench.providers.isEmpty {
                Text("No provider check yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(workbench.providers) { provider in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(provider.provider) · \(provider.status)")
                    if let reason = provider.reason, !reason.isEmpty {
                        Text(reason.replacingOccurrences(of: "_", with: " "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let authType = provider.authType, !authType.isEmpty {
                        Text(authType)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Divider()

            Text("Beeper accepts a token without a terminal.")
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField("Beeper access token", text: $token)
                .textFieldStyle(.roundedBorder)
            TextField("Beeper URL, optional", text: $url)
                .textFieldStyle(.roundedBorder)
            Button("Connect Beeper") {
                workbench.perform(
                    .connectBeeper(token: token, url: url.isEmpty ? nil : url),
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
                token = ""
            }
            .disabled(workbench.busy || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onDisappear {
            authState.stopPollingAuth()
            authState.stopRemoteLoginPolling()
        }
    }
}
#endif
