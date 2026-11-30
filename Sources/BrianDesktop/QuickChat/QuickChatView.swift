#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

/// The quick chat card: a compact transcript of the latest exchange, Brian's
/// permission prompts, a working card while a reply runs, attachment chips,
/// and a one-line composer with slash-command suggestions and a mic button.
struct QuickChatView: View {
    @ObservedObject var controller: QuickChatController
    @ObservedObject var model: DesktopModel
    @FocusState private var focused: Bool

    private let accent = Color(red: 0.77, green: 0.33, blue: 0.16)

    private var isRemote: Bool { model.settings?.mode == .remote }
    private var isStreaming: Bool { model.snapshot.phase == .streaming }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            card
        }
        .frame(width: 620, height: 460, alignment: .bottom)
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
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.regularMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.3), radius: 22, y: 8)
        .padding(24)
    }

    @ViewBuilder
    private var readyContent: some View {
        if !latestExchange.isEmpty { transcript }
        dialogs
        working
        chips
        slashList
        composer
    }

    @ViewBuilder
    private var dialogs: some View {
        if !model.snapshot.pendingDialogs.isEmpty {
            DialogBar(dialogs: model.snapshot.pendingDialogs) { dialog, confirmed, value in
                controller.answer(dialog, confirmed: confirmed, value: value)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var working: some View {
        if isStreaming || controller.voice.isListening {
            let listening = controller.voice.isListening
            WorkingCard(
                accent: accent,
                label: listening ? "Listening" : "Working",
                detail: listening ? controller.voice.transcript : model.snapshot.statusLine,
                listeningLevel: listening ? Double(controller.voice.level) : nil,
                startedAt: controller.workStartedAt,
                onStop: listening ? nil : { controller.stopWork() }
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
                .accessibilityLabel(model.snapshot.statusLine)
            Text("Brian")
                .font(.system(size: 13, weight: .semibold))
            if let label = model.snapshot.modelLabel {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if controller.needsAccessibility {
                Button {
                    QuickChatHotkeys.requestAccessibility()
                } label: {
                    Label("Enable shortcuts", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .help("Double-tap ⌘ and hold Fn need Accessibility access.")
            }
            Button {
                controller.hidePanel()
                controller.openMainWindow()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open the full Brian window")
            .accessibilityLabel("Open Brian")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var setupNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Finish setting up Brian in the main window first.")
                .font(.callout)
            Button("Open Brian") {
                controller.hidePanel()
                controller.openMainWindow()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }

    // MARK: transcript

    /// The most recent user message and everything after it.
    private var latestExchange: [ChatMessage] {
        let all = model.snapshot.messages
        guard let start = all.lastIndex(where: { $0.role == .user }) else { return Array(all.suffix(2)) }
        return Array(all[start...])
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(latestExchange) { message in
                        row(message).id(message.id)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
            .frame(maxHeight: 250)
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
            Text(message.text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .assistant:
            Text(message.isComplete || message.text.isEmpty ? message.text : message.text + "▍")
                .font(.system(size: 14))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .status:
            Text(message.text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var scrollToken: String {
        latestExchange.map { "\($0.id.uuidString):\($0.text.count)" }.joined(separator: "|")
    }

    // MARK: chips

    @ViewBuilder
    private var chips: some View {
        let showShot = !isRemote && (controller.screenshot != nil || controller.isCapturing)
        if showShot || controller.notice != nil {
            HStack(spacing: 8) {
                if showShot {
                    screenshotChip
                }
                if let notice = controller.notice {
                    Text(notice)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }

    private var screenshotChip: some View {
        HStack(spacing: 6) {
            if let shot = controller.screenshot, let image = NSImage(data: shot.data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 40, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text("Screenshot")
                    .font(.system(size: 11, weight: .medium))
                Button {
                    controller.removeScreenshot()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Remove screenshot")
            } else {
                ProgressView().controlSize(.mini)
                Text("Capturing screen…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.07), in: Capsule())
    }

    // MARK: composer

    private var slashMatches: [SlashCommand] {
        guard !isRemote else { return [] }
        return SlashSuggestions.matches(for: controller.draft, in: model.snapshot.commands)
    }

    @ViewBuilder
    private var slashList: some View {
        let matches = slashMatches
        if !matches.isEmpty {
            VStack(spacing: 0) {
                ForEach(matches) { command in
                    Button {
                        controller.draft = "/\(command.name) "
                    } label: {
                        HStack(spacing: 8) {
                            Text("/\(command.name)")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                            if !command.detail.isEmpty {
                                Text(command.detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Ask Brian", text: $controller.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($focused)
                .onSubmit { controller.submit() }
            if controller.voiceEnabled {
                Button {
                    controller.toggleMic()
                } label: {
                    Image(systemName: controller.voice.isListening ? "mic.fill" : "mic")
                        .font(.system(size: 15))
                        .foregroundStyle(controller.voice.isListening ? accent : .secondary)
                }
                .buttonStyle(.plain)
                .help("Talk to Brian (or hold Fn)")
                .accessibilityLabel("Voice input")
            }
            Button {
                controller.submit()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 22))
            }
            .buttonStyle(.plain)
            .foregroundStyle(controller.canSubmit ? Color.accentColor : Color.secondary.opacity(0.4))
            .disabled(!controller.canSubmit)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var statusColor: Color {
        switch model.snapshot.phase {
        case .ready: return .green
        case .launching, .streaming: return .orange
        case .failed, .exited: return .red
        case .idle: return .secondary
        }
    }
}

/// The working card from function: an accent label, a breathing dot grid,
/// elapsed time and a stop button; while listening the grid follows the mic.
private struct WorkingCard: View {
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
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(accent)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 8)
                DotGrid(color: accent, t: t, level: listeningLevel)
                if let startedAt, listeningLevel == nil {
                    Text(elapsed(context.date.timeIntervalSince(startedAt)))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if let onStop {
                    Button(action: onStop) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                            .frame(width: 4.5, height: 4.5)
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
