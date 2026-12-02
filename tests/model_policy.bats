#!/usr/bin/env bats
# Tests fuer mode_bootstrap_globals / mode_check (Modell-Zeilen der Agent-Dateien,
# Idempotenz, Lazy-Bootstrap, Privacy). Die Architekt-Modell-Policy mit Fable-Probe
# ist seit bbac8eb (PO-Entscheid 2026-07-29: Opus ist Standard) entfernt.
#
# WICHTIG — set -e / bats-Interaktion:
#   Das tatara-Skript aktiviert beim Sourcen 'set -euo pipefail'. Das wuerde im bats-
#   Testkontext bei jeder Funktion mit Exit != 0 sofort den Test abbrechen, bevor die
#   Assertion laeuft. Loesung: Unit-Funktionen werden in Subshells aufgerufen:
#     run bash -c 'set +euo pipefail; source <skript>; <funktion>'
#   Dabei wird main() VOR dem Source als No-op ueberschrieben, damit das Skript beim
#   Sourcen nicht in show_help+exit1 laeuft. Nach dem Source heben wir set -e mit
#   'set +euo pipefail' erneut auf, damit Nicht-Null-Exits der Funktionen den Test
#   nicht abwuergen. Blackbox-Tests laufen als eigener 'bash tatara --flag'-Prozess.

# Welches Skript geprueft wird: Default tatara, fuer die universelle Fassung
# TATARA_UNDER_TEST=<pfad>/tatara-universal setzen.
TATARA="${TATARA_UNDER_TEST:-$(cd "$BATS_TEST_DIRNAME/.." && pwd)/tatara}"
STUBS_DIR="$BATS_TEST_DIRNAME/stubs"

setup() {
    export TATARA_LANG=de   # Phase 5: Bestandstests deterministisch deutsch (locale-unabhaengig)
    unset CLAUDECODE        # nicht aus der Claude-Session erben
    # Isoliertes HOME fuer jeden Test
    HOME="$BATS_TEST_TMPDIR/home"
    mkdir -p "$HOME"

    # Stub-Log-Datei (wird von claude-Stub beschrieben)
    CLAUDE_STUB_LOG="$BATS_TEST_TMPDIR/calls.log"
    export CLAUDE_STUB_LOG
    export HOME

    # Standard-PATH: Stubs (claude+git+bd) vorgelagert
    STUB_PATH="${STUBS_DIR}:${PATH}"
}

# Hilfsfunktion: PATH ohne claude-Stub, aber mit git + bd + curl (M-3: Haertung).
_path_no_claude() {
    local nodir="$BATS_TEST_TMPDIR/nostubs_$$"
    mkdir -p "$nodir"
    cp "$STUBS_DIR/git"  "$nodir/git"
    cp "$STUBS_DIR/bd"   "$nodir/bd"
    cp "$STUBS_DIR/curl" "$nodir/curl"
    # System-PATH beibehalten (coreutils: grep/awk/jq), aber jedes Verzeichnis
    # mit echter claude-Binary herausfiltern — sonst findet command -v claude
    # die System-Installation und der no-claude-Pfad ist nicht testbar.
    local clean="" dir
    local IFS=':'
    for dir in $PATH; do
        [ -n "$dir" ] && [ -x "$dir/claude" ] && continue
        clean="${clean:+$clean:}$dir"
    done
    printf '%s' "${nodir}:${clean}"
}

# ==============================================================================
# Smoke-Tests
# ==============================================================================

@test "smoke: bash -n Syntaxpruefung besteht" {
    run bash -n "$TATARA"
    [ "$status" -eq 0 ]
}

@test "smoke: shellcheck besteht (falls shellcheck im PATH)" {
    if ! command -v shellcheck >/dev/null 2>&1; then
        skip "shellcheck nicht im PATH"
    fi
    run shellcheck "$TATARA"
    [ "$status" -eq 0 ]
}

