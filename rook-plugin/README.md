# Rook for Codex and Claude Code

See your Codex and Claude Code sessions, and their subagents, in Rook Town. Ask an agent to "Save this to Rook" and the answer arrives in your AI Inbox.

Needs the Rook app for Mac: https://userook.app

```sh
codex plugin marketplace add maryamtb/rook && codex plugin add rook@rook
claude plugin marketplace add maryamtb/rook && claude plugin install rook@rook
```

Codex asks you to approve the hooks once. Town, saving and save suggestions each have their own switch in Rook, under Connect. Agents cannot read your Rook notes. The hooks drop your prompts and the replies before they reach Rook, so it only gets text you save or are offered to save.
