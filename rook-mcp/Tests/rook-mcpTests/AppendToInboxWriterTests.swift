import XCTest
@testable import rook_mcp

final class AppendToInboxWriterTests: XCTestCase {
    private let client = ClientInfo(name: "test-client", version: "1.0")
    private let note = AppendToInboxArgs(content: "first\nsecond", title: "Example")

    func testUnavailableGroupReturnsEntitlementError() {
        let result = AppendToInboxWriter(directory: nil, client: client).write(note)
        guard case .failure(let code, _) = result else { return XCTFail("Expected an unavailable group") }
        XCTAssertEqual(code, -32001)
    }

    func testMissingDirectoryReturnsWriteError() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let result = AppendToInboxWriter(directory: missing, client: client).write(note)
        guard case .failure(let code, _) = result else { return XCTFail("Expected a failed open") }
        XCTAssertEqual(code, -32005)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }

    func testWritableButUnreadableQueueRefusesToAppend() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("inbox-pending.jsonl")
        let original = Data("unfinished".utf8)
        try original.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: file.path)
        XCTAssertThrowsError(try Data(contentsOf: file))
        let result = AppendToInboxWriter(directory: directory, client: client).write(note)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertEqual(try Data(contentsOf: file), original)
        guard case .failure(let code, let message) = result else { return XCTFail("Cannot verify the last row") }
        XCTAssertEqual(code, -32005)
        XCTAssertTrue(message.contains("retry this save verbatim"))
    }

    func testSaveAfterPartialRowStartsOnItsOwnLine() throws {
        try checkNextSave(after: Data(#"{"content":"interrupted"#.utf8))
    }

    func testSaveAfterMissingTerminatorPreservesBothRows() throws {
        try checkNextSave(after: Data(#"{"content":"previous","status":"ok"}"#.utf8))
    }

    private func checkNextSave(after previous: Data) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("inbox-pending.jsonl")
        try previous.write(to: file)
        let writer = AppendToInboxWriter(directory: directory, client: client)
        guard case .success = writer.write(note) else { return XCTFail("Expected the next save to succeed") }
        let lines = try Data(contentsOf: file).split(separator: 0x0a, omittingEmptySubsequences: false)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines.first, previous)
        XCTAssertEqual(lines.last, Data())
        guard lines.count == 3 else { return }
        let saved = try JSONDecoder().decode([String: String].self, from: lines[1])
        XCTAssertEqual(saved["content"], note.content)
        XCTAssertEqual(saved["status"], "ok")
    }

    func testAppendsOnlyToTemporaryInboxAndRedactsPausedContent() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = AppendToInboxWriter(directory: directory, client: client)
        guard case .success(let time) = writer.write(note),
              case .success = writer.write(note, status: "paused_by_user") else {
            return XCTFail("Expected two rows in the temporary inbox")
        }

        let file = directory.appendingPathComponent("inbox-pending.jsonl")
        let data = try Data(contentsOf: file)
        XCTAssertEqual(data.last, 0x0a)
        XCTAssertEqual(data.filter { $0 == 0x0a }.count, 2)
        let rows = try data.split(separator: 0x0a).map { try JSONDecoder().decode([String: String].self, from: $0) }
        XCTAssertEqual(rows.map { $0["status"] }, ["ok", "paused_by_user"])
        let saved = try XCTUnwrap(rows.first)
        XCTAssertEqual(saved["ts"], time)
        XCTAssertEqual(saved["client_name"], client.name)
        XCTAssertEqual(saved["client_version"], client.version)
        XCTAssertEqual(saved["title"], note.title)
        XCTAssertEqual(saved["content"], note.content)
        XCTAssertEqual(rows.last?["content"], "")
        XCTAssertNil(rows.last?["title"])
    }
}
