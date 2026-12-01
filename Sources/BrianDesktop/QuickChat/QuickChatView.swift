#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

/// Brian Desktop's floating Quick Chat panel: compact neutral frosted card
/// with Brian's own mark, synced transcript, permission prompts, animated
/// Working card, screenshot chip, slash suggestions, and voice input.
struct QuickChatView: View {
    @ObservedObject var controller: QuickChatController
    @ObservedObject var model: DesktopModel
    @ObservedObject private var blobStore = BrianBlobStore.shared
    @FocusState private var focused: Bool

    private var isRemote: Bool { model.settings?.mode == .remote }
    private var isStreaming: Bool { model.snapshot.phase == .streaming }
    private var isWorking: Bool { isStreaming || controller.voice.isListening }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            card
        }
        .frame(width: 680, height: 540, alignment: .bottom)
        .onAppear { focused = true }
    }

    private var card: some View {
        VStack(spacing: 0) {
            header
            if model.launchStep == .ready {
                readyContent
            } else {
                setupNotice
            }
        }
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(BrianTheme.quickChatTint)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(BrianTheme.borderStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.20), radius: 20, y: 8)
        .padding(.horizontal, 54)
        .padding(.top, 44)
        .padding(.bottom, 52)
    }

    @ViewBuilder
    private var readyContent: some View {
        if !latestExchange.isEmpty {
            transcript
        }
        dialogs
        chips
        slashList
        bottomDock
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .animation(.easeInOut(duration: 0.18), value: isWorking)
            .onChange(of: isWorking) { _, working in
                if !working { focused = true }
            }
    }

    @ViewBuilder
    private var dialogs: some View {
        if !model.snapshot.pendingDialogs.isEmpty {
            DialogBar(dialogs: model.snapshot.pendingDialogs) { dialog, confirmed, value in
                controller.answer(dialog, confirmed: confirmed, value: value)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private var bottomDock: some View {
        Group {
            if isWorking {
                let listening = controller.voice.isListening
                WorkingDockContent(
                    accent: BrianTheme.accent,
                    label: listening ? "Listening" : "Working",
                    detail: listening ? controller.voice.transcript : model.snapshot.statusLine,
                    listeningLevel: listening ? Double(controller.voice.level) : nil,
                    startedAt: controller.workStartedAt,
                    onStop: listening ? { controller.toggleMic() } : { controller.stopWork() }
                )
                .transition(.opacity)
            } else {
                composer
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 50)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            BrianMark(
                size: 20,
                state: controller.voice.isListening ? .listening : (isStreaming ? .thinking : .idle)
            )
            Text(blobStore.displayName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(BrianTheme.ink)
            if !shortModelLabel.isEmpty {
                Text(shortModelLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(BrianTheme.hoverFill, in: Capsule())
                    .lineLimit(1)
            }
            Spacer()
            if controller.needsAccessibility {
                Button {
                    QuickChatHotkeys.requestAccessibility()
                } label: {
                    HStack(spacing: 4) {
                        BrianIcon(kind: .info, size: 11.5, strokeWidth: 1.7)
                        Text("Enable shortcuts")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(BrianTheme.secondaryInk)
                .help("Double-tap ⌘ and hold Fn need Accessibility access.")
            }
            SubtleIconButton(icon: .expand, label: "Open Brian") {
                controller.hidePanel()
                controller.openMainWindow()
            }
            SubtleIconButton(icon: .close, label: "Close Quick chat") {
                controller.hidePanel()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var setupNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Finish setting up Brian in the main window first.")
                .font(.system(size: 13.5))
                .foregroundStyle(BrianTheme.secondaryInk)
            Button("Open Brian") {
                controller.hidePanel()
                controller.openMainWindow()
            }
            .buttonStyle(.borderedProminent)
            .tint(BrianTheme.accent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    // MARK: - Transcript

    private var latestExchange: [ChatMessage] {
        let all = model.snapshot.messages
        guard let start = all.lastIndex(where: { $0.role == .user }) else { return Array(all.suffix(2)) }
        return Array(all[start...])
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(latestExchange) { message in
                        row(message).id(message.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .frame(maxHeight: 260)
            .onChange(of: scrollToken) { _, _ in
                guard let id = latestExchange.last?.id else { return }
                proxy.scrollTo(id, anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private func row(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.system(size: 13.5))
                    .foregroundStyle(BrianTheme.ink)
                    .lineLimit(4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(BrianTheme.userBubble, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        case .assistant:
            if !message.text.isEmpty {
                MarkdownText(
                    text: message.isComplete ? message.text : message.text + "▍",
                    fontSize: 14
                )
            }
        case .status:
            Text(message.text)
                .font(.system(size: 12))
                .foregroundStyle(BrianTheme.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var scrollToken: String {
        latestExchange.map { "\($0.id.uuidString):\($0.text.count)" }.joined(separator: "|")
    }

    // MARK: - Chips & Notice

    @ViewBuilder
    private var chips: some View {
        let showShot = !isRemote && (controller.screenshot != nil || controller.isCapturing)
        if showShot || controller.notice != nil {
            HStack(spacing: 8) {
                if showShot {
                    screenshotChip
                }
                if let notice = controller.notice {
                    HStack(spacing: 5) {
                        BrianIcon(kind: .info, size: 12, strokeWidth: 1.65)
                        Text(notice)
                            .font(.system(size: 11.5))
                            .lineLimit(1)
                    }
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(BrianTheme.hoverFill, in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private var screenshotChip: some View {
        HStack(spacing: 6) {
            if let shot = controller.screenshot, let image = NSImage(data: shot.data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 38, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text("Screenshot")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(BrianTheme.ink)
                Button {
                    controller.removeScreenshot()
                } label: {
                    BrianIcon(kind: .close, size: 11, strokeWidth: 1.9)
                }
                .buttonStyle(.plain)
                .foregroundStyle(BrianTheme.secondaryInk)
                .accessibilityLabel("Remove screenshot")
            } else {
                ProgressView().controlSize(.mini)
                Text("Capturing screen…")
                    .font(.system(size: 11.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(BrianTheme.userBubble, in: Capsule())
    }

    // MARK: - Slash Suggestions & Composer

    private var slashMatches: [SlashCommand] {
        guard !isRemote else { return [] }
        return SlashSuggestions.matches(for: controller.draft, in: model.snapshot.commands)
    }

    @ViewBuilder
    private var slashList: some View {
        let matches = slashMatches
        if !matches.isEmpty {
            VStack(spacing: 2) {
                ForEach(matches) { command in
                    QuickSlashRow(command: command) {
                        controller.draft = "/\(command.name) "
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Ask \(blobStore.displayName) anything…", text: $controller.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 14.5))
                .foregroundStyle(BrianTheme.ink)
                .focused($focused)
                .onSubmit { controller.submit() }

            if controller.voiceEnabled {
                Button {
                    controller.toggleMic()
                } label: {
                    BrianIcon(kind: .mic, size: 14.5, strokeWidth: 1.7)
                        .foregroundStyle(controller.voice.isListening ? BrianTheme.ink : BrianTheme.secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(
                            controller.voice.isListening ? BrianTheme.selectedFill : .clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .help("Talk to Brian (or hold Fn)")
                .accessibilityLabel("Voice input")
            }

            Button {
                controller.submit()
            } label: {
                BrianIcon(kind: .arrowUp, size: 14, strokeWidth: 2.0)
                    .foregroundStyle(BrianTheme.onAccent)
                    .frame(width: 28, height: 28)
                    .background(
                        controller.canSubmit ? BrianTheme.accent : BrianTheme.accent.opacity(0.26),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!controller.canSubmit)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var shortModelLabel: String {
        guard let raw = model.snapshot.modelLabel, !raw.isEmpty else { return "" }
        if let slash = raw.lastIndex(of: "/") {
            return String(raw[raw.index(after: slash)...]).trimmingCharacters(in: .whitespaces)
        }
        return raw
    }
}

private struct QuickSlashRow: View {
    let command: SlashCommand
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("/\(command.name)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(BrianTheme.ink)
                if !command.detail.isEmpty {
                    Text(command.detail)
                        .font(.system(size: 12))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(hovering ? BrianTheme.hoverFill : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// The working state inside the floating dock pill: monochrome label,
/// breathing dot grid, elapsed time, and stop button; while listening the grid
/// follows the mic level.
private struct WorkingDockContent: View {
    let accent: Color
    let label: String
    let detail: String
    let listeningLevel: Double?
    let startedAt: Date?
    let onStop: (() -> Void)?

    @State private var appeared = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
            let t = context.date.timeIntervalSince(appeared)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(accent)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 11.5))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 8)
                DotGrid(color: accent, t: t, level: listeningLevel)
                if let startedAt, listeningLevel == nil {
                    Text(elapsed(context.date.timeIntervalSince(startedAt)))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                if let onStop {
                    Button(action: onStop) {
                        BrianIcon(kind: .stop, size: 13, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.onAccent)
                            .frame(width: 28, height: 28)
                            .background(accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func elapsed(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s < 60 ? "\(s)s" : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 4×7 dots. Idle work pulses left to right; listening lights each column by mic level.
private struct DotGrid: View {
    let color: Color
    let t: Double
    let level: Double?
    private let columns = 7
    private let rows = 4

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<columns, id: \.self) { column in
                VStack(spacing: 4) {
                    ForEach(0..<rows, id: \.self) { row in
                        Circle()
                            .fill(color.opacity(opacity(column: column, row: row)))
                            .frame(width: 4, height: 4)
                    }
                }
            }
        }
    }

    private func opacity(column: Int, row: Int) -> Double {
        if let level {
            let shape = 0.55 + 0.45 * sin(t * 4 + Double(column) * 0.8)
            let lit = level * shape * Double(rows) - Double(rows - 1 - row)
            return 0.18 + 0.82 * min(max(lit, 0), 1)
        }
        let wave = sin(t * 3.2 - Double(column) * 0.9 + Double(row) * 0.35)
        return 0.25 + 0.55 * max(0, wave)
    }
}
#endif
