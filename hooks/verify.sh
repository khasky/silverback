#!/usr/bin/env bash
# An edit sets a marker. A recognized successful check clears it. Unknown
# results produce a notice, failures or missing checks trigger one reminder.
set -euo pipefail

event=${1:?usage: verify.sh edit|ran|prompt|stop}
IFS= read -r -d '' payload || true
# Copilot CLI documents the field as sessionId.
re='"(session_id|sessionId)"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)"'
[[ $payload =~ $re ]] || exit 0
session=${BASH_REMATCH[2]}
dir="$HOME/.silverback/state"
mark="$dir/$session.edited"

here=${BASH_SOURCE[0]%[/\\]*}
if [ "$here" = "${BASH_SOURCE[0]}" ]; then here=.; fi
# Match the executable and subcommand, never arbitrary arguments.
is_check() {
  local rest segment first status=1
  local command_re='"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
  local split_re='^([^;&|]*)[;&|](.*)$'
  local lead_re='^[[:space:](${]+(.*)$'
  local assign_re='^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+(.*)$'
  local key value check
  while IFS='=' read -r key value; do
    if [ "$key" = check ]; then check=${value%$'\r'}; fi
  done < "$here/policy.txt"
  [[ $payload =~ $command_re ]] || return 1
  rest="${BASH_REMATCH[1]//\\n/;};"
  shopt -s nocasematch
  while [[ $rest =~ $split_re ]]; do
    segment=${BASH_REMATCH[1]}
    rest=${BASH_REMATCH[2]}
    if [[ $segment =~ $lead_re ]]; then segment=${BASH_REMATCH[1]}; fi
    while [[ $segment =~ $assign_re ]]; do segment=${BASH_REMATCH[1]}; done
    segment=${segment//\\\\//}
    first=${segment%% *}
    segment="${first##*/}${segment#"$first"}"
    if [[ $segment =~ $check ]]; then status=0; break; fi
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
    if [ -e "$mark" ] && is_check; then
      failure='"(exit_code|exitCode|returncode)"[[:space:]]*:[[:space:]]*-?[1-9]|"(is_error|interrupted)"[[:space:]]*:[[:space:]]*true|"success"[[:space:]]*:[[:space:]]*false|"status"[[:space:]]*:[[:space:]]*"(failed|error)"'
      success='"(exit_code|exitCode|returncode)"[[:space:]]*:[[:space:]]*0([,}]|[[:space:]])|"success"[[:space:]]*:[[:space:]]*true'
      if [[ $payload =~ $failure ]]; then echo failed > "$mark"
      elif [[ $payload =~ $success ]]; then rm -f "$mark"
      else echo attempted > "$mark"; fi
    fi
    ;;
  prompt)
    if [ -e "$mark" ]; then rm -f "$mark"; fi
    ;;
  stop)
    [ -f "$mark" ] || exit 0
    # A turn the check already sent back ends the second time.
    re='"stop_hook_active"[[:space:]]*:[[:space:]]*true'
    if [[ $payload =~ $re ]]; then exit 0; fi
    result=''
    IFS= read -r result < "$mark" || true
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
        if [ "$result" = attempted ]; then
          echo '{"systemMessage":"silverback: check attempted, outcome unavailable. Verify its output before claiming success."}'
          exit 0
        fi
        # Kimi Code documents a Stop block as exit 2 with the reason on stderr.
        re='"client_type"[[:space:]]*:[[:space:]]*"kimi'
        if [[ $payload =~ $re ]]; then
          printf '%s\n' 'silverback: edits remain unchecked or the last check failed. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line.' >&2
          exit 2
        fi
        printf '%s\n' '{"decision":"block","reason":"silverback: edits remain unchecked or the last check failed. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line."}'
        ;;
    esac
    ;;
esac
exit 0
