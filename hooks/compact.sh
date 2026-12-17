#!/usr/bin/env bash
# PreCompact hook: what the compaction summary must keep, printed as extra
# instructions for it. Codex (the payload carries a turn_id) takes no plain
# text from this event, so there it prints nothing.
set -euo pipefail
IFS= read -r -d '' payload || true
if printf '%s' "$payload" | grep -q '"turn_id"[[:space:]]*:'; then exit 0; fi
# /silverback:rules off writes rules=off to the switch file: no ruleset then.
. "$(dirname "${BASH_SOURCE[0]}")/switch.sh"
switch_state rules
if [ "$switch_value" = off ]; then exit 0; fi
printf '%s\n' 'Keep in the summary, verbatim where it is a command, path or error: the task as the user stated it and every constraint or correction they gave; the files changed; each check run with its exact command and result, and each check not run; the open items. Record a finished step as claimed, with the command that proves it, so the next context re-runs that command before repeating the claim.'
