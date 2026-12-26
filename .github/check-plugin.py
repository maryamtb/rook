import json
import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLUGIN = ROOT / "rook-plugin"
CLAUDE_COMMAND = "${CLAUDE_PLUGIN_ROOT}/scripts/rook"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def check_manifests():
    market = read(ROOT / ".claude-plugin/marketplace.json")
    sources = [p["source"] for p in market["plugins"] if p["name"] == "rook"]
    require(market["name"] == "rook" and sources == ["./rook-plugin"], "Expected rook@rook in ./rook-plugin")
    claude = read(PLUGIN / ".claude-plugin/plugin.json")
    codex = read(PLUGIN / ".codex-plugin/plugin.json")
    require(claude["name"] == codex["name"] == "rook", "Client plugin names must match rook@rook")
    version = claude["version"]
    require(isinstance(version, str) and version.strip() and version == codex["version"],
            "Expected matching nonempty client versions")
    require(codex["hooks"] == "./hooks/hooks.json", "Codex must use the shared hooks")
    require(codex["mcpServers"]["rook-app"]["cwd"] == ".", "Run the Codex command from the plugin root")
    servers = read(PLUGIN / ".mcp.json")["mcpServers"]
    for manifest, command in [(servers, CLAUDE_COMMAND), (codex["mcpServers"], "./scripts/rook")]:
        server = manifest["rook-app"]
        require(server["command"] == command and server["args"] == ["mcp"], f"Check {command} mcp")


def check_hooks():
    hooks = read(PLUGIN / "hooks/hooks.json")["hooks"]
    events = {"SessionStart": "session", "UserPromptSubmit": "prompt", "SessionEnd": "event",
              "SubagentStart": "subagent", "SubagentStop": "event"}
    require(hooks.keys() == events.keys(), "Check the set of plugin hook events")
    for event, action in events.items():
        actions = [(h["type"], h["command"]) for group in hooks[event] for h in group["hooks"]]
        expected = ("command", f'"{CLAUDE_COMMAND}" {action}')
        require(actions == [expected], f"Unexpected {event} command")


if __name__ == "__main__":
    check_manifests()
    check_hooks()
    launcher = PLUGIN / "scripts/rook"
    require(os.access(launcher, os.X_OK), "The Rook launcher must be executable")
    subprocess.run(["/bin/sh", "-n", launcher], check=True)
    print("Checked rook@rook manifests, hooks and launcher")
