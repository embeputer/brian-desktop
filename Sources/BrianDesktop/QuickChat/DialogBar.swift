#if os(macOS)
import BrianClient
import SwiftUI

/// Permission prompts and choices Brian is waiting on. Shown in the main
/// window and in the quick chat so a prompt is never left without a way to answer.
struct DialogBar: View {
    let dialogs: [PendingDialog]
    let answer: (PendingDialog, Bool?, String?) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(dialogs) { dialog in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "hand.raised.fill")
                            .foregroundStyle(BrianTheme.accent)
                        Text(dialog.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(BrianTheme.ink)
                            .lineLimit(2)
                    }
                    if !dialog.message.isEmpty {
                        Text(dialog.message)
                            .font(.callout)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .lineLimit(4)
                    }
                    HStack(spacing: 8) {
                        switch dialog.kind {
                        case .confirm:
                            Button("Allow") { answer(dialog, true, nil) }
                                .buttonStyle(.borderedProminent)
                                .tint(BrianTheme.accent)
                                .keyboardShortcut(.defaultAction)
                            Button("Reject") { answer(dialog, false, nil) }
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
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(BrianTheme.borderStrong, lineWidth: 1)
                )
            }
        }
    }
}
#endif
