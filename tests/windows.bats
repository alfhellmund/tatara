#!/usr/bin/env bats
# Tests fuer die Windows-Unterstuetzung (Git Bash / MSYS2).
#
# Auf macOS/Linux wird Windows ueber einen uname-Stub simuliert
# (MINGW64_NT-10.0-26100). Installer laufen NIE echt: winget, scoop und
# powershell sind Stubs, die nur ihre Aufrufe protokollieren.
# Auf einem echten Windows-Runner (Git Bash) laufen dieselben Tests; dort
# meldet bereits das echte uname MINGW64_NT-..., der Stub aendert nichts.

# Windows-Unterstuetzung gibt es nur in der universellen Fassung.
TATARA="$(cd "$BATS_TEST_DIRNAME/.." && pwd)/tatara-universal"
STUBS_DIR="$BATS_TEST_DIRNAME/stubs"
WIN_UNAME="MINGW64_NT-10.0-26100"

setup() {
    export TATARA_LANG=de
    export HOME="$BATS_TEST_TMPDIR/home"
    export PROJECTS_ROOT="$BATS_TEST_TMPDIR/dev"
    mkdir -p "$HOME" "$PROJECTS_ROOT"
    export PS_STUB_LOG="$BATS_TEST_TMPDIR/ps.log"
    export PKG_STUB_LOG="$BATS_TEST_TMPDIR/pkg.log"
    export CURL_STUB_LOG="$BATS_TEST_TMPDIR/curl.log"
    export CLAUDE_STUB_LOG="$BATS_TEST_TMPDIR/claude.log"
    unset CLAUDECODE
}

# ---------------------------------------------------------------------------
# Hilfs-Funktionen
# ---------------------------------------------------------------------------

# Globals vollstaendig anlegen, damit mode_tatara nichts nachinstalliert.
_setup_full_globals() {
    local d="$HOME/.claude"
    mkdir -p "$d/agents" "$d/hooks"
    printf 'dummy\n' > "$d/CLAUDE.md"
    printf 'dummy\n' > "$d/software-development-workflow.md"
    local a
    for a in architect architect-reviewer developer qa-reviewer security-reviewer test-writer; do
        printf 'dummy\n' > "$d/agents/$a.md"
    done
    for a in post-commit-verify.sh stop-absichtserklaerung.sh; do
        printf '#!/usr/bin/env bash\nexit 0\n' > "$d/hooks/$a"
        chmod +x "$d/hooks/$a"
    done
    # Hook-Registrierung gehoert zu den Globals (sonst meldet --check sie als fehlend).
    cat > "$d/settings.json" <<'SETTINGS_FIXTURE'
{
  "hooks": {
    "PostToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/post-commit-verify.sh" } ] } ],
    "Stop": [ { "hooks": [ { "type": "command", "command": "$HOME/.claude/hooks/stop-absichtserklaerung.sh" } ] } ]
  }
}
SETTINGS_FIXTURE
}

# Baut ein bin-Verzeichnis und gibt einen PATH aus, der damit beginnt.
# $1 = uname-Ausgabe; ab $2 = Werkzeuge, die verfuegbar sein sollen:
#   git (Stub) | realgit (echtes git) | bd | claude | curl | winget | scoop | powershell | jq
# Alles, was NICHT genannt ist, wird aus dem System-PATH ausgeblendet, soweit es
# eines dieser Werkzeuge ist (claude, bd, winget, scoop, powershell).
_win_path() {
    local os="$1"; shift
    local bin="$BATS_TEST_TMPDIR/winbin"
    mkdir -p "$bin"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s"\n' "$os" > "$bin/uname"
    chmod +x "$bin/uname"
    local t real
    for t in "$@"; do
        case "$t" in
            realgit) real="$(command -v git)"; ln -sf "$real" "$bin/git" ;;
            jq)      real="$(command -v jq)";  ln -sf "$real" "$bin/jq" ;;
            *)       cp "$STUBS_DIR/$t" "$bin/$t" ;;
        esac
    done
    local clean="" dir hidden
    local IFS=':'
    for dir in $PATH; do
        [[ -n "$dir" ]] || continue
        [[ "$dir" == "$STUBS_DIR" ]] && continue
        hidden=0
        for t in claude bd winget scoop powershell; do
            [[ -e "$dir/$t" || -e "$dir/$t.exe" || -e "$dir/$t.cmd" ]] && hidden=1
        done
        [[ $hidden -eq 1 ]] && continue
        clean="${clean:+$clean:}$dir"
    done
    printf '%s' "$bin:$clean"
}

