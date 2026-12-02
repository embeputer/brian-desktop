#if os(macOS)
import AppKit
import BrianClient
import SwiftUI
import UniformTypeIdentifiers

struct ComposerAttachment: Identifiable, Equatable {
    enum Payload: Equatable {
        case image(PromptImage, thumbnailData: Data)
        case text(String, byteCount: Int)
    }

    let id: UUID
    let fileName: String
    let payload: Payload

    init(id: UUID = UUID(), fileName: String, payload: Payload) {
        self.id = id
        self.fileName = fileName
        self.payload = payload
    }

    var isImage: Bool {
        if case .image = payload { return true }
        return false
    }

    var promptImage: PromptImage? {
        if case .image(let image, _) = payload { return image }
        return nil
    }

    var formattedContextBlock: String? {
        guard case .text(let content, _) = payload else { return nil }
        return "<attached_file name=\"\(fileName)\">\n\(content)\n</attached_file>"
    }

    var badgeText: String {
        switch payload {
        case .image:
            return "IMG"
        case .text(_, let byteCount):
            let ext = URL(fileURLWithPath: fileName).pathExtension.uppercased()
            if !ext.isEmpty && ext.count <= 5 {
                return ext
            }
            if byteCount >= 1024 {
                return "\(byteCount / 1024)KB"
            }
            return "TXT"
        }
    }
}

enum ComposerAttachmentLoader {
    private static let maxImageBytes = 8 * 1024 * 1024
    private static let maxTextBytes = 128 * 1024

    @MainActor
    static func pickFiles() -> (attachments: [ComposerAttachment], error: String?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        panel.message = "Choose images or text/code files to attach to your message."
        panel.allowedContentTypes = [
            .image,
            .plainText,
            .sourceCode,
            .json,
            .yaml,
            .commaSeparatedText,
            .html,
            .xml,
            .data,
        ]
        guard panel.runModal() == .OK else { return ([], nil) }

        var loaded: [ComposerAttachment] = []
        var skipped: [String] = []

        for url in panel.urls {
            if let attachment = load(url: url) {
                loaded.append(attachment)
            } else {
                skipped.append(url.lastPathComponent)
            }
        }

        let errorMessage: String? = skipped.isEmpty
            ? nil
            : "Could not attach \(skipped.joined(separator: ", ")) (unsupported binary or over size limit)."
        return (loaded, errorMessage)
    }

    static func load(url: URL) -> ComposerAttachment? {
        let fileName = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let isConvertibleImage = ["heic", "heif", "tiff", "tif", "bmp"].contains(ext)
        let isDirectImage = imageMimeType(forExtension: ext) != nil
        let sizeLimit = isConvertibleImage ? (32 * 1024 * 1024) : (isDirectImage ? maxImageBytes : maxTextBytes)
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let fileSize = values.fileSize,
           fileSize > sizeLimit
        {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else { return nil }

        if let mimeType = imageMimeType(forExtension: ext) {
            guard data.count <= maxImageBytes else { return nil }
            let image = PromptImage(data: data, mimeType: mimeType)
            return ComposerAttachment(fileName: fileName, payload: .image(image, thumbnailData: data))
        }

        if let nsImage = NSImage(data: data),
           ["heic", "heif", "tiff", "tif", "bmp"].contains(ext),
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]),
           png.count <= maxImageBytes
        {
            let image = PromptImage(data: png, mimeType: "image/png")
            return ComposerAttachment(fileName: fileName, payload: .image(image, thumbnailData: png))
        }

        guard data.count <= maxTextBytes,
              let text = String(data: data, encoding: .utf8),
              !text.contains("\0")
        else {
            return nil
        }

        return ComposerAttachment(fileName: fileName, payload: .text(text, byteCount: data.count))
    }

    private static func imageMimeType(forExtension ext: String) -> String? {
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        default: return nil
        }
    }
}

