# Sourced by the hooks: switch_state NAME sets switch_value to the state of one
# switch (push, delete, history, publish, agents, memory, git, attribution,
# verify, rules; push, delete and history also take auto, verify takes project
# and observe, rules takes lite). The last NAME=<state> line of
# ~/.silverback/guard, which /silverback:guard and /silverback:rules write,
# wins; without one, the plugin option Claude Code exports as
# CLAUDE_PLUGIN_OPTION_<NAME> (set in /plugin or /config); without that, on. A
# value it does not know reads as on, so a typo never turns a guard off.
# In a Claude Code cloud session (CLAUDE_CODE_REMOTE=true) a prompt waits for a
# user who left, so push, delete and history read auto there unless a line in
# the file sets them or the option turns them off.
# It runs no child process and no subshell: on Windows each one costs a process
# start, which under load is what pushed the hooks past their timeout. Bash 3.2
# (macOS /bin/bash) has no ${x^^}, so the option name is upper-cased by hand.
switch_state() {
  local found='' line value var='' rest i c
  local lower=abcdefghijklmnopqrstuvwxyz upper=ABCDEFGHIJKLMNOPQRSTUVWXYZ
  if [ -f "$HOME/.silverback/guard" ]; then
    # A file saved on Windows ends its lines in CRLF.
    while IFS= read -r line || [ -n "$line" ]; do
      line=${line%$'\r'}
      case $line in "$1="*) found=$line ;; esac
    done < "$HOME/.silverback/guard"
  fi
  if [ -n "$found" ]; then
    value=${found#*=}
  else
    for ((i = 0; i < ${#1}; i++)); do
      c=${1:i:1}
      rest=${lower%%"$c"*}
      if [ ${#rest} -lt 26 ]; then var+=${upper:${#rest}:1}; else var+=$c; fi
    done
    var="CLAUDE_PLUGIN_OPTION_$var"
    value=${!var:-on}
  fi
  case $value in
    [Oo][Ff][Ff] | [Ff][Aa][Ll][Ss][Ee] | 0) switch_value=off ;;
    [Oo][Bb][Ss][Ee][Rr][Vv][Ee]) switch_value=observe ;;
    [Ll][Ii][Tt][Ee]) if [ "$1" = rules ]; then switch_value=lite; else switch_value=on; fi ;;
    [Aa][Uu][Tt][Oo]) case $1 in push | delete | history) switch_value=auto ;; *) switch_value=on ;; esac ;;
    [Pp][Rr][Oo][Jj][Ee][Cc][Tt]) if [ "$1" = verify ]; then switch_value=project; else switch_value=on; fi ;;
    *) switch_value=on ;;
  esac
  if [ "$switch_value" = on ] && [ -z "$found" ] && [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then
    case $1 in push | delete | history) switch_value=auto ;; esac
  fi
}
