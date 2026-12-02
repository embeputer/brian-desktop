#if os(macOS)
import AppKit
import BrianClient
import SwiftUI

/// Permission prompts and choices Brian is waiting on (including Brian Auto-Approve
/// evaluations). Shown in the main window, sub-pages, and quick chat so a prompt is
/// never left without a way to answer.
struct DialogBar: View {
    let dialogs: [PendingDialog]
    let answer: (PendingDialog, Bool?, String?) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(dialogs) { dialog in
                dialogCard(dialog)
            }
        }
        .onAppear {
            if !dialogs.isEmpty {
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
        .onChange(of: dialogs.map(\.id)) { oldIDs, newIDs in
            let added = Set(newIDs).subtracting(oldIDs)
            if !added.isEmpty {
                NSApp.requestUserAttention(.informationalRequest)
            }
        }
    }

    private func dialogCard(_ dialog: PendingDialog) -> some View {
        let isAutoApprove = dialog.title.hasPrefix("Brian Auto-Approve")
        let isHighRisk = dialog.title.localizedCaseInsensitiveContains("High risk")
        let parts = splitReasonAndPreview(dialog.message)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: isAutoApprove ? "checkmark.shield.fill" : "hand.raised.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isHighRisk ? Color.red : BrianTheme.accent)
                Text(dialog.title)
                    .font(BrianFont.ui(13, weight: .semibold))
                    .foregroundStyle(BrianTheme.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }

            if !parts.reason.isEmpty {
                Text(parts.reason)
                    .font(BrianFont.ui(12.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let preview = parts.preview, !preview.isEmpty {
                ScrollView {
                    Text(preview)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(BrianTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(8)
                }
                .frame(maxHeight: 110)
                .background(BrianTheme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(BrianTheme.border, lineWidth: 1)
                )
            }

            HStack(spacing: 8) {
                switch dialog.kind {
                case .confirm:
                    Button("Allow") { answer(dialog, true, nil) }
                        .buttonStyle(.borderedProminent)
                        .tint(isHighRisk ? Color.red : BrianTheme.accent)
                        .keyboardShortcut(.defaultAction)
                    Button("Deny") { answer(dialog, false, nil) }
                        .buttonStyle(.bordered)
                case .select(let options):
                    ForEach(options, id: \.self) { option in
                        Button(option) { answer(dialog, nil, option) }
                    }
                    Button("Cancel") { answer(dialog, nil, nil) }
                }
                Spacer(minLength: 0)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isHighRisk ? Color.red.opacity(0.45) : BrianTheme.borderStrong, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
    }

    private func splitReasonAndPreview(_ message: String) -> (reason: String, preview: String?) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = trimmed.range(of: "\n\n") else {
            return (trimmed, nil)
        }
        let reason = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (reason, preview.isEmpty ? nil : preview)
    }
}
#endif
