import Foundation

enum Constants {
    #if DEBUG
    static let groupID: String = "group.com.userook.rook.dev"
    #else
    static let groupID: String = "AMKQ4HTK35.group.com.userook.rook"
    #endif

    private static var group: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    static var launch: TownLaunch? {
        TownLaunch(in: group, arguments: Array(CommandLine.arguments.dropFirst()))
    }

    static var inbox: URL? {
        inbox(in: group, arguments: Array(CommandLine.arguments.dropFirst()))
    }

    static var server: (directory: URL, mode: String?)? {
        server(in: group, arguments: Array(CommandLine.arguments.dropFirst()))
    }

    static func server(in group: URL?, arguments: [String]) -> (directory: URL, mode: String?)? {
        guard let directory = inbox(in: group, arguments: arguments) else { return nil }
        return (directory, arguments.first { $0 == "--inline-chat" })
    }

    static func inbox(in group: URL?, arguments: [String]) -> URL? {
        guard let group else { return nil }
        var args = arguments[...]
        switch args.popFirst() {
        case nil: return group
        case "--inline-chat": return args.isEmpty ? group : nil
        case "--town-inbox":
            if args.first == "--inline-chat" { args.removeFirst() }
        case "--save-suggestion":
            guard let client = args.popFirst(), ["codex-inline", "claude-inline"].contains(client) else { return nil }
        default: return TownLaunch(in: group, arguments: arguments)?.directory
        }
        return destination(in: group, arguments: args)
    }

    fileprivate static func destination(in group: URL, arguments: ArraySlice<String>) -> URL? {
        guard !arguments.isEmpty else { return group }
        #if DEBUG
        guard arguments.count == 1, let id = arguments.first.flatMap(UUID.init(uuidString:)) else { return nil }
        let directory = group.appendingPathComponent("Town-\(id.uuidString)", isDirectory: true)
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        return directory
        #else
        return nil
        #endif
    }
}

struct TownLaunch {
    enum Role: Equatable {
        case connection
        // Codex terminals can share one process, so each hook names its own session.
        case hold(client: String, host: pid_t)
        case event(client: String)
    }

    let directory: URL
    let role: Role

    init?(in group: URL?, arguments: [String]) {
        guard let group else { return nil }
        var args = arguments[...]
        let mode = args.popFirst()
        switch mode {
        case "--town":
            role = .connection
            if args.first == "--inline-chat" { args.removeFirst() }
        case "--town-hold", "--town-event":
            guard let client = args.popFirst(), ["codex", "claude"].contains(client) else { return nil }
            if mode == "--town-event" {
                role = .event(client: client)
            } else {
                guard let host = args.popFirst().flatMap(pid_t.init), host > 1 else { return nil }
                role = .hold(client: client, host: host)
            }
        default: return nil
        }
        guard let inbox = Constants.destination(in: group, arguments: args) else { return nil }
        directory = inbox
    }

    var enabled: Bool {
        // Saving has its own switches. This one is "Show agents in Town".
        !FileManager.default.fileExists(atPath: directory.appendingPathComponent("town-hidden.flag").path)
    }

    func marker(for client: String, session: UUID) -> URL {
        directory.appendingPathComponent("\(session.uuidString).\(client).townsession")
    }

    static func matches(_ file: URL, descriptor: Int32) -> Bool {
        var info = stat()
        var current = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_size == 0, info.st_nlink == 1,
              lstat(file.path, &current) == 0 else { return false }
        return current.st_dev == info.st_dev && current.st_ino == info.st_ino
    }
}
