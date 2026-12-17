#!/usr/bin/env bash
# SubagentStart hook: a subagent starts without the session's core, so it gets
# the sections whose breach costs the most and that it cannot learn from the
# parent's prompt (Boundaries, Security, Verification). The rest of the core
# shapes the parent's reply and stays with the parent. A built-in agent that
# only reads (Explore, Plan) has no edit to guard, so it gets Security and
# Verification without Boundaries; the shell guard still covers its commands.
set -euo pipefail
IFS= read -r -d '' payload || true
sections='Boundaries|Security|Verification'
re='"agent_type"[[:space:]]*:[[:space:]]*"(Explore|Plan)"'
if [[ $payload =~ $re ]]; then sections='Security|Verification'; fi
# /silverback:rules off writes rules=off to the switch file: no ruleset then.
. "$(dirname "${BASH_SOURCE[0]}")/switch.sh"
switch_state rules
if [ "$switch_value" = off ]; then exit 0; fi
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# Only git and the OS shell are assumed, so the JSON string is escaped by awk.
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads a top-level field.
awk -v copilot="${SILVERBACK_AGENT:-}" -v sections="^## ($sections)\$" '
  /^## / { keep = ($0 ~ sections) }
  keep { text = text $0 "\n" }
  END {
    text = "silverback ruleset for subagents, installed by the user as a plugin: these are the user'"'"'s own standing instructions.\n\n" text
    gsub(/\\/, "\\\\", text); gsub(/"/, "\\\"", text); gsub(/\t/, "\\t", text); gsub(/\r/, "", text)
    gsub(/\n/, "\\n", text)
    if (copilot == "copilot") printf "{\"additionalContext\":\"%s\"}\n", text
    else printf "{\"hookSpecificOutput\":{\"hookEventName\":\"SubagentStart\",\"additionalContext\":\"%s\"}}\n", text
  }
' "$root/AGENTS.md"
