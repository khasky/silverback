# Only clients without a reliable native ask need a local confirmation.
desktop=''
kimi_re='"client_type"[[:space:]]*:[[:space:]]*"kimi'
codex_re='"turn_id"[[:space:]]*:'
if [[ ${GROK_HOOK_EVENT:-} == PreToolUse ]]; then
  desktop='Grok Build'
elif [[ ${SILVERBACK_AGENT:-} == copilot ]]; then
  desktop=''
elif [[ $payload =~ $kimi_re ]]; then
  desktop='Kimi Code'
  # Kimi treats unexpected hook errors as permission to proceed.
  trap 'status=$?; if [ "$status" != 0 ] && [ "$status" != 2 ]; then echo "silverback: the guard failed (exit $status), so the call is blocked: the user runs it." >&2; exit 2; fi' EXIT
elif [[ -n ${DROID_PLUGIN_ROOT:-} ]]; then
  desktop=Droid
elif [[ $payload =~ $codex_re ]]; then
  desktop=Codex
fi

confirm_request() {
  local windows=${SYSTEMROOT:-${SystemRoot:-}} answer python
  [[ -n $desktop && ${CLAUDE_CODE_REMOTE:-} != true ]] || return 1
  case $OSTYPE in
    msys*|cygwin*)
      [[ -n $windows ]] || return 1
      answer=$(printf '%s' "$payload" | "${windows//\\//}/System32/WindowsPowerShell/v1.0/powershell.exe" \
        -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File "$here/confirm.ps1" -RequestKind "$1") || return 1
      ;;
    darwin*|linux*)
      python=$(type -P python3) || return 1
      [[ $python == /* ]] || return 1
      answer=$(printf '%s' "$payload" | "$python" -I -B "$here/dialog.py" "$desktop" "$1") || return 1
      ;;
    *) return 1 ;;
  esac
  [[ ${answer%$'\r'} == confirmed ]]
}
