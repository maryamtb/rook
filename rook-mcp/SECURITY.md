# Security Policy

## Trust Boundary

`rook-mcp` runs as a child process of an MCP client (Claude Desktop, Cursor, Claude Code, Codex, Gemini CLI, etc.). The client invokes `tools/call` with content the agent generated. The server treats that content as untrusted input: sanitize, bound, rate-limit, audit.

## Inbox Flow

`rook-mcp` writes new rows to the inbox file. Rook drains them into the user's inbox. The diagram below shows the full lifecycle of one `append_to_inbox` call.

```mermaid
sequenceDiagram
    participant Agent as MCP Client
    participant MCP as rook-mcp
    participant Pending as inbox-pending.jsonl
    participant Rook as Rook app

    Agent->>MCP: tools/call append_to_inbox
    Note over MCP: sanitize<br/>rate-limit<br/>pause check
    MCP->>Pending: open with O_EXLOCK (lock + open in one step)
    MCP->>Pending: append JSON row
    MCP->>Pending: F_FULLFSYNC (force to disk)
    MCP->>Pending: close
    MCP-->>Agent: queued on this Mac
    Note over Rook: Later (FSEvent or poll)
    Rook->>Pending: rename → inbox-pending.processing.jsonl
    alt Import succeeds
        Rook->>Rook: persist accepted saves in the inbox
        Rook->>Pending: delete processing file
    else Batch cannot be read or saved
        Rook->>Pending: retain batch for the next launch
    end
```

## Input Sanitization

Every `append_to_inbox` call passes through `MCPSanitizer`:

- **Title**: strip control characters, trim whitespace, reject if empty, truncate to 200 characters.
- **Content**: strip null bytes, reject if empty, reject if longer than 100,000 characters.

Rook formats supported Markdown when displaying saved content.

## Rate Limit

Rolling 60-second window: at most 100 writes in any 60-second period, per `rook-mcp` process. Defends against a runaway agent calling `tools/call` in a loop.

Each spawned process counts independently. Two MCP clients running at the same time (Cursor and Claude Code, for example) each have their own count, by design.

## Pause Flag

When a validated `append_to_inbox` request encounters `mcp-paused.flag`, the helper returns `-32003 paused`. The 1.3.8 helper attempts to record the refusal with the client name, version, time and status. It omits the title and clears the body before writing that row.

## App group access

The Mac app and the signed helper in `Rook.app/Contents/Helpers/` share an app group. Use this bundled helper to deliver notes. macOS controls access to the shared directory. Resolving a path does not prove that a process can write there.

The writer returns `-32001` when it has no inbox directory and `-32005` when it cannot write the file. The unit tests supply these conditions directly. They do not establish which processes macOS permits to write.

## Inbox append

The helper checks the inbox file before acknowledging a save.

- The writer refuses a symlink at the final path component and checks that the opened file is regular.
- After acquiring the exclusive lock it compares the file and device identifiers with the pending path. If the app rotated the file while the writer waited, the writer retries on the new path.
- While holding the lock it checks the last byte of a nonempty file and adds a missing line feed before the next record. If the check fails, it refuses the append.
- The writer checks the byte count and requires `F_FULLFSYNC` to succeed before acknowledging a save.

## Parent Exit Cleanup

The server watches its parent process and exits when the parent exits:

```swift
DispatchSource.makeProcessSource(identifier: parentPid, eventMask: .exit, ...)
```

If the parent crashes without closing its end of stdin, the EOF we normally rely on never arrives, and `readLine` would block forever. Watching the parent's PID directly gives a backup exit signal that doesn't depend on the pipe.

## Sandbox

The bundled helper runs under the macOS app sandbox (`com.apple.security.app-sandbox = true`). It uses its app group entitlement to access the shared container. The helper performs the following operations there.

- appends saves to `inbox-pending.jsonl`
- writes one collection at a time to `inbox-collection-review.json`, for you to review
- keeps one marker file per agent session, so Rook Town can show it
- reads your pause, off, Town and save suggestion settings

## Plugin Hooks

The [plugin script](../rook-plugin/scripts/rook) passes four fields to the helper: the event name, session ID, subagent ID and subagent type. It drops prompts, replies and file paths first. Rook Town markers hold the session ID, a hash of each subagent ID, the subagent type and a count of finished subagents.

When save suggestions are on, the prompt hook adds a short instruction asking the agent to offer useful answers. The agent then sends the answer to the helper, and it's saved only if you accept.

## Reporting a Vulnerability

Use GitHub's [private vulnerability reporting](https://docs.github.com/en/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability) on this repository (Security tab → "Report a vulnerability"). Please do not file public issues for security findings.

Include the client, Rook version and steps to reproduce with synthetic data. Keep personal notes, prompts and credentials out of the report.
