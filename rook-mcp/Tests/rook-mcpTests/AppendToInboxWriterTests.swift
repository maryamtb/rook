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
