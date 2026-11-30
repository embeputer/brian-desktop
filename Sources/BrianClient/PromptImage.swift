import Foundation

/// An image attached to a prompt. Brian's RPC `prompt` command takes
/// `images: [{ type: "image", data: <base64>, mimeType }]` next to `message`.
public struct PromptImage: Equatable, Sendable {
    public var data: Data
    public var mimeType: String

    public init(data: Data, mimeType: String = "image/png") {
        self.data = data
        self.mimeType = mimeType
    }

    var wireObject: [String: Any] {
        [
            "type": "image",
            "data": data.base64EncodedString(),
            "mimeType": mimeType,
        ]
    }
}
