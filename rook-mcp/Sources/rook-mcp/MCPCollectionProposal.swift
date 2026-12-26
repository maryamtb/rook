import Foundation
import Darwin

struct MCPCollectionProposal: Codable, Equatable, Identifiable {
    struct Draft: Codable, Equatable {
        struct Entry: Codable, Equatable {
            let title: String
            let content: String
            var folder: String?
        }

        let title: String
        let notes: [Entry]

        func validate() throws {
            guard (1...25).contains(notes.count) else { throw Failure.count }
            // Older Rook builds migrate any notebook named Trash to the global trash.
            guard title != "Trash", !notes.contains(where: { $0.folder == "Trash" }) else { throw Failure.reserved }
            guard Self.validName(title) else { throw Failure.label }
            var remaining = 100_000
            for entry in notes {
                guard Self.validName(entry.title), entry.folder.map(Self.validName) ?? true else { throw Failure.label }
                guard !entry.content.utf8.contains(0),
                      !entry.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.body }
                remaining -= entry.content.count
                guard remaining >= 0 else { throw Failure.size }
            }
        }

        static func validName(_ value: String) -> Bool {
            !value.isEmpty && value.count <= 200 &&
            value.trimmingCharacters(in: .whitespacesAndNewlines) == value &&
            value.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        }
    }

    enum Failure: Error {
        case count, label, reserved, body, size, busy, invalid, paused, disabled
    }

    static let filename = "inbox-collection-review.json"
    static let limit = 512 * 1024
    let id: UUID
    let client: String
    let draft: Draft

    static func checkAccess(in directory: URL) throws {
        let files = FileManager.default
        if files.fileExists(atPath: directory.appendingPathComponent("mcp-disabled.flag").path) { throw Failure.disabled }
        if files.fileExists(atPath: directory.appendingPathComponent("mcp-paused.flag").path) { throw Failure.paused }
    }

    func submit(in directory: URL) throws {
        try Self.checkAccess(in: directory)
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.limit else { throw Failure.size }
        try draft.validate()
        guard Draft.validName(client) else { throw Failure.label }
        let temporary = directory.appendingPathComponent(UUID().uuidString)
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try file.write(contentsOf: data)
        try file.synchronize()
        try file.close()
        try Self.checkAccess(in: directory)
        let target = directory.appendingPathComponent(Self.filename)
        guard renamex_np(temporary.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw Failure.busy }
            throw CocoaError(.fileWriteUnknown)
        }
    }

    static func pending(in directory: URL) throws -> Self? {
        try access(in: directory, reviewing: false) { _ in }
    }

    func resolve(in directory: URL, action: () throws -> Void) throws {
        let resolved = try Self.access(in: directory, reviewing: true) { current in
            guard current == self else { throw Failure.invalid }
            try action()
            try FileManager.default.removeItem(at: directory.appendingPathComponent(Self.filename))
        }
        guard resolved != nil else { throw Failure.invalid }
    }

    private static func access(in directory: URL, reviewing: Bool, action: (Self) throws -> Void) throws -> Self? {
        let path = directory.appendingPathComponent(filename).path
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_EXLOCK)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw Failure.busy }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              sameFile(path, info) else { throw Failure.invalid }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count == min(Int(info.st_size), limit + 1) else { throw Failure.invalid }
        guard data.count <= limit, let proposal = try? JSONDecoder().decode(Self.self, from: data),
              Draft.validName(proposal.client), (try? proposal.draft.validate()) != nil else {
            // Only discovery can reject a corrupt temporary offer. An active review
            // must never discard a replacement or a valid request after a failed save.
            guard !reviewing, sameFile(path, info), unlink(path) == 0 else { throw Failure.invalid }
            return nil
        }
        try action(proposal)
        return proposal
    }

    private static func sameFile(_ path: String, _ info: stat) -> Bool {
        var current = stat()
        return lstat(path, &current) == 0 && info.st_ino == current.st_ino && info.st_dev == current.st_dev
    }
}
