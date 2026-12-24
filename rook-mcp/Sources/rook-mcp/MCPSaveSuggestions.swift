import Foundation

struct MCPSaveSuggestions: Codable, Equatable {
    enum Topic: String, CaseIterable, Codable, Sendable {
        case fixes, code, explanations, decisions, plans

        var label: String {
            switch self {
            case .fixes: "Solutions and debugging fixes"
            case .code: "Reusable code snippets"
            case .explanations: "Technical explanations"
            case .decisions: "Project decisions"
            case .plans: "Plans and checklists"
            }
        }
    }

    private static let file = "mcp-save-suggestions.json"
    var enabled = false
    var topics: Set<Topic> = [.fixes, .code, .explanations]

    static func load(from directory: URL?) throws -> Self {
        guard let directory else { throw CocoaError(.fileReadNoPermission) }
        do {
            let data = try Data(contentsOf: directory.appendingPathComponent(file))
            return try JSONDecoder().decode(Self.self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return Self()
        }
    }

    func save(in directory: URL?) throws {
        guard let directory else { throw CocoaError(.fileWriteNoPermission) }
        try JSONEncoder().encode(self).write(to: directory.appendingPathComponent(Self.file), options: .atomic)
    }
}
