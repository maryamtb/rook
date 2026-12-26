import XCTest
@testable import rook_mcp

final class SaveSuggestionTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func instructions() throws -> String? {
        let result = AppendToInboxHandler.initialization(in: directory, mode: "--inline-chat")
        let data = try JSONEncoder().encode(result)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return object["instructions"] as? String
    }

    func testChoicesAreOptInAndSurviveDisabling() throws {
        var preferences = try MCPSaveSuggestions.load(from: directory)
        XCTAssertFalse(preferences.enabled)
        XCTAssertEqual(preferences.topics, [.fixes, .code, .explanations])
        XCTAssertNil(try instructions())
        preferences.enabled = true
        preferences.topics = [.decisions, .plans]
        try preferences.save(in: directory)
        let message = try XCTUnwrap(instructions())
        XCTAssertTrue(message.contains("explicitly requests"))
        XCTAssertFalse(message.contains("checklists"))
        preferences.enabled = false
        try preferences.save(in: directory)
        XCTAssertNil(try instructions())
        XCTAssertEqual(try MCPSaveSuggestions.load(from: directory), preferences)
        XCTAssertThrowsError(try preferences.save(in: nil))
        XCTAssertThrowsError(try preferences.save(in: directory.appendingPathComponent("missing")))
    }

    func testOrdinaryConnectionsRemainManualWhenSuggestionsAreOn() throws {
        try MCPSaveSuggestions(enabled: true).save(in: directory)
        XCTAssertNil(AppendToInboxHandler.initialization(in: directory, mode: nil).instructions)
        let params = InitializeParams(clientInfo: nil, protocolVersion: "2025-11-25", capabilities: ["elicitation": .object([:])])
        XCTAssertNil(SaveOffers(directory: directory, mode: nil, params: params))
    }

    func testInactiveOrDamagedPreferencesNeverInstructTheAgent() throws {
        var preferences = MCPSaveSuggestions()
        preferences.enabled = true
        preferences.topics = []
        try preferences.save(in: directory)
        XCTAssertNil(try instructions())
        preferences.topics = [.code]
        try preferences.save(in: directory)
        for flag in ["mcp-disabled.flag", "mcp-paused.flag"] {
            let url = directory.appendingPathComponent(flag)
            try Data().write(to: url)
            XCTAssertNil(try instructions())
            try FileManager.default.removeItem(at: url)
            XCTAssertNotNil(try instructions())
        }
        let file = directory.appendingPathComponent("mcp-save-suggestions.json")
        try Data(#"{"enabled":true,"topics":["code","unrecognized"]}"#.utf8).write(to: file)
        XCTAssertNil(try instructions())
    }
}

extension SaveSuggestionTests {
    private func submission(_ fields: [String: String] = [:]) throws -> Data {
        let event = ["hook_event_name": "UserPromptSubmit", "session_id": "PRIVATE_SESSION",
                     "prompt": "PRIVATE_PROMPT", "cwd": "/PRIVATE_DIRECTORY"]
        return try JSONEncoder().encode(event.merging(fields) { _, new in new })
    }

    func testInlineOfferIsOnlyContextForTheAnsweringAgent() throws {
        let input = try submission()
        XCTAssertNil(SaveSuggestionHook.inlineContext(input, in: directory))
        try MCPSaveSuggestions(enabled: true, topics: [.explanations, .plans]).save(in: directory)
        let server = AppendToInboxHandler.initialization(in: directory, mode: "--inline-chat")
        let instructions = try XCTUnwrap(server.instructions)
        for phrase in ["this turn", "explicitly requests", "offer_to_save", "only the replacement", "ask which part", "never retry"] {
            XCTAssertTrue(instructions.contains(phrase), phrase)
        }
        let data = try XCTUnwrap(SaveSuggestionHook.inlineContext(input, in: directory))
        let object = try JSONDecoder().decode([String: [String: String]].self, from: data)
        XCTAssertEqual(Array(object.keys), ["hookSpecificOutput"])
        let output = try XCTUnwrap(object["hookSpecificOutput"])
        XCTAssertEqual(output.count, 2)
        XCTAssertEqual(output["hookEventName"], "UserPromptSubmit")
        let guidance = try XCTUnwrap(output["additionalContext"])
        for phrase in ["explanations", "checklists", "offer_to_save", "verbatim", "sensitive", "append_to_inbox"] {
            XCTAssertTrue(guidance.contains(phrase), phrase)
        }
        for excluded in ["PRIVATE_", "debugging", "code snippets", "decisions", "♜", "Choose what to save", "Y or y", "╭─"] {
            XCTAssertFalse(guidance.contains(excluded), excluded)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["mcp-save-suggestions.json"])
    }

    func testInlineContextRequiresAnActiveTopLevelSubmission() throws {
        try MCPSaveSuggestions(enabled: true).save(in: directory)
        for change in [["agent_id": "sub"], ["session_id": ""], ["hook_event_name": "Stop"]] {
            XCTAssertNil(try SaveSuggestionHook.inlineContext(submission(change), in: directory))
        }
        XCTAssertNil(SaveSuggestionHook.inlineContext(Data([255]), in: directory))
        let big = try submission(["prompt": String(repeating: "a", count: 131072)])
        XCTAssertNil(SaveSuggestionHook.inlineContext(big, in: directory))
        try Data().write(to: directory.appendingPathComponent("mcp-paused.flag"))
        XCTAssertNil(try SaveSuggestionHook.inlineContext(submission(), in: directory))
    }
}