# ==============================================================================
# Plattform-Erkennung
# ==============================================================================

@test "WIN-1: Git Bash (MINGW64_NT) -> tatara -h laeuft (Exit 0)" {
    local p; p="$(_win_path "$WIN_UNAME" git bd curl)"
    run env PATH="$p" bash "$TATARA" -h
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [[ "$output" == *"Git Bash oder WSL"* ]] || { echo "Hilfe nennt Windows nicht: $output"; false; }
}

@test "WIN-2: MSYS2 (MSYS_NT) wird ebenfalls akzeptiert" {
    local p; p="$(_win_path "MSYS_NT-10.0-26100" git bd curl)"
    run env PATH="$p" bash "$TATARA" -h
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
}

@test "WIN-3: Cygwin und unbekannte Systeme werden abgelehnt, Meldung nennt das System" {
    local p; p="$(_win_path "CYGWIN_NT-10.0" git bd curl)"
    run env PATH="$p" bash "$TATARA" -h
    [ "$status" -eq 1 ] || { echo "Exit $status erwartet 1, Output: $output"; false; }
    [[ "$output" == *"CYGWIN_NT-10.0"* ]] || { echo "System fehlt in Meldung: $output"; false; }
}

# ==============================================================================
# pkg_install (git) unter Windows
# ==============================================================================

@test "WIN-4: pkg_install mit winget -> winget install --id Git.Git, kein sudo" {
    local p; p="$(_win_path "$WIN_UNAME" winget scoop)"
    run env PATH="$p" bash -c "main(){ :; }; source '$TATARA'; set +euo pipefail; pkg_install git git git git git Git.Git git"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    grep -qx 'winget install --id Git.Git -e --source winget --accept-package-agreements --accept-source-agreements' "$PKG_STUB_LOG" \
        || { echo "winget-Aufruf fehlt/falsch:"; cat "$PKG_STUB_LOG" 2>/dev/null; false; }
    ! grep -q '^scoop' "$PKG_STUB_LOG" || { echo "scoop trotz winget aufgerufen"; false; }
}

@test "WIN-5: pkg_install ohne winget, mit scoop -> scoop install git" {
    local p; p="$(_win_path "$WIN_UNAME" scoop)"
    run env PATH="$p" bash -c "main(){ :; }; source '$TATARA'; set +euo pipefail; pkg_install git git git git git Git.Git git"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    grep -qx 'scoop install git' "$PKG_STUB_LOG" || { echo "scoop-Aufruf fehlt:"; cat "$PKG_STUB_LOG" 2>/dev/null; false; }
}

@test "WIN-6: pkg_install ohne winget und scoop -> Abbruch mit klarer Meldung" {
    local p; p="$(_win_path "$WIN_UNAME")"
    run env PATH="$p" bash -c "main(){ :; }; source '$TATARA'; pkg_install git git git git git Git.Git git"
    [ "$status" -eq 1 ] || { echo "Exit $status erwartet 1, Output: $output"; false; }
    [[ "$output" == *"weder winget noch scoop"* ]] || { echo "Meldung fehlt: $output"; false; }
}

# ==============================================================================
# bd unter Windows
# ==============================================================================

@test "WIN-7: bd fehlt, Zustimmung -> offizielles install.ps1 via powershell, kein curl, MSYS-Pfadumsetzung aus" {
    local p; p="$(_win_path "$WIN_UNAME" git curl powershell)"
    export PS_STUB_INSTALL_SRC="$STUBS_DIR/bd"
    export PS_STUB_INSTALL_DST="$BATS_TEST_TMPDIR/winbin/bd"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; ensure_bd" <<< "y"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    grep -qxF "1|*|-NoProfile -Command irm 'https://raw.githubusercontent.com/gastownhall/beads/main/install.ps1' | iex" "$PS_STUB_LOG" \
        || { echo "powershell-Aufruf fehlt/falsch:"; cat "$PS_STUB_LOG" 2>/dev/null; false; }
    [ ! -s "$CURL_STUB_LOG" ] || { echo "curl unter Windows aufgerufen:"; cat "$CURL_STUB_LOG"; false; }
}

