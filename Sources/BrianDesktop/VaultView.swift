#if os(macOS)
import AppKit
import BrianClient
import LocalAuthentication
import SwiftUI

@MainActor
final class VaultController: ObservableObject {
    @Published private(set) var isUnlocked = false
    @Published private(set) var isUnlocking = false
    @Published private(set) var items: [VaultItem] = []
    @Published var errorMessage: String?
    @Published var statusToast: String?

    private let store: VaultStore
    private var lastActivity = Date()
    private var lastSecretChangeCount: Int?
    private var autoLockTimer: Timer?
    private var toastTask: Task<Void, Never>?
    private var sleepObserver: NSObjectProtocol?

    static let inactivityTimeout: TimeInterval = 5 * 60
    static let clipboardClearDelay: TimeInterval = 30

    init(store: VaultStore = VaultStore()) {
        self.store = store
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.lock()
            }
        }
    }

    deinit {
        autoLockTimer?.invalidate()
        toastTask?.cancel()
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
    }

    func touchActivity() {
        lastActivity = Date()
    }

    func unlock() {
        guard !isUnlocking, !isUnlocked else { return }
        isUnlocking = true
        errorMessage = nil

        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var authError: NSError?
        let policy: LAPolicy = .deviceOwnerAuthentication

        guard context.canEvaluatePolicy(policy, error: &authError) else {
            isUnlocking = false
            errorMessage = authError?.localizedDescription
                ?? "macOS authentication isn't available on this device."
            return
        }

        context.evaluatePolicy(policy, localizedReason: "Unlock your Brian Vault") { [weak self] success, evalError in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isUnlocking = false
                guard success else {
                    if let laError = evalError as? LAError,
                       laError.code == .userCancel || laError.code == .appCancel || laError.code == .systemCancel {
                        return
                    }
                    self.errorMessage = evalError?.localizedDescription ?? "Authentication failed."
                    return
                }
                do {
                    self.items = try self.store.loadItems()
                        .sorted { $0.updatedAt > $1.updatedAt }
                    self.isUnlocked = true
                    self.lastActivity = Date()
                    self.startAutoLockTimer()
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func lock() {
        autoLockTimer?.invalidate()
        autoLockTimer = nil
        clearSecretClipboardIfUnchanged()
        items = []
        isUnlocked = false
        errorMessage = nil
    }

    @discardableResult
    func upsert(_ item: VaultItem) -> Bool {
        guard isUnlocked else {
            errorMessage = "Vault is locked."
            return false
        }
        touchActivity()
        var updated = item
        updated.updatedAt = Date()
        var next = items
        if let index = next.firstIndex(where: { $0.id == updated.id }) {
            next[index] = updated
        } else {
            next.insert(updated, at: 0)
        }
        next.sort { $0.updatedAt > $1.updatedAt }
        return persist(next, toast: "Saved \"\(updated.title)\"")
    }

    func delete(_ item: VaultItem) {
        guard isUnlocked else { return }
        touchActivity()
        let next = items.filter { $0.id != item.id }
        _ = persist(next, toast: "Deleted \"\(item.title)\"")
    }

    func copySecret(_ value: String, label: String, autoClear: Bool = true) {
        guard !value.isEmpty else { return }
        touchActivity()
        let pb = NSPasteboard.general
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString(value, forType: .string)
        if autoClear {
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        }
        pb.writeObjects([item])
        let changeCount = pb.changeCount

        if autoClear {
            lastSecretChangeCount = changeCount
            showToast("Copied \(label) · clears in 30s")
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.clipboardClearDelay) { [weak self] in
                if NSPasteboard.general.changeCount == changeCount {
                    NSPasteboard.general.clearContents()
                    if self?.lastSecretChangeCount == changeCount {
                        self?.lastSecretChangeCount = nil
                    }
                }
            }
        } else {
            showToast("Copied \(label)")
        }
    }

    private func clearSecretClipboardIfUnchanged() {
        guard let changeCount = lastSecretChangeCount else { return }
        if NSPasteboard.general.changeCount == changeCount {
            NSPasteboard.general.clearContents()
        }
        lastSecretChangeCount = nil
    }

    private func persist(_ next: [VaultItem], toast: String) -> Bool {
        do {
            try store.saveItems(next)
            items = next
            errorMessage = nil
            showToast(toast)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        statusToast = text
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.statusToast = nil
        }
    }

    private func startAutoLockTimer() {
        autoLockTimer?.invalidate()
        autoLockTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isUnlocked else { return }
                if Date().timeIntervalSince(self.lastActivity) >= Self.inactivityTimeout {
                    self.lock()
                }
            }
        }
    }
}

