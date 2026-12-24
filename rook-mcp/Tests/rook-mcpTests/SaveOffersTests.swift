import Foundation
import XCTest
@testable import rook_mcp

final class SaveOffersTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let call = JSONRPCID.int(13)
    private let answer: [String: JSONValue] = ["action": .string("accept"), "content": .object(["save": .string("Yes")])]

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try MCPSaveSuggestions(enabled: true, topics: [.explanations]).save(in: directory)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func session(_ version: String = "2025-06-18", capability: JSONValue = .object([:])) -> SaveOffers? {
        let params = InitializeParams(clientInfo: nil, protocolVersion: version, capabilities: ["elicitation": capability])
        return SaveOffers(directory: directory, mode: "--inline-chat", params: params)
    }

    private func draft(_ body: String = "Original", title: String = "Example") -> JSONValue {
        .object(["title": .string(title), "content": .string(body), "topic": .string("explanations")])
    }

    private func response(_ offers: SaveOffers) throws -> [String: JSONValue] {
        let request = offers.begin(id: call, arguments: draft())
        guard case .object(let fields) = request, let id = fields["id"] else {
            throw CocoaError(.coderInvalidValue)
        }
        return ["id": id, "jsonrpc": .string("2.0"), "result": .object(answer)]
    }

    func testOnlyFormCapableConnections() throws {
        XCTAssertNil(session("2024-11-05"))
        XCTAssertNil(session(capability: .object(["url": .object([:])])))
        XCTAssertNil(session(capability: .bool(true)))
        XCTAssertNotNil(session("2025-11-25", capability: .object(["form": .object([:])])))
        try MCPSaveSuggestions(enabled: false).save(in: directory)
        XCTAssertNil(session())
    }

    func testOnlyExplicitInlineSessionsCanOfferAndConfirmSaves() throws {
        let params = InitializeParams(clientInfo: nil, protocolVersion: "2025-06-18", capabilities: ["elicitation": .object([:])])
        for base in [[], ["--town"], ["--town-inbox"]] {
            let manual = try XCTUnwrap(Constants.server(in: directory, arguments: base))
            XCTAssertNil(SaveOffers(directory: manual.directory, mode: manual.mode, params: params), "\(base)")
            let inline = try XCTUnwrap(Constants.server(in: directory, arguments: base + ["--inline-chat"]))
            let offers = try XCTUnwrap(SaveOffers(directory: inline.directory, mode: inline.mode, params: params), "\(base)")
            var declined = try response(offers)
            declined["result"] = .object(["action": .string("decline")])
            XCTAssertNil(try XCTUnwrap(offers.resolve(declined)).note)
            let accepted = try response(offers)
            XCTAssertEqual(offers.resolve(accepted)?.note?.content, "Original")
            XCTAssertNil(offers.resolve(accepted))
        }
    }

    func testInvalidFlagOrderNeverEnablesOffersOrFallsBackToTheGroup() {
        let id = UUID().uuidString
        for args in [["--town", id, "--inline-chat"], ["--town-inbox", "--inline-chat", "--inline-chat"],
                     ["--town-subagent", id, "codex", "--inline-chat"], ["--save-suggestion"],
                     ["--save-suggestion", "other"], ["--save-suggestion", "codex-inline", "--inline-chat"],
                     ["--inline-chat", "--town"], ["--inline-chat", id]] {
            XCTAssertNil(Constants.inbox(in: directory, arguments: args), "\(args)")
            XCTAssertNil(Constants.server(in: directory, arguments: args), "\(args)")
        }
    }

    func testOptOutAlsoRemovesTheToolAfterInitialization() throws {
        let offers = try XCTUnwrap(session())
        XCTAssertEqual(offers.availableTool?.name, "offer_to_save")
        try MCPSaveSuggestions(enabled: false).save(in: directory)
        XCTAssertNil(offers.availableTool)
        XCTAssertNil(offers.begin(id: call, arguments: draft()))
    }

    func testOnlyMatchedYesConsumesTheOriginalOnce() throws {
        let offers = try XCTUnwrap(session())
        let reply = try response(offers)
        XCTAssertNil(offers.begin(id: .int(23), arguments: draft("Other")))
        var stale = reply
        stale["id"] = .string("unrelated")
        XCTAssertNil(offers.resolve(stale))
        let accepted = try XCTUnwrap(offers.resolve(reply))
        XCTAssertEqual(accepted.id, call)
        XCTAssertEqual(accepted.note?.content, "Original")
        XCTAssertEqual(accepted.note?.title, "Example")
        XCTAssertNil(offers.resolve(reply))
        let fresh = try response(offers)
        XCTAssertNotEqual(fresh["id"], reply["id"])
        offers.cancel(call)
        XCTAssertNil(offers.resolve(fresh))
    }

    func testInvalidOrDeclinedResponsesCannotBeReplayed() throws {
        let offers = try XCTUnwrap(session())
        let invalid: [JSONValue] = [.null, .object([:]), .object(["action": .string("accept")]),
            .object(["action": .string("accept"), "content": .object([:])]),
            .object(["action": .string("accept"), "content": .object(["save": .string("Skip")])]),
            .object(["action": .string("decline"), "content": .object(["save": .string("Yes")])]),
            .object(["action": .string("cancel")])]
        for value in invalid {
            let valid = try response(offers)
            var reply = valid
            reply["result"] = value
            XCTAssertNil(try XCTUnwrap(offers.resolve(reply)).note)
            XCTAssertNil(offers.resolve(valid))
        }
        var failed = try response(offers)
        failed["error"] = .object([:])
        XCTAssertNil(try XCTUnwrap(offers.resolve(failed)).note)
    }

    func testClaudeButtonsRequireExplicitAcceptanceOfTheMatchingForm() throws {
        let params = InitializeParams(clientInfo: ClientInfo(name: "claude-code", version: "2.1.353"),
                                      protocolVersion: "2025-11-25", capabilities: ["elicitation": .object(["form": .object([:])])])
        let offers = try XCTUnwrap(SaveOffers(directory: directory, mode: "--inline-chat", params: params))
        let tool = try XCTUnwrap(offers.availableTool)
        XCTAssertTrue(tool.description.contains("Never retry or call append_to_inbox for this offer"))
        guard case .object(let form) = offers.begin(id: call, arguments: draft()),
              case .object(let fields) = form["params"] else { return XCTFail("Missing Claude confirmation") }
        XCTAssertEqual(fields["requestedSchema"], .object(["type": .string("object"), "properties": .object([:])]))
        let accept = JSONValue.object(["action": .string("accept"), "content": .object([:])])
        let reply: [String: JSONValue] = ["jsonrpc": .string("2.0"), "id": try XCTUnwrap(form["id"]), "result": accept]
        XCTAssertEqual(offers.resolve(reply)?.note?.content, "Original")
        XCTAssertNil(offers.resolve(reply))
        let invalid: [JSONValue] = [.object(answer), .object(["action": .string("accept")]),
            .object(["action": .string("accept"), "content": .object(["save": .string("Skip")])]),
            .object(["action": .string("decline"), "content": .object([:])]),
            .object(["action": .string("cancel"), "content": .object([:])])]
        for result in invalid {
            var declined = try response(offers)
            declined["result"] = result
            XCTAssertNil(try XCTUnwrap(offers.resolve(declined)).note)
        }
    }

    func testRecheckChoicesAfterShowingTheMenu() throws {
        let offers = try XCTUnwrap(session())
        let reply = try response(offers)
        try MCPSaveSuggestions(enabled: true, topics: [.code]).save(in: directory)
        XCTAssertNil(try XCTUnwrap(offers.resolve(reply)).note)
        XCTAssertNil(offers.begin(id: call, arguments: draft()))
    }

    func testOrdinaryHyphenatedTextStillQualifies() throws {
        let offers = try XCTUnwrap(session())
        XCTAssertNil(offers.begin(id: call, arguments: draft("sk-example")))
        XCTAssertNotNil(offers.begin(id: call, arguments: draft("Use task-based concurrency.")))
    }

    func testUnsafeOrOversizedOffersCannotPrompt() throws {
        let offers = try XCTUnwrap(session())
        let maxBody = String(repeating: "a", count: SaveOffers.limit)
        let maxTitle = String(repeating: "b", count: 80)
        for body in ["", "   ", "a\u{0}b", "token = DEMO", maxBody + "x"] {
            XCTAssertNil(offers.begin(id: call, arguments: draft(body)))
        }
        for title in ["", "  ", "first\nsecond", "name\u{202e}fake", "API_KEY=example", maxTitle + "x"] {
            XCTAssertNil(offers.begin(id: call, arguments: draft(title: title)))
        }
        XCTAssertNil(offers.begin(id: nil, arguments: draft()))
        XCTAssertNotNil(offers.begin(id: call, arguments: draft(maxBody, title: maxTitle)))
    }
}