@test "WIN-8: bd fehlt, Ablehnung -> Abbruch, kein Installer" {
    local p; p="$(_win_path "$WIN_UNAME" git curl powershell)"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; ensure_bd" <<< "n"
    [ "$status" -eq 1 ] || { echo "Exit $status erwartet 1, Output: $output"; false; }
    [[ "$output" == *"bd wird benoetigt"* ]] || { echo "Abbruchmeldung fehlt: $output"; false; }
    [ ! -s "$PS_STUB_LOG" ] || { echo "powershell trotz Nein aufgerufen"; false; }
}

# ==============================================================================
# claude unter Windows
# ==============================================================================

@test "WIN-9: claude fehlt, Zustimmung -> install.ps1 via powershell, kein curl" {
    local p; p="$(_win_path "$WIN_UNAME" git bd curl powershell)"
    export PS_STUB_INSTALL_SRC="$STUBS_DIR/claude"
    export PS_STUB_INSTALL_DST="$BATS_TEST_TMPDIR/winbin/claude"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; ensure_claude" <<< "y"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    grep -qxF "1|*|-NoProfile -Command irm 'https://claude.ai/install.ps1' | iex" "$PS_STUB_LOG" \
        || { echo "powershell-Aufruf fehlt/falsch:"; cat "$PS_STUB_LOG" 2>/dev/null; false; }
    [ ! -s "$CURL_STUB_LOG" ] || { echo "curl unter Windows aufgerufen:"; cat "$CURL_STUB_LOG"; false; }
    [[ "$output" == *"claude installiert (claude stub 0.0.0)"* ]] || { echo "Erfolgsmeldung fehlt: $output"; false; }
}

@test "WIN-10: claude-Installer schlaegt fehl -> Warnung mit winget-Alternative, Exit 0 (Soft-Check)" {
    local p; p="$(_win_path "$WIN_UNAME" git bd curl powershell)"
    run env PATH="$p" PS_STUB_MODE=fail TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; ensure_claude" <<< "y"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [[ "$output" == *"winget install Anthropic.ClaudeCode"* ]] || { echo "Alternative fehlt: $output"; false; }
    [[ "$output" != *"brew install --cask"* ]] || { echo "brew-Hinweis unter Windows: $output"; false; }
}

@test "WIN-11: claude fehlt, Ablehnung -> manueller PowerShell-Weg + winget genannt" {
    local p; p="$(_win_path "$WIN_UNAME" git bd curl powershell)"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; ensure_claude" <<< "n"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [[ "$output" == *"irm https://claude.ai/install.ps1 | iex"* ]] || { echo "PowerShell-Weg fehlt: $output"; false; }
    [[ "$output" == *"winget install Anthropic.ClaudeCode"* ]] || { echo "winget fehlt: $output"; false; }
    [ ! -s "$PS_STUB_LOG" ] || { echo "powershell trotz Nein aufgerufen"; false; }
}

@test "WIN-12: --check ohne claude nennt unter Windows install.ps1" {
    _setup_full_globals
    local p; p="$(_win_path "$WIN_UNAME" git bd curl)"
    run env PATH="$p" bash "$TATARA" --check
    [ "$status" -eq 0 ] || { echo "Exit $status erwartet 0 (claude ist Soft-Check), Output: $output"; false; }
    [[ "$output" == *"https://claude.ai/install.ps1"* ]] || { echo "install.ps1 fehlt: $output"; false; }
}

# ==============================================================================
# Kickoff: MSYS-Pfadumsetzung fuer "/kickoff" abgeschaltet
# ==============================================================================

@test "WIN-13: kickoff startet claude mit /kickoff; nur /kickoff von der MSYS-Pfadumsetzung ausgenommen" {
    local p; p="$(_win_path "$WIN_UNAME" git bd)"
    local bin="$BATS_TEST_TMPDIR/winbin"
    cat > "$bin/claude" <<EOF
#!/usr/bin/env bash
case "\${1:-}" in
    auth) printf '%s\n' '{"loggedIn":true}' ;;
    *)    printf '%s|%s|%s\n' "\${MSYS_NO_PATHCONV:-}" "\${MSYS2_ARG_CONV_EXCL:-}" "\$*" >> "$CLAUDE_STUB_LOG" ;;
