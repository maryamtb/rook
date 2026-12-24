import CryptoKit
import Darwin
import Foundation

// One marker per agent session, however many sessions share a process.
final class TownSession {
    let descriptor: Int32
    private let marker: URL

    init?(_ file: URL) {
        var descriptor = TownConnection.lock(file)
        if descriptor < 0, errno == EEXIST {
            Self.removeStaleMarker(file)
            descriptor = TownConnection.lock(file)
        }
        guard descriptor >= 0 else { return nil }
        self.descriptor = descriptor
        marker = file
    }

    deinit {
        if TownLaunch.matches(marker, descriptor: descriptor) { unlink(marker.path) }
        close(descriptor)
    }

    // Stays until the session ends, which removes the marker, or its app exits.
    func wait(for host: pid_t) {
        let done = DispatchSemaphore(value: 0)
        let file = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .delete, queue: .global())
        let process = DispatchSource.makeProcessSource(identifier: host, eventMask: .exit, queue: .global())
        file.setEventHandler { done.signal() }
        process.setEventHandler { done.signal() }
        file.resume()
        process.resume()
        // Either may have happened before the watch began.
        guard TownLaunch.matches(marker, descriptor: descriptor), kill(host, 0) == 0 || errno == EPERM else { return }
        done.wait()
    }

    private static func removeStaleMarker(_ file: URL) {
        // An abandoned marker may still have a Town reader. Only a live session holds it exclusively.
        let stale = open(file.path, O_RDONLY | O_SHLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard stale >= 0 else { return }
        defer { close(stale) }
        // Wait for Town to finish any pending unlink before checking the name and reusing it.
        let cleanup = open(file.deletingLastPathComponent().path,
                           O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK)
        guard cleanup >= 0 else { return }
        defer { close(cleanup) }
        if TownLaunch.matches(file, descriptor: stale) { unlink(file.path) }
    }
}

enum TownHook {
    private static let inputLimit = 1024 * 1024

    static func run() {
        guard let launch = Constants.launch, let input = readInput() else { return }
        if case .hold(_, let host) = launch.role {
            // The hook that started this may be cleaned up with its own group.
            setsid()
            hold(input, launch: launch)?.wait(for: host)
        } else {
            receive(input, launch: launch)
        }
    }

    static func hold(_ input: Data, launch: TownLaunch) -> TownSession? {
        guard case .hold(let client, _) = launch.role, launch.enabled, input.count <= inputLimit,
              let event = try? JSONDecoder().decode(Session.self, from: input) else { return nil }
        return TownSession(launch.marker(for: client, session: event.session_id))
    }

    private static func readInput() -> Data? {
        var stream = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        var data = Data()
        while data.count <= inputLimit {
            let remaining = Int32((deadline - ProcessInfo.processInfo.systemUptime) * 1000)
            guard remaining > 0, poll(&stream, 1, remaining) > 0 else { return nil }
            // FileHandle.read(upToCount:) can wait for the full count even after poll reports data.
            let count = Darwin.read(stream.fd, &buffer, min(buffer.count, inputLimit + 1 - data.count))
            guard count > 0 else { return count == 0 ? data : nil }
            data.append(buffer, count: count)
        }
        return nil
    }

    static func receive(_ input: Data, launch: TownLaunch, patience: TimeInterval = 2) {
        guard case .event(let client) = launch.role, input.count <= inputLimit,
              let session = try? JSONDecoder().decode(Session.self, from: input) else { return }
        let file = launch.marker(for: client, session: session.session_id)
        if session.hook_event_name == "SessionEnd" {
            unlink(file.path)
            return
        }
        guard let event = try? JSONDecoder().decode(Event.self, from: input),
              event.hook_event_name == .stop || launch.enabled,
              !event.agent_id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // A first subagent can arrive while its session is still being marked.
        let deadline = ProcessInfo.processInfo.systemUptime + (event.hook_event_name == .start ? patience : 0)
        while !record(event, in: file, launch: launch), ProcessInfo.processInfo.systemUptime < deadline { usleep(20_000) }
    }

