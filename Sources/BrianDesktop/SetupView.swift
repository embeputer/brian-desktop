#if os(macOS)
import SwiftUI

struct SetupView: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject private var blobStore = BrianBlobStore.shared
    @State private var showsRemoteForm = false

    var body: some View {
        ZStack {
            BrianTheme.canvas
                .ignoresSafeArea()

            if showsRemoteForm {
                remoteForm
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .trailing).combined(with: .opacity)
                    ))
            } else {
                choice
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: showsRemoteForm)
        .preferredColorScheme(.light)
    }

    private var choice: some View {
        VStack(spacing: 28) {
            VStack(spacing: 12) {
                BrianBlobView(shape: blobStore.shape, color: blobStore.color, size: 48, state: model.isBusy ? .thinking : .idle)
                Text("How would you like to run \(blobStore.displayName)?")
                    .font(NewSpiritFont.font(size: 30))
                    .foregroundStyle(BrianTheme.ink)
                    .multilineTextAlignment(.center)
                Text("You can switch between local and remote anytime.")
                    .font(.system(size: 14))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }

            HStack(alignment: .top, spacing: 14) {
                StartChoiceCard(
                    title: "Run locally",
                    message: "Runs on this Mac. Fast and private, pauses while your computer sleeps."
                ) {
                    model.startLocal()
                } icon: {
                    BrianIcon(kind: .laptop, size: 20, strokeWidth: 1.6)
                }
                .disabled(model.isBusy)

                StartChoiceCard(
                    title: "Connect to a server",
                    message: "Connect to a remote Linux or Mac server running brian serve so it stays always on."
                ) {
                    model.setupError = nil
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                        showsRemoteForm = true
                    }
                } icon: {
                    BrianIcon(kind: .server, size: 20, strokeWidth: 1.6)
                }
                .disabled(model.isBusy)
            }

            if model.isBusy {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Setting up brian…")
                        .font(.system(size: 13))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                .transition(.opacity)
            }

            status
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var remoteForm: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("Connect to a server")
                    .font(NewSpiritFont.font(size: 30))
                    .foregroundStyle(BrianTheme.ink)
                Text("Point Brian Desktop at a machine running brian serve.")
                    .font(.system(size: 14))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }

            VStack(alignment: .leading, spacing: 12) {
                BrianField(placeholder: "192.168.1.20:7333 or host.ts.net:7333", text: $model.remoteAddress)
                SecureField("Access token", text: $model.remoteToken)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(BrianTheme.border, lineWidth: 1)
                    )
                Text("Find the bearer token in ~/.brian/agent/serve.json on your server. Works directly over LAN/Tailscale or an HTTPS URL.")
                    .font(.system(size: 12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    BrianPrimaryButton(title: model.isBusy ? "Connecting…" : "Connect", disabled: model.isBusy) {
                        model.startRemote()
                    }
                    if model.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .padding(.top, 2)
            }
            .padding(20)
            .frame(width: 380)
            .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(BrianTheme.border, lineWidth: 1)
            )

            Button {
                model.setupError = nil
                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                    showsRemoteForm = false
                }
            } label: {
                HStack(spacing: 5) {
                    BrianIcon(kind: .arrowLeft, size: 13, strokeWidth: 1.7)
                    Text("Back")
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(BrianTheme.secondaryInk)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            status
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var status: some View {
        VStack(spacing: 8) {
            if let setupError = model.setupError, !setupError.isEmpty {
                Text(setupError)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
            if model.canCancelSetup {
                Button("Cancel") { model.cancelSetup() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }
        }
    }
}

private struct StartChoiceCard<Icon: View>: View {
    let title: String
    let message: String
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                icon()
                    .foregroundStyle(BrianTheme.ink)
                    .frame(width: 36, height: 36)
                    .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(BrianTheme.border, lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(BrianTheme.ink)
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
            .frame(width: 248, alignment: .topLeading)
            .frame(minHeight: 152, alignment: .topLeading)
            .background(
                hovering ? BrianTheme.elevated : BrianTheme.surface,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(hovering ? BrianTheme.ink.opacity(0.22) : BrianTheme.border, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(hovering ? 0.06 : 0.02), radius: hovering ? 12 : 4, y: hovering ? 4 : 1)
            .scaleEffect(hovering ? 1.01 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { over in
            withAnimation(.easeOut(duration: 0.16)) {
                hovering = over
            }
        }
    }
}
#endif
