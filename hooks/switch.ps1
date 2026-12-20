# PowerShell twin of switch.sh, dot-sourced by the hooks: the state of one
# switch. The last name=<state> line of ~/.silverback/guard wins; without one,
# the plugin option CLAUDE_PLUGIN_OPTION_<NAME>; without that, on. A value it
# does not know reads as on, so a typo never turns a guard off. In a Claude Code
# cloud session push, delete and history read auto unless something else is set.
function Get-SwitchState([string]$name) {
  $userHome = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }
  $file = Join-Path $userHome '.silverback/guard'
  $value = $null
  if (Test-Path -LiteralPath $file) {
    $line = @(Get-Content -LiteralPath $file | Where-Object { $_ -like "$name=*" }) | Select-Object -Last 1
    if ($line) { $value = $line.Substring($name.Length + 1) }
  }
  $fromFile = $null -ne $value
  if (-not $fromFile) { $value = [Environment]::GetEnvironmentVariable("CLAUDE_PLUGIN_OPTION_$($name.ToUpper())") }
  $takesAuto = $name -in 'push', 'delete', 'history'
  switch -regex ([string]$value) {
    '^(off|false|0)$' { return 'off' }
    '^observe$' { return 'observe' }
    '^lite$' { if ($name -eq 'rules') { return 'lite' } else { return 'on' } }
    '^auto$' { if ($takesAuto) { return 'auto' } else { return 'on' } }
    '^project$' { if ($name -eq 'verify') { return 'project' } else { return 'on' } }
    default {
      if ($takesAuto -and -not $fromFile -and $env:CLAUDE_CODE_REMOTE -ceq 'true') { return 'auto' }
      return 'on'
    }
  }
}
