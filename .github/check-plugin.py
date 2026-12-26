import json
import os
import plistlib
import subprocess
import tempfile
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


def mock_app(app, version, helper_version=None):
    helper = app / "Contents/Helpers/rook-mcp.app"
    executable = helper / "Contents/MacOS/rook-mcp"
    executable.parent.mkdir(parents=True, exist_ok=True)
    for bundle, identifier, number in [(app, "com.rook.app", version),
                                       (helper, "com.userook.rook.mcp", helper_version or version)]:
        info = {"CFBundleIdentifier": identifier, "CFBundleShortVersionString": number}
        (bundle / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    executable.write_text('#!/bin/sh\nprintf "%s\\n" "$0" "$*"\n')
    executable.chmod(0o700)
    return str(executable)


def isolated_launcher(launcher):
    source = launcher.read_text()
    require(source.count('"/Applications/Rook.app"') == source.count("/usr/bin/mdfind") == 1,
            "Isolate the launcher search paths before testing")
    script = source.replace('"/Applications/Rook.app"', '"$TEST_SYSTEM"')
    script = script.replace("/usr/bin/mdfind", "list_apps")
    return 'list_apps() { printf "%s\\n" "$TEST_SYSTEM" "$TEST_INDEXED"; }\n' + script


def check_selection(launcher, root):
    system = root / "Applications/Rook.app"
    home = root / "Test Home"
    personal = home / "Applications/Rook.app"
    indexed = root / "Renamed Rook.app"
    script = isolated_launcher(launcher)
    environment = {"HOME": str(home), "TEST_SYSTEM": str(system), "TEST_INDEXED": str(indexed)}

    def run(action):
        return subprocess.run(["/bin/sh", "-c", script, "rook", action], env=environment, cwd=root,
                              stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=5)

    def expect(expected):
        result = run("mcp")
        require(result.returncode == 0 and result.stdout.splitlines() == [expected, "--town-inbox --inline-chat"],
                f"Expected {expected}, got {result.stdout} {result.stderr}")

    mock_app(system, "1.3.7")
    expect(mock_app(personal, "1.3.8"))
    expect(mock_app(system, "1.3.10"))
    mock_app(system, "1.3.8", "1.3.7")
    mock_app(personal, "1.3.8beta")
    expect(mock_app(indexed, "1.4.0"))
    mock_app(system, "1.3.8")
    (system / "Contents/Helpers/rook-mcp.app/Contents/Info.plist").unlink()
    mock_app(personal, "1.3.8")
    (personal / "Contents/Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": "com.rook.app.dev", "CFBundleShortVersionString": "1.3.8"
    }))
    mock_app(indexed, "1.3.7")
    result = run("mcp")
    require(result.returncode != 0 and not result.stdout and "1.3.8" in result.stderr and "reconnect" in result.stderr,
            "When no copy qualifies, ask for Rook 1.3.8 or later without starting a helper")
    hook = run("prompt")
    require(hook.returncode == 0 and not hook.stdout and not hook.stderr, "Unavailable hooks must stay quiet")


if __name__ == "__main__":
    check_manifests()
    check_hooks()
    launcher = PLUGIN / "scripts/rook"
    require(os.access(launcher, os.X_OK), "The Rook launcher must be executable")
    subprocess.run(["/bin/sh", "-n", launcher], check=True)
    with tempfile.TemporaryDirectory() as directory:
        check_selection(launcher, Path(directory))
    print("Checked rook@rook manifests, hooks and launcher")
