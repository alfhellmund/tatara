#!/usr/bin/env bash
# ~/.claude/hooks/pre-bash-guard.sh
# PreToolUse-Hook: blockiert destruktive Bash-Befehle.
#
# Konfiguration in settings.json:
#   "PreToolUse": [{ "matcher": "Bash", "hooks": [{ "type": "command",
#     "command": "~/.claude/hooks/pre-bash-guard.sh" }] }]

set -uo pipefail

input=$(cat)
command=$(echo "$input" | jq -r '.tool_input.command // empty')

if [ -z "$command" ]; then
    exit 0
fi

# Destruktive Muster (erweiterte reguläre Ausdrücke). Jedes Muster zielt
# auf das Wurzel- oder Home-Verzeichnis als Ganzes; `rm -rf /tmp/build`
# oder `rm -rf ~/.cache` bleiben erlaubt, sonst blockiert der Hook zu viel
# (Anti-Pattern 1 in Abschnitt 14.9).
# shellcheck disable=SC2016  # $HOME soll hier wörtlich im Muster stehen
BLOCKED_PATTERNS=(
    'rm -[a-zA-Z]*r[a-zA-Z]* +/( |$|\*)'
    'rm -[a-zA-Z]*r[a-zA-Z]* +~( |$|/\*)'
    'rm -[a-zA-Z]*r[a-zA-Z]* +"?\$HOME"?( |$|/\*)'
    'rm .*--no-preserve-root'
    '> */dev/(sd|disk|nvme)'
    'dd +if=/dev/(zero|random|urandom) +of=/dev/'
    'mkfs\.'
    'shred +-'
    ':\(\) *\{ *:\|:& *\}; *:'
    'chmod +-R +777 +/( |$)'
    'chown +-R +[a-zA-Z0-9_]+ +/( |$)'
)

for pattern in "${BLOCKED_PATTERNS[@]}"; do
    if echo "$command" | grep -qE -e "$pattern"; then
        echo "[guard] Blockiert: '$pattern' in: $command" >&2
        jq -n \
            --arg reason "Destruktiver Bash-Befehl blockiert: '$pattern'" \
            --arg context "Geblockt in ~/.claude/hooks/pre-bash-guard.sh. Pruefe sichereren Ansatz." \
            '{
                hookSpecificOutput: {
                    hookEventName: "PreToolUse",
                    permissionDecision: "deny",
                    permissionDecisionReason: $reason,
                    additionalContext: $context
                }
            }'
        exit 2
    fi
done

exit 0
