@testable import BrianClient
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

    func testRpcReducerTracksParallelSubBrianLifecycle() throws {
        var reducer = RpcReducer()

        let startEvent = """
        {"type":"tool_execution_start","toolCallId":"call_sub_1","toolName":"subagent","args":{"tasks":[{"agent":"scout","task":"Audit auth"},{"agent":"reviewer","task":"Check SQL"}]}}
        """
        _ = reducer.apply(Data(startEvent.utf8))
        XCTAssertEqual(reducer.snapshot.subBrianRuns.count, 1)
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].mode, .parallel)
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].tasks.count, 2)
        XCTAssertEqual(reducer.snapshot.activeSubBrianCount, 2)
        XCTAssertEqual(reducer.snapshot.messages.last?.subBrianRunID, "call_sub_1")

        let updateEvent = """
        {"type":"tool_execution_update","toolCallId":"call_sub_1","toolName":"subagent","partialResult":{"details":{"mode":"parallel","results":[{"agent":"scout","task":"Audit auth","exitCode":0,"usage":{"turns":2},"messages":[{"role":"assistant","content":[{"type":"text","text":"Auth looks solid."}]}]},{"agent":"reviewer","task":"Check SQL","exitCode":-1,"usage":{"turns":1},"messages":[]}]}}}
        """
        _ = reducer.apply(Data(updateEvent.utf8))
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].tasks[0].status, .completed)
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].tasks[0].output, "Auth looks solid.")
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].tasks[0].turns, 2)
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].tasks[1].status, .running)
        XCTAssertEqual(reducer.snapshot.activeSubBrianCount, 1)

        let endEvent = """
        {"type":"tool_execution_end","toolCallId":"call_sub_1","toolName":"subagent","isError":false,"result":{"details":{"mode":"parallel","results":[{"agent":"scout","task":"Audit auth","exitCode":0,"usage":{"turns":2},"messages":[{"role":"assistant","content":[{"type":"text","text":"Auth looks solid."}]}]},{"agent":"reviewer","task":"Check SQL","exitCode":0,"usage":{"turns":3},"messages":[{"role":"assistant","content":[{"type":"text","text":"No SQL issues."}]}]}]}}}
        """
        _ = reducer.apply(Data(endEvent.utf8))
        XCTAssertTrue(reducer.snapshot.subBrianRuns[0].isComplete)
        XCTAssertFalse(reducer.snapshot.subBrianRuns[0].isError)
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].completedCount, 2)
        XCTAssertEqual(reducer.snapshot.subBrianRuns[0].tasks[1].output, "No SQL issues.")
        XCTAssertEqual(reducer.snapshot.activeSubBrianCount, 0)
    }

    func testMcpToggleAndAuthLogoutCliArguments() throws {
        XCTAssertEqual(try BrianCli.arguments(for: .mcpEnable(name: "linear")), ["mcp", "enable", "linear"])
        XCTAssertEqual(try BrianCli.arguments(for: .mcpDisable(name: "linear")), ["mcp", "disable", "linear"])
        XCTAssertEqual(try BrianCli.arguments(for: .authLogout(provider: "xai")), ["auth", "logout", "xai"])
    }
}
