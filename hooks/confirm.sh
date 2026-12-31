# Only a positive reply from the desktop for this payload releases the guard.
confirm_droid() {
  local windows=${SYSTEMROOT:-${SystemRoot:-}} answer
  [[ ( $OSTYPE == msys* || $OSTYPE == cygwin* ) && -n $windows ]] || return 1
  answer=$(printf '%s' "$payload" | "${windows//\\//}/System32/WindowsPowerShell/v1.0/powershell.exe" \
    -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File "$here/confirm.ps1" -Kind "$1") || return 1
  [[ ${answer%$'\r'} == confirmed ]]
}