    private static func record(_ event: Event, in file: URL, launch: TownLaunch) -> Bool {
        let descriptor = open(file.path, O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        guard TownLaunch.matches(file, descriptor: descriptor),
              flock(descriptor, LOCK_SH | LOCK_NB) == -1, errno == EWOULDBLOCK else { return false }
        event.apply(to: descriptor, launch: launch)
        return true
    }

    private struct Session: Decodable {
        let hook_event_name: String
        let session_id: UUID
    }

    private struct Event: Decodable {
        enum Kind: String, Decodable {
            case start = "SubagentStart"
            case stop = "SubagentStop"
        }

        let hook_event_name: Kind
        let agent_id: String
        let agent_type: String?

        private var role: String {
            guard let agent_type, agent_type.utf8.count <= 48,
                  agent_type.caseInsensitiveCompare(agent_id) != .orderedSame, UUID(uuidString: agent_type) == nil,
                  agent_type.range(of: #"\A[A-Za-z0-9_:-]+\z"#, options: .regularExpression) != nil,
                  !SaveSuggestionHook.containsCredential(agent_type.lowercased()) else { return "Subagent" }
            return agent_type
        }

        func apply(to descriptor: Int32, launch: TownLaunch) {
            let hash = SHA256.hash(data: Data(agent_id.utf8)).map { String(format: "%02x", $0) }.joined()
            let key = "com.userook.town." + hash
            if hook_event_name == .stop {
                guard fremovexattr(descriptor, key, 0) == 0, launch.enabled else { return }
                countStop(on: descriptor)
                return
            }
            let size = flistxattr(descriptor, nil, 0, 0)
            guard size >= 0, size + key.utf8.count + 1 <= 64 * 1024 else { return }
            _ = Data(role.utf8).withUnsafeBytes {
                fsetxattr(descriptor, key, $0.baseAddress, $0.count, 0, 0)
            }
        }

        private func countStop(on descriptor: Int32) {
            // The parent owns the file lock. An exclusive attribute creation serializes
            // writers on this marker without waiting on other sessions' cleanup.
            let counting = "com.userook.town.counting"
            let incomplete = "com.userook.town.incomplete"
            let deadline = ProcessInfo.processInfo.systemUptime + 0.25
            while fsetxattr(descriptor, counting, "1", 1, 0, XATTR_CREATE) != 0 {
                guard errno == EEXIST, ProcessInfo.processInfo.systemUptime < deadline else {
                    fsetxattr(descriptor, incomplete, "1", 1, 0, 0)
                    return
                }
                if fgetxattr(descriptor, incomplete, nil, 0, 0, 0) >= 0 { return }
                usleep(1_000)
            }
            defer { fremovexattr(descriptor, counting, 0) }
            guard fgetxattr(descriptor, incomplete, nil, 0, 0, 0) < 0, errno == ENOATTR else { return }
            let key = "com.userook.town.stopped"
            guard let next = nextCount(on: descriptor, key: key),
                  fsetxattr(descriptor, key, next, next.utf8.count, 0, 0) == 0 else {
                fsetxattr(descriptor, incomplete, "1", 1, 0, 0)
                return
            }
        }

        private func nextCount(on descriptor: Int32, key: String) -> String? {
            var bytes = [UInt8](repeating: 0, count: 10)
            let length = fgetxattr(descriptor, key, &bytes, bytes.count, 0, 0)
            guard length >= 0 || errno == ENOATTR || errno == ERANGE else { return nil }
            let digits = bytes.prefix(max(0, length))
            let valid = digits.allSatisfy { (48...57).contains($0) }
            let previous = valid ? Int32(String(decoding: digits, as: UTF8.self)) ?? 0 : 0
            return String(previous == .max ? previous : previous + 1)
        }
    }
}