esac
exit 0
EOF
    chmod +x "$bin/claude"
    mkdir -p "$BATS_TEST_TMPDIR/proj"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; kickoff_handoff '$BATS_TEST_TMPDIR/proj'" <<< "y"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    # MSYS_NO_PATHCONV darf NICHT gesetzt sein: die Session erbt es (Review M1).
    grep -qxF '|/kickoff|/kickoff' "$CLAUDE_STUB_LOG" \
        || { echo "claude-Aufruf fehlt/falsch:"; cat "$CLAUDE_STUB_LOG" 2>/dev/null; false; }
}

# ==============================================================================
# Projekt-Geruest: .gitattributes, Hook als 100755 trotz core.fileMode=false
# ==============================================================================

@test "WIN-14: neues Projekt hat .gitattributes (*.sh eol=lf) und committet den Hook als 100755 trotz core.fileMode=false" {
    _setup_full_globals
    local p; p="$(_win_path "$WIN_UNAME" realgit bd)"
    # Git for Windows arbeitet mit core.fileMode=false — hier ueber die
    # Umgebung erzwungen, damit es auch auf macOS/Linux greift.
    run env PATH="$p" TATARA_INTERACTIVE=0 \
        GIT_CONFIG_COUNT=3 \
        GIT_CONFIG_KEY_0=core.fileMode GIT_CONFIG_VALUE_0=false \
        GIT_CONFIG_KEY_1=user.name     GIT_CONFIG_VALUE_1="Test User" \
        GIT_CONFIG_KEY_2=user.email    GIT_CONFIG_VALUE_2="test@example.com" \
        bash "$TATARA" proj </dev/null
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    local proj="$PROJECTS_ROOT/proj"
    grep -qx '\*.sh text eol=lf' "$proj/.gitattributes" || { echo ".gitattributes fehlt/falsch"; cat "$proj/.gitattributes"; false; }
    local mode
    mode="$(git -C "$proj" ls-tree HEAD .claude/hooks/post-commit-verify.sh | cut -d' ' -f1)"
    [ "$mode" = "100755" ] || { echo "Hook-Modus im Commit: '$mode' erwartet 100755"; false; }
    git -C "$proj" ls-tree --name-only HEAD | grep -qx '.gitattributes' || { echo ".gitattributes nicht committet"; false; }
}

# ==============================================================================
# Projekt-Hook: CR aus jq-Ausgabe (natives jq.exe unter Git Bash)
# ==============================================================================

@test "WIN-15: Projekt-Hook verkraftet CRLF aus jq und zeigt den Commit-Stat aus .cwd" {
    command -v jq >/dev/null 2>&1 || skip "jq nicht installiert"
    command -v git >/dev/null 2>&1 || skip "git nicht installiert"
    local repo="$BATS_TEST_TMPDIR/repo" hook="$BATS_TEST_TMPDIR/hook.sh" bin="$BATS_TEST_TMPDIR/crbin"
    mkdir -p "$repo" "$bin"
    git -C "$repo" init -q
    printf 'x\n' > "$repo/f.txt"
    git -C "$repo" add f.txt
    git -C "$repo" -c user.name=T -c user.email=t@e.x commit -q -m "marker-commit-xyz"
    bash -c "main(){ :; }; source '$TATARA'; tpl_post_commit_verify_sh" > "$hook"
    # jq-Wrapper, der wie ein natives jq.exe unter MSYS jede Zeile mit CRLF beendet
    local realjq; realjq="$(command -v jq)"
    printf '#!/usr/bin/env bash\n"%s" "$@" | sed "s/$/\\r/"\n' "$realjq" > "$bin/jq"
    chmod +x "$bin/jq"
    local input
    input="$(printf '{"tool_input":{"command":"git commit -m x"},"cwd":"%s"}' "$repo")"
    run bash -c "cd '$BATS_TEST_TMPDIR' && printf '%s' '$input' | PATH='$bin:$PATH' bash '$hook'"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [[ "$output" == *"marker-commit-xyz"* ]] || { echo "Commit-Stat aus .cwd fehlt: $output"; false; }
}