struct ComposerAttachmentStrip: View {
    let attachments: [ComposerAttachment]
    let onRemove: (UUID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(attachments) { item in
                    HStack(spacing: 6) {
                        if case .image(_, let thumbData) = item.payload,
                           let nsImage = NSImage(data: thumbData)
                        {
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 20, height: 20)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        } else {
                            Text(item.badgeText)
                                .font(BrianFont.ui(9.5, weight: .bold))
                                .foregroundStyle(BrianTheme.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(BrianTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }

                        Text(item.fileName)
                            .font(BrianFont.ui(11.5, weight: .medium))
                            .foregroundStyle(BrianTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 150, alignment: .leading)

                        Button {
                            onRemove(item.id)
                        } label: {
                            BrianIcon(kind: .close, size: 10, strokeWidth: 1.8)
                                .foregroundStyle(BrianTheme.secondaryInk)
                                .frame(width: 16, height: 16)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Remove \(item.fileName)")
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 5)
                    .padding(.vertical, 4)
                    .background(BrianTheme.surface, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                    )
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
    }
}

/// Claude-style composer `+` menu: attach files/images, toggle MCP plugins on/off without disconnecting,
/// pick installed skills, or insert slash commands.
struct ComposerMenuPopover: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject var workbench: AgentWorkbench

    let onAttachFiles: () -> Void
    let onSelectSkill: (BrianSkill) -> Void
    let onInsertSlash: () -> Void
    let onOpenIntegrations: () -> Void

    @State private var expandedSection: Section? = nil
    @State private var togglingServers: Set<String> = []

    enum Section {
        case connectors
        case skills
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            menuActionRow(
                icon: .plus,
                title: "Add files or images…",
                subtitle: "Attach screenshots, code, or notes"
            ) {
                onAttachFiles()
            }

            Divider()
                .overlay(BrianTheme.border)
                .padding(.vertical, 4)

            // Connectors / MCP plugins (enable/disable without disconnecting)
            sectionHeader(
                icon: .integrations,
                title: "Connectors",
                badge: connectorsBadge,
                expanded: expandedSection == .connectors
            ) {
                withAnimation(.easeOut(duration: 0.14)) {
                    expandedSection = expandedSection == .connectors ? nil : .connectors
                }
            }

            if expandedSection == .connectors {
                connectorsList
                    .padding(.top, 2)
                    .padding(.bottom, 4)
            }

            // Skills
            sectionHeader(
                icon: .dream,
                title: "Skills",
                badge: workbench.skills.isEmpty ? nil : "\(workbench.skills.count)",
                expanded: expandedSection == .skills
            ) {
                withAnimation(.easeOut(duration: 0.14)) {
                    expandedSection = expandedSection == .skills ? nil : .skills
                }
            }

            if expandedSection == .skills {
                skillsList
                    .padding(.top, 2)
                    .padding(.bottom, 4)
            }

            Divider()
                .overlay(BrianTheme.border)
                .padding(.vertical, 4)

            menuActionRow(
                icon: .fork,
                title: "Slash commands",
                subtitle: "Type / to run built-in actions"
            ) {
                onInsertSlash()
            }
        }
        .padding(8)
        .frame(width: 288)
        .onAppear {
            if workbench.mcp.servers.isEmpty && workbench.skills.isEmpty && !workbench.busy {
                workbench.reload(
                    executablePath: model.executablePath,
                    workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
                )
            }
        }
    }

    private var connectorsBadge: String? {
        let total = workbench.mcp.servers.count
        guard total > 0 else { return nil }
        let enabled = workbench.mcp.servers.filter(\.enabled).count
        return "\(enabled)/\(total)"
    }

    @ViewBuilder
    private var connectorsList: some View {
        if workbench.mcp.servers.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("No connectors added yet.")
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Button("Browse connectors…") {
                    onOpenIntegrations()
                }
                .buttonStyle(.plain)
                .font(BrianFont.ui(12, weight: .medium))
                .foregroundStyle(BrianTheme.accent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(workbench.mcp.servers) { server in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(serverStatusColor(server))
                                .frame(width: 6, height: 6)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(server.name)
                                    .font(BrianFont.ui(12.5, weight: .medium))
                                    .foregroundStyle(server.enabled ? BrianTheme.ink : BrianTheme.secondaryInk)
                                    .lineLimit(1)
                                Text(server.enabled
                                    ? (server.tools.isEmpty ? server.state : "\(server.tools.count) tools")
                                    : "Disabled")
                                    .font(BrianFont.ui(10.5))
                                    .foregroundStyle(BrianTheme.secondaryInk)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { server.enabled },
                                    set: { newValue in
                                        toggleServer(server, enabled: newValue)
                                    }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .disabled(workbench.busy || togglingServers.contains(server.name))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                    }

                    Button {
                        onOpenIntegrations()
                    } label: {
                        Text("Manage connectors…")
                            .font(BrianFont.ui(11.5, weight: .medium))
                            .foregroundStyle(BrianTheme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxHeight: 200)
        }
    }

    @ViewBuilder
    private var skillsList: some View {
        if workbench.skills.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("No skills installed yet.")
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Button("Browse skills…") {
                    onOpenIntegrations()
                }
                .buttonStyle(.plain)
                .font(BrianFont.ui(12, weight: .medium))
                .foregroundStyle(BrianTheme.accent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(workbench.skills) { skill in
                        Button {
                            onSelectSkill(skill)
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(skill.name)
                                    .font(BrianFont.ui(12.5, weight: .medium))
                                    .foregroundStyle(BrianTheme.ink)
                                    .lineLimit(1)
                                if !skill.description.isEmpty {
                                    Text(skill.description)
                                        .font(BrianFont.ui(11))
                                        .foregroundStyle(BrianTheme.secondaryInk)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(ComposerMenuRowStyle())
                    }

                    Button {
                        onOpenIntegrations()
                    } label: {
                        Text("Manage skills…")
                            .font(BrianFont.ui(11.5, weight: .medium))
                            .foregroundStyle(BrianTheme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxHeight: 200)
        }
    }

    private func toggleServer(_ server: McpServerSummary, enabled: Bool) {
        togglingServers.insert(server.name)
        let command: BrianCliCommand = enabled ? .mcpEnable(name: server.name) : .mcpDisable(name: server.name)
        workbench.perform(
            command,
            executablePath: model.executablePath,
            workingDirectory: URL(fileURLWithPath: model.workingDirectoryPath)
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            togglingServers.remove(server.name)
        }
    }

    private func serverStatusColor(_ server: McpServerSummary) -> Color {
        if !server.enabled {
            return BrianTheme.secondaryInk.opacity(0.35)
        }
        if server.error != nil || server.state.lowercased().contains("error") {
            return .red
        }
        return BrianTheme.accent
    }

    private func menuActionRow(
        icon: BrianIcon.Kind,
        title: String,
        subtitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                BrianIcon(kind: icon, size: 14, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.ink)
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(BrianFont.ui(13, weight: .medium))
                        .foregroundStyle(BrianTheme.ink)
                    Text(subtitle)
                        .font(BrianFont.ui(11))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(ComposerMenuRowStyle())
    }

    private func sectionHeader(
        icon: BrianIcon.Kind,
        title: String,
        badge: String?,
        expanded: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                BrianIcon(kind: icon, size: 14, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.ink)
                    .frame(width: 20, height: 20)
                Text(title)
                    .font(BrianFont.ui(13, weight: .medium))
                    .foregroundStyle(BrianTheme.ink)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(BrianFont.ui(11, weight: .medium))
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(BrianTheme.surface, in: Capsule())
                }
                BrianIcon(kind: .chevronDown, size: 11, strokeWidth: 1.8)
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(ComposerMenuRowStyle())
    }
}

private struct ComposerMenuRowStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed || hovering ? BrianTheme.hoverFill : Color.clear)
            )
            .onHover { hovering = $0 }
    }
}
#endif
