# PowerShell twin of guard-switch.sh: the same commands, file and messages, and
# the same prompt step of the verification check (verify.ps1 prompt).
# scripts/lint.py runs both scripts against the same prompts.
$ErrorActionPreference = 'Stop'

$raw = [Console]::In.ReadToEnd()
$userHome = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }
# A new request starts the verification check clean (see verify.ps1).
if ($raw -match '"(session_id|sessionId)"\s*:\s*"([A-Za-z0-9_-]+)"') {
  Remove-Item -LiteralPath (Join-Path $userHome ".silverback/state/$($Matches[2]).edited") -Force -ErrorAction SilentlyContinue
}
try {
  $prompt = [string]($raw | ConvertFrom-Json).prompt
} catch {
  exit 0
}
$prompt = $prompt -replace '[\r\n\t]', ' '

# Typed as text the command arrives as is; an interactive session can wrap it
# as <command-name>/silverback:guard</command-name><command-args>push off</command-args>.
$envelope = '^\s*(?:<command-message>silverback:(guard|rules)</command-message>\s*)?<command-name>\s*/silverback:(guard|rules)\s*</command-name>\s*(?:<command-args>([^<]*)</command-args>)?\s*$'
$literal = '^\s*/silverback:(guard|rules)(\s+(.*))?$'
$argText = ''
if ($prompt -cmatch $envelope) {
  $command = $Matches[2]
  if ($Matches[1] -and $Matches[1] -cne $command) { exit 0 }
  $argText = [string]$Matches[3]
} elseif ($prompt -cmatch $literal) {
  $command = $Matches[1]
  $argText = [string]$Matches[3]
} else {
  exit 0
}

$switchFile = Join-Path $userHome '.silverback/guard'
$switches = 'push', 'delete', 'history', 'publish', 'agents', 'memory', 'git', 'attribution', 'verify'
. "$PSScriptRoot/switch.ps1"
function Get-Switch([string]$name) { Get-SwitchState $name }

function Get-Label([string]$name) {
  switch ($name) {
    'push' { 'push prompt' }
    'delete' { 'delete and discard prompt' }
    'history' { 'history-rewrite prompt' }
    'publish' { 'publish and merge prompt' }
    'agents' { 'agent-file prompt' }
    'memory' { 'memory-file prompt' }
    'git' { 'git-file prompt' }
    'attribution' { 'attribution rule and co-author prompt' }
    'verify' { 'verification check' }
    'rules' { 'ruleset' }
  }
}
# One line per switch: its state and the command that changes it.
function Get-Line([string]$name) {
  $now = Get-Switch $name
  $flip = if ($name -eq 'verify') { 'on|project|observe|off' } elseif ($name -eq 'rules') { 'on|lite|off' } elseif ($name -in 'push', 'delete', 'history') { 'on|auto|off' } elseif ($now -eq 'on') { 'off' } else { 'on' }
  if ($name -eq 'rules') { "$(Get-Label $name): $now (/silverback:rules $flip)" }
  else { "$(Get-Label $name): $now (/silverback:guard $name $flip)" }
}

$words = @($argText.ToLowerInvariant() -split '\s+' | Where-Object { $_ })
$name = ''
$value = ''
if ($command -eq 'rules') {
  $title = 'silverback rules:'
  $usage = 'usage: /silverback:rules [on|lite|off].'
  if ($words.Count -eq 1 -and $words[0] -match '^(on|lite|off)$') { $name = 'rules'; $value = $words[0] }
} else {
  $title = 'silverback guard:'
  $usage = 'usage: /silverback:guard [push|delete|history] [on|auto|off], /silverback:guard [publish|agents|memory|git|attribution] [on|off], /silverback:guard verify [on|project|observe|off].'
  if ($words.Count -eq 2 -and (($words[0] -match '^(push|delete|history|publish|agents|memory|git|attribution)$' -and $words[1] -match '^(on|off)$') -or
      ($words[0] -match '^(push|delete|history)$' -and $words[1] -eq 'auto') -or
      ($words[0] -eq 'verify' -and $words[1] -match '^(on|project|observe|off)$'))) { $name = $words[0]; $value = $words[1] }
}
if ($name) {
  if ((Get-Switch $name) -eq $value) {
    $title += " $(Get-Label $name) is already $value."
  } else {
    $null = New-Item -ItemType Directory -Force -Path (Split-Path $switchFile)
    $lock = "$switchFile.lock"
    try {
      $null = New-Item -ItemType Directory -Path $lock -ErrorAction Stop
    } catch {
      [Console]::Error.WriteLine('silverback: switch file busy. Check its lock before retrying.')
      exit 2
    }
    $temp = Join-Path $lock 'new'
    try {
      $lines = @()
      if ([IO.File]::Exists($switchFile)) {
        $lines = @([IO.File]::ReadAllLines($switchFile) | Where-Object { $_ -notlike "$name=*" })
      }
      [IO.File]::WriteAllLines($temp, [string[]]($lines + "$name=$value"))
      if ([IO.File]::Exists($switchFile)) { [IO.File]::Replace($temp, $switchFile, (Join-Path $lock 'old')) }
      else { [IO.File]::Move($temp, $switchFile) }
    } finally {
      [IO.File]::Delete((Join-Path $lock 'old'))
      [IO.File]::Delete($temp)
      [IO.Directory]::Delete($lock)
    }
    $title += " $(Get-Label $name) turned $value."
  }
} elseif ($words.Count -ne 0) {
  $title += " $usage"
}

$reason = $title
if ($command -eq 'rules') {
  $reason += '\n' + (Get-Line 'rules') + '\nA change reaches the main session at its next start (a new session or /clear) and subagents at once. The guard hooks stay as /silverback:guard sets them.'
} else {
  foreach ($switch in $switches) { $reason += '\n' + (Get-Line $switch) }
}
[Console]::Out.WriteLine('{"decision":"block","reason":"' + $reason + '"}')
exit 0
