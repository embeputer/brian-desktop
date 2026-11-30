@testable import BrianClient
import Foundation
import XCTest

final class QuickChatTests: XCTestCase {
    // MARK: summon gesture

    func testSecondTapFiresOnKeyUp() {
        var d = DoubleTapDetector()
        let l = DoubleTapDetector.leftCommand
        _ = d.commandKey(l, isDown: true, at: 0)
        _ = d.commandKey(l, isDown: false, at: 0.1)
        _ = d.commandKey(l, isDown: true, at: 0.25)
        XCTAssertTrue(d.commandKey(l, isDown: false, at: 0.3))
    }

    func testSlowSecondTapDoesNotFire() {
        var d = DoubleTapDetector()
        let l = DoubleTapDetector.leftCommand
        _ = d.commandKey(l, isDown: true, at: 0)
        _ = d.commandKey(l, isDown: false, at: 0.1)
        _ = d.commandKey(l, isDown: true, at: 2)
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 2.1))
    }

    func testLongHoldIsNotATap() {
        var d = DoubleTapDetector()
        let l = DoubleTapDetector.leftCommand
        _ = d.commandKey(l, isDown: true, at: 0)
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 1))
        _ = d.commandKey(l, isDown: true, at: 1.1)
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 1.2))
    }

    func testCommandShortcutDoesNotCountAsTap() {
        var d = DoubleTapDetector()
        let l = DoubleTapDetector.leftCommand
        _ = d.commandKey(l, isDown: true, at: 0)
        d.otherKey() // ⌘C
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 0.1))
        _ = d.commandKey(l, isDown: true, at: 0.2)
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 0.3))
    }

    func testLeftPlusRightFiresOnceAndNotOnRelease() {
        var d = DoubleTapDetector()
        let l = DoubleTapDetector.leftCommand
        let r = DoubleTapDetector.rightCommand
        XCTAssertFalse(d.commandKey(l, isDown: true, at: 0))
        XCTAssertTrue(d.commandKey(r, isDown: true, at: 0.1))
        XCTAssertFalse(d.commandKey(r, isDown: false, at: 0.2))
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 0.25))
        // the release must not leave a half-finished tap behind
        XCTAssertFalse(d.commandKey(l, isDown: true, at: 0.3))
        XCTAssertFalse(d.commandKey(l, isDown: false, at: 0.35))
    }

    // MARK: slash suggestions

    func testSlashSuggestionsPreferPrefixThenContains() {
        let commands = [
            SlashCommand(name: "compact", detail: "", source: "builtin"),
            SlashCommand(name: "skill:commit", detail: "", source: "skill"),
            SlashCommand(name: "model", detail: "", source: "builtin"),
        ]
        XCTAssertEqual(SlashSuggestions.matches(for: "/co", in: commands).map(\.name), ["compact", "skill:commit"])
        XCTAssertEqual(SlashSuggestions.matches(for: "/", in: commands).count, 3)
        XCTAssertTrue(SlashSuggestions.matches(for: "/compact now", in: commands).isEmpty)
        XCTAssertTrue(SlashSuggestions.matches(for: "/compact ", in: commands).isEmpty)
        XCTAssertTrue(SlashSuggestions.matches(for: "hello", in: commands).isEmpty)
    }

    // MARK: images + dialogs over the wire

    func testPromptCarriesImages() throws {
        let (session, transport) = try makeSession()
        try session.sendPrompt("what is this", images: [PromptImage(data: Data([1, 2, 3]), mimeType: "image/png")])
        let prompt = try object(transport.written.last!)
        XCTAssertEqual(prompt["type"] as? String, "prompt")
        let images = try XCTUnwrap(prompt["images"] as? [[String: Any]])
        XCTAssertEqual(images.first?["type"] as? String, "image")
        XCTAssertEqual(images.first?["mimeType"] as? String, "image/png")
        XCTAssertEqual(images.first?["data"] as? String, Data([1, 2, 3]).base64EncodedString())
    }

    func testPromptWithoutImagesOmitsKey() throws {
        let (session, transport) = try makeSession()
        try session.sendPrompt("hi")
        XCTAssertNil(try object(transport.written.last!)["images"])
    }

    func testConfirmWaitsForAnswerWhenSurfaced() throws {
        let (session, transport) = try makeSession()
        session.surfacesDialogs = true
        let written = transport.written.count
        transport.emit(#"{"type":"extension_ui_request","id":"ui-1","method":"confirm","title":"Run rm?","message":"in /tmp"}"#)
        XCTAssertEqual(transport.written.count, written, "must not auto-cancel")
        XCTAssertEqual(session.snapshot.pendingDialogs.map(\.title), ["Run rm?"])
        XCTAssertEqual(session.snapshot.pendingDialogs.first?.message, "in /tmp")

        try session.answerDialog(id: "ui-1", confirmed: true)
        let reply = try object(transport.written.last!)
        XCTAssertEqual(reply["type"] as? String, "extension_ui_response")
        XCTAssertEqual(reply["id"] as? String, "ui-1")
        XCTAssertEqual(reply["confirmed"] as? Bool, true)
        XCTAssertTrue(session.snapshot.pendingDialogs.isEmpty)
    }

    func testSelectAnswersWithValueAndCancelWithCancelled() throws {
        let (session, transport) = try makeSession()
        session.surfacesDialogs = true
        transport.emit(#"{"type":"extension_ui_request","id":"s-1","method":"select","title":"Allow?","options":["Allow once","Always allow","Reject"]}"#)
        XCTAssertEqual(session.snapshot.pendingDialogs.first?.kind, .select(options: ["Allow once", "Always allow", "Reject"]))
        try session.answerDialog(id: "s-1", value: "Always allow")
        XCTAssertEqual(try object(transport.written.last!)["value"] as? String, "Always allow")

        transport.emit(#"{"type":"extension_ui_request","id":"s-2","method":"select","title":"Pick","options":["a"]}"#)
        try session.answerDialog(id: "s-2")
        XCTAssertEqual(try object(transport.written.last!)["cancelled"] as? Bool, true)
    }

    func testDialogsStillCancelByDefault() throws {
        let (session, transport) = try makeSession()
        transport.emit(#"{"type":"extension_ui_request","id":"ui-9","method":"confirm","title":"x","message":"y"}"#)
        XCTAssertEqual(try object(transport.written.last!)["cancelled"] as? Bool, true)
        XCTAssertTrue(session.snapshot.pendingDialogs.isEmpty)
    }

    func testExitClearsPendingDialogs() throws {
        let (session, transport) = try makeSession()
        session.surfacesDialogs = true
        transport.emit(#"{"type":"extension_ui_request","id":"ui-1","method":"confirm","title":"x","message":"y"}"#)
        transport.onExit?(1)
        XCTAssertTrue(session.snapshot.pendingDialogs.isEmpty)
    }

    // MARK: helpers

    private func makeSession() throws -> (BrianSession, QuickTransport) {
        let transport = QuickTransport()
        let session = BrianSession(
            configuration: BrianLaunchConfiguration(
                executableURL: URL(fileURLWithPath: "/usr/bin/brian"),
                arguments: ["--mode", "rpc", "--no-session"],
                workingDirectory: nil
            ),
            transport: transport
        )
        try session.start()
        return (session, transport)
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

private final class QuickTransport: RpcTransport {
    var onStdout: ((Data) -> Void)?
    var onStderr: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?
    private(set) var written: [Data] = []
    func start() throws {}
    func write(_ data: Data) throws { written.append(data) }
    func closeInput() {}
    func terminate() {}
    func emit(_ json: String) { onStdout?(Data((json + "\n").utf8)) }
}
