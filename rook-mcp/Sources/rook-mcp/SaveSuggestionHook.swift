import Foundation

enum SaveSuggestionHook {
    private static let inputLimit = 128 * 1024

    static func activeTopics(in directory: URL?) -> Set<MCPSaveSuggestions.Topic>? {
        guard let directory,
              !FileManager.default.fileExists(atPath: directory.appendingPathComponent(DisabledFlag.fileName).path),
              !FileManager.default.fileExists(atPath: directory.appendingPathComponent(PauseFlag.fileName).path),
              let choices = try? MCPSaveSuggestions.load(from: directory),
              choices.enabled, !choices.topics.isEmpty else { return nil }
        return choices.topics
    }

    static func run() {
        guard let directory = Constants.inbox else { return }
        var input = Data()
        while input.count <= inputLimit {
            guard let part = try? FileHandle.standardInput.read(upToCount: inputLimit + 1 - input.count),
                  !part.isEmpty else { break }
            input.append(part)
        }
        if let data = inlineContext(input, in: directory) { FileHandle.standardOutput.write(data) }
    }

    static func containsCredential(_ text: String) -> Bool {
        let markers = ["private key-----", "api_key", "api-key:", "authorization:", "bearer "]
        let credential = #"\bsk-|(?:password|passwd|token|secret|api[ _-]?key|authorization)["']?\s*[:=]"#
        return markers.contains(where: text.contains) || text.range(of: credential, options: .regularExpression) != nil
    }

    private struct Submission: Decodable {
        let hook_event_name: String
        let session_id: String
        let agent_id: String?
    }

    static func inlineContext(_ input: Data, in directory: URL?) -> Data? {
        guard input.count <= inputLimit, let active = activeTopics(in: directory),
              let event = try? JSONDecoder().decode(Submission.self, from: input),
              event.hook_event_name == "UserPromptSubmit", event.agent_id == nil,
              !event.session_id.isEmpty else { return nil }
        let topics = MCPSaveSuggestions.Topic.allCases.filter(active.contains).map {
            $0.rawValue + " (" + ($0 == .explanations ? "including comparisons" : $0.label.lowercased()) + ")"
        }
        let guidance = """
        Rook inline hook for this turn only. For a useful answer worth reusing in one of these topics \
        (\(topics.joined(separator: ", "))), show the entire answer to the user first, then call offer_to_save \
        once if available. Pass its verbatim Markdown, a brief plain subject and the selected topic ID. \
        Judge by meaning. Skip sensitive content, progress, questions, acknowledgments, saves and strict formats. \
        Rook handles the question and saving. Never print an offer, retry, or call append_to_inbox for this offer. \
        If unavailable or skipped, finish quietly. Do not repeat the answer.
        """
        return try? JSONEncoder().encode(["hookSpecificOutput": [
            "hookEventName": event.hook_event_name, "additionalContext": guidance
        ]])
    }
}
