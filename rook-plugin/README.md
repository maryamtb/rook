# Rook for Codex and Claude Code

See your Codex and Claude Code sessions, and their subagents, in Rook Town. Ask an agent to "Save this to Rook" and the answer arrives in your AI Inbox.

Requires [Rook for Mac](https://userook.app) 1.3.8 or later. The plugin checks `/Applications/Rook.app`, then `~/Applications/Rook.app`, then Spotlight. It skips older copies and copies whose bundled helper version differs from the app. If no compatible copy is available, install the latest Rook and reconnect.

Run the command for your client.

```sh
codex plugin marketplace add maryamtb/rook && codex plugin add rook@rook
claude plugin marketplace add maryamtb/rook && claude plugin install rook@rook
```

Codex asks you to approve the hooks once. Town, saving and save suggestions each have their own switch in Rook, under Connect. The helper has no tool for reading your notes. The hooks pass session and agent details to Rook and omit prompts, replies and file paths. Saves and save offers send their text separately. See [what the helper receives](../rook-mcp/SECURITY.md#plugin-hooks).
