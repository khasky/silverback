#!/usr/bin/env bash
# UserPromptSubmit hook behind /silverback:guard and /silverback:rules. The
# first turns the guard's prompts (push, delete, history rewrite, publish,
# protected files) and the attribution rule off or on, hands the first three to
# auto mode's classifier with auto, and sets the verification check at the end
# of a turn to on, project, observe or off; the second
# turns the ruleset the plugin's hooks put in context off or on, or cuts it to
# its lite form, leaving every guard as it is. It answers the command itself and blocks the prompt, so no
# model turn runs and the agent never writes the switch file. Any other prompt
# passes untouched, a bare /guard or /rules included: that name may belong to
# another plugin.
# It also does the prompt step of the verification check (verify.sh prompt),
# so an agent that wires both runs one bash per prompt instead of two. A prompt
# that is not the command starts no process past reading stdin, unless a mark
# is there to remove.
set -euo pipefail

IFS= read -r -d '' payload || true

# A new request starts the verification check clean (see verify.sh).
re='"(session_id|sessionId)"[[:space:]]*:[[:space:]]*"([A-Za-z0-9_-]+)"'
if [[ $payload =~ $re ]] && [ -e "$HOME/.silverback/state/${BASH_REMATCH[2]}.edited" ]; then
  rm -f "$HOME/.silverback/state/${BASH_REMATCH[2]}.edited"
fi

prompt=''
re='"prompt"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
if [[ $payload =~ $re ]]; then
  prompt=${BASH_REMATCH[1]}
  prompt=${prompt//\\n/ }
  prompt=${prompt//\\r/ }
  prompt=${prompt//\\t/ }
fi

# Typed as text the command arrives as is; an interactive session can wrap it
# as <command-name>/silverback:guard</command-name><command-args>push off</command-args>.
envelope='^[[:space:]]*(<command-message>silverback:(guard|rules)</command-message>[[:space:]]*)?<command-name>[[:space:]]*/silverback:(guard|rules)[[:space:]]*</command-name>[[:space:]]*(<command-args>([^<]*)</command-args>)?[[:space:]]*$'
literal='^[[:space:]]*/silverback:(guard|rules)([[:space:]]+(.*))?$'
args=''
if [[ $prompt =~ $envelope ]]; then
  command=${BASH_REMATCH[3]}
  args=${BASH_REMATCH[5]:-}
  [ -z "${BASH_REMATCH[2]:-}" ] || [ "${BASH_REMATCH[2]}" = "$command" ] || exit 0
elif [[ $prompt =~ $literal ]]; then
  command=${BASH_REMATCH[1]}
  args=${BASH_REMATCH[3]}
else
  exit 0
fi

switch_file="$HOME/.silverback/guard"
switches='push delete history publish agents memory git attribution verify'
here=${BASH_SOURCE[0]%[/\\]*}
if [ "$here" = "${BASH_SOURCE[0]}" ]; then here=.; fi
. "$here/switch.sh"
label() {
  case $1 in
    push) description='push prompt' ;;
    delete) description='delete and discard prompt' ;;
    history) description='history-rewrite prompt' ;;
    publish) description='publish and merge prompt' ;;
    agents) description='agent-file prompt' ;;
    memory) description='memory-file prompt' ;;
    git) description='git-file prompt' ;;
    attribution) description='attribution rule and co-author prompt' ;;
    verify) description='verification check' ;;
    rules) description='ruleset' ;;
  esac
}
# One line per switch: its state and the command that changes it.
line() {
  local now flip
  switch_state "$1"
  now=$switch_value
  label "$1"
  if [ "$1" = verify ]; then
    flip='on|project|observe|off'
  elif [ "$1" = rules ]; then
    flip='on|lite|off'
  elif [[ $1 =~ ^(push|delete|history)$ ]]; then
    flip='on|auto|off'
  elif [ "$now" = on ]; then flip=off; else flip=on; fi
  if [ "$1" = rules ]; then
    printf -v reply '%s: %s (/silverback:rules %s)' "$description" "$now" "$flip"
  else
    printf -v reply '%s: %s (/silverback:guard %s %s)' "$description" "$now" "$1" "$flip"
  fi
}

read -r -a words <<< "$(printf '%s' "$args" | tr '[:upper:]' '[:lower:]')"
set -- ${words[@]+"${words[@]}"}
name='' value=''
if [ "$command" = rules ]; then
  title='silverback rules:'
  usage='usage: /silverback:rules [on|lite|off].'
  if [ $# -eq 1 ] && [[ $1 =~ ^(on|lite|off)$ ]]; then name=rules value=$1; fi
else
  title='silverback guard:'
  usage='usage: /silverback:guard [push|delete|history] [on|auto|off], /silverback:guard [publish|agents|memory|git|attribution] [on|off], /silverback:guard verify [on|project|observe|off].'
  if [ $# -eq 2 ] && { { [[ $1 =~ ^(push|delete|history|publish|agents|memory|git|attribution)$ ]] && [[ $2 =~ ^(on|off)$ ]]; } ||
    { [[ $1 =~ ^(push|delete|history)$ ]] && [ "$2" = auto ]; } ||
    { [ "$1" = verify ] && [[ $2 =~ ^(on|project|observe|off)$ ]]; }; }; then name=$1 value=$2; fi
fi
if [ -n "$name" ]; then
  switch_state "$name"
  label "$name"
  if [ "$switch_value" = "$value" ]; then
    title="$title $description is already $value."
  else
    mkdir -p "${switch_file%/*}"
    if ! mkdir "$switch_file.lock" 2>/dev/null; then
      echo "silverback: switch file busy. Check its lock before retrying." >&2
      exit 2
    fi
    trap 'rm -f "$switch_file.lock/new"; rmdir "$switch_file.lock"' EXIT
    {
      if [ -f "$switch_file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
          case $line in "$name="*) continue ;; esac
          printf '%s\n' "$line"
        done < "$switch_file"
      fi
      # Written even when on: the line outranks the plugin option.
      printf '%s=%s\n' "$name" "$value"
    } > "$switch_file.lock/new"
    mv -f "$switch_file.lock/new" "$switch_file"
    title="$title $description turned $value."
  fi
elif [ $# -ne 0 ]; then
  title="$title $usage"
fi

reason=$title
if [ "$command" = rules ]; then
  line rules
  reason="$reason\\n$reply\\nA change reaches the main session at its next start (a new session or /clear) and subagents at once. The guard hooks stay as /silverback:guard sets them."
else
  for name in $switches; do line "$name"; reason="$reason\\n$reply"; done
fi
printf '{"decision":"block","reason":"%s"}\n' "$reason"
exit 0
