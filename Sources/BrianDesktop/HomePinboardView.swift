#if os(macOS)
import BrianClient
import SwiftUI

struct HomePinboardView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject private var blobStore = BrianBlobStore.shared
    @ObservedObject var pinboard: HomePinboardStore
    @ObservedObject var goals: GoalsStore
    @ObservedObject var workbench: AgentWorkbench
    @Binding var selectedPin: HomePin?
    let onOpenGoals: () -> Void
    let onOpenRoutines: () -> Void

    @State private var showsNewPin = false
    @State private var showsDreamSheet = false

    private let columns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
    ]

    private var activeGoals: [BrianGoal] {
        goals.goals.filter { !$0.completed }
    }

    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: Date())
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting)
                        .font(NewSpiritFont.font(size: 26))
                        .foregroundStyle(BrianTheme.ink)
                    Text(dateLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }

                Spacer()

                BrianSecondaryButton(title: pinboard.isDreaming ? "Dreaming…" : "Dream", icon: .dream, disabled: pinboard.isDreaming) {
                    showsDreamSheet = true
                }

                BrianPrimaryButton(title: "New pin") {
                    showsNewPin = true
                }
            }
            .padding(.horizontal, 36)
            .padding(.top, 24)
            .padding(.bottom, 16)

            Rectangle()
                .fill(BrianTheme.border)
                .frame(height: 1)

            ScrollView {
                if let activePin = selectedPin {
                    pinDetail(activePin)
                        .frame(maxWidth: 740, alignment: .leading)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 22)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 22) {
                        dreamStrip

                        if pinboard.sortedPins.isEmpty && activeGoals.isEmpty && workbench.routines.isEmpty {
                            emptyBoard
                        } else {
                            masonryBoardGrid
                        }
                    }
                    .frame(maxWidth: 780, alignment: .leading)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(BrianTheme.canvas)
        .sheet(isPresented: $showsNewPin) {
            NewPinSheet { kind, title, body in
                pinboard.addPin(kind: kind, title: title, body: body)
            }
        }
        .sheet(isPresented: $showsDreamSheet) {
            DreamSheet(
                pinboard: pinboard,
                onDreamNow: {
                    showsDreamSheet = false
                    model.runDreamNow()
                },
                onToggleNightly: { enabled in
                    model.setNightlyDreamEnabled(enabled)
                },
                onScoutNow: {
                    showsDreamSheet = false
                    model.runScoutNow()
                },
                onToggleProactiveScouting: { enabled in
                    model.setProactiveScoutingEnabled(enabled)
                }
            )
        }
    }

    private enum BoardCardItem: Identifiable {
        case pin(HomePin)
        case goals
        case routines

        var id: String {
            switch self {
            case .pin(let pin): return "pin-\(pin.id.uuidString)"
            case .goals: return "goals-snapshot"
            case .routines: return "routines-snapshot"
            }
        }
    }

    private var boardCardColumns: ([BoardCardItem], [BoardCardItem]) {
        var items: [(BoardCardItem, Int)] = pinboard.sortedPins.map { pin in
            let weight = max(2, min(10, 2 + pin.body.count / 55))
            return (.pin(pin), weight)
        }
        if !activeGoals.isEmpty {
            items.append((.goals, 3 + min(4, activeGoals.count)))
        }
        if !workbench.routines.isEmpty {
            items.append((.routines, 2 + min(4, workbench.routines.count)))
        }

        var left: [BoardCardItem] = []
        var right: [BoardCardItem] = []
        var leftWeight = 0
        var rightWeight = 0
        for (item, weight) in items {
            if leftWeight <= rightWeight {
                left.append(item)
                leftWeight += weight
            } else {
                right.append(item)
                rightWeight += weight
            }
        }
        return (left, right)
    }

    private var masonryBoardGrid: some View {
        let (leftItems, rightItems) = boardCardColumns
        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(leftItems) { item in
                    boardCardView(item)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 14) {
                ForEach(rightItems) { item in
                    boardCardView(item)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func boardCardView(_ item: BoardCardItem) -> some View {
        switch item {
        case .pin(let pin):
            PinCard(
                pin: pin,
                onSelect: { selectedPin = pin },
                onTogglePinned: { pinboard.togglePinned(pin.id) },
                onRemove: {
                    if selectedPin?.id == pin.id { selectedPin = nil }
                    pinboard.removePin(pin.id)
                }
            )
        case .goals:
            GoalsSnapshotCard(
                goals: Array(activeGoals.prefix(4)),
                onToggleStep: { goalID, stepID in
                    goals.toggleStep(goalID: goalID, stepID: stepID)
                },
                onOpenGoals: onOpenGoals
            )
        case .routines:
            RoutinesSnapshotCard(
                routines: Array(workbench.routines.prefix(4)),
                onOpenRoutines: onOpenRoutines
            )
        }
    }

    private var dreamStrip: some View {
        HStack(spacing: 12) {
            BrianMark(size: 28, state: .dreaming, animated: pinboard.isDreaming)

            VStack(alignment: .leading, spacing: 1) {
                if pinboard.isDreaming {
                    Text("Dreaming — consolidating memory & drafting your briefing…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                } else if let last = pinboard.lastDream {
                    Text("Last dreamed \(relativeTime(last.date))")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Text(pinboard.nightlyDreamEnabled ? "Nightly consolidation on · \(pinboard.dreamTime)" : "Nightly consolidation off")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BrianTheme.secondaryInk)
                } else {
                    Text("Dreaming")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Text(pinboard.nightlyDreamEnabled ? "Scheduled nightly at \(pinboard.dreamTime) to distill memory & pin briefings" : "Distill recent conversations into memory and pin a crisp briefing")
                        .font(.system(size: 11.5))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
            }

            Spacer()

            if pinboard.isDreaming {
                ProgressView()
                    .controlSize(.small)
            } else {
                BrianSecondaryButton(title: "Dream now") {
                    model.runDreamNow()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }

    private var emptyBoard: some View {
        VStack(spacing: 10) {
            BrianIcon(kind: .home, size: 26, strokeWidth: 1.4)
                .foregroundStyle(BrianTheme.secondaryInk.opacity(0.6))
            Text("Your pinboard is clear")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(BrianTheme.ink)
            Text("\(blobStore.displayName) pins dream briefings, open follow-ups, and active priorities here.")
                .font(.system(size: 12.5))
                .foregroundStyle(BrianTheme.secondaryInk)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                BrianPrimaryButton(title: "Dream now") {
                    model.runDreamNow()
                }
                BrianSecondaryButton(title: "Add a pin", icon: .plus) {
                    showsNewPin = true
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private func pinDetail(_ pin: HomePin) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Button {
                    selectedPin = nil
                } label: {
                    HStack(spacing: 5) {
                        BrianIcon(kind: .arrowLeft, size: 12, strokeWidth: 1.7)
                        Text("Board")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(BrianTheme.secondaryInk)
                }
                .buttonStyle(.plain)

                Text("·")
                    .foregroundStyle(BrianTheme.borderStrong)

                Text(pin.kind.rawValue)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(BrianTheme.surface, in: Capsule())

                Spacer()

                BrianSecondaryButton(title: pin.pinned ? "Unpin" : "Pin") {
                    pinboard.togglePinned(pin.id)
                    if let updated = pinboard.pins.first(where: { $0.id == pin.id }) {
                        selectedPin = updated
                    }
                }

                BrianSecondaryButton(title: "Dismiss") {
                    selectedPin = nil
                    pinboard.removePin(pin.id)
                }
            }

            Text(pin.title)
                .font(NewSpiritFont.font(size: 24))
                .foregroundStyle(BrianTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            if !pin.body.isEmpty {
                MarkdownText(
                    text: pin.body,
                    fontSize: 14.5,
                    foregroundColor: BrianTheme.ink.opacity(0.88)
                )
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }

    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct PinCard: View {
    let pin: HomePin
    let onSelect: () -> Void
    let onTogglePinned: () -> Void
    let onRemove: () -> Void

    @State private var hovering = false
    @State private var showsMenu = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(pin.kind.rawValue)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(BrianTheme.surface, in: Capsule())

                if pin.pinned {
                    BrianIcon(kind: .pin, size: 11, strokeWidth: 1.6)
                        .foregroundStyle(BrianTheme.secondaryInk)
                }

                Spacer()

                Button {
                    showsMenu.toggle()
                } label: {
                    BrianIcon(kind: .ellipsis, size: 14, strokeWidth: 1.7)
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hovering || showsMenu ? 1 : 0.45)
                .popover(isPresented: $showsMenu, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Button {
                            showsMenu = false
                            onSelect()
                        } label: {
                            Text("Open & reply")
                                .font(.system(size: 13))
                                .foregroundStyle(BrianTheme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            showsMenu = false
                            onTogglePinned()
                        } label: {
                            Text(pin.pinned ? "Unpin" : "Pin to top")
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
                            Text("Dismiss")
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
                    .frame(width: 140)
                }
            }

            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(pin.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BrianTheme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if !pin.body.isEmpty {
                        MarkdownText(
                            text: pin.body,
                            fontSize: 12.5,
                            foregroundColor: BrianTheme.secondaryInk,
                            compact: true,
                            maxBlocks: 6,
                            selectable: false
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hovering ? BrianTheme.borderStrong : BrianTheme.border, lineWidth: 1)
        )
        .onHover { hovering = $0 }
    }
}

private struct GoalsSnapshotCard: View {
    let goals: [BrianGoal]
    let onToggleStep: (UUID, UUID) -> Void
    let onOpenGoals: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Active goals")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(BrianTheme.surface, in: Capsule())
                Spacer()
                Button("View all", action: onOpenGoals)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(goals) { goal in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(goal.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(BrianTheme.ink)
                            if !goal.steps.isEmpty {
                                Text("\(goal.completedStepCount)/\(goal.steps.count)")
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(BrianTheme.secondaryInk)
                            }
                        }
                        if let nextStep = goal.steps.first(where: { !$0.done }) {
                            Button {
                                onToggleStep(goal.id, nextStep.id)
                            } label: {
                                HStack(spacing: 7) {
                                    Circle()
                                        .strokeBorder(BrianTheme.borderStrong, lineWidth: 1.2)
                                        .frame(width: 13, height: 13)
                                    Text(nextStep.title)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(BrianTheme.secondaryInk)
                                        .lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }
}

private struct RoutinesSnapshotCard: View {
    let routines: [RoutineSummary]
    let onOpenRoutines: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Upcoming routines")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(BrianTheme.surface, in: Capsule())
                Spacer()
                Button("Manage", action: onOpenRoutines)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(routines) { routine in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(routine.payload)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(BrianTheme.ink)
                            .lineLimit(1)
                        Text(routine.when)
                            .font(.system(size: 11.5))
                            .foregroundStyle(BrianTheme.secondaryInk)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }
}

private struct NewPinSheet: View {
    let onCreate: (HomePin.Kind, String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: HomePin.Kind = .note
    @State private var title = ""
    @State private var bodyText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("New pin")
                    .font(NewSpiritFont.font(size: 22))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
                BrianSegmentedControl(
                    options: [HomePin.Kind.note, .followup, .nudge],
                    label: { $0.rawValue },
                    selection: $kind
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Title")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "What should stay on your board?", text: $title)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Details")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                BrianField(placeholder: "Notes, context, or open question (optional)", text: $bodyText, axis: .vertical, lineLimit: 3...6)
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Cancel") { dismiss() }
                BrianPrimaryButton(
                    title: "Add pin",
                    disabled: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    onCreate(kind, title, bodyText)
                    dismiss()
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 460)
        .background(BrianTheme.canvas)
    }
}

private struct DreamSheet: View {
    @ObservedObject var pinboard: HomePinboardStore
    let onDreamNow: () -> Void
    let onToggleNightly: (Bool) -> Void
    let onScoutNow: () -> Void
    let onToggleProactiveScouting: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                BrianMark(size: 28, state: .dreaming)
                Text("Dreaming & Scouting")
                    .font(NewSpiritFont.font(size: 22))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
            }

            Text("Each night, Brian reviews your recent conversations and active goals, distills durable facts into your memory vault, and pins a fresh briefing to Home.")
                .font(.system(size: 13))
                .foregroundStyle(BrianTheme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nightly dream routine")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Text("Runs daily at \(pinboard.dreamTime) via brian routines")
                        .font(.system(size: 12))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { pinboard.nightlyDreamEnabled },
                    set: { onToggleNightly($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            .padding(12)
            .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Proactive scouting")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Text("Scans memory & goals daily at 9:00 AM for concrete opportunities — stays quiet if nothing is worth interrupting")
                        .font(.system(size: 12))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { pinboard.proactiveScoutingEnabled },
                    set: { onToggleProactiveScouting($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
            .padding(12)
            .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if !pinboard.dreams.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recent dreams")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.secondaryInk)
                    ForEach(pinboard.dreams.prefix(3)) { entry in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(BrianTheme.secondaryInk)
                            Text(entry.summary)
                                .font(.system(size: 12.5))
                                .foregroundStyle(BrianTheme.ink)
                                .lineLimit(3)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(BrianTheme.border, lineWidth: 1)
                        )
                    }
                }
            }

            HStack {
                Spacer()
                BrianSecondaryButton(title: "Done") { dismiss() }
                BrianSecondaryButton(title: pinboard.isScouting ? "Scouting…" : "Scout now", disabled: pinboard.isScouting || pinboard.isDreaming, action: onScoutNow)
                BrianPrimaryButton(title: "Dream now", disabled: pinboard.isDreaming || pinboard.isScouting, action: onDreamNow)
            }
        }
        .padding(22)
        .frame(width: 440)
        .background(BrianTheme.canvas)
    }
}
#endif
