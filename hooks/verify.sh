#!/usr/bin/env bash
# An edit sets a marker. A recognized check records its outcome in it: passed
# ends the turn quietly, unknown results produce a notice, failures or missing
# checks trigger one reminder. With verify=project a cloud session runs the
# repository's own scripts/check.sh instead.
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
# Match the executable and subcommand, never arbitrary arguments. Sets
# check_name to the matched words and masked to 1 when the exit status belongs
# to something after the check (a pipe, ; or ||), so it says nothing about it.
is_check() {
  local rest segment raw tail first status=1
  local command_re='"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
  local split_re='^([^;&|]*)([;&|])(.*)$'
  local lead_re='^[[:space:](${]+(.*)$'
  local assign_re='^[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+(.*)$'
  local key value check
  check_name=''
  masked=0
  while IFS='=' read -r key value; do
    if [ "$key" = check ]; then check=${value%$'\r'}; fi
  done < "$here/policy.txt"
  [[ $payload =~ $command_re ]] || return 1
  rest="${BASH_REMATCH[1]//\\n/;};"
  shopt -s nocasematch
  while [[ $rest =~ $split_re ]]; do
    raw=${BASH_REMATCH[1]}
    tail="${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
    rest=${BASH_REMATCH[3]}
    segment=$raw
    if [[ $segment =~ $lead_re ]]; then segment=${BASH_REMATCH[1]}; fi
    while [[ $segment =~ $assign_re ]]; do segment=${BASH_REMATCH[1]}; done
    segment=${segment//\\\\//}
    first=${segment%% *}
    segment="${first##*/}${segment#"$first"}"
    if [[ $segment =~ $check ]]; then
      check_name=${BASH_REMATCH[0]%[ :]}
      status=0
      break
    fi
  done
  shopt -u nocasematch
  if [ $status = 0 ]; then
    while [[ $tail == *[\;[:space:]] ]]; do tail=${tail%?}; done
    if [[ $raw == *'>' ]]; then tail=">$tail"; fi
    tail=${tail//&&/}
    tail=${tail//>&/}
    tail=${tail//&>/}
    if [[ $tail == *[\;\|\&]* ]]; then masked=1; fi
  fi
  return $status
}

case $event in
  edit)
    [ -d "$dir" ] || mkdir -p "$dir"
    : > "$mark"
    ;;
  ran)
    if [ -e "$mark" ] && is_check; then
      failure='"hook_event_name"[[:space:]]*:[[:space:]]*"PostToolUseFailure"|"(exit_code|exitCode|returncode)"[[:space:]]*:[[:space:]]*-?[1-9]|"(is_error|interrupted)"[[:space:]]*:[[:space:]]*true|"success"[[:space:]]*:[[:space:]]*false|"status"[[:space:]]*:[[:space:]]*"(failed|error)"'
      success='"(exit_code|exitCode|returncode)"[[:space:]]*:[[:space:]]*0([,}]|[[:space:]])|"success"[[:space:]]*:[[:space:]]*true'
      # Claude Code sends no exit code: PostToolUse runs after a command that
      # succeeded and PostToolUseFailure after one that did not. Its shell
      # result carries "interrupted"; these fields mark a command still running
      # or a non-zero exit it does not count as an error.
      claude='"hook_event_name"[[:space:]]*:[[:space:]]*"PostToolUse"'
      finished='"interrupted"[[:space:]]*:[[:space:]]*false'
      unclear='"(backgroundTaskId|returnCodeInterpretation|exitMeaning|hiddenRunFailure)"[[:space:]]*:'
      status=attempted
      if [[ $payload =~ $failure ]]; then status=failed
      elif [ "$masked" = 1 ]; then :
      elif [[ $payload =~ $success ]]; then status=passed
      elif [[ $payload =~ $claude && $payload =~ $finished && ! $payload =~ $unclear ]]; then status=passed; fi
      current=''
      IFS= read -r current < "$mark" || true
      if [ "$status" = failed ]; then
        printf 'failed %s\n' "$check_name" > "$mark"
      else
        # Another check passing does not answer for the one that failed.
        case $current in
          "failed $check_name") ;;
          failed*) exit 0 ;;
        esac
        if [ "$status" = attempted ] && [ "$current" = passed ]; then exit 0; fi
        printf '%s\n' "$status" > "$mark"
      fi
    fi
    ;;
  prompt)
    if [ -e "$mark" ]; then rm -f "$mark"; fi
    ;;
  stop)
    [ -f "$mark" ] || exit 0
    . "$here/switch.sh"
    switch_state verify
    again=0
    re='"stop_hook_active"[[:space:]]*:[[:space:]]*true'
    if [[ $payload =~ $re ]]; then again=1; fi
    # The repository's own gate, only where the machine is disposable: a hook
    # runs outside the sandbox, so on a user's computer it would hand the
    # repository's scripts everything the user can reach.
    project=${CLAUDE_PROJECT_DIR:-.}
    if [ "$switch_value" = project ] && [ "${CLAUDE_CODE_REMOTE:-}" = true ] && [ -f "$project/scripts/check.sh" ]; then
      tries=0
      if [ "$again" = 1 ] && [ -f "$dir/$session.tries" ]; then IFS= read -r tries < "$dir/$session.tries" || true; fi
      log="$dir/$session.check.log"
      if (cd "$project" && bash scripts/check.sh) > "$log" 2>&1 < /dev/null; then
        rm -f "$mark" "$dir/$session.tries" "$log"
        exit 0
      fi
      tries=$((tries + 1))
      if [ "$tries" -gt 3 ]; then
        rm -f "$mark" "$dir/$session.tries" "$log"
        echo '{"systemMessage":"silverback: scripts/check.sh still fails after three attempts to fix it. The turn ends with a failing check."}'
        exit 0
      fi
      printf '%s\n' "$tries" > "$dir/$session.tries"
      {
        echo 'silverback: scripts/check.sh failed. Fix what it reports. If the check is wrong or needs something this session cannot reach, say what blocks it and leave the check as it is.'
        tail -n 80 "$log" | tail -c 8000
      } >&2
      # Claude Code reads an empty stdout next to "no such file" on stderr as a
      # missing hook script.
      echo 'scripts/check.sh failed'
      exit 2
    fi
    # A turn the check already sent back ends the second time.
    if [ "$again" = 1 ]; then exit 0; fi
    result=''
    IFS= read -r result < "$mark" || true
    rm -f "$mark"
    if [ "$result" = passed ]; then exit 0; fi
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
