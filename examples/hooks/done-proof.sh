#!/usr/bin/env bash
# ~/.claude/hooks/done-proof.sh
# Stop-Hook: erzwingt Belege, bevor Claude eine Antwort abschließt.

set -uo pipefail

input=$(cat)
cwd=$(echo "$input" | jq -r '.cwd // "."')
cd "$cwd" || exit 1

# Ohne git-Repo gibt es nichts zu belegen.
git_dir=$(git rev-parse --git-dir 2>/dev/null) || exit 0

# 0. Billiger Ausstieg. Stop feuert nach jeder Antwort, der teure Teil
# darf also nicht laufen, wenn sich seit der letzten gruenen Pruefung
# nichts geaendert hat. Endlosschleifen faengt der Harness: Nach acht
# Blockaden in Folge beendet Claude Code den Turn trotzdem; der Input
# traegt dann stop_hook_active=true.
state_file="$git_dir/done-proof-state"
tree_hash=$( { git rev-parse HEAD 2>/dev/null; git status --porcelain 2>/dev/null; } \
    | shasum | cut -d' ' -f1)
if [ -f "$state_file" ] && [ "$(cat "$state_file")" = "$tree_hash" ]; then
    exit 0
fi

ISSUES=()

# 1. Working Tree sauber?
if ! git diff --quiet HEAD 2>/dev/null; then
    ISSUES+=("Uncommittete Aenderungen im Working Tree.")
fi
if ! git diff --cached --quiet 2>/dev/null; then
    ISSUES+=("Gestaged aber nicht committet.")
fi
if [ -n "$(git ls-files --others --exclude-standard 2>/dev/null)" ]; then
    ISSUES+=("Unversionierte Dateien (git status).")
fi
last_commit=$(git log -1 --oneline 2>/dev/null || echo "kein Commit")
echo "[done-proof] Letzter Commit: ${last_commit}"

# 2. Tests pruefen (Python-Beispiel, fuer andere Sprachen analog anpassen)
if command -v pytest &>/dev/null && { [ -f "pytest.ini" ] || [ -f "pyproject.toml" ]; }; then
    echo "[done-proof] Fuehre Tests aus ..."
    if ! pytest --tb=short -q 2>&1; then
        ISSUES+=("Tests fehlgeschlagen.")
    else
        echo "[done-proof] Tests gruen."
    fi
fi

if [ ${#ISSUES[@]} -gt 0 ]; then
    echo "" >&2
    echo "[done-proof] Antwort blockiert, folgende Punkte offen:" >&2
    for issue in "${ISSUES[@]}"; do
        echo "  - ${issue}" >&2
    done
    exit 2
fi

printf '%s' "$tree_hash" > "$state_file"
echo "[done-proof] Alle Pruefungen bestanden, Claude darf stoppen."
exit 0
