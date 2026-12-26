import Foundation

final class SaveOffers {
    static let limit = 32 * 1024

    struct Note: Decodable {
        let title: String
        let content: String
        let topic: MCPSaveSuggestions.Topic

        var valid: Bool {
            guard title.utf8.count <= 320, title.count <= 80,
                  title.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil,
                  MCPSanitizer.sanitizeTitle(title) == title else { return false }
            guard content.utf8.count <= SaveOffers.limit, !content.contains("\0"),
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            return !SaveSuggestionHook.containsCredential((title + "\n" + content).lowercased())
        }
    }

    struct Decision {
        let id: JSONRPCID
        let note: Note?
    }

    private struct Pending {
        let token = UUID().uuidString
        let id: JSONRPCID
        let note: Note
    }

    private let directory: URL
    private let schema: JSONValue
    private let confirmation: JSONValue
    private var pending: Pending?
    let version: String

    init?(directory: URL?, mode: String?, params: InitializeParams?) {
        guard mode == "--inline-chat", let directory, let version = params?.protocolVersion,
              ["2025-06-18", "2025-11-25"].contains(version),
              case .object(let modes) = params?.capabilities?["elicitation"],
              modes.isEmpty || modes["form"] == .object([:]),
              SaveSuggestionHook.activeTopics(in: directory) != nil else { return nil }
        self.directory = directory
        self.version = version
        if params?.clientInfo?.name == "claude-code" {
            schema = .object(["type": .string("object"), "properties": .object([:])])
            confirmation = .object([:])
        } else {
            schema = Self.choiceSchema
            confirmation = .object(["save": .string("Yes")])
        }
    }

    var availableTool: ToolDescriptor? {
        SaveSuggestionHook.activeTopics(in: directory) == nil ? nil : Self.tool
    }

    static let tool = ToolDescriptor(
        name: "offer_to_save",
        description: "After showing a useful answer, offer it to the user once. Rook saves only after confirmation. Never retry or call append_to_inbox for this offer.",
        inputSchema: InputSchema(properties: [
            "title": SchemaProperty(type: "string", description: "Short plain subject, up to 80 characters. Omit private details."),
            "content": SchemaProperty(type: "string", description: "The entire answer already displayed, verbatim Markdown, up to 32 KiB. Never include the question."),
            "topic": SchemaProperty(type: "string", description: "One selected topic ID from the current Rook hook.")
        ], required: ["title", "content", "topic"]),
        annotations: ToolAnnotations(title: "Offer to save to Rook", readOnlyHint: false, destructiveHint: false,
                                     idempotentHint: false, openWorldHint: false)
    )

    func begin(id: JSONRPCID?, arguments: JSONValue?) -> JSONValue? {
        guard pending == nil, let id, id != .null,
              let note = try? arguments?.decode(as: Note.self), note.valid,
              SaveSuggestionHook.activeTopics(in: directory)?.contains(note.topic) == true else { return nil }
        let offer = Pending(id: id, note: note)
        pending = offer
        return .object([
            "jsonrpc": .string("2.0"), "id": .string(offer.token), "method": .string("elicitation/create"),
            "params": .object(["message": .string("Save “\(note.title)” to Rook?"), "requestedSchema": schema])
        ])
    }

    private static let choiceSchema = JSONValue.object([
        "type": .string("object"), "required": .array([.string("save")]),
        "properties": .object(["save": .object([
            "type": .string("string"), "title": .string("Rook"), "enum": .array([.string("Yes"), .string("Skip")])
        ])])
    ])

    func resolve(_ message: [String: JSONValue]) -> Decision? {
        guard let offer = pending, message["id"] == .string(offer.token) else { return nil }
        pending = nil
        guard message["jsonrpc"] == .string("2.0"), message["error"] == nil, message["method"] == nil,
              case .object(let result) = message["result"], result["action"] == .string("accept"),
              result["content"] == confirmation,
              SaveSuggestionHook.activeTopics(in: directory)?.contains(offer.note.topic) == true
        else { return Decision(id: offer.id, note: nil) }
        return Decision(id: offer.id, note: offer.note)
    }

    func cancel(_ id: JSONRPCID) {
        if pending?.id == id { pending = nil }
    }

    func supersede() -> JSONRPCID? {
        defer { pending = nil }
        return pending?.id
    }
}
