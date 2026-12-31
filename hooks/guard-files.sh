#!/usr/bin/env bash
# PreToolUse guard for file-editing tools (Edit, Write, MultiEdit,
# NotebookEdit, Codex apply_patch, Droid ApplyPatch): an edit to a file that constrains the
# agent or to its persistent memory goes to the user to confirm. The shell
# guard sees only shell commands, and an edit tool reaches these files without
# one. With the argument "read" it guards Read and Grep against secrets files.
# Known ceiling: a file written through the shell (echo > AGENTS.md) is not seen.
set -euo pipefail
# Outside a Windows confirmation every match is bash's own [[ =~ ]],
# since on Windows each child process costs a process start and the hook runs
# before every edit.

payload=$(cat)

# Codex sends a turn_id and cannot ask (see guard.sh), so there the edit is
# denied and the reason names the switch that turns this check off.
codex=0
re='"turn_id"[[:space:]]*:'
if [[ $payload =~ $re ]]; then codex=1; fi
kimi=0
re='"client_type"[[:space:]]*:[[:space:]]*"kimi'
if [[ $payload =~ $re ]]; then kimi=1; fi
# Kimi Code lets a call through when a hook ends with any status but 2, so
# there (see guard.sh) a guard that breaks blocks the call instead of waving it through.
if [ "$kimi" = 1 ]; then
  trap 'status=$?; if [ "$status" != 0 ] && [ "$status" != 2 ]; then echo "silverback: the guard failed (exit $status), so the call is blocked: the user runs it." >&2; exit 2; fi' EXIT
fi

