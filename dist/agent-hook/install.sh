#!/bin/sh
#
# Install the Ghostty coding-agent activity hook into Claude Code and Codex.
#
# This copies ghostty-agent-hook.sh into your Ghostty config directory and
# merges the necessary hook entries into ~/.claude/settings.json and
# ~/.codex/hooks.json, preserving any existing settings and user-defined hooks.
# Re-running is safe and idempotent (it replaces only the entries it previously
# installed).
#
# Usage:  sh dist/agent-hook/install.sh
#
# After installing, restart any running `claude` or `codex` sessions for the
# hooks to take effect.

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ghostty"
CLAUDE_HOOK_DEST="$CONFIG_DIR/claude-agent-hook.sh"
CODEX_HOOK_DEST="$CONFIG_DIR/codex-agent-hook.sh"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
CODEX_HOME_DIR="${CODEX_HOME:-$HOME/.codex}"
CODEX_HOOKS="$CODEX_HOME_DIR/hooks.json"

if ! command -v python3 >/dev/null 2>&1; then
  echo "error: python3 is required to merge ~/.claude/settings.json" >&2
  exit 1
fi

mkdir -p "$CONFIG_DIR" "$HOME/.claude" "$CODEX_HOME_DIR"
cp "$SCRIPT_DIR/ghostty-agent-hook.sh" "$CLAUDE_HOOK_DEST"
cp "$SCRIPT_DIR/ghostty-agent-hook.sh" "$CODEX_HOOK_DEST"
chmod +x "$CLAUDE_HOOK_DEST" "$CODEX_HOOK_DEST"

python3 - "$CLAUDE_SETTINGS" "$CLAUDE_HOOK_DEST" <<'PY'
import json, sys

settings_path, cmd = sys.argv[1], sys.argv[2]

try:
    with open(settings_path) as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
except json.JSONDecodeError:
    print("error: ~/.claude/settings.json is not valid JSON; aborting", file=sys.stderr)
    sys.exit(1)

if not isinstance(data, dict):
    print("error: ~/.claude/settings.json is not a JSON object; aborting", file=sys.stderr)
    sys.exit(1)

hooks = data.setdefault("hooks", {})

# (event name, matcher-or-None). Tool events use a "*" matcher.
events = [
    ("SessionStart", None),
    ("SessionEnd", None),
    ("UserPromptSubmit", None),
    ("Stop", None),
    ("SubagentStop", None),
    ("Notification", None),
    ("PreToolUse", "*"),
    ("PostToolUse", "*"),
]

def is_ours(defn):
    handlers = defn.get("hooks", [])
    if not isinstance(handlers, list):
        return False
    return any(
        h.get("command", "") == cmd or "claude-agent-hook.sh" in h.get("command", "")
        for h in handlers
        if isinstance(h, dict)
    )

def make_entry(matcher):
    entry = {"hooks": [{"type": "command", "command": cmd}]}
    if matcher is not None:
        entry["matcher"] = matcher
    return entry

for name, matcher in events:
    lst = hooks.get(name)
    if not isinstance(lst, list):
        lst = []
        hooks[name] = lst
    # Drop any entries we installed previously, then append a fresh one.
    lst[:] = [d for d in lst if not (isinstance(d, dict) and is_ours(d))]
    lst.append(make_entry(matcher))

with open(settings_path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")

print("Installed Ghostty agent hooks into", settings_path)
PY

python3 - "$CODEX_HOOKS" "$CODEX_HOOK_DEST" <<'PY'
import json, sys

hooks_path, cmd = sys.argv[1], sys.argv[2]

try:
    with open(hooks_path) as f:
        data = json.load(f)
except FileNotFoundError:
    data = {}
except json.JSONDecodeError:
    print("error: ~/.codex/hooks.json is not valid JSON; aborting", file=sys.stderr)
    sys.exit(1)

if not isinstance(data, dict):
    print("error: ~/.codex/hooks.json is not a JSON object; aborting", file=sys.stderr)
    sys.exit(1)

hooks = data.setdefault("hooks", {})
if not isinstance(hooks, dict):
    print("error: ~/.codex/hooks.json hooks field is not a JSON object; aborting", file=sys.stderr)
    sys.exit(1)

# (event name, matcher-or-None). Omitted matchers match all occurrences.
events = [
    ("SessionStart", None),
    ("UserPromptSubmit", None),
    ("PreToolUse", "*"),
    ("PermissionRequest", "*"),
    ("PostToolUse", "*"),
    ("PreCompact", "*"),
    ("PostCompact", "*"),
    ("SubagentStart", "*"),
    ("SubagentStop", "*"),
    ("Stop", None),
]

def is_ours(defn):
    handlers = defn.get("hooks", [])
    if not isinstance(handlers, list):
        return False
    return any(
        h.get("command", "") == cmd
        or "codex-agent-hook.sh" in h.get("command", "")
        or "ghostty-agent-hook.sh" in h.get("command", "")
        for h in handlers
        if isinstance(h, dict)
    )

def make_entry(matcher):
    entry = {"hooks": [{"type": "command", "command": cmd, "timeout": 5}]}
    if matcher is not None:
        entry["matcher"] = matcher
    return entry

for name, matcher in events:
    lst = hooks.get(name)
    if not isinstance(lst, list):
        lst = []
        hooks[name] = lst
    # Drop any entries we installed previously, then append a fresh one.
    lst[:] = [d for d in lst if not (isinstance(d, dict) and is_ours(d))]
    lst.append(make_entry(matcher))

with open(hooks_path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")

print("Installed Ghostty agent hooks into", hooks_path)
PY

echo "Claude hook script: $CLAUDE_HOOK_DEST"
echo "Codex hook script: $CODEX_HOOK_DEST"
echo "Done. Restart any running 'claude' or 'codex' sessions for the hooks to take effect."
echo "For Codex, run /hooks and trust the new Ghostty hook if prompted."
