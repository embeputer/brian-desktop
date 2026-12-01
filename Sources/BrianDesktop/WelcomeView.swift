#if os(macOS)
import AppKit
import CoreText
import SwiftUI

struct WelcomeView: View {
    let onContinue: () -> Void
    @ObservedObject private var blobStore = BrianBlobStore.shared
    @State private var appeared = false
    @State private var hoveringContinue = false

    var body: some View {
        ZStack {
            BrianTheme.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 40)

                VStack(spacing: 24) {
                    BrianBlobView(
                        shape: blobStore.shape,
                        color: blobStore.color,
                        size: 92,
                        state: .idle
                    )
                    .shadow(color: blobStore.color.fill.opacity(0.24), radius: 22, y: 10)
                    .scaleEffect(appeared ? 1 : 0.88)
                    .opacity(appeared ? 1 : 0)

                    VStack(spacing: 10) {
                        Text(blobStore.displayName)
                            .font(NewSpiritFont.font(size: 46))
                            .foregroundStyle(BrianTheme.ink)
                            .accessibilityAddTraits(.isHeader)

                        Text("Your personal agent for work, school, and life.")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                    }
                    .offset(y: appeared ? 0 : 10)
                    .opacity(appeared ? 1 : 0)

                    Button(action: onContinue) {
                        HStack(spacing: 8) {
                            Text("Continue")
                            BrianIcon(kind: .arrowRight, size: 15, strokeWidth: 1.9)
                                .offset(x: hoveringContinue ? 2 : 0)
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 12)
                        .background(
                            BrianTheme.accent.opacity(hoveringContinue ? 0.88 : 1),
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.16)) {
                            hoveringContinue = hovering
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Continue")
                    .padding(.top, 8)
                    .offset(y: appeared ? 0 : 12)
                    .opacity(appeared ? 1 : 0)
                }

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.light)
        .onAppear {
            NewSpiritFont.registerBundledFonts()
            withAnimation(.spring(response: 0.55, dampingFraction: 0.84)) {
                appeared = true
            }
        }
    }
}

enum NewSpiritFont {
    private static let candidates = ["New Spirit", "NewSpirit-Regular", "PP New Spirit", "PPNewSpirit-Regular"]
    private static var didRegister = false

    static func registerBundledFonts() {
        guard !didRegister else { return }
        didRegister = true
        for url in bundledFontURLs() {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func font(size: CGFloat) -> Font {
        registerBundledFonts()
        for name in candidates {
            if NSFont(name: name, size: size) != nil {
                return .custom(name, size: size)
            }
        }
        return .custom("AvenirNext-Medium", size: size)
    }

    private static func bundledFontURLs() -> [URL] {
        var directories: [URL] = []
        if let resources = Bundle.main.resourceURL {
            directories.append(resources)
            directories.append(resources.appendingPathComponent("Fonts"))
        }
        let besideExecutable = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("Fonts")
        directories.append(besideExecutable)
        return directories.flatMap(fontFiles(in:))
    }

    private static func fontFiles(in directory: URL) -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return [] }
        return items.filter { ["otf", "ttf", "otc", "ttc"].contains($0.pathExtension.lowercased()) }
    }
}
#endif
