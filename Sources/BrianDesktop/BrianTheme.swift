#if os(macOS)
import AppKit
import SwiftUI

/// Brian Desktop visual design tokens: clean native macOS monochrome palette
/// pairing a frosted translucent sidebar with a crisp pure-white (or deep
/// neutral dark) canvas and Brian's own New Spirit + B-tile identity.
enum BrianTheme {
    /// Crisp charcoal primary accent (black in light mode, near-white in dark).
    static let accent = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1),
        dark: NSColor(srgbRed: 0.94, green: 0.94, blue: 0.95, alpha: 1)
    ))

    /// Foreground color placed on top of `accent` (white in light, charcoal in dark).
    static let onAccent = Color(nsColor: .dynamic(
        light: NSColor.white,
        dark: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1)
    ))

    /// Main chat canvas: pure white in light mode, deep neutral charcoal in dark.
    static let canvas = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1)
    ))

    /// Subtle neutral tint layered over `.ultraThinMaterial` for the frosted sidebar.
    static let sidebarTint = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 0.55),
        dark: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 0.65)
    ))

    /// Secondary neutral surface for cards and panels.
    static let surface = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.97, green: 0.97, blue: 0.975, alpha: 1),
        dark: NSColor(srgbRed: 0.14, green: 0.14, blue: 0.15, alpha: 1)
    ))

    /// Elevated composer card surface.
    static let elevated = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: NSColor(srgbRed: 0.15, green: 0.15, blue: 0.16, alpha: 1)
    ))

    /// User message pill fill.
    static let userBubble = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.945, green: 0.945, blue: 0.955, alpha: 1),
        dark: NSColor(srgbRed: 0.21, green: 0.21, blue: 0.225, alpha: 1)
    ))

    /// Code block background.
    static let codeBackground = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.965, green: 0.965, blue: 0.97, alpha: 1),
        dark: NSColor(srgbRed: 0.14, green: 0.14, blue: 0.15, alpha: 1)
    ))

    /// Quick Chat floating card neutral frost tint.
    static let quickChatTint = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.99, green: 0.99, blue: 0.995, alpha: 0.86),
        dark: NSColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 0.88)
    ))

    /// Primary ink.
    static let ink = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1),
        dark: NSColor(srgbRed: 0.94, green: 0.94, blue: 0.95, alpha: 1)
    ))

    /// Muted secondary ink.
    static let secondaryInk = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.44, green: 0.44, blue: 0.47, alpha: 1),
        dark: NSColor(srgbRed: 0.60, green: 0.60, blue: 0.63, alpha: 1)
    ))

    /// Subtle hairline border.
    static let border = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.09),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.10)
    ))

    /// Focused / elevated border.
    static let borderStrong = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.16),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.18)
    ))

    /// Hover / active pill fill.
    static let hoverFill = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.055),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    ))

    /// Selected sidebar item fill.
    static let selectedFill = Color(nsColor: .dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.085),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.12)
    ))
}

private extension NSColor {
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        }
    }
}

/// Brian's live blob companion mark (customizable shape & color via BrianBlobStore).
struct BrianMark: View {
    var size: CGFloat = 28
    var framed: Bool = false
    var state: BrianBlobState = .idle
    var animated: Bool = true

    @ObservedObject private var store = BrianBlobStore.shared

    var body: some View {
        if framed {
            let radius = size * 0.24
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(BrianTheme.surface)
                BrianBlobView(
                    shape: store.shape,
                    color: store.color,
                    size: size * 0.78,
                    state: state,
                    animated: animated
                )
            }
            .frame(width: size, height: size)
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(BrianTheme.border, lineWidth: 0.75)
            }
            .accessibilityHidden(true)
        } else {
            BrianBlobView(
                shape: store.shape,
                color: store.color,
                size: size,
                state: state,
                animated: animated
            )
            .accessibilityHidden(true)
        }
    }
}

private struct BrianGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let ox = rect.midX - s / 2
        let oy = rect.midY - s / 2
        var path = Path()

        // Left vertical pill spine
        let spine = CGRect(x: ox + 0.19 * s, y: oy + 0.15 * s, width: 0.175 * s, height: 0.70 * s)
        path.addRoundedRect(in: spine, cornerSize: CGSize(width: 0.0875 * s, height: 0.0875 * s))

        // Upper right D-lobe
        addDLobe(to: &path, x: ox + 0.425 * s, y: oy + 0.15 * s, w: 0.345 * s, h: 0.322 * s, leftR: 0.055 * s)

        // Lower right D-lobe (wider, optically grounded)
        addDLobe(to: &path, x: ox + 0.425 * s, y: oy + 0.528 * s, w: 0.405 * s, h: 0.322 * s, leftR: 0.055 * s)

        return path
    }

    private func addDLobe(to path: inout Path, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, leftR: CGFloat) {
        let r = h / 2.0
        path.move(to: CGPoint(x: x + leftR, y: y))
        path.addLine(to: CGPoint(x: x + w - r, y: y))
        path.addArc(center: CGPoint(x: x + w - r, y: y + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: x + leftR, y: y + h))
        path.addArc(center: CGPoint(x: x + leftR, y: y + h - leftR), radius: leftR, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: x, y: y + leftR))
        path.addArc(center: CGPoint(x: x + leftR, y: y + leftR), radius: leftR, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
    }
}

