# Windows-Checkliste: einmaliger Durchlauf auf echtem Windows

Die CI-Suite prüft `tatara-universal` unter Git Bash, aber mit gestubbten Installern. Diese
Checkliste deckt ab, was nur auf einem echten Rechner sichtbar wird: die
offiziellen Installer, PATH nach der Installation, `bd init`, Login und Kickoff.

**Ausgangslage:** frisches Windows 10/11 (echt oder VM), nur **Git for Windows**
installiert (Standardoptionen, also `core.autocrlf=true`). Kein claude, kein bd,
kein jq. Alle Befehle in **Git Bash**, sofern nicht anders vermerkt.

Geprüft wird die universelle Fassung `tatara-universal`; das bisherige `tatara`
läuft unter Windows nicht.

Bei jeder Abweichung: Befehl, vollständige Ausgabe und Schrittnummer notieren.

| # | Schritt | Erwartetes Ergebnis |
|---|---------|---------------------|
| 1 | `uname -s` | `MINGW64_NT-10.0-…` |
| 2 | `git clone https://github.com/alfhellmund/tatara.git && cd tatara` (vor dem Merge: `git clone -b feature/tatara-universal …`) | Klon ohne Fehler |
| 3 | `file tatara-universal` | `… script text executable` **ohne** `with CRLF line terminators` |
| 4 | `./tatara-universal -h` | Hilfe; Abschnitt Plattform nennt „Windows (Git Bash oder WSL)“, Paketmanager „winget oder scoop“ |
| 5 | `git config --global user.name "Test"` und `git config --global user.email "test@example.com"` | — |
| 6 | `./tatara-universal --check` | Exit ≠ 0; bd fehlt „wird bei Setup zur Installation angeboten“; claude-Zeile nennt `https://claude.ai/install.ps1` |
| 7 | `./tatara-universal --bootstrap-globals` | Rückfrage claude-Installation (PowerShell); mit `y` beantworten |
| 7a | | PowerShell-Installer läuft durch; danach entweder „claude installiert (…)“ oder „claude noch nicht im PATH — neue Shell öffnen …“ |
| 7b | | Warnung, dass jq fehlt und die Hook-Registrierung übersprungen wird; `~/.claude/` enthält CLAUDE.md, Workflow, 6 Agenten, 2 Hooks |
| 8 | Git Bash schließen, neu öffnen; `claude --version` | Version wird angezeigt (sonst: `echo $PATH` notieren — enthält es `~/.local/bin`?) |
| 9 | `claude auth login` | Browser-Login klappt; `claude auth status` zeigt `"loggedIn": true` |
| 10 | `./tatara-universal demo "Windows-Probe"` | Rückfrage bd-Installation (PowerShell, gastownhall/beads); mit `y` beantworten |
| 10a | | Beads-Installer läuft durch; danach Warnung „bd liegt in …/Programs/bd und ist nicht im PATH — für diesen Lauf ergänzt“ mit PowerShell-Befehl für den dauerhaften Eintrag, dann „bd installiert“ |
| 10a' | Den PowerShell-Befehl aus der Warnung in einer PowerShell ausführen, Git Bash neu öffnen, `bd --version` | Version wird angezeigt |
| 10b | | Projekt unter `~/Development/demo` angelegt; `bd init` ohne Fehler; Initial-Commit |
| 10c | | Rückfrage Kickoff; mit `y` beantworten → claude startet **direkt im Kickoff** (nicht: Fehlermeldung zu `C:/Program Files/Git/kickoff`) |
| 11 | claude beenden; `cd ~/Development/demo && git ls-files -s .claude/hooks/post-commit-verify.sh` | Modus `100755` |
| 12 | `file .claude/hooks/post-commit-verify.sh` | kein `CRLF` |
| 13 | `cat .gitattributes` | enthält `*.sh text eol=lf` |
| 14 | `winget install jqlang.jq`, Shell neu öffnen, `jq --version` | jq vorhanden |
| 15 | In `demo`: `claude`, dann einen Commit per Claude ausführen lassen | Nach dem Commit erscheint der Hook-Kontext „HEAD-COMMIT STAT …“ mit dem richtigen Commit |
| 16 | `cd ~/tatara && ./tatara-universal --snapshot-globals` | Exit 1, „wird unter Windows nicht unterstützt“; Skript unverändert (`git status` sauber) |

## Was die Ergebnisse bedeuten

- **3, 12 mit CRLF:** `.gitattributes` greift nicht. Bitte `git config core.autocrlf` notieren.
- **7a/10a ohne Installation:** Der PowerShell-Aufruf scheitert, z. B. wegen
  Execution Policy oder Proxy. Bitte die Ausgabe der PowerShell notieren.
- **8 nicht im PATH:** Das ist für die laufende Shell zu erwarten. Ein Fehler
  ist es nur, wenn `claude` auch in einer neuen Git Bash fehlt.
- **10a ohne Warnung, aber Abbruch „bd nach Installation nicht im PATH“:** Der
  Beads-Installer hat bd nicht unter `%LOCALAPPDATA%\Programs\bd` abgelegt
  (z. B. Fallback auf `go install`). Bitte die Installer-Ausgabe notieren.
- **10c mit Pfad-Fehler:** Git Bash wertet `MSYS2_ARG_CONV_EXCL` nicht aus.
  tatara setzt bewusst nur diese Variable und nur für `/kickoff`, weil die
  Claude-Session sie erbt; ob Git for Windows sie beachtet, klärt erst dieser
  Schritt.
- **15 ohne Hook-Kontext:** Claude Code führt den Hook nicht in Git Bash aus.
  Bitte `claude --debug` und die Hook-Zeilen der Ausgabe notieren.
