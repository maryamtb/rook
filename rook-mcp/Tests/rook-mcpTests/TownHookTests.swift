import XCTest
@testable import rook_mcp

final class TownHookTests: XCTestCase {
    private let group = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: group)
    }

    private func hold(_ session: UUID, event: String = "SessionStart") throws -> TownSession? {
        // Every session names the same host, as Codex terminals do.
        let launch = try XCTUnwrap(TownLaunch(in: group, arguments: ["--town-hold", "codex", "\(getpid())"]))
        return TownHook.hold(try input(event, session), launch: launch)
    }

    private func send(_ event: String, _ session: UUID, agent: String? = nil) throws {
        let launch = try XCTUnwrap(TownLaunch(in: group, arguments: ["--town-event", "codex"]))
        TownHook.receive(try input(event, session, agent: agent), launch: launch, patience: 0)
    }

    private func input(_ event: String, _ session: UUID, agent: String? = nil) throws -> Data {
        var fields = ["hook_event_name": event, "session_id": session.uuidString.lowercased()]
        if let agent { fields.merge(["agent_id": agent, "agent_type": "default"]) { $1 } }
        return try JSONEncoder().encode(fields)
    }

    private func children(_ session: UUID) -> Int {
        let path = group.appendingPathComponent("\(session.uuidString).codex.townsession").path
        let size = listxattr(path, nil, 0, 0)
        guard size > 0 else { return 0 }
        var names = [CChar](repeating: 0, count: size)
        listxattr(path, &names, size, 0)
        return names.split(separator: 0).filter { $0.count == "com.userook.town.".utf8.count + 64 }.count
    }

    private var markers: Int { ((try? FileManager.default.contentsOfDirectory(atPath: group.path)) ?? []).filter { $0.hasSuffix(".townsession") }.count }

    func testFortySessionsInOneProcessAllAppearWithTheirOwnSubagents() throws {
        let sessions = (0..<40).map { _ in UUID() }
        let held = try sessions.map { try XCTUnwrap(hold($0)) }
        XCTAssertEqual(markers, 40)
        for (index, session) in sessions.enumerated() {
            for child in 0..<(index % 4) { try send("SubagentStart", session, agent: "\(index)-\(child)") }
        }
        XCTAssertEqual(sessions.map(children), (0..<40).map { $0 % 4 })
        try send("SubagentStop", sessions[3], agent: "3-0")
        XCTAssertEqual(children(sessions[3]), 2)
        XCTAssertEqual(children(sessions[7]), 3)
        withExtendedLifetime(held) {}
    }

    func testLaterHooksKeepOneMarkerAndEndingRemovesOnlyThatSession() throws {
        let first = UUID(), second = UUID()
        let held = [try XCTUnwrap(hold(first)), try XCTUnwrap(hold(second, event: "UserPromptSubmit"))]
        XCTAssertNil(try hold(first, event: "UserPromptSubmit"))
        XCTAssertEqual(markers, 2)
        try send("SessionEnd", first)
        XCTAssertEqual(markers, 1)
        // The watch ends once the marker is gone, even though the shared process lives on.
        held[0].wait(for: getpid())
        try send("SubagentStart", second, agent: "still here")
        XCTAssertEqual(children(second), 1)
        XCTAssertNotNil(try hold(first))
        withExtendedLifetime(held) {}
    }

    func testClosingWhileWaitingAndAnExitedHostBothRelease() throws {
        let session = UUID()
        let held = try XCTUnwrap(hold(session))
        let released = expectation(description: "released")
        DispatchQueue.global().async { held.wait(for: getpid()); released.fulfill() }
        usleep(100_000)
        try send("SessionEnd", session)
        wait(for: [released], timeout: 3)
        try XCTUnwrap(hold(UUID())).wait(for: 99_999_999)
    }

    func testACrashedSessionIsReplacedWithoutItsOldSubagents() throws {
        let session = UUID()
        let file = group.appendingPathComponent("\(session.uuidString).codex.townsession")
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: Data()))
        setxattr(file.path, "com.userook.town." + String(repeating: "a", count: 64), "x", 1, 0, 0)
        try send("SubagentStart", session, agent: "ignored")
        XCTAssertEqual(children(session), 1)
        let held = try XCTUnwrap(hold(session))
        XCTAssertEqual(children(session), 0)
        withExtendedLifetime(held) {}
    }

    func testOnlyTheTownSwitchHidesAgents() throws {
        for flag in [DisabledFlag.fileName, PauseFlag.fileName] {
            FileManager.default.createFile(atPath: group.appendingPathComponent(flag).path, contents: Data())
        }
        let held = try XCTUnwrap(hold(UUID()))
        FileManager.default.createFile(atPath: group.appendingPathComponent("town-hidden.flag").path, contents: Data())
        XCTAssertNil(try hold(UUID()))
        XCTAssertEqual(markers, 1)
        withExtendedLifetime(held) {}
    }

    // The names each app really sends, checked against the installed apps.
    func testEveryAppCanConnectManyTimesAtOnce() throws {
        let names = ["codex-mcp-client": "codex", "claude-code": "claude", "gemini-cli-mcp-client": "gemini",
                     "cursor-vscode": "cursor", "Cursor": "cursor", "Visual Studio Code": "code"]
        var open = [TownConnection]()
        for name in names.keys {
            for _ in 0..<10 {
                let connection = try XCTUnwrap(TownConnection(TownLaunch(in: group, arguments: ["--town"])))
                for text in [#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"\#(name)","version":"1"}}}"#,
                             #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#] {
                    let data = Data(text.utf8)
                    connection.observe(try JSONDecoder().decode(JSONRPCRequest.self, from: data), data: data)
                }
                open.append(connection)
            }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: group.path)
        XCTAssertEqual(files.count, 60)
        for client in Set(names.values) {
            XCTAssertEqual(files.filter { $0.hasSuffix(".\(client).town") }.count, names.values.filter { $0 == client }.count * 10)
        }
        open.removeAll()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: group.path), [])
    }

    func testMalformedLaunchesAndEventsAreIgnored() throws {
        for arguments in [["--town-hold", "codex"], ["--town-hold", "codex", "1"], ["--town-hold", "other", "99"], ["--town-event"]] {
            XCTAssertNil(TownLaunch(in: group, arguments: arguments))
        }
        let launch = try XCTUnwrap(TownLaunch(in: group, arguments: ["--town-hold", "claude", "99"]))
        XCTAssertNil(TownHook.hold(Data(#"{"hook_event_name":"SessionStart","session_id":"../x"}"#.utf8), launch: launch))
        XCTAssertEqual(markers, 0)
    }
}
