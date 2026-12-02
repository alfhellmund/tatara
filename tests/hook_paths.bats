#!/usr/bin/env bats
# Projekt-Hook-Registrierung muss Pfade mit Leerzeichen vertragen.
# Claude Code reicht "command" als String an eine Shell (sh -c; unter Windows
# Git Bash). Ein ungequotetes $CLAUDE_PROJECT_DIR wird dort am Leerzeichen
# zerlegt — der Hook laeuft dann still nicht.

# Welches Skript geprueft wird: Default tatara, fuer die universelle Fassung
# TATARA_UNDER_TEST=<pfad>/tatara-universal setzen.
TATARA="${TATARA_UNDER_TEST:-$(cd "$BATS_TEST_DIRNAME/.." && pwd)/tatara}"

# Liest den command-Wert aus tpl_claude_settings_json (ohne jq, JSON-Escapes \" aufgeloest).
_project_hook_command() {
    bash -c "main(){ :; }; source '$TATARA'; tpl_claude_settings_json" \
        | sed -n 's/^ *"command": "\(.*\)"$/\1/p' | sed 's/\\"/"/g'
}

@test "HOOKPATH-1: Projekt-Hook laeuft, wenn der Projektpfad ein Leerzeichen enthaelt" {
    local proj="$BATS_TEST_TMPDIR/Max Mustermann/proj"
    mkdir -p "$proj/.claude/hooks"
    printf '#!/bin/sh\necho hook-gestartet\n' > "$proj/.claude/hooks/post-commit-verify.sh"
    chmod +x "$proj/.claude/hooks/post-commit-verify.sh"
    local cmd; cmd="$(_project_hook_command)"
    [ -n "$cmd" ] || { echo "command nicht gefunden"; false; }
    run env CLAUDE_PROJECT_DIR="$proj" sh -c "$cmd"
    [ "$status" -eq 0 ] || { echo "Exit $status, command: $cmd, Output: $output"; false; }
    [ "$output" = "hook-gestartet" ] || { echo "Hook nicht gestartet, command: $cmd, Output: $output"; false; }
}

@test "HOOKPATH-2: settings.json-Vorlage bleibt gueltiges JSON" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    run bash -c "main(){ :; }; source '$TATARA'; tpl_claude_settings_json | jq -e '.hooks.PostToolUse[0].hooks[0].command'"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [ "$output" = '"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/post-commit-verify.sh"' ] || { echo "Output: $output"; false; }
}