# ==============================================================================
# --snapshot-globals unter Windows: klar abgelehnt
# ==============================================================================

@test "WIN-16: --snapshot-globals unter Windows -> Exit 1 mit Hinweis, nichts geschrieben" {
    _setup_full_globals
    local p; p="$(_win_path "$WIN_UNAME" git bd)"
    local copy="$BATS_TEST_TMPDIR/tatara-copy"
    cp "$TATARA" "$copy"
    run env PATH="$p" bash "$copy" --snapshot-globals
    [ "$status" -eq 1 ] || { echo "Exit $status erwartet 1, Output: $output"; false; }
    [[ "$output" == *"unter Windows nicht unterstuetzt"* ]] || { echo "Hinweis fehlt: $output"; false; }
    cmp -s "$TATARA" "$copy" || { echo "Skript wurde veraendert"; false; }
    [ ! -e "$copy.bak" ] || { echo "Backup angelegt"; false; }
}

# ==============================================================================
# bd ausserhalb des PATH (install.ps1 legt es nach %LOCALAPPDATA%\Programs\bd)
# ==============================================================================

@test "WIN-17: bd nach install.ps1 nur in LOCALAPPDATA/Programs/bd -> PATH fuer den Lauf ergaenzt, Hinweis fuer dauerhaft" {
    local p; p="$(_win_path "$WIN_UNAME" git curl powershell)"
    local bin="$BATS_TEST_TMPDIR/winbin" lad="$BATS_TEST_TMPDIR/LocalAppData"
    mkdir -p "$lad/Programs/bd"
    # cygpath-Stub: C:\Fake\Local -> $lad
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s"\n' "$lad" > "$bin/cygpath"
    chmod +x "$bin/cygpath"
    export PS_STUB_INSTALL_SRC="$STUBS_DIR/bd"
    export PS_STUB_INSTALL_DST="$lad/Programs/bd/bd"
    run env PATH="$p" LOCALAPPDATA='C:\Fake\Local' TATARA_INTERACTIVE=1 \
        bash -c "main(){ :; }; source '$TATARA'; ensure_bd && command -v bd" <<< "y"
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [[ "$output" == *"$lad/Programs/bd/bd"* ]] || { echo "bd nicht ueber ergaenzten PATH gefunden: $output"; false; }
    [[ "$output" == *'C:\Fake\Local\Programs\bd'* ]] || { echo "Windows-Pfad fuer dauerhaften Eintrag fehlt: $output"; false; }
    [[ "$output" == *"bd installiert"* ]] || { echo "Erfolgsmeldung fehlt: $output"; false; }
}

@test "WIN-18: powershell fehlt -> ensure_bd bricht mit Meldung ab (Exit 1, nicht 127)" {
    local p; p="$(_win_path "$WIN_UNAME" git curl)"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; ensure_bd" <<< "y"
    [ "$status" -eq 1 ] || { echo "Exit $status erwartet 1, Output: $output"; false; }
    [[ "$output" == *"powershell nicht gefunden"* ]] || { echo "Meldung fehlt: $output"; false; }
}

@test "WIN-19: git fehlt unter Windows -> Rueckfrage winget/scoop; Nein bricht ab, ohne zu installieren" {
    local p; p="$(_win_path "$WIN_UNAME" winget)"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; check_git(){ return 1; }; ensure_git" <<< "n"
    [ "$status" -eq 1 ] || { echo "Exit $status erwartet 1, Output: $output"; false; }
    [[ "$output" == *"via winget bzw. scoop installieren"* ]] || { echo "Rueckfrage fehlt: $output"; false; }
    [ ! -s "$PKG_STUB_LOG" ] || { echo "winget trotz Nein aufgerufen"; cat "$PKG_STUB_LOG"; false; }
}

@test "WIN-20: git fehlt unter Windows, Ja -> winget install Git.Git" {
    local p; p="$(_win_path "$WIN_UNAME" winget)"
    run env PATH="$p" TATARA_INTERACTIVE=1 bash -c "main(){ :; }; source '$TATARA'; check_git(){ return 1; }; ensure_git" <<< "y"
    grep -q '^winget install --id Git.Git ' "$PKG_STUB_LOG" || { echo "winget nicht aufgerufen. Output: $output"; false; }
}

