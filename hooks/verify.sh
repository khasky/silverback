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
# Past reading stdin it starts a process only to create or remove the mark:
# every match is bash's own [[ =~ ]], since on Windows each child process costs
# a process start and the hook runs after every tool call.
set -euo pipefail

event=${1:?usage: verify.sh edit|ran|prompt|stop}
payload=$(cat)
# Copilot CLI documents the field as sessionId.
re='"(session_id|sessionId)"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)"'
[[ $payload =~ $re ]] || exit 0
session=${BASH_REMATCH[2]}
dir="$HOME/.silverback/state"
mark="$dir/$session.edited"

# Words that name a check, and the first words of a segment that only reads,
# moves or commits files (cat test.log, grep -r lint, git commit -m "tests").
checks='test|tests|spec|specs|check|checks|lint|build|typecheck|verify|compile|vet|selftest|pytest|unittest|jest|vitest|mocha|tsc|eslint|ruff|mypy|pyright|tox|nox|make|ctest|phpunit|rspec|shellcheck|clippy|pester'
readers='test|[[]|cat|less|more|head|tail|grep|egrep|fgrep|rg|ls|dir|tree|find|echo|printf|type|gc|get-content|get-childitem|select-string|sls|sed|awk|wc|sort|diff|git|mkdir|touch|cp|mv|rm|cd|write-host|write-output|set-content|out-file|new-item|copy-item|move-item|remove-item'

# Returns 0 when a segment of the shell command (split at ; & | and escaped
# newlines) is a check: it names one of the checks and does not start with a
# reader. Case is ignored throughout.
is_check() {
  local rest segment first status=1
  local command_re='"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
  local split_re='^([^;&|]*)[;&|](.*)$'
  local lead_re='^[[:space:](${]+(.*)$'
  local assign_re='^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+(.*)$'
  local first_re='^([^[:space:]]+)'
  local reader_re="^($readers)\$"
  local check_re="(^|[^a-z0-9])($checks)([^a-z0-9]|\$)"
  [[ $payload =~ $command_re ]] || return 1
  rest="${BASH_REMATCH[1]//\\n/;};"
  shopt -s nocasematch
  while [[ $rest =~ $split_re ]]; do
    segment=${BASH_REMATCH[1]}
    rest=${BASH_REMATCH[2]}
    if [[ $segment =~ $lead_re ]]; then segment=${BASH_REMATCH[1]}; fi
    while [[ $segment =~ $assign_re ]]; do segment=${BASH_REMATCH[1]}; done
    [[ $segment =~ $first_re ]] || continue
    first=${BASH_REMATCH[1]##*/}
    first=${first##*\\}
    [[ $first =~ $reader_re ]] && continue
    if [[ $segment =~ $check_re ]]; then status=0; break; fi
  done
  shopt -u nocasematch
  return $status
}

case $event in
  edit)
    [ -d "$dir" ] || mkdir -p "$dir"
    : > "$mark"
    ;;
  ran)
    if [ -e "$mark" ] && is_check; then rm -f "$mark"; fi
    ;;
  prompt)
    if [ -e "$mark" ]; then rm -f "$mark"; fi
    ;;
  stop)
    [ -f "$mark" ] || exit 0
    # A turn the check already sent back ends the second time.
    re='"stop_hook_active"[[:space:]]*:[[:space:]]*true'
    if [[ $payload =~ $re ]]; then exit 0; fi
    rm -f "$mark"
    here=${BASH_SOURCE[0]%[/\\]*}
    if [ "$here" = "${BASH_SOURCE[0]}" ]; then here=.; fi
    . "$here/switch.sh"
    switch_state verify
    case $switch_value in
      off) ;;
      observe)
        printf '%s %s files edited after the last check\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$session" \
          >> "$HOME/.silverback/verify.log"
        ;;
      *)
        # Kimi Code documents a Stop block as exit 2 with the reason on stderr.
        re='"client_type"[[:space:]]*:[[:space:]]*"kimi'
        if [[ $payload =~ $re ]]; then
          printf '%s\n' 'silverback: files were edited after the last test, build, lint or type check ran. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line.' >&2
          exit 2
        fi
        printf '%s\n' '{"decision":"block","reason":"silverback: files were edited after the last test, build, lint or type check ran. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line."}'
        ;;
    esac
    ;;
esac
exit 0
