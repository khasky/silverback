#!/usr/bin/env bash
# The verification check at the end of a turn. One script on four events,
# named by its argument:
#   edit    PostToolUse on a file edit: marks the session as edited.
#   ran     PostToolUse on a shell command: clears the mark when the command
#           is a check (a test, build, lint or type check), see is_check.
#   prompt  UserPromptSubmit: clears the mark, so a new request starts clean.
#   stop    Stop: a turn that edited files and ran no check after the last
#           edit is sent back once, to run the check that exercises the change
#           or to say which check did not run.
# /silverback:guard verify on|observe|off sets the mode: observe logs the turn
# to ~/.silverback/verify.log instead of sending it back. The mark lives under
# ~/.silverback, which the shell guard keeps the agent out of.
# Known ceiling: a check is recognised by its words, not by what it exercises,
# so any test run clears the mark, one that skips the changed code included.
set -euo pipefail

event=${1:?usage: verify.sh edit|ran|prompt|stop}
payload=$(cat)
# Copilot CLI documents the field as sessionId.
session=$(printf '%s' "$payload" |
  grep -oE '"(session_id|sessionId)"[[:space:]]*:[[:space:]]*"[A-Za-z0-9_-]+"' | head -n 1 |
  sed -E 's/.*"([A-Za-z0-9_-]+)"$/\1/') || true
[ -n "$session" ] || exit 0
dir="$HOME/.silverback/state"
mark="$dir/$session.edited"

# Words that name a check, and the first words of a segment that only reads,
# moves or commits files (cat test.log, grep -r lint, git commit -m "tests").
checks='test|tests|spec|specs|check|checks|lint|build|typecheck|verify|compile|vet|selftest|pytest|unittest|jest|vitest|mocha|tsc|eslint|ruff|mypy|pyright|tox|nox|make|ctest|phpunit|rspec|shellcheck|clippy|pester'
readers='test|[[]|cat|less|more|head|tail|grep|egrep|fgrep|rg|ls|dir|tree|find|echo|printf|type|gc|get-content|get-childitem|select-string|sls|sed|awk|wc|sort|diff|git|mkdir|touch|cp|mv|rm|cd|write-host|write-output|set-content|out-file|new-item|copy-item|move-item|remove-item'

# Exits 0 when a segment of the shell command (split at ; & | and newlines)
# is a check: it names one of the checks and does not start with a reader.
is_check() {
  printf '%s' "$payload" |
    grep -oE '"command"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"' | head -n 1 |
    sed -E 's/^"command"[[:space:]]*:[[:space:]]*"//; s/"$//; s/\\n/;/g' |
    tr ';&|' '\n\n\n' |
    awk -v checks="$checks" -v readers="$readers" '
      {
        line = tolower($0)
        sub(/^[[:space:](${]+/, "", line)
        while (match(line, /^[a-z_][a-z0-9_]*=[^[:space:]]*[[:space:]]+/)) line = substr(line, RLENGTH + 1)
        split(line, words, /[[:space:]]+/)
        first = words[1]
        sub(/.*[\/\\]/, "", first)
        if (first == "" || first ~ ("^(" readers ")$")) next
        if (line ~ ("(^|[^a-z0-9])(" checks ")([^a-z0-9]|$)")) { found = 1; exit }
      }
      END { exit !found }'
}

case $event in
  edit)
    mkdir -p "$dir"
    : > "$mark"
    ;;
  ran)
    if is_check; then rm -f "$mark"; fi
    ;;
  prompt)
    rm -f "$mark"
    ;;
  stop)
    [ -f "$mark" ] || exit 0
    # A turn the check already sent back ends the second time.
    if printf '%s' "$payload" | grep -qE '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then exit 0; fi
    rm -f "$mark"
    . "$(dirname "${BASH_SOURCE[0]}")/switch.sh"
    case $(switch_state verify) in
      off) ;;
      observe)
        printf '%s %s files edited after the last check\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$session" \
          >> "$HOME/.silverback/verify.log"
        ;;
      *)
        # Kimi Code documents a Stop block as exit 2 with the reason on stderr.
        if printf '%s' "$payload" | grep -q '"client_type"[[:space:]]*:[[:space:]]*"kimi'; then
          printf '%s\n' 'silverback: files were edited after the last test, build, lint or type check ran. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line.' >&2
          exit 2
        fi
        printf '%s\n' '{"decision":"block","reason":"silverback: files were edited after the last test, build, lint or type check ran. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line."}'
        ;;
    esac
    ;;
esac
exit 0