# ==============================================================================
# Adopt-Modus und Probelauf (Review M3/M4/M5)
# ==============================================================================

# Echtes git mit Identitaet und core.fileMode=false (wie Git for Windows).
_git_env() {
    printf '%s\n' GIT_CONFIG_COUNT=3 \
        GIT_CONFIG_KEY_0=core.fileMode GIT_CONFIG_VALUE_0=false \
        GIT_CONFIG_KEY_1=user.name     "GIT_CONFIG_VALUE_1=Test User" \
        GIT_CONFIG_KEY_2=user.email    GIT_CONFIG_VALUE_2=test@example.com
}

_run_tatara_realgit() {
    local p; p="$(_win_path "$WIN_UNAME" realgit bd)"
    local envs=(); local l
    while IFS= read -r l; do envs+=("$l"); done < <(_git_env)
    run env PATH="$p" TATARA_INTERACTIVE=0 "${envs[@]}" bash "$TATARA" "$@" </dev/null
}

@test "ADOPT-1: bestehendes Repo mit CRLF-Skript -> keine .gitattributes, Arbeitsbaum danach sauber" {
    _setup_full_globals
    local proj="$PROJECTS_ROOT/alt"
    mkdir -p "$proj"
    git -C "$proj" init -q
    printf 'echo hi\r\n' > "$proj/run.sh"
    git -C "$proj" add run.sh
    git -C "$proj" -c user.name=T -c user.email=t@e.x commit -q -m init
    _run_tatara_realgit alt
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [ ! -e "$proj/.gitattributes" ] || { echo ".gitattributes im Adopt-Modus angelegt"; false; }
    local st; st="$(git -C "$proj" status --short)"
    [ -z "$st" ] || { echo "Arbeitsbaum nicht sauber: $st"; false; }
}

@test "ADOPT-2: vorhandener, versionierter Hook (100644) bleibt 100644" {
    _setup_full_globals
    local proj="$PROJECTS_ROOT/alt"
    mkdir -p "$proj/.claude/hooks"
    git -C "$proj" init -q
    git -C "$proj" config core.fileMode false
    printf '#!/bin/bash\nexit 0\n' > "$proj/.claude/hooks/post-commit-verify.sh"
    git -C "$proj" add .claude/hooks/post-commit-verify.sh
    git -C "$proj" -c user.name=T -c user.email=t@e.x commit -q -m init
    _run_tatara_realgit alt
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    local mode
    mode="$(git -C "$proj" ls-tree HEAD .claude/hooks/post-commit-verify.sh | cut -d' ' -f1)"
    [ "$mode" = "100644" ] || { echo "Modus des Nutzer-Hooks veraendert: $mode"; false; }
}

@test "ADOPT-3: bestehendes Repo ohne Hook -> neuer Hook als 100755 committet (core.fileMode=false)" {
    _setup_full_globals
    local proj="$PROJECTS_ROOT/alt"
    mkdir -p "$proj"
    git -C "$proj" init -q
    printf 'x\n' > "$proj/f.txt"
    git -C "$proj" add f.txt
    git -C "$proj" -c user.name=T -c user.email=t@e.x commit -q -m init
    _run_tatara_realgit alt
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    local mode
    mode="$(git -C "$proj" ls-tree HEAD .claude/hooks/post-commit-verify.sh | cut -d' ' -f1)"
    [ "$mode" = "100755" ] || { echo "Hook-Modus '$mode' erwartet 100755"; false; }
}

@test "DRYRUN-1: Probelauf fuer neues Projekt nennt genau die Dateien, die der echte Lauf anlegt" {
    _setup_full_globals
    _run_tatara_realgit --dry-run neu
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    [ ! -e "$PROJECTS_ROOT/neu" ] || { echo "Probelauf hat geschrieben"; false; }
    local announced
    announced="$(printf '%s\n' "$output" | sed -n 's/.*wuerde anlegen: //p' | sort)"
    _run_tatara_realgit neu
    [ "$status" -eq 0 ] || { echo "Exit $status, Output: $output"; false; }
    local created
    created="$(git -C "$PROJECTS_ROOT/neu" ls-tree -r --name-only HEAD | sort)"
    [ "$announced" = "$created" ] || { echo "Probelauf:"; echo "$announced"; echo "Angelegt:"; echo "$created"; false; }
}