# ==============================================================================
# AK-17 — Source-Guard: tatara ist sourcebar, Funktionen werden definiert
# ==============================================================================

# ==============================================================================
# Hilfsfunktion: Unit-Funktion in Subshell ausfuehren und Output+Status liefern.
# Strategie: main() vor source als No-op, nach source set +euo pipefail,
# dann Funktion aufrufen. Der run-Befehl faengt stdout + exit.
# ==============================================================================

# ==============================================================================
# Unit-Tests fuer substitute_architect_model (AK-15)
# ==============================================================================

# ==============================================================================
# Hilfsfunktion: Volles ~/.claude-Verzeichnis aufsetzen (damit --check nicht
# wegen fehlender Globals failt, sondern wegen Policy-Logik)
# ==============================================================================

_setup_full_globals() {
    local claude_dir="${BATS_TEST_TMPDIR}/home/.claude"
    local agents_dir="${claude_dir}/agents"
    local hooks_dir="${claude_dir}/hooks"
    mkdir -p "$agents_dir" "$hooks_dir"
    printf 'dummy\n' > "${claude_dir}/CLAUDE.md"
    printf 'dummy\n' > "${claude_dir}/software-development-workflow.md"
    for agent in architect architect-reviewer developer qa-reviewer security-reviewer test-writer; do
        printf 'dummy\n' > "${agents_dir}/${agent}.md"
    done
    # Seit 2026-09-05 gehoeren die globalen Hooks und ihre Registrierung zu den
    # Globals: --check meldet sie, --snapshot-globals braucht sie als Quelle,
    # --bootstrap-globals legt sie an. "Vollstaendig" heisst also auch diese.
    for hook in post-commit-verify.sh stop-absichtserklaerung.sh; do
        printf '#!/usr/bin/env bash\nexit 0\n' > "${hooks_dir}/${hook}"
        chmod +x "${hooks_dir}/${hook}"
    done
    cat > "${claude_dir}/settings.json" <<'SETTINGS_FIXTURE'
{
  "hooks": {
    "PostToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/post-commit-verify.sh" } ] } ],
    "Stop": [ { "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/stop-absichtserklaerung.sh" } ] } ]
  }
}
SETTINGS_FIXTURE
}

# ==============================================================================
# Blackbox-Tests fuer mode_bootstrap_globals (AK-7, AK-9, AK-10)
# ==============================================================================

# AK-7: Bootstrap in leerem ~/.claude ->
#         architect.md + architect-reviewer.md: 'model: opus';
#         developer.md + test-writer.md: 'model: sonnet';
#         qa-reviewer.md + security-reviewer.md: 'model: opus'
@test "AK-7: Bootstrap schreibt die Modell-Zeilen in alle Agent-Dateien (Architekt: opus)" {
    run bash -c "
        export HOME='${BATS_TEST_TMPDIR}/home'
        export PATH='${STUB_PATH}'
        export CLAUDE_STUB_LOG='${CLAUDE_STUB_LOG}'
        bash '${TATARA}' --bootstrap-globals
    "
    [ "$status" -eq 0 ] \
        || { echo "AK-7: Bootstrap Exit-Code $status erwartet 0. Output: $output"; false; }

    local agents_dir="${BATS_TEST_TMPDIR}/home/.claude/agents"

    # architect.md -> model: opus
    grep -q '^model: opus' "${agents_dir}/architect.md" \
        || { echo "AK-7: architect.md enthaelt nicht 'model: opus'. Inhalt:"; grep '^model:' "${agents_dir}/architect.md" 2>/dev/null || echo "(Datei fehlt)"; false; }

    # architect-reviewer.md -> model: opus
    grep -q '^model: opus' "${agents_dir}/architect-reviewer.md" \
        || { echo "AK-7: architect-reviewer.md enthaelt nicht 'model: opus'"; false; }

    # developer.md -> model: sonnet
    grep -q '^model: sonnet' "${agents_dir}/developer.md" \
        || { echo "AK-7: developer.md enthaelt nicht 'model: sonnet'. Inhalt:"; grep '^model:' "${agents_dir}/developer.md" 2>/dev/null || echo "(Datei fehlt)"; false; }

    # test-writer.md -> model: sonnet
    grep -q '^model: sonnet' "${agents_dir}/test-writer.md" \
        || { echo "AK-7: test-writer.md enthaelt nicht 'model: sonnet'"; false; }

    # qa-reviewer.md -> model: opus
    grep -q '^model: opus' "${agents_dir}/qa-reviewer.md" \
        || { echo "AK-7: qa-reviewer.md enthaelt nicht 'model: opus'"; false; }

    # security-reviewer.md -> model: opus
    grep -q '^model: opus' "${agents_dir}/security-reviewer.md" \
        || { echo "AK-7: security-reviewer.md enthaelt nicht 'model: opus'"; false; }
}