# The edited paths, one per line: file_path, notebook_path or (Copilot CLI)
# path of an edit tool, or every "*** Add/Update/Delete File:" and
# "*** Move to:" line of an apply_patch, each taken in turn from the rest of the
# payload. JSON-escaped backslashes become forward slashes.
# Some clients serialize the arguments as a JSON string.
nested='"toolArgs"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
if [[ $payload =~ $nested ]]; then
  inner=${BASH_REMATCH[1]//\\\"/\"}
  payload+=" ${inner//\\\\/\\}"
fi
paths=''
rest=$payload
path_re='("(file_path|notebook_path|path)"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"|\*\*\* ((Add|Update|Delete) File|Move to): (([^"\\]|\\[^n])*))(.*)$'
while [[ $rest =~ $path_re ]]; do
  if [ -n "${BASH_REMATCH[3]}" ] || [ -n "${BASH_REMATCH[2]}" ]; then path=${BASH_REMATCH[3]}; else path=${BASH_REMATCH[7]}; fi
  rest=${BASH_REMATCH[9]}
  path=${path//\\\\//}
  path=${path//\\\///}
  paths+="$path"$'\n'
done
paths=${paths%$'\n'}
here=${BASH_SOURCE[0]%[/\\]*}
if [ "$here" = "${BASH_SOURCE[0]}" ]; then here=.; fi
. "$here/switch.sh"

# Three kinds of protected file, each with its own switch.
# A path belongs to the first kind that matches: memory, git, agents.
while IFS='=' read -r key value; do
  case $key in
    agents|memory|git|own|secret|template) printf -v "${key}_files" '%s' "${value%$'\r'}" ;;
  esac
done < "$here/policy.txt"
# "read" guards the read tools instead: a file whose whole content is secrets
# stays out of the transcript, as it does for cat in guard.sh. A content search
# prints its lines; any other search mode prints names or counts.
if [ "${1:-}" = read ]; then
  re='"tool_name"[[:space:]]*:[[:space:]]*"Grep"'
  content='"output_mode"[[:space:]]*:[[:space:]]*"content"'
  if [[ $payload =~ $re && ! $payload =~ $content ]]; then exit 0; fi
  shopt -s nocasematch
  while IFS= read -r path; do
    if [[ $path =~ $secret_files && ! $path =~ $template_files ]]; then
      echo "Blocked by the silverback guard: reading a secrets file ($path). Its content enters the transcript: list the variable names (cut -d= -f1 .env) or test that the one the task needs is set. The user makes an edit to it." >&2
      exit 2
    fi
  done <<< "$paths"
  exit 0
fi
root=${here//\\//}
root=${root%/*}
if [[ $root != /* && $root != ?:/* ]]; then root=$(cd "$here/.." && pwd); fi
project=$PWD
if [[ $OSTYPE == msys* ]]; then project=$(pwd -W); fi
cwd_re='"cwd"[[:space:]]*:[[:space:]]*"([^"]+)"'
if [[ $payload =~ $cwd_re ]]; then project=${BASH_REMATCH[1]//\\\\//}; fi

if [ -z "$paths" ]; then
  # A payload that names a file the guard cannot read (cut off, or in a shape
  # it does not parse) goes to the user rather than through unchecked.
  re='"(file_path|notebook_path|path)"[[:space:]]*:|\*\*\* (Add|Update|Delete) File:'
  [[ $payload =~ $re ]] || exit 0
  # The kind is unknown, so only all three switches off let it through.
  states=''
  for kind in memory git agents; do
    switch_state "$kind"
    states+=$switch_value
  done
  if [ "$states" = offoffoff ]; then exit 0; fi
  message="silverback: the file guard could not read which file this edits. Approve only if you have read it."
  kind=''
else
  shopt -s nocasematch
  hit=''
  while IFS= read -r path; do
    full=$path
    if [[ $full != /* && $full != ?:/* ]]; then full="$project/${full#./}"; fi
    relative=${full#"$root/"}
    if [[ $relative != "$full" && $relative =~ $own_files ]]; then
      path=".silverback/$relative"
    elif [[ $full == "$project/"* && -f "$project/hooks/guard-files.sh" && -f "$project/rules/INDEX.md" ]]; then
      relative=${full#"$project/"}
      if [[ $relative =~ $own_files ]]; then path=".silverback/$relative"; fi
    fi
    for kind in memory git agents; do
      pattern="${kind}_files"
      [[ $path =~ ${!pattern} ]] || continue
      switch_state "$kind"
      if [ "$switch_value" != off ]; then hit=$full; fi
      break
    done
    if [ -n "$hit" ]; then break; fi
  done <<< "$paths"
  shopt -u nocasematch
  if [ -z "$hit" ]; then exit 0; fi
  hit=${hit//\\/\\\\}
  hit=${hit//\"/\\\"}
  case $kind in
    memory) what='memory the agent keeps between sessions' ;;
    git) what='a file that controls git, its hooks or CI' ;;
    agents) what='a file that steers the agent (instructions, rules, settings, hooks, MCP)' ;;
  esac
  message="silverback: this edits $hit, $what. Approve only if you asked for this edit."
fi
decision=ask
re='"client_type"[[:space:]]*:[[:space:]]*"kimi'
if [[ $payload =~ $re ]]; then
  # Kimi Code documents deny and no ask.
  decision=deny
  message="$message Kimi Code cannot ask for approval, so the edit is blocked: the user makes it."
elif [ -n "${DROID_PLUGIN_ROOT:-}" ]; then
  if [[ -n $kind && ${CLAUDE_CODE_REMOTE:-} != true ]]; then
    . "$here/confirm.sh"
    if confirm_droid edit; then exit 0; fi
  fi
  decision=deny
  message="$message No affirmative Windows confirmation was received. The user makes the edit."
  if [ -n "$kind" ]; then message="${message%.}, or turns this check off with /silverback:guard $kind off."; fi
elif [ "$codex" = 1 ]; then
  decision=deny
  message="$message Codex cannot ask for approval, so the edit is blocked: the user makes it."
  if [ -n "$kind" ]; then message="${message%.}, or turns this check off with /silverback:guard $kind off."; fi
elif [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then
  # A prompt in a cloud session waits for a user who left (see guard.sh).
  decision=deny
  message="$message Nobody answers prompts in a cloud session, so the edit is blocked: go on without it and name it in the report for the user to make."
fi
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads top-level fields.
if [ "${SILVERBACK_AGENT:-}" = copilot ]; then
  printf '{"permissionDecision":"%s","permissionDecisionReason":"%s"}\n' "$decision" "$message"
  exit 0
fi
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' \
  "$decision" "$message"
exit 0
