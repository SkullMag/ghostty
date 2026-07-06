#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:-"$ROOT/macos/build/Debug/Ghostty.app"}"

if [[ ! -d "$APP" ]]; then
  echo "Ghostty app not found: $APP" >&2
  echo "Build it first with: zig build -Doptimize=Debug" >&2
  exit 1
fi

if [[ "$(osascript -e 'tell application "System Events" to get UI elements enabled' 2>/dev/null || true)" != "true" ]]; then
  cat >&2 <<'EOF'
macOS Accessibility automation is not enabled.

Enable it in:
  System Settings > Privacy & Security > Accessibility

Add/enable the terminal or editor app that is running this script/Codex.
In this session, Codex is running inside Ghostty, so enable Ghostty if unsure.
If this still fails, add /usr/bin/osascript directly. In the file picker,
press Cmd+Shift+G and enter /usr/bin/osascript.
Then rerun:
  scripts/validate-scrollback-mode.sh
EOF
  exit 2
fi

debug_bin="$APP/Contents/MacOS/ghostty"

run_osascript() {
  /usr/bin/osascript "$@"
}

run_case() {
  local name="$1"
  local command_keys="$2"
  local expected="$3"

  printf '' | pbcopy

  VALIDATION_COMMAND_KEYS="$command_keys" run_osascript <<'APPLESCRIPT'
on scrollbackHotkey()
  tell application "System Events"
    key code 4 using {command down, shift down}
  end tell
  delay 0.2
end scrollbackHotkey

on typeQuote()
  tell application "System Events"
    key code 39 using {shift down}
  end tell
  delay 0.1
end typeQuote

delay 0.3

set the clipboard to "printf 'prefix \"alpha beta\" suffix\n'"
tell application "System Events"
  keystroke "v" using {command down}
  key code 36
end tell
delay 0.5

scrollbackHotkey()
tell application "System Events"
  keystroke "k"
  delay 0.1
  keystroke "0"
  delay 0.1

  set keysToType to system attribute "VALIDATION_COMMAND_KEYS"
  repeat with i from 1 to length of keysToType
    set c to character i of keysToType
    if c is "\"" then
      my typeQuote()
    else
      keystroke c
      delay 0.1
    end if
  end repeat
end tell
delay 0.4
APPLESCRIPT

  local actual
  actual="$(pbpaste)"
  if [[ "$actual" != "$expected" ]]; then
    printf 'FAIL %s\nexpected: <%s>\nactual:   <%s>\n' "$name" "$expected" "$actual" >&2
    return 1
  fi

  printf 'PASS %s\n' "$name"
}

pkill -f "$debug_bin" 2>/dev/null || true
rm -f /tmp/ghostty-scrollback.log /tmp/ghostty-appkit-input.log
open -n "$APP"
sleep 1

run_case 'yi"' 'yi"' 'alpha beta'
run_case 'yt"' 'yt"' 'prefix '