# AK-9: Idempotenz — architect.md mit 'model: sonnet' vorhanden, Bootstrap mit opus-Policy ->
#         Datei bleibt byte-identisch (cmp), stdout enthaelt 'behalten:'
@test "AK-9: Idempotenz — vorhandene architect.md bleibt unveraendert, stdout zeigt 'behalten:'" {
    local agents_dir="${BATS_TEST_TMPDIR}/home/.claude/agents"
    mkdir -p "$agents_dir"

    # Vorhandene Datei mit abweichender Modell-Zeile
    printf '%s\n' \
        '---' \
        'name: architect' \
        'model: sonnet' \
        '---' \
        'Content here.' > "${agents_dir}/architect.md"

    local snapshot_file="$BATS_TEST_TMPDIR/architect_snapshot.md"
    cp "${agents_dir}/architect.md" "$snapshot_file"

    run bash -c "
        export HOME='${BATS_TEST_TMPDIR}/home'
        export PATH='${STUB_PATH}'
        export CLAUDE_STUB_LOG='${CLAUDE_STUB_LOG}'
        bash '${TATARA}' --bootstrap-globals
    "
    [ "$status" -eq 0 ] \
        || { echo "AK-9: Exit-Code $status erwartet 0"; false; }

    # Datei muss byte-identisch geblieben sein
    cmp "${agents_dir}/architect.md" "$snapshot_file" \
        || { echo "AK-9: architect.md wurde modifiziert, byte-identisch erwartet:"; diff "$snapshot_file" "${agents_dir}/architect.md"; false; }

    # stdout muss 'behalten:' enthalten
    [[ "$output" == *"behalten:"* ]] \
        || { echo "AK-9: stdout enthaelt nicht 'behalten:'. Output: $output"; false; }
}

# AK-10: Lazy — nur developer.md fehlt, alle anderen vorhanden, ENV ungesetzt ->
#          kein claude-Call, developer.md wird mit 'model: sonnet' geschrieben
@test "AK-10: Lazy-Bootstrap schreibt nur fehlende developer.md, kein claude-Call" {
    local agents_dir="${BATS_TEST_TMPDIR}/home/.claude/agents"
    local claude_dir="${BATS_TEST_TMPDIR}/home/.claude"
    mkdir -p "$agents_dir"

    # Alle Dateien ausser developer.md anlegen
    printf 'dummy\n' > "${claude_dir}/CLAUDE.md"
    printf 'dummy\n' > "${claude_dir}/software-development-workflow.md"
    for agent in architect architect-reviewer qa-reviewer security-reviewer test-writer; do
        printf 'dummy\n' > "${agents_dir}/${agent}.md"
    done
    # developer.md absichtlich NICHT anlegen

    run bash -c "
        export HOME='${BATS_TEST_TMPDIR}/home'
        export PATH='${STUB_PATH}'
        export CLAUDE_STUB_LOG='${CLAUDE_STUB_LOG}'
        bash '${TATARA}' --bootstrap-globals
    "
    [ "$status" -eq 0 ] \
        || { echo "AK-10: Exit-Code $status erwartet 0"; false; }

    # developer.md muss existieren und 'model: sonnet' enthalten
    [[ -f "${agents_dir}/developer.md" ]] \
        || { echo "AK-10: developer.md wurde nicht angelegt"; false; }
    grep -q '^model: sonnet' "${agents_dir}/developer.md" \
        || { echo "AK-10: developer.md enthaelt nicht 'model: sonnet'. Inhalt:"; grep '^model:' "${agents_dir}/developer.md" 2>/dev/null || echo "(kein model:-Feld)"; false; }

    # Kein -p-Call (Lockerung: Log darf existieren z.B. fuer auth status, aber kein -p)
    if [[ -f "$CLAUDE_STUB_LOG" ]]; then
        if grep -Eq '(^|[[:space:]"])-p([[:space:]"]|$)' "$CLAUDE_STUB_LOG" 2>/dev/null; then
            echo "AK-10: Stub-Log enthaelt -p-Call obwohl kein Probe erlaubt:"
            cat "$CLAUDE_STUB_LOG"
            false
        fi
    fi
}