/// Clean native macOS Markdown renderer for assistant replies: supports
/// paragraphs, headings, bullet lists, inline markdown, and fenced code blocks
/// with a copy action.
struct MarkdownText: View {
    let text: String
    var fontSize: CGFloat = 14.5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .code(let language, let code):
                    CodeBlockView(language: language, code: code)
                case .heading(let level, let content):
                    inlineText(content)
                        .font(.system(size: level <= 2 ? fontSize + 3 : fontSize + 1.5, weight: .semibold))
                        .foregroundStyle(BrianTheme.ink)
                        .padding(.top, 4)
                case .bullet(let content):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(BrianTheme.secondaryInk)
                        inlineText(content)
                            .font(.system(size: fontSize))
                            .foregroundStyle(BrianTheme.ink)
                            .lineSpacing(4)
                    }
                    .padding(.leading, 4)
                case .paragraph(let content):
                    inlineText(content)
                        .font(.system(size: fontSize))
                        .foregroundStyle(BrianTheme.ink)
                        .lineSpacing(4.5)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inlineText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }

    private enum Block {
        case paragraph(String)
        case heading(Int, String)
        case bullet(String)
        case code(String, String)
    }

    private var blocks: [Block] {
        var result: [Block] = []
        let lines = text.components(separatedBy: "\n")
        var i = 0
        var paragraphBuffer: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                result.append(.paragraph(joined))
            }
            paragraphBuffer.removeAll()
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushParagraph()
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                result.append(.code(language, codeLines.joined(separator: "\n")))
                i += 1
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                i += 1
                continue
            }

            if trimmed.hasPrefix("### ") {
                flushParagraph()
                result.append(.heading(3, String(trimmed.dropFirst(4))))
                i += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                flushParagraph()
                result.append(.heading(2, String(trimmed.dropFirst(3))))
                i += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                flushParagraph()
                result.append(.heading(1, String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                result.append(.bullet(String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            paragraphBuffer.append(line)
            i += 1
        }
        flushParagraph()
        return result
    }
}

struct CodeBlockView: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        BrianIcon(kind: copied ? .check : .copy, size: 12, strokeWidth: 1.7)
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(BrianTheme.secondaryInk)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(BrianTheme.border.opacity(0.45))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(BrianTheme.ink)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(BrianTheme.codeBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }
}

/// Subtle hoverable icon button using Brian's bespoke geometric vector icon set.
struct SubtleIconButton: View {
    let icon: BrianIcon.Kind
    let label: String
    var active: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            BrianIcon(kind: icon, size: 15, strokeWidth: 1.65)
                .foregroundStyle(active ? BrianTheme.ink : BrianTheme.secondaryInk)
                .frame(width: 28, height: 28)
                .background(
                    active ? BrianTheme.selectedFill : (hovering ? BrianTheme.hoverFill : .clear),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .onHover { hovering = $0 }
    }
}

/// Custom flat monochrome text field (replaces default macOS `.roundedBorder`).
struct BrianField: View {
    let placeholder: String
    @Binding var text: String
    var axis: Axis = .horizontal
    var lineLimit: ClosedRange<Int>? = nil

    var body: some View {
        Group {
            if let lineLimit {
                TextField(placeholder, text: $text, axis: axis)
                    .lineLimit(lineLimit)
            } else {
                TextField(placeholder, text: $text, axis: axis)
            }
        }
        .textFieldStyle(.plain)
        .font(.system(size: 13))
        .foregroundStyle(BrianTheme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }
}

/// Custom monochrome solid primary button (replaces default macOS gray push button).
struct BrianPrimaryButton: View {
    let title: String
    var disabled: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(BrianTheme.onAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    disabled ? BrianTheme.accent.opacity(0.28) : (hovering ? BrianTheme.accent.opacity(0.86) : BrianTheme.accent),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
    }
}

/// Custom monochrome hairline secondary button.
struct BrianSecondaryButton: View {
    let title: String
    var icon: BrianIcon.Kind? = nil
    var disabled: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    BrianIcon(kind: icon, size: 12.5, strokeWidth: 1.7)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(disabled ? BrianTheme.secondaryInk.opacity(0.5) : BrianTheme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                hovering && !disabled ? BrianTheme.hoverFill : BrianTheme.elevated,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(BrianTheme.borderStrong, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
    }
}

/// Brian's UI typography (Avenir Next — clean geometric sans instead of default Apple SF).
enum BrianFont {
    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black:
            name = "AvenirNext-Bold"
        case .semibold:
            name = "AvenirNext-DemiBold"
        case .medium:
            name = "AvenirNext-Medium"
        default:
            name = "AvenirNext-Regular"
        }
        return .custom(name, size: size)
    }
}

/// Custom monochrome pill segmented switcher (replaces default blue macOS Picker).
struct BrianSegmentedControl<Option: Identifiable & Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let active = option == selection
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(BrianFont.ui(12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? BrianTheme.ink : BrianTheme.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background {
                            if active {
                                Capsule()
                                    .fill(BrianTheme.elevated)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                                    )
                                    .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(BrianTheme.surface, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
        )
    }
}

/// Structured surface card for form sections and empty states.
struct BrianCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(BrianTheme.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 1)
        )
    }
}
#endif
