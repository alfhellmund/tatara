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

# ------------------------------------------------------------------------------
# Globale Hooks: dieselbe Klasse, aber $HOME statt $CLAUDE_PROJECT_DIR.
# ------------------------------------------------------------------------------

# Ruft merge_global_hooks mit HOME=$1 auf (Skript gesourct, main laeuft nicht).
_merge() {
    HOME="$1" TATARA_LANG=de bash -c "source '$TATARA'; merge_global_hooks" 2>&1
}

_global_cmds() {
    jq -r '[.hooks[][].hooks[]?.command] | .[]' "$1/.claude/settings.json"
}

@test "HOOKPATH-3: globale Hook-Vorlage laeuft, wenn das Heimatverzeichnis ein Leerzeichen enthaelt" {
    local home="$BATS_TEST_TMPDIR/Max Mustermann"
    mkdir -p "$home/.claude/hooks"
    local h cmd
    for h in post-commit-verify.sh stop-absichtserklaerung.sh; do
        printf '#!/bin/sh\necho %s\n' "$h" > "$home/.claude/hooks/$h"
        chmod +x "$home/.claude/hooks/$h"
        cmd="$(bash -c "source '$TATARA'; tpl_global_hooks_json" | jq -r --arg h "$h" '[.[][].hooks[].command | select(endswith($h))][0]')"
        [ -n "$cmd" ] && [ "$cmd" != null ] || { echo "command fuer $h fehlt"; false; }
        run env HOME="$home" sh -c "$cmd"
        [ "$status" -eq 0 ] && [ "$output" = "$h" ] || { echo "$h: Exit $status, command: $cmd, Output: $output"; false; }
    done
}

@test "HOOKPATH-4: Altform \$HOME/... wird auf die gequotete Form gehoben, nicht verdoppelt" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    local home="$BATS_TEST_TMPDIR/home"
    mkdir -p "$home/.claude"
    cat > "$home/.claude/settings.json" <<'JSON'
{
  "model": "opus",
  "hooks": {
    "Stop": [ { "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/stop-absichtserklaerung.sh", "statusMessage": "alt" } ] } ],
    "PostToolUse": [
      { "matcher": "Bash", "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/post-commit-verify.sh" } ] },
      { "matcher": "Edit", "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/fremd.sh" } ] }
    ]
  }
}
JSON
    run _merge "$home"
    [ "$status" -eq 0 ] || { echo "Exit $status: $output"; false; }
    run _global_cmds "$home"
    echo "$output"
    [ "$(grep -c 'post-commit-verify.sh' <<<"$output")" -eq 1 ]
    [ "$(grep -c 'stop-absichtserklaerung.sh' <<<"$output")" -eq 1 ]
    grep -qx '"$HOME"/.claude/hooks/post-commit-verify.sh' <<<"$output"
    grep -qx '"$HOME"/.claude/hooks/stop-absichtserklaerung.sh' <<<"$output"
    # Fremder Hook bleibt wie er ist, auch in Altform
    grep -qx '$HOME/.claude/hooks/fremd.sh' <<<"$output"
    [ "$(jq -r .model "$home/.claude/settings.json")" = opus ]
    [ "$(jq -r '.hooks.Stop[0].hooks[0].statusMessage' "$home/.claude/settings.json")" = alt ]
}

@test "HOOKPATH-5: absolut eingetragener Hook bleibt stehen und wird nicht verdoppelt" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    local home="$BATS_TEST_TMPDIR/home"
    mkdir -p "$home/.claude"
    jq -n --arg home "$home" '{hooks: {
        Stop: [ {hooks: [ {type: "command", command: ($home + "/.claude/hooks/stop-absichtserklaerung.sh")} ]} ],
        PostToolUse: [ {matcher: "Bash", hooks: [ {type: "command", command: ($home + "/.claude/hooks/post-commit-verify.sh")} ]} ] }}' \
        > "$home/.claude/settings.json"
    # Erwartung aus der Fixture lesen: unter Git Bash setzt die MSYS-Umsetzung
    # das --arg fuer jq.exe in die C:/-Form um.
    local absolut
    absolut="$(jq -r '.hooks.PostToolUse[0].hooks[0].command' "$home/.claude/settings.json" | tr -d '\r')"
    run _merge "$home"
    [ "$status" -eq 0 ] || { echo "Exit $status: $output"; false; }
    run _global_cmds "$home"
    echo "$output"
    [ "$(grep -c 'post-commit-verify.sh' <<<"$output")" -eq 1 ]
    [ "$(grep -c 'stop-absichtserklaerung.sh' <<<"$output")" -eq 1 ]
    grep -qxF "$absolut" <<<"$output"
}

