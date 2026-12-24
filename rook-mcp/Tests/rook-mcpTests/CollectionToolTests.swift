import XCTest
@testable import rook_mcp

final class CollectionToolTests: XCTestCase {
    typealias Proposal = MCPCollectionProposal

    func testDescriptorAndInput() throws {
        XCTAssertTrue(CollectionTool.receipt.contains("MCP"))
        XCTAssertTrue(CollectionTool.receipt.contains("No notes saved"))
        XCTAssertTrue(CollectionTool.refusal(.busy).1.contains("MCP"))
        let descriptor = CollectionTool.descriptor
        XCTAssertEqual(descriptor.name, "save_collection")
        XCTAssertTrue(descriptor.description.contains("Never retry"))
        XCTAssertEqual(descriptor.inputSchema.properties["notes"]?.items?.required, ["title", "content"])
        let note: JSONValue = .object(["title": .string("One"), "content": .string("## Plan"), "folder": .string("QA")])
        var input: [String: JSONValue] = ["title": .string("Release"), "notes": .array([note])]
        let proposal = try CollectionTool.make(.object(input), client: "Codex")
        XCTAssertEqual(proposal.draft.notes.first?.folder, "QA")
        input["target"] = .string("personal")
        XCTAssertThrowsError(try CollectionTool.make(.object(input), client: "Claude"))
        input["target"] = nil
        input["notes"] = .array([note, .object(["title": .string("x"), "content": .string("x"), "id": .int(2)])])
        XCTAssertThrowsError(try CollectionTool.make(.object(input), client: "Claude"))
        XCTAssertTrue(CollectionTool.refusal(.size).1.contains("Do not summarize"))
    }

    func testTrashIsReservedOnlyForNotebookNames() throws {
        let note = Proposal.Draft.Entry(title: "Trash", content: "How to restore a note")
        try Proposal.Draft(title: "Restore", notes: [note]).validate()
        XCTAssertThrowsError(try Proposal.Draft(title: "Trash", notes: [note]).validate())
        var grouped = note
        grouped.folder = "Trash"
        XCTAssertThrowsError(try Proposal.Draft(title: "Restore", notes: [grouped]).validate())
    }

    func testBounds() throws {
        let label = String(repeating: "🐦", count: 200)
        let note = Proposal.Draft.Entry(title: label, content: String(repeating: "a", count: 4_000))
        let full = Proposal.Draft(title: label, notes: Array(repeating: note, count: 25))
        try full.validate()
        XCTAssertThrowsError(try Proposal.Draft(title: label, notes: []).validate())
        XCTAssertThrowsError(try Proposal.Draft(title: label, notes: full.notes + [note]).validate())
        for name in ["", " \n", "One\nTwo", label + "x"] {
            XCTAssertThrowsError(try Proposal.Draft(title: name, notes: [note]).validate())
        }
        for body in ["\0", " ", String(repeating: "a", count: 100_001)] {
            XCTAssertThrowsError(try Proposal.Draft(title: "x", notes: [.init(title: "t", content: body)]).validate())
        }
    }

    func testWireLimitAndStaleReview() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let id = UUID()
        func proposal(_ body: String) -> Proposal {
            Proposal(id: id, client: "Codex", draft: .init(title: "P", notes: [.init(title: "T", content: body)]))
        }
        let overhead = try JSONEncoder().encode(proposal("")).count
        let fragment = "🇨🇦"
        let count = (Proposal.limit - overhead) / fragment.utf8.count
        let body = String(repeating: fragment, count: count) + String(repeating: "x", count: (Proposal.limit - overhead) % fragment.utf8.count)
        XCTAssertEqual(try JSONEncoder().encode(proposal(body)).count, Proposal.limit)
        XCTAssertThrowsError(try proposal(body + "x").submit(in: dir))
        try proposal(body).submit(in: dir)
        XCTAssertThrowsError(try proposal("different").resolve(in: dir) { XCTFail("Changed content") })
        XCTAssertEqual(try Proposal.pending(in: dir), proposal(body))
    }

    func testMalformedPendingFileDoesNotBlockLaterReviews() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent(Proposal.filename)
        try Data("{".utf8).write(to: path)
        XCTAssertNil(try Proposal.pending(in: dir))
        let draft = Proposal.Draft(title: "Next", notes: [.init(title: "T", content: "Private")])
        let proposal = Proposal(id: UUID(), client: "Codex", draft: draft)
        try proposal.submit(in: dir)
        try proposal.resolve(in: dir) {
            XCTAssertThrowsError(try Proposal.pending(in: dir))
            XCTAssertTrue(FileManager.default.fileExists(atPath: path.path))
        }
    }

    func testPrivateHandoffAndDismiss() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let draft = Proposal.Draft(title: "Project", notes: [.init(title: "title", content: "private")])
        let first = Proposal(id: UUID(), client: "Codex", draft: draft)
        let next = Proposal(id: UUID(), client: "Claude", draft: draft)
        let url = dir.appendingPathComponent(Proposal.filename)
        for flag in [DisabledFlag.fileName, PauseFlag.fileName] {
            let marker = dir.appendingPathComponent(flag)
            try Data().write(to: marker)
            XCTAssertThrowsError(try first.submit(in: dir))
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            try FileManager.default.removeItem(at: marker)
        }
        try first.submit(in: dir)
        XCTAssertThrowsError(try next.submit(in: dir))
        XCTAssertEqual(try Proposal.pending(in: dir), first)
        XCTAssertThrowsError(try next.resolve(in: dir) { XCTFail("Wrong review") })
        XCTAssertThrowsError(try first.resolve(in: dir) { throw CocoaError(.fileWriteUnknown) })
        XCTAssertEqual(try Proposal.pending(in: dir), first)
        try first.resolve(in: dir) {}
        XCTAssertNil(try Proposal.pending(in: dir))
        try next.submit(in: dir)
        XCTAssertEqual(try Proposal.pending(in: dir), next)
    }
}