# ==============================================================================
# Blackbox-Tests fuer mode_check (AK-11, AK-12, AK-13, AK-14)
# WICHTIG M2: --check darf NIE einen 'claude -p'-Probe-Call machen.
# ==============================================================================

# ==============================================================================
# AK-18 — Privacy: Auth-Daten aus 'claude auth status' duerfen nie in Ausgabe erscheinen.
# Diese Tests sind Invarianten-Tests: gruen wenn kein Leak, rot wenn Impl Daten durchleitet.
# Aktuell gruen (kein auth-Call existent) — werden rot bei Implementierungsfehler.
# ==============================================================================

@test "AK-18a: --bootstrap-globals gibt keine Privacy-Marker aus" {
    run bash -c "
        export HOME='${BATS_TEST_TMPDIR}/home'
        export PATH='${STUB_PATH}'
        export CLAUDE_STUB_LOGGED_IN=1
        export CLAUDE_STUB_LOG='${CLAUDE_STUB_LOG}'
        bash '${TATARA}' --bootstrap-globals 2>&1
    "
    [[ "$output" != *"subscriptionType"* ]] \
        || { echo "AK-18a: 'subscriptionType' in --bootstrap-globals Ausgabe sichtbar (Privacy-Leak)"; false; }
    [[ "$output" != *"x@y.z"* ]] \
        || { echo "AK-18a: E-Mail 'x@y.z' in --bootstrap-globals Ausgabe sichtbar (Privacy-Leak)"; false; }
    [[ "$output" != *"ORG-SECRET"* ]] \
        || { echo "AK-18a: 'ORG-SECRET' in --bootstrap-globals Ausgabe sichtbar (Privacy-Leak)"; false; }
}

@test "AK-18b: --check gibt keine Privacy-Marker aus" {
    _setup_full_globals

    run bash -c "
        export HOME='${BATS_TEST_TMPDIR}/home'
        export PATH='${STUB_PATH}'
        export CLAUDE_STUB_LOGGED_IN=1
        export CLAUDE_STUB_LOG='${CLAUDE_STUB_LOG}'
        bash '${TATARA}' --check 2>&1
    "
    [[ "$output" != *"subscriptionType"* ]] \
        || { echo "AK-18b: 'subscriptionType' in --check Ausgabe sichtbar (Privacy-Leak)"; false; }
    [[ "$output" != *"x@y.z"* ]] \
        || { echo "AK-18b: E-Mail 'x@y.z' in --check Ausgabe sichtbar (Privacy-Leak)"; false; }
    [[ "$output" != *"ORG-SECRET"* ]] \
        || { echo "AK-18b: 'ORG-SECRET' in --check Ausgabe sichtbar (Privacy-Leak)"; false; }
}
