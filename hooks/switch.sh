# Sourced by the hooks: the state of one switch (push, delete, history,
# agents, memory, git, attribution, verify, rules). The last name=<state> line
# of ~/.silverback/guard, which /silverback:guard and /silverback:rules write,
# wins; without one, the plugin
# option Claude Code exports as CLAUDE_PLUGIN_OPTION_<NAME> (set in /plugin or
# /config); without that, on. A value it does not know reads as on, so a typo
# never turns a guard off.
switch_state() {
  local line value var
  line=$(grep -E "^$1=" "$HOME/.silverback/guard" 2>/dev/null | tail -n 1) || true
  if [ -n "$line" ]; then
    value=${line#*=}
  else
    var="CLAUDE_PLUGIN_OPTION_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')"
    value=${!var:-on}
  fi
  case $(printf '%s' "$value" | tr '[:upper:]' '[:lower:]') in
    off | false | 0) echo off ;;
    observe) echo observe ;;
    *) echo on ;;
  esac
}
