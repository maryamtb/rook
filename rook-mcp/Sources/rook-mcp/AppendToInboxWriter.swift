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
        // O_EXLOCK locks the file in the same step that opens it — but that
        // atomicity does NOT cover a QUEUED open: the path resolves to the
        // inode before blocking on the lock, so if Rook rotates
        // inbox-pending → inbox-processing while we wait, we wake holding a
        // lock on the RENAMED file and our row is deleted with it. After
        // acquiring the lock, confirm the path still names our inode;
        // otherwise retry against the fresh pending file.
        var fd: Int32 = -1
        var st: stat = stat()
        var attempts = 0
        while true {
            fd = open(pendingPath, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_EXLOCK, 0o600)
            if fd < 0 {
                return .failure(code: -32005, message: "store_write_failed: open: \(errnoMsg())")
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

        return flush(line, to: fd, timestamp: timestamp)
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
