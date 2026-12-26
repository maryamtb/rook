import Foundation
import Darwin

/// One row of `inbox-pending.jsonl`. Rook reads the same format, so keep field
/// names in sync.
struct InboxRow: Encodable {
    let ts: String
    /// Per-append unique id. `ts` is second-precision, so concurrent appends in
    /// the same wall-clock second collide; the drain's replay-dedup keys on this
    /// instead so distinct rows in a burst are never mistaken for replays.
    let rowId: String
    let tool: String = "appendToInbox"
    var content: String
    var title: String?
    let clientName: String
    let clientVersion: String
    let status: String

    func encoded(using encoder: JSONEncoder) throws -> Data {
        // A refused save is an audit event. Never queue its note.
        var row = self
        if status != "ok" {
            row.content = ""
            row.title = nil
        }
        return try encoder.encode(row)
    }
}

struct AppendToInboxWriter {
    let directory: URL?
    let client: ClientInfo

    enum Result {
        case success(timestamp: String)
        case failure(code: Int, message: String)
    }

    private static let encoder: JSONEncoder = {
        let encoder: JSONEncoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()
    private static let isoFormatter: ISO8601DateFormatter = ISO8601DateFormatter()

    func write(_ note: AppendToInboxArgs, status: String = "ok") -> Result {
        guard let directory else {
            return .failure(code: -32001, message: "entitlement_unavailable: containerURL nil")
        }
        let timestamp = Self.isoFormatter.string(from: Date())
        let row = InboxRow(
            ts: timestamp,
            rowId: UUID().uuidString,
            content: note.content,
            title: note.title,
            clientName: client.name,
            clientVersion: client.version,
            status: status
        )
        guard let rowData = try? row.encoded(using: Self.encoder) else {
            return .failure(code: -32005, message: "store_write_failed: encode")
        }
        let path = directory.appendingPathComponent("inbox-pending.jsonl").path
        return Self.append(rowData + Data([0x0a]), to: path, timestamp: timestamp)
    }

    private static func append(_ line: Data, to pendingPath: String, timestamp: String) -> Result {
        // An open queued on O_EXLOCK can wake on the rotated inode.
        // Check the path again while holding the lock.
        var fd: Int32 = -1
        var st: stat = stat()
        var attempts = 0
        while true {
            fd = open(pendingPath, O_RDWR | O_APPEND | O_CREAT | O_NOFOLLOW | O_EXLOCK, 0o600)
            if fd < 0 {
                return .failure(code: -32005, message: "store_write_failed: open: \(errnoMsg()). Check inbox access, then retry this save verbatim.")
            }
            if fstat(fd, &st) != 0 {
                close(fd)
                return .failure(code: -32005, message: "store_write_failed: fstat: \(errnoMsg())")
            }
            guard (st.st_mode & S_IFMT) == S_IFREG else {
                close(fd)
                return .failure(code: -32005, message: "store_write_failed: not a regular file")
            }
            var pathSt: stat = stat()
            if stat(pendingPath, &pathSt) == 0, pathSt.st_ino == st.st_ino, pathSt.st_dev == st.st_dev {
                break
            }
            flock(fd, LOCK_UN)
            close(fd)
            attempts += 1
            if attempts >= 10 {
                return .failure(code: -32005, message: "store_write_failed: rotation contention; retry this save verbatim")
            }
        }
        defer { close(fd) }
        defer { flock(fd, LOCK_UN) }

        guard let record = separate(line, from: fd, size: st.st_size) else {
            return .failure(code: -32005, message: "store_write_failed: Cannot read the last inbox byte. Check inbox access, then retry this save verbatim.")
        }
        return flush(record, to: fd, timestamp: timestamp)
    }

    private static func separate(_ line: Data, from fd: Int32, size: off_t) -> Data? {
        guard size > 0 else { return line }
        var last: UInt8 = 0
        guard pread(fd, &last, 1, size - 1) == 1 else { return nil }
        // A short write can leave the previous row without its line feed.
        return last == 0x0a ? line : Data([0x0a]) + line
    }

    private static func flush(_ line: Data, to fd: Int32, timestamp: String) -> Result {
        let written: Int = line.withUnsafeBytes { ptr -> Int in
            Darwin.write(fd, ptr.baseAddress, ptr.count)
        }
        if written < 0 {
            return .failure(code: -32005, message: "store_write_failed: write: \(errnoMsg())")
        }
        guard written == line.count else {
            return .failure(code: -32005, message: "store_write_failed: short write")
        }

        if fcntl(fd, F_FULLFSYNC) != 0 {
            return .failure(code: -32005, message: "store_write_failed: F_FULLFSYNC: \(errnoMsg())")
        }

        return .success(timestamp: timestamp)
    }

    private static func errnoMsg() -> String {
        String(cString: strerror(errno))
    }
}
