import Foundation

enum CollectionTool {
    typealias Proposal = MCPCollectionProposal

    static let receipt = "Sent for review. Click the MCP icon in Rook and choose Review. No notes saved yet. Do not retry."

    static let descriptor = ToolDescriptor(
        name: "save_collection",
        description: """
        Only when explicitly asked to save an organized collection, send one new project for local review in \
        Rook’s AI Inbox. No access to existing notes. Use 1 to 25 notes, at most 100,000 content characters \
        total (512 KiB encoded), plain titles up to 200 characters, and one optional folder per note. Avoid Trash for project or folder names. \
        Keep supplied text verbatim unless asked to edit it. Never retry automatically or fall back to individual saves.
        """,
        inputSchema: InputSchema(properties: [
            "title": SchemaProperty(type: "string", description: "New project name"),
            "notes": SchemaProperty(type: "array", description: "Ordered notes", items: InputSchema(properties: [
                "title": SchemaProperty(type: "string", description: "Note title"),
                "content": SchemaProperty(type: "string", description: "Markdown note body"),
                "folder": SchemaProperty(type: "string", description: "Optional folder label. Omit for a top-level note.")
            ], required: ["title", "content"]))
        ], required: ["title", "notes"]),
        annotations: ToolAnnotations(title: "Send collection to Rook for review", readOnlyHint: false,
                                     destructiveHint: false, idempotentHint: false, openWorldHint: false)
    )

    static func call(id: JSONRPCID?, arguments: JSONValue?, in directory: URL?) {
        guard let id, id != .null else { return }
        guard let directory else {
            return Server.writeError(id: id, code: -32001, message: "Open Rook and check the MCP connection.")
        }
        do {
            try Proposal.checkAccess(in: directory)
            guard RateLimiter.check() else {
                return Server.writeError(id: id, code: -32002, message: "Too many requests. Wait for the user to retry.")
            }
            let proposal = try make(arguments, client: AppendToInboxHandler.clientName)
            try proposal.submit(in: directory)
            Server.writeResult(id: id, result: ToolsCallResult(content: [TextContent(text: receipt)]))
        } catch let failure as Proposal.Failure {
            let (code, message) = refusal(failure)
            Server.writeError(id: id, code: code, message: message)
        } catch {
            Server.writeError(id: id, code: -32001, message: "Check MCP Activity in Rook. Do not retry automatically.")
        }
    }

    static func make(_ arguments: JSONValue?, client: String) throws -> Proposal {
        guard case .object(let fields) = arguments, fields.count == 2,
              case .array(let rows) = fields["notes"] else { throw Proposal.Failure.invalid }
        guard (1...25).contains(rows.count) else { throw Proposal.Failure.count }
        for row in rows {
            guard case .object(let note) = row, case .string = note["title"], case .string = note["content"]
            else { throw Proposal.Failure.invalid }
            if note.count == 2 { continue }
            guard note.count == 3, case .string = note["folder"] else { throw Proposal.Failure.invalid }
        }
        guard let draft = try? arguments?.decode(as: Proposal.Draft.self) else { throw Proposal.Failure.invalid }
        return Proposal(id: UUID(), client: client, draft: draft)
    }

    static func refusal(_ failure: Proposal.Failure) -> (Int, String) {
        switch failure {
        case .disabled: (-32006, "MCP is disabled. Ask the user to check Rook Settings. Do not retry.")
        case .paused: (-32003, "MCP is paused. Wait for the user to resume in Rook. Do not retry.")
        case .busy: (-32007, "Check MCP Activity in Rook before sending another request. Do not retry.")
        case .count, .size:
            (-32005, "Use 1–25 notes, 100,000 characters total and 512 KiB encoded. Ask before splitting verbatim. Do not summarize.")
        case .reserved: (-32004, "Trash is reserved. Choose a different project or folder name.")
        case .label: (-32004, "Use plain, single-line names of 1–200 characters without surrounding spaces.")
        case .body: (-32004, "Provide nonempty Markdown for each note without NUL characters.")
        case .invalid: (-32004, "Provide title and notes with title, content and optional folder only. Omit destinations and IDs.")
        }
    }
}
