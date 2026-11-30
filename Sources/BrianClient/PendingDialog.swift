import Foundation

/// A question Brian asked through an extension UI request (a permission prompt
/// or a choice). It stays pending until the client answers or cancels it.
public struct PendingDialog: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case confirm
        case select(options: [String])
    }

    public var id: String
    public var title: String
    public var message: String
    public var kind: Kind

    public init(id: String, title: String, message: String = "", kind: Kind) {
        self.id = id
        self.title = title
        self.message = message
        self.kind = kind
    }
}