@test "HOOKPATH-6: neue settings.json bekommt die gequotete Form; zweiter Lauf aendert nichts" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    local home="$BATS_TEST_TMPDIR/home"
    mkdir -p "$home/.claude"
    run _merge "$home"
    [ "$status" -eq 0 ] || { echo "Exit $status: $output"; false; }
    run _global_cmds "$home"
    grep -qx '"$HOME"/.claude/hooks/post-commit-verify.sh' <<<"$output"
    cp "$home/.claude/settings.json" "$BATS_TEST_TMPDIR/erster-lauf.json"
    run _merge "$home"
    [ "$status" -eq 0 ] || { echo "Exit $status: $output"; false; }
    cmp -s "$home/.claude/settings.json" "$BATS_TEST_TMPDIR/erster-lauf.json" \
        || { diff "$BATS_TEST_TMPDIR/erster-lauf.json" "$home/.claude/settings.json"; false; }
}

@test "HOOKPATH-7: Snapshot schreibt Heimatpfade als gequotetes \"\$HOME\" in die Vorlage" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    is_win=0; case "$(uname -s)" in MINGW*|MSYS*) is_win=1 ;; esac
    [ "$is_win" -eq 0 ] || skip "Snapshot ist unter Windows abgeschaltet"
    local home="$BATS_TEST_TMPDIR/home" a h
    mkdir -p "$home/.claude/agents" "$home/.claude/hooks"
    printf '# Global\n' > "$home/.claude/CLAUDE.md"
    printf '# Workflow\n' > "$home/.claude/software-development-workflow.md"
    for a in architect architect-reviewer developer qa-reviewer security-reviewer test-writer; do
        printf -- '---\nname: %s\n---\n' "$a" > "$home/.claude/agents/$a.md"
    done
    for h in post-commit-verify.sh stop-absichtserklaerung.sh; do
        printf '#!/bin/sh\nexit 0\n' > "$home/.claude/hooks/$h"
    done
    jq -n --arg home "$home" '{hooks: {
        Stop: [ {hooks: [ {type: "command", command: ($home + "/.claude/hooks/stop-absichtserklaerung.sh")} ]} ],
        PostToolUse: [ {matcher: "Bash", hooks: [ {type: "command", command: "$HOME/.claude/hooks/post-commit-verify.sh"} ]} ] }}' \
        > "$home/.claude/settings.json"
    local copy="$BATS_TEST_TMPDIR/tatara_copy"
    cp "$TATARA" "$copy"
    run env HOME="$home" TATARA_LANG=de bash "$copy" --snapshot-globals </dev/null
    [ "$status" -eq 0 ] || { echo "Exit $status: $output"; false; }
    run bash -c "source '$copy'; tpl_global_hooks_json | jq -r '[.[][].hooks[].command] | .[]'"
    echo "$output"
    grep -qx '"$HOME"/.claude/hooks/stop-absichtserklaerung.sh' <<<"$output"
    grep -qx '"$HOME"/.claude/hooks/post-commit-verify.sh' <<<"$output"
}

@test "HOOKPATH-8: Hook, der sich nur durch den Export-Filter von der Vorlage unterscheidet, wird nicht verdoppelt" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    local home="$BATS_TEST_TMPDIR/home"
    mkdir -p "$home/.claude"
    # Autoren-Fassung: Vorlagen-Befehl plus der Verweis, den sanitize_for_export
    # beim Snapshot entfernt.
    bash -c "source '$TATARA'; tpl_global_hooks_json" \
        | jq '{hooks: {UserPromptSubmit: (.UserPromptSubmit
            | .[0].hooks[0].command |= sub("konkret[.]"; "konkret. Siehe feedback_beispiel_regel.md."))}}' \
        > "$home/.claude/settings.json"
    grep -q 'Siehe feedback_beispiel_regel.md' "$home/.claude/settings.json" \
        || { echo "Fixture ohne Filter-Verweis:"; cat "$home/.claude/settings.json"; false; }
    run _merge "$home"
    [ "$status" -eq 0 ] || { echo "Exit $status: $output"; false; }
    run jq '.hooks.UserPromptSubmit | length' "$home/.claude/settings.json"
    [ "$output" -eq 1 ] || { cat "$home/.claude/settings.json"; false; }
    grep -q 'Siehe feedback_beispiel_regel.md' "$home/.claude/settings.json"
}
