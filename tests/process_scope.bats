#!/usr/bin/env bats
# Reichweite des vollen Prozesses und Export-Hygiene (Stand 2026-11-29).
#
# Die lokalen Globals ordnen den vollen Ablauf (Change-Klassen, TDD Rot/Gruen,
# Review-Pflichten) seit 2026-09-15 einem einzelnen Projekt zu. tatara exportiert
# die allgemeine Form: leichter Ablauf als Default, voller Prozess nur per
# datiertem Eintrag in der Projekt-CLAUDE.md, den der Kickoff vorschlaegt.

# Welches Skript geprueft wird: Default tatara, fuer die universelle Fassung
# TATARA_UNDER_TEST=<pfad>/tatara-universal setzen.
TATARA="${TATARA_UNDER_TEST:-$(cd "$BATS_TEST_DIRNAME/.." && pwd)/tatara}"

_run_fn() {
    # Idiom aus model_policy.bats: main als No-op, dann sourcen.
    run bash -c "main(){ :; }; source '$TATARA'; set +euo pipefail; $1"
}

# Fixture mit den lokalen Formulierungen, die der Filter umschreiben muss.
_fixture() {
    cat <<'FIXTURE'
# Software-Entwicklung — Arbeitsablauf

Dieses Dokument beschreibt den vollstaendigen Arbeitsablauf fuer Software-Entwicklung
**in Metrys** — Rollen, Change-Klassen, Gate-Sets, Failing-Tests als eigener Commit.
Es gilt **nur fuer Metrys**. Bis 2026-09-15 stand hier etwas anderes; BaroWatch
war betroffen.

---
**Reichweite (2026-09-15):** Der Ablauf unten ist der **Metrys-Prozess**, BaroWatch litt.
**Metrys** — detaillierte Phasen und Rollen: **~/.claude/software-development-workflow.md**. Kurzfassung:
Drei Kernrollen. Die Rollen-Pflichten (wer wann laufen **muss**) sind Metrys-spezifisch, siehe Reichweite.
- **Delegationspflicht:** Schwelle sechs. Die Schwelle stand bis 2026-09-11 bei drei (gemessen in Metrys). In Metrys setzt ein Hook sie durch.
FIXTURE
}

@test "SCOPE-1: Export-Filter laesst keinen Projektnamen durch und behaelt die Struktur" {
    local fx="$BATS_TEST_TMPDIR/fx.md"
    _fixture > "$fx"
    _run_fn "sanitize_for_export < '$fx'"
    [ "$status" -eq 0 ]
    ! grep -q -E 'Metrys|BaroWatch' <<<"$output" \
        || { echo "Projektname im Export:"; echo "$output"; false; }
    grep -q '\*\*im vollen Prozess\*\*' <<<"$output"
    grep -q '^\*\*Reichweite:\*\* .*\*\*volle Prozess\*\*' <<<"$output"
    grep -q '^\*\*Voller Prozess\*\* — detaillierte Phasen' <<<"$output"
    grep -q 'gelten nur im vollen Prozess,' <<<"$output"
    grep -q '^- \*\*Delegationspflicht:\*\* Schwelle sechs\.$' <<<"$output"
    # Der uebersprungene Absatz endet an der Leerzeile: Trenner bleibt erhalten.
    grep -qx -- '---' <<<"$output"
}

@test "SCOPE-2: assert_export_clean faengt den ungefilterten Fixture-Text" {
    local fx="$BATS_TEST_TMPDIR/fx.md"
    _fixture > "$fx"
    _run_fn "assert_export_clean '$fx'"
    [ "$status" -ne 0 ]
    grep -q 'Metrys' <<<"$output"
}

@test "SCOPE-3: eingebettete Globals sind frei von Projektnamen" {
    _run_fn "tpl_global_claude_md; tpl_global_workflow_md"
    [ "$status" -eq 0 ]
    ! grep -q -E 'Metrys|BaroWatch' <<<"$output" || false
    grep -q 'Er gilt nur in Projekten, deren CLAUDE.md ihn ausdruecklich festlegt' <<<"$output"
}

@test "SCOPE-4: Projekt-CLAUDE.md (de/en) nennt den leichten Ablauf als Default" {
    _run_fn "TATARA_LANG=de tpl_project_claude_md demo 'x'"
    [ "$status" -eq 0 ]
    grep -q '^Leichter Ablauf (Default):' <<<"$output"
    grep -q 'software-development-workflow\.md' <<<"$output"
    _run_fn "TATARA_LANG=en tpl_project_claude_md demo 'x'"
    [ "$status" -eq 0 ]
    grep -q '^Light process (default):' <<<"$output"
    ! grep -q 'Global workflow applies' <<<"$output" || false
}

@test "SCOPE-5: Kickoff laesst den Prozess waehlen und datiert eintragen" {
    _run_fn "tpl_kickoff_skill"
    [ "$status" -eq 0 ]
    grep -q 'choose the process' <<<"$output"
    grep -q 'Keep the light default unless the project is size L' <<<"$output"
    grep -q "today's date and the reason" <<<"$output"
}

@test "SCOPE-6: Kommentare behalten ihren Satzanfang, Rollen-Jargon wird allgemein" {
    local fx="$BATS_TEST_TMPDIR/hook.sh"
    cat > "$fx" <<'HOOK'
# ERWEITERUNG (2026-09-01, BaroWatch): Derselbe Fehler dreimal --
# erst die Nachfrage des PO loest die Handlung aus. Fuer den PO ist das schlimm.
# SendMessage fehlte bis 2026-09-07 und hat die PL-Sitzung blockiert: Seit der
# Rollentrennung ist eine Nachricht an eine Lane ihre HAEUFIGSTE Handlung — ein
POLL="PO bleibt im Code unberuehrt"
HOOK
    _run_fn "sanitize_for_export < '$fx'"
    [ "$status" -eq 0 ]
    grep -qx '# ERWEITERUNG (2026-09-01): Derselbe Fehler dreimal --' <<<"$output"
    grep -q 'des Nutzers loest' <<<"$output"
    grep -q 'Fuer den Nutzer ist' <<<"$output"
    grep -q 'koordinierende Sitzungen blockiert' <<<"$output"
    ! grep -q -E 'BaroWatch|PL-Sitzung|Lane' <<<"$output" || false
    grep -qx 'POLL="PO bleibt im Code unberuehrt"' <<<"$output"
}

@test "SCOPE-7: Deny-Liste faengt Rollen-Jargon, nicht aber Woerter mit PO darin" {
    local fx="$BATS_TEST_TMPDIR/jargon.md"
    printf '%s\n' '# der PO entscheidet' > "$fx"
    _run_fn "assert_export_clean '$fx'"
    [ "$status" -ne 0 ]
    printf '%s\n' 'POSIX und EXPORT sind erlaubt' > "$fx"
    _run_fn "assert_export_clean '$fx'"
    [ "$status" -eq 0 ]
}

@test "SCOPE-8: eingebetteter Stop-Hook ist syntaktisch gueltig und frei von Jargon" {
    _run_fn "tpl_global_hook_stop_absichtserklaerung"
    [ "$status" -eq 0 ]
    ! grep -q -E 'PL-Sitzung|Lane|BaroWatch|Metrys' <<<"$output" || false
    printf '%s\n' "$output" > "$BATS_TEST_TMPDIR/stop.sh"
    bash -n "$BATS_TEST_TMPDIR/stop.sh"
}
