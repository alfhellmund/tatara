#!/usr/bin/env bash
# ~/.claude/hooks/stop-notification.sh
# Stop-Hook: benachrichtigt, wenn Claude eine Antwort abgeschlossen hat.

set -uo pipefail

# Der Stop-Input enthaelt u. a. cwd, session_id und last_assistant_message;
# fuer die Benachrichtigung reicht das Projekt (Basename des cwd).
input=$(cat)
cwd=$(echo "$input" | jq -r '.cwd // "unbekannt"')
project=$(basename "$cwd")

title="Claude Code fertig"
message="Antwort beendet in: ${project}"

if command -v osascript &>/dev/null; then
    osascript -e "display notification \"${message}\" \
        with title \"${title}\" sound name \"Glass\""
    exit 0
fi

if command -v notify-send &>/dev/null; then
    notify-send "$title" "$message"
    exit 0
fi

echo "[stop-hook] Kein Notification-Tool (osascript/notify-send)." >&2
exit 1
