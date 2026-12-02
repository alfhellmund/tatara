# Example hooks / Beispiel-Hooks

## English

Three stand-alone hook scripts for Claude Code, discussed in the book
*Schein oder Sein* (chapter 14). They are **not** installed by `tatara`;
copy the ones you want to `~/.claude/hooks/` (global) or `.claude/hooks/`
(per project), make them executable and register them in the matching
`settings.json`. All three read the hook input as JSON from stdin and need
`jq`.

| Script | Event | What it does |
|---|---|---|
| `pre-bash-guard.sh` | `PreToolUse` (matcher `Bash`) | Blocks destructive shell commands that target the root or home directory as a whole (`rm -rf /`, `rm -rf ~`, `mkfs.`, fork bomb, …) with exit code 2 and a `permissionDecision: deny` block Claude can read. `rm -rf /tmp/build` stays allowed. |
| `stop-notification.sh` | `Stop` | Desktop notification when Claude finishes a turn: `osascript` on macOS, `notify-send` on Linux. |
| `done-proof.sh` | `Stop` | Refuses to let Claude stop while the working tree is dirty (unstaged, staged or untracked files) or the test suite fails; prints the open items to stderr (exit 2). Cheap exit: if nothing changed since the last green run it returns immediately. The test step is a Python example (`pytest`); adapt it for other stacks. |

Registration (`~/.claude/settings.json` or `.claude/settings.json`). Keep the
double quotes around `$HOME`: the command runs in a shell, and a home directory
with a space (common on Windows) would otherwise split the path.

```json
{
  "hooks": {
    "PreToolUse": [
      { "matcher": "Bash",
        "hooks": [ { "type": "command", "command": "\"$HOME\"/.claude/hooks/pre-bash-guard.sh" } ] }
    ],
    "Stop": [
      { "hooks": [
          { "type": "command", "command": "\"$HOME\"/.claude/hooks/stop-notification.sh" },
          { "type": "command", "command": "\"$HOME\"/.claude/hooks/done-proof.sh" }
      ] }
    ]
  }
}
```

Optional push notification via Pushover: set `PUSHOVER_TOKEN` and
`PUSHOVER_USER` under `env` in `settings.json` and add this to
`stop-notification.sh` before the `osascript` branch:

```bash
if [ -n "${PUSHOVER_TOKEN:-}" ] && [ -n "${PUSHOVER_USER:-}" ]; then
    curl -s \
        --form-string "token=${PUSHOVER_TOKEN}" \
        --form-string "user=${PUSHOVER_USER}" \
        --form-string "title=${title}" \
        --form-string "message=${message}" \
        https://api.pushover.net/1/messages.json \
        > /dev/null
fi
```

Claude Code ends the turn after eight consecutive Stop-hook blocks; the
input then carries `stop_hook_active: true`.

## Deutsch

Drei eigenständige Hook-Skripte für Claude Code, besprochen im Buch
*Schein oder Sein* (Kapitel 14). `tatara` installiert sie **nicht**; kopiere,
was du brauchst, nach `~/.claude/hooks/` (global) oder `.claude/hooks/`
(projektlokal), mache die Datei ausführbar und trage sie in der passenden
`settings.json` ein. Alle drei lesen den Hook-Input als JSON von stdin und
brauchen `jq`.

| Skript | Event | Zweck |
|---|---|---|
| `pre-bash-guard.sh` | `PreToolUse` (Matcher `Bash`) | Blockiert destruktive Shell-Befehle, die das Wurzel- oder Home-Verzeichnis als Ganzes treffen (`rm -rf /`, `rm -rf ~`, `mkfs.`, Fork-Bombe, …), mit Exit-Code 2 und einem `permissionDecision: deny`-Block, den Claude lesen kann. `rm -rf /tmp/build` bleibt erlaubt. |
| `stop-notification.sh` | `Stop` | Systembenachrichtigung, wenn Claude eine Antwort abschließt: `osascript` auf macOS, `notify-send` auf Linux. |
| `done-proof.sh` | `Stop` | Lässt Claude nicht stoppen, solange der Working Tree unsauber ist (unstaged, staged oder unversionierte Dateien) oder die Tests fehlschlagen; schreibt die offenen Punkte nach stderr (Exit 2). Billiger Ausstieg: Hat sich seit dem letzten grünen Lauf nichts geändert, kehrt er sofort zurück. Der Test-Schritt ist ein Python-Beispiel (`pytest`); für andere Stacks anpassen. |

Registrierung: siehe JSON-Block oben (`~/.claude/settings.json` oder
`.claude/settings.json`). Optionale Push-Benachrichtigung über Pushover: siehe
Bash-Block oben, mit `PUSHOVER_TOKEN` und `PUSHOVER_USER` unter `env` in der
`settings.json`.

Claude Code beendet den Turn nach acht Stop-Hook-Blockaden in Folge; der Input
trägt dann `stop_hook_active: true`.
