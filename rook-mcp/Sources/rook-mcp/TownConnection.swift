import Foundation
import Darwin

final class TownConnection {
    private let launch: TownLaunch
    private var client: String?
    private var marker: URL?
    private var descriptor: Int32 = -1

    init?(_ launch: TownLaunch?) {
        guard let launch, launch.role == .connection else { return nil }
        self.launch = launch
    }

    deinit {
        if let marker, TownLaunch.matches(marker, descriptor: descriptor) { unlink(marker.path) }
        if descriptor >= 0 { close(descriptor) }
    }

    func observe(_ request: JSONRPCRequest, data: Data) {
        guard descriptor < 0, request.jsonrpc == "2.0" else { return }
        switch request.method {
        case "initialize":
            client = Self.client(for: request)
        case "notifications/initialized":
            guard let client, Self.isNotification(data) else { return }
            occupy(client)
        default: break
        }
    }

    private static func isNotification(_ data: Data) -> Bool {
        // JSONRPCRequest decodes both an absent field and explicit null as nil.
        guard let fields = try? JSONDecoder().decode([String: JSONValue].self, from: data),
              fields["id"] == nil, fields["error"] == nil, fields["result"] == nil else { return false }
        switch fields["params"] {
        case nil, .object: return true
        default: return false
        }
    }

    private static func client(for request: JSONRPCRequest) -> String? {
        guard let id = request.id, id != .null,
              let params = try? request.params?.decode(as: InitializeParams.self),
              params.capabilities != nil, params.protocolVersion?.isEmpty == false,
              let info = params.clientInfo, !info.version.isEmpty else { return nil }
        switch info.name.lowercased() {
        case "codex", "codex-mcp-client", "codex_cli_rs": return "codex"
        case "claude-code": return "claude"
        case "cursor", "cursor-vscode": return "cursor"
        case "visual studio code", "vscode", "vs code": return "code"
        case "gemini", "gemini-cli", "gemini-cli-mcp-client": return "gemini"
        default: return nil
        }
    }

    private func occupy(_ client: String) {
        guard launch.enabled else { return }
        let file = launch.directory.appendingPathComponent("\(UUID().uuidString).\(client).town")
        descriptor = Self.lock(file)
        if descriptor >= 0 { marker = file }
    }

    // The empty file alone is never evidence of a live agent. A crash releases the lock.
    static func lock(_ file: URL) -> Int32 {
        open(file.path, O_CREAT | O_EXCL | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC | O_RDWR, 0o600)
    }
}
