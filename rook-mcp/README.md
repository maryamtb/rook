# rook-mcp

A Model Context Protocol server that saves text into the [Rook](https://userook.app) notes app on macOS. Speaks stdio JSON-RPC 2.0. It can save to Rook but has no tool for reading your notes.

When an MCP client (Claude Desktop, Cursor, Claude Code, Codex, Gemini CLI, etc.) calls `append_to_inbox`, this server writes a JSON line to a shared macOS app-group container. Rook adds accepted saves to your inbox. Several saves can share a daily note.

## Plugin

The [Rook plugin](../rook-plugin/README.md) sets up this server in Codex and Claude Code, and adds hooks that show your sessions in Rook Town and suggest answers to save. It needs Rook 1.3.8 or later.

## Install

`rook-mcp` is included inside `Rook.app` at `Contents/Helpers/rook-mcp.app`. Install Rook from [userook.app](https://userook.app), then point your MCP client at the bundled binary. For manual connections, check that the path points to Rook 1.3.8 or later.

```
/Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp
```

### Claude Desktop

`~/Library/Application Support/Claude/claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "rook": {
      "command": "/Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp"
    }
  }
}
```

### Cursor

`~/.cursor/mcp.json`:

```json
{
  "mcpServers": {
    "rook": {
      "command": "/Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp"
    }
  }
}
```

### Claude Code

Install with user scope so the server is available from any directory:

```
claude mcp add rook -s user /Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp
```

### Codex

```
codex mcp add rook -- /Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp
```

Or add it manually to `~/.codex/config.toml`:

```toml
[mcp_servers.rook]
command = "/Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp"
```

### Gemini CLI

`~/.gemini/settings.json`:

```json
{
  "mcpServers": {
    "rook": {
      "command": "/Applications/Rook.app/Contents/Helpers/rook-mcp.app/Contents/MacOS/rook-mcp"
    }
  }
}
```

Gemini CLI prompts for trust on first use of the server.

## Tools

### `append_to_inbox`

Saves text to the user's Rook notes app. The model should call this when the user asks to save, capture, remember, jot down, note, log, add, or stash something in Rook.

**Input:**

| Field | Type | Required | Notes |
|-------|------|----------|-------|
| `content` | string | yes | The text to save. Up to 100,000 characters. |
| `title` | string | no | Short heading shown above the content. Up to 200 characters. |

The response `Saved to Rook inbox under "Test".` confirms that the helper wrote the entry to the local inbox queue. Rook imports queued entries when it runs.

### `save_collection`

Sends one new project of 1 to 25 notes to Rook. The proposal is stored locally for review. Rook creates the notes only if you accept it.

### `offer_to_save`

Asks whether to save an answer you have already seen. It's available only when save suggestions are on in Rook and the client supports forms. Rook saves the answer only if you accept.

### Errors

| Code | Slug | Meaning |
|------|------|---------|
| -32600 | invalid request | Missing or wrong `jsonrpc` version, or method called before `initialize` |
| -32001 | entitlement_unavailable | The helper could not access its inbox or complete the request |
| -32002 | rate_limited | More than 100 writes in the last 60 seconds |
| -32003 | paused | MCP is paused in Rook |
| -32004 | input_invalid | Content or title failed validation, or params had wrong shape |
| -32005 | store_write_failed | File write to the inbox failed, or the content is too long |
| -32006 | disabled | MCP is turned off in Rook |
| -32007 | busy | Another collection is waiting for review |

## Building

Use macOS 14 or later and Swift 5.9 or later. Run these commands at the repository root.

```sh
swift build -c release --package-path rook-mcp
swift test --package-path rook-mcp
```

The tests use temporary directories and synthetic input. They do not exercise macOS app group permissions. For delivery to your notes, configure your client with the signed helper bundled with Rook. Standalone builds are for development and testing.

## Security

See [SECURITY.md](SECURITY.md) for the trust boundary, sanitizer, rate limit, pause flag, and vulnerability reporting policy.