private enum VaultFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case login = "Passwords"
    case card = "Cards"
    case note = "Notes"

    var id: String { rawValue }

    func matches(_ kind: VaultItemKind) -> Bool {
        switch self {
        case .all: return true
        case .login: return kind == .login
        case .card: return kind == .card
        case .note: return kind == .note
        }
    }
}

struct VaultView: View {
    @ObservedObject var controller: VaultController
    @State private var selectedFilter: VaultFilter = .all
    @State private var searchQuery = ""
    @State private var revealedIDs: Set<UUID> = []
    @State private var editorDraft: VaultEditorDraft?

    private var filteredItems: [VaultItem] {
        controller.items.filter { item in
            selectedFilter.matches(item.kind) && item.matches(query: searchQuery)
        }
    }

    var body: some View {
        Group {
            if controller.isUnlocked {
                unlockedBody
            } else {
                lockedBody
            }
        }
        .sheet(item: $editorDraft) { draft in
            VaultEditorSheet(
                draft: draft,
                onActivity: { controller.touchActivity() },
                onSave: { saved in
                    controller.upsert(saved) ? nil : (controller.errorMessage ?? "Couldn't save item to vault.")
                }
            )
        }
        .onChange(of: searchQuery) { _, _ in
            controller.touchActivity()
        }
        .onChange(of: controller.isUnlocked) { _, unlocked in
            if !unlocked {
                revealedIDs.removeAll()
                editorDraft = nil
            }
        }
    }

