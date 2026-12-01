import BrianClient
import Foundation
import XCTest

final class RemoteParityTests: XCTestCase {
    func testLocalFolderGatewaySandboxesPathsAndExecutesFileOps() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("brian-gateway-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Reject absolute and traversal paths
        XCTAssertThrowsError(try LocalFolderGateway.resolveSafePath("/etc/passwd", inside: root))
        XCTAssertThrowsError(try LocalFolderGateway.resolveSafePath("../escape.txt", inside: root))
        XCTAssertThrowsError(try LocalFolderGateway.resolveSafePath("sub/../../escape.txt", inside: root))

        // Write, read, list, search inside sandbox
        let writeOut = try LocalFolderGateway.execute(
            action: "write",
            params: ["path": "notes/hello.txt", "content": "Hello remote Brian\nLine two"],
            rootURL: root
        )
        XCTAssertTrue(writeOut.contains("notes/hello.txt"))

        let readOut = try LocalFolderGateway.execute(
            action: "read",
            params: ["path": "notes/hello.txt"],
            rootURL: root
        )
        XCTAssertEqual(readOut, "Hello remote Brian\nLine two")

        let listOut = try LocalFolderGateway.execute(
            action: "list",
            params: ["path": "."],
            rootURL: root
        )
        XCTAssertEqual(listOut, "notes/")

        let searchOut = try LocalFolderGateway.execute(
            action: "search",
            params: ["query": "remote brian"],
            rootURL: root
        )
        XCTAssertTrue(searchOut.contains("notes/hello.txt:1:"))
    }

    func testSkillNewIncludesInstructionsFlagWhenProvided() throws {
        let without = try BrianCli.arguments(for: .skillNew(name: "demo", description: "Demo skill"))
        XCTAssertEqual(without, ["skill", "new", "demo", "--description", "Demo skill"])

        let withBody = try BrianCli.arguments(
            for: .skillNew(name: "demo", description: "Demo skill", instructions: "Step 1\nStep 2")
        )
        XCTAssertEqual(withBody, ["skill", "new", "demo", "--description", "Demo skill", "--instructions", "Step 1\nStep 2"])
    }

    func testHomeTabDefaultsToBoardRemembersChatAndResetsAfterTwoHours() {
        let suite = "brian.homeTab.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(BrianHomeTabPersistence.resolveInitialTab(defaults: defaults, now: t0), .board)

        BrianHomeTabPersistence.recordSelection(.chat, defaults: defaults, now: t0)
        // 30 minutes later: stays on Chat
        XCTAssertEqual(
            BrianHomeTabPersistence.resolveInitialTab(defaults: defaults, now: t0.addingTimeInterval(30 * 60)),
            .chat
        )
        // 2 hours later: returns to Board
        XCTAssertEqual(
            BrianHomeTabPersistence.resolveInitialTab(defaults: defaults, now: t0.addingTimeInterval(2 * 60 * 60)),
            .board
        )
    }
}