    private var lockedBody: some View {
        VStack(spacing: 18) {
            Spacer()

            ZStack {
                Circle()
                    .fill(BrianTheme.surface)
                    .frame(width: 64, height: 64)
                    .overlay(
                        Circle()
                            .strokeBorder(BrianTheme.border, lineWidth: 1)
                    )
                BrianIcon(kind: .vault, size: 26, strokeWidth: 1.7)
                    .foregroundStyle(BrianTheme.ink)
            }

            VStack(spacing: 6) {
                Text("Vault")
                    .font(NewSpiritFont.font(size: 26))
                    .foregroundStyle(BrianTheme.ink)
                Text("Passwords, bank cards, and secure notes — AES-256 encrypted on this Mac.")
                    .font(BrianFont.ui(13.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            Button {
                controller.unlock()
            } label: {
                HStack(spacing: 8) {
                    BrianIcon(kind: .vault, size: 14, strokeWidth: 1.8)
                    Text(controller.isUnlocking ? "Unlocking…" : "Unlock with Touch ID or Password")
                        .font(BrianFont.ui(13.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(BrianTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(controller.isUnlocking)

            if let error = controller.errorMessage {
                Text(error)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            Text("Auto-locks after 5 minutes of inactivity or when your Mac sleeps.")
                .font(BrianFont.ui(11.5))
                .foregroundStyle(BrianTheme.secondaryInk.opacity(0.72))

            Spacer()
            Spacer().frame(height: 60)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 28)
    }

    private var unlockedBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar
                controlsBar

                if let error = controller.errorMessage {
                    Text(error)
                        .font(BrianFont.ui(12.5))
                        .foregroundStyle(Color.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if controller.items.isEmpty {
                    emptyVaultView
                } else if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Text("No matching items")
                            .font(BrianFont.ui(14, weight: .semibold))
                            .foregroundStyle(BrianTheme.ink)
                        Text("Try a different search or filter.")
                            .font(BrianFont.ui(12.5))
                            .foregroundStyle(BrianTheme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredItems) { item in
                            VaultItemRow(
                                item: item,
                                isRevealed: revealedIDs.contains(item.id),
                                onToggleReveal: {
                                    controller.touchActivity()
                                    if revealedIDs.contains(item.id) {
                                        revealedIDs.remove(item.id)
                                    } else {
                                        revealedIDs.insert(item.id)
                                    }
                                },
                                onCopy: { value, label, autoClear in
                                    controller.copySecret(value, label: label, autoClear: autoClear)
                                },
                                onEdit: {
                                    controller.touchActivity()
                                    editorDraft = VaultEditorDraft(existing: item)
                                },
                                onDelete: {
                                    controller.delete(item)
                                }
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: 740, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, 110)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .overlay(alignment: .bottom) {
            if let toast = controller.statusToast {
                Text(toast)
                    .font(BrianFont.ui(12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(BrianTheme.ink.opacity(0.9), in: Capsule())
                    .padding(.bottom, 84)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: controller.statusToast)
    }

    private var headerBar: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Vault")
                    .font(NewSpiritFont.font(size: 26))
                    .foregroundStyle(BrianTheme.ink)
                Text("\(controller.items.count) encrypted \(controller.items.count == 1 ? "item" : "items") · Keychain AES-256")
                    .font(BrianFont.ui(12.5))
                    .foregroundStyle(BrianTheme.secondaryInk)
            }

            Spacer()

            Menu {
                Button("New Password") {
                    controller.touchActivity()
                    editorDraft = VaultEditorDraft(kind: .login)
                }
                Button("New Bank Card") {
                    controller.touchActivity()
                    editorDraft = VaultEditorDraft(kind: .card)
                }
                Button("New Secure Note") {
                    controller.touchActivity()
                    editorDraft = VaultEditorDraft(kind: .note)
                }
            } label: {
                HStack(spacing: 5) {
                    BrianIcon(kind: .plus, size: 12, strokeWidth: 2.0)
                    Text("Add")
                        .font(BrianFont.ui(12.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(BrianTheme.accent, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Button {
                controller.lock()
            } label: {
                HStack(spacing: 5) {
                    BrianIcon(kind: .vault, size: 12.5, strokeWidth: 1.7)
                    Text("Lock")
                        .font(BrianFont.ui(12.5, weight: .medium))
                }
                .foregroundStyle(BrianTheme.secondaryInk)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(BrianTheme.surface, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .help("Lock the Vault now")
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(VaultFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        controller.touchActivity()
                        selectedFilter = filter
                    } label: {
                        Text(filter.rawValue)
                            .font(BrianFont.ui(12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .white : BrianTheme.secondaryInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? BrianTheme.ink : BrianTheme.surface,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : BrianTheme.border, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()

            TextField("Search vault…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(BrianFont.ui(12.5))
                .foregroundStyle(BrianTheme.ink)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .frame(width: 210)
                .background(BrianTheme.surface, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                )
        }
    }

    private var emptyVaultView: some View {
        VStack(spacing: 14) {
            Text("Your vault is empty")
                .font(BrianFont.ui(15, weight: .semibold))
                .foregroundStyle(BrianTheme.ink)
            Text("Store passwords, bank cards, and recovery codes encrypted with your Mac's Keychain.")
                .font(BrianFont.ui(13))
                .foregroundStyle(BrianTheme.secondaryInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 10) {
                Button {
                    editorDraft = VaultEditorDraft(kind: .login)
                } label: {
                    HStack(spacing: 6) {
                        BrianIcon(kind: .vault, size: 13.5, strokeWidth: 1.7)
                        Text("Add Password")
                            .font(BrianFont.ui(12.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(BrianTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    editorDraft = VaultEditorDraft(kind: .card)
                } label: {
                    HStack(spacing: 6) {
                        BrianIcon(kind: .creditCard, size: 14, strokeWidth: 1.7)
                        Text("Add Bank Card")
                            .font(BrianFont.ui(12.5, weight: .semibold))
                    }
                    .foregroundStyle(BrianTheme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(BrianTheme.surface, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
        )
    }
}

private struct VaultItemRow: View {
    let item: VaultItem
    let isRevealed: Bool
    let onToggleReveal: () -> Void
    let onCopy: (String, String, Bool) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrianTheme.hoverFill)
                        .frame(width: 34, height: 34)
                    BrianIcon(kind: iconKind, size: 16, strokeWidth: 1.7)
                        .foregroundStyle(BrianTheme.ink)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.title.isEmpty ? item.kind.label : item.title)
                            .font(BrianFont.ui(14, weight: .semibold))
                            .foregroundStyle(BrianTheme.ink)
                        if item.kind == .card, !item.cardBrand.isEmpty {
                            Text(item.cardBrand)
                                .font(BrianFont.ui(10.5, weight: .semibold))
                                .foregroundStyle(BrianTheme.secondaryInk)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(BrianTheme.hoverFill, in: Capsule())
                        }
                    }
                    if !item.safeSubtitle.isEmpty {
                        Text(item.safeSubtitle)
                            .font(BrianFont.ui(12))
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    Button(action: onToggleReveal) {
                        BrianIcon(kind: isRevealed ? .eyeOff : .eye, size: 14, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isRevealed ? "Hide sensitive values" : "Reveal sensitive values")

                    Button(action: onEdit) {
                        BrianIcon(kind: .pencil, size: 13.5, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Edit")

                    Button {
                        confirmingDelete = true
                    } label: {
                        BrianIcon(kind: .trash, size: 13.5, strokeWidth: 1.7)
                            .foregroundStyle(BrianTheme.secondaryInk)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Delete")
                    .confirmationDialog(
                        "Delete \"\(item.title)\"?",
                        isPresented: $confirmingDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive, action: onDelete)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("This permanently removes the item from your encrypted vault.")
                    }
                }
            }

            Divider().overlay(BrianTheme.border.opacity(0.6))

            switch item.kind {
            case .login:
                loginDetails
            case .card:
                cardDetails
            case .note:
                noteDetails
            }
        }
        .padding(14)
        .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(BrianTheme.border, lineWidth: 0.75)
        )
    }

    private var iconKind: BrianIcon.Kind {
        switch item.kind {
        case .login: return .vault
        case .card: return .creditCard
        case .note: return .memory
        }
    }

    private var loginDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !item.username.isEmpty {
                secretFieldRow(
                    label: "Username",
                    value: item.username,
                    display: item.username,
                    autoClear: false
                )
            }
            if !item.password.isEmpty {
                secretFieldRow(
                    label: "Password",
                    value: item.password,
                    display: isRevealed ? item.password : String(repeating: "•", count: min(14, max(8, item.password.count))),
                    monospaced: true,
                    autoClear: true
                )
            }
            if !item.url.isEmpty {
                secretFieldRow(
                    label: "Website",
                    value: item.url,
                    display: item.url,
                    autoClear: false
                )
            }
            if isRevealed && !item.notes.isEmpty {
                Text(item.notes)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .textSelection(.enabled)
                    .padding(.top, 2)
            }
        }
    }

    private var cardDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !item.cardDigits.isEmpty {
                secretFieldRow(
                    label: "Number",
                    value: item.cardDigits,
                    display: isRevealed ? item.formattedCardNumber : item.maskedCardNumber,
                    monospaced: true,
                    autoClear: true
                )
            }
            HStack(spacing: 16) {
                if !item.formattedExpiry.isEmpty {
                    secretFieldRow(
                        label: "Expiry",
                        value: item.formattedExpiry,
                        display: item.formattedExpiry,
                        monospaced: true,
                        autoClear: false
                    )
                }
                if !item.cvv.isEmpty {
                    secretFieldRow(
                        label: "CVV",
                        value: item.cvv,
                        display: isRevealed ? item.cvv : String(repeating: "•", count: max(3, item.cvv.count)),
                        monospaced: true,
                        autoClear: true
                    )
                }
            }
            if !item.cardholderName.isEmpty {
                secretFieldRow(
                    label: "Name",
                    value: item.cardholderName,
                    display: item.cardholderName,
                    autoClear: false
                )
            }
            if !item.billingZip.isEmpty {
                secretFieldRow(
                    label: "ZIP",
                    value: item.billingZip,
                    display: item.billingZip,
                    autoClear: false
                )
            }
            if isRevealed && !item.notes.isEmpty {
                Text(item.notes)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(BrianTheme.secondaryInk)
                    .textSelection(.enabled)
                    .padding(.top, 2)
            }
        }
    }

    private var noteDetails: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(isRevealed ? (item.notes.isEmpty ? "(Empty note)" : item.notes) : "••••••••••••••••••••••••")
                .font(isRevealed ? BrianFont.ui(12.5) : Font.system(size: 12.5, design: .monospaced))
                .foregroundStyle(BrianTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !item.notes.isEmpty {
                copyChip(label: "Copy") {
                    onCopy(item.notes, "Note", true)
                }
            }
        }
    }

    private func secretFieldRow(
        label: String,
        value: String,
        display: String,
        monospaced: Bool = false,
        autoClear: Bool
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(BrianFont.ui(11.5, weight: .medium))
                .foregroundStyle(BrianTheme.secondaryInk.opacity(0.72))
                .frame(width: 68, alignment: .leading)

            if autoClear {
                Text(display)
                    .font(monospaced ? Font.system(size: 12.5, design: .monospaced) : BrianFont.ui(12.5))
                    .foregroundStyle(BrianTheme.ink)
                    .lineLimit(1)
            } else {
                Text(display)
                    .font(monospaced ? Font.system(size: 12.5, design: .monospaced) : BrianFont.ui(12.5))
                    .foregroundStyle(BrianTheme.ink)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 6)

            copyChip(label: "Copy") {
                onCopy(value, label, autoClear)
            }
        }
    }

    private func copyChip(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                BrianIcon(kind: .copy, size: 11.5, strokeWidth: 1.7)
                Text(label)
                    .font(BrianFont.ui(11, weight: .medium))
            }
            .foregroundStyle(BrianTheme.secondaryInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(BrianTheme.hoverFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct VaultEditorDraft: Identifiable, Equatable {
    let id = UUID()
    let existingID: UUID?
    let createdAt: Date?
    var kind: VaultItemKind
    var title: String
    var url: String
    var username: String
    var password: String
    var bankName: String
    var cardholderName: String
    var cardNumber: String
    var expiryMonth: String
    var expiryYear: String
    var cvv: String
    var billingZip: String
    var notes: String

    init(kind: VaultItemKind) {
        self.existingID = nil
        self.createdAt = nil
        self.kind = kind
        self.title = ""
        self.url = ""
        self.username = ""
        self.password = ""
        self.bankName = ""
        self.cardholderName = ""
        self.cardNumber = ""
        self.expiryMonth = ""
        self.expiryYear = ""
        self.cvv = ""
        self.billingZip = ""
        self.notes = ""
    }

    init(existing: VaultItem) {
        self.existingID = existing.id
        self.createdAt = existing.createdAt
        self.kind = existing.kind
        self.title = existing.title
        self.url = existing.url
        self.username = existing.username
        self.password = existing.password
        self.bankName = existing.bankName
        self.cardholderName = existing.cardholderName
        self.cardNumber = existing.cardNumber
        self.expiryMonth = existing.expiryMonth
        self.expiryYear = existing.expiryYear
        self.cvv = existing.cvv
        self.billingZip = existing.billingZip
        self.notes = existing.notes
    }
}

private struct VaultEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: VaultEditorDraft
    @State private var showSecret = false
    @State private var saveError: String?
    let onActivity: () -> Void
    let onSave: (VaultItem) -> String?

    init(
        draft: VaultEditorDraft,
        onActivity: @escaping () -> Void,
        onSave: @escaping (VaultItem) -> String?
    ) {
        _draft = State(initialValue: draft)
        self.onActivity = onActivity
        self.onSave = onSave
    }

    private var canSave: Bool {
        !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(draft.existingID == nil ? "Add to Vault" : "Edit \(draft.kind.label)")
                    .font(NewSpiritFont.font(size: 20))
                    .foregroundStyle(BrianTheme.ink)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    BrianIcon(kind: .close, size: 13, strokeWidth: 1.8)
                        .foregroundStyle(BrianTheme.secondaryInk)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
            }

            if draft.existingID == nil {
                HStack(spacing: 6) {
                    ForEach(VaultItemKind.allCases) { kind in
                        let selected = draft.kind == kind
                        Button {
                            draft.kind = kind
                        } label: {
                            Text(kind.label)
                                .font(BrianFont.ui(12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : BrianTheme.secondaryInk)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(selected ? BrianTheme.ink : BrianTheme.surface, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? Color.clear : BrianTheme.border, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    field("Title", placeholder: draft.kind == .card ? "e.g. Chase Sapphire" : "e.g. GitHub", text: $draft.title)

                    switch draft.kind {
                    case .login:
                        field("Website", placeholder: "https://github.com", text: $draft.url)
                        field("Username / Email", placeholder: "you@example.com", text: $draft.username)
                        passwordField
                    case .card:
                        field("Bank / Issuer", placeholder: "Chase, Revolut, Wise…", text: $draft.bankName)
                        field("Cardholder Name", placeholder: "Full name on card", text: $draft.cardholderName)
                        cardNumberField
                        HStack(spacing: 10) {
                            field("Exp Month", placeholder: "MM", text: $draft.expiryMonth)
                            field("Exp Year", placeholder: "YY", text: $draft.expiryYear)
                            field("CVV", placeholder: "123", text: $draft.cvv)
                        }
                        field("Billing ZIP", placeholder: "Optional", text: $draft.billingZip)
                    case .note:
                        EmptyView()
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(draft.kind == .note ? "Encrypted Note" : "Notes")
                            .font(BrianFont.ui(11.5, weight: .semibold))
                            .foregroundStyle(BrianTheme.secondaryInk)
                        TextEditor(text: $draft.notes)
                            .font(BrianFont.ui(13))
                            .frame(minHeight: draft.kind == .note ? 130 : 70)
                            .padding(6)
                            .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                            )
                    }
                }
            }

            if let saveError {
                Text(saveError)
                    .font(BrianFont.ui(12))
                    .foregroundStyle(Color.red)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(BrianFont.ui(13, weight: .medium))
                .foregroundStyle(BrianTheme.secondaryInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)

                Button {
                    save()
                } label: {
                    Text("Save Encrypted")
                        .font(BrianFont.ui(13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(canSave ? BrianTheme.accent : BrianTheme.secondaryInk.opacity(0.72), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
        }
        .padding(22)
        .frame(width: 460, height: 520)
        .background(BrianTheme.canvas)
        .onChange(of: draft) { _, _ in
            onActivity()
        }
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Password")
                    .font(BrianFont.ui(11.5, weight: .semibold))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Spacer()
                Button {
                    draft.password = VaultPasswordGenerator.generate(length: 20, includeSymbols: true)
                    showSecret = true
                } label: {
                    Text("Generate Strong Password")
                        .font(BrianFont.ui(11, weight: .semibold))
                        .foregroundStyle(BrianTheme.accent)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Group {
                    if showSecret {
                        TextField("Enter or generate password", text: $draft.password)
                            .font(Font.system(size: 13, design: .monospaced))
                    } else {
                        SecureField("Enter or generate password", text: $draft.password)
                            .font(Font.system(size: 13, design: .monospaced))
                    }
                }
                .textFieldStyle(.plain)

                Button {
                    showSecret.toggle()
                } label: {
                    BrianIcon(kind: showSecret ? .eyeOff : .eye, size: 14, strokeWidth: 1.7)
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(BrianTheme.border, lineWidth: 0.75)
            )
        }
    }

    private var cardNumberField: some View {
        let brand = VaultCardFormatter.brand(for: draft.cardNumber)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Card Number")
                    .font(BrianFont.ui(11.5, weight: .semibold))
                    .foregroundStyle(BrianTheme.secondaryInk)
                Spacer()
                if !brand.isEmpty {
                    Text(brand)
                        .font(BrianFont.ui(11, weight: .semibold))
                        .foregroundStyle(BrianTheme.secondaryInk)
                }
            }
            TextField("4242 4242 4242 4242", text: $draft.cardNumber)
                .textFieldStyle(.plain)
                .font(Font.system(size: 13, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                )
        }
    }

    private func field(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(BrianFont.ui(11.5, weight: .semibold))
                .foregroundStyle(BrianTheme.secondaryInk)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(BrianFont.ui(13))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(BrianTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(BrianTheme.border, lineWidth: 0.75)
                )
        }
    }

    private func save() {
        let isLogin = draft.kind == .login
        let isCard = draft.kind == .card
        let item = VaultItem(
            id: draft.existingID ?? UUID(),
            kind: draft.kind,
            title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
            url: isLogin ? draft.url.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            username: isLogin ? draft.username.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            password: isLogin ? draft.password : "",
            bankName: isCard ? draft.bankName.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            cardholderName: isCard ? draft.cardholderName.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            cardNumber: isCard ? draft.cardNumber.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            expiryMonth: isCard ? draft.expiryMonth.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            expiryYear: isCard ? draft.expiryYear.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            cvv: isCard ? draft.cvv.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            billingZip: isCard ? draft.billingZip.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            notes: draft.notes,
            createdAt: draft.createdAt ?? Date(),
            updatedAt: Date()
        )
        if let error = onSave(item) {
            saveError = error
        } else {
            saveError = nil
            dismiss()
        }
    }
}
#endif
