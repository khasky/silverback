# PowerShell twin of guard-files.sh for agents that run Windows hooks through
# PowerShell (Codex): the same paths, the same messages. scripts/lint.py runs
# both scripts against the same edits.
param([string]$Mode)
$ErrorActionPreference = 'Stop'

$raw = [Console]::In.ReadToEnd()
$codex = $raw -match '"turn_id"\s*:'

. "$PSScriptRoot/switch.ps1"
# The edited paths: file_path, notebook_path or (Copilot CLI) path of an edit tool, or every
# "*** Add/Update/Delete File:" and "*** Move to:" line of an apply_patch
# (its text in command on Codex, in input on Droid's ApplyPatch).
$paths = @()
try {
  $parsed = $raw | ConvertFrom-Json
  $toolInput = if ($null -ne $parsed.tool_input) { $parsed.tool_input } else { $parsed.toolArgs }
  if ($toolInput -is [string]) { $toolInput = $toolInput | ConvertFrom-Json }
  foreach ($name in 'file_path', 'notebook_path', 'path') {
    if ($toolInput.$name) { $paths += [string]$toolInput.$name }
  }
  foreach ($patch in @($toolInput.command, $toolInput.input) | Where-Object { $_ }) {
    foreach ($match in [regex]::Matches([string]$patch,'(?m)^\*\*\* ((Add|Update|Delete) File|Move to): (.+?)\r?$')) {
      $paths += $match.Groups[3].Value
    }
  }
} catch {
  # Unparsed: decided below from the raw text.
}
$paths = @($paths | ForEach-Object { $_ -replace '\\', '/' })

# Three kinds of protected file, each with its own switch.
# A path belongs to the first kind that matches: memory, git, agents.
$kinds = [ordered]@{}
foreach ($line in [IO.File]::ReadAllLines("$PSScriptRoot/policy.txt")) {
  $key, $value = $line -split '=', 2
  if ($key -in 'memory','git','agents') { $kinds[$key] = $value }
  if ($key -eq 'own') { $own = $value }
  if ($key -eq 'secret') { $secret = $value }
  if ($key -eq 'template') { $template = $value }
}
# "read" guards the read tools instead (see guard-files.sh).
if ($Mode -eq 'read') {
  if ($parsed.tool_name -eq 'Grep' -and $toolInput.output_mode -ne 'content') { exit 0 }
  foreach ($path in $paths) {
    if ($path -match $secret -and $path -notmatch $template) {
      [Console]::Error.WriteLine("Blocked by the silverback guard: reading a secrets file ($path). Its content enters the transcript: list the variable names (cut -d= -f1 .env) or test that the one the task needs is set. The user makes an edit to it.")
      exit 2
    }
  }
  exit 0
}
function Get-GuardPath([string]$Value) {
  # Windows may expand the script root but leave an 8.3 alias in the edit payload.
  if ($env:OS -eq 'Windows_NT' -and $Value -match '^[A-Za-z]:[\\/]' -and $Value -match '~\d') {
    $Value = [IO.Path]::GetFullPath($Value)
  }
  return $Value -replace '\\','/'
}
$root = Get-GuardPath (Split-Path $PSScriptRoot)
$project = if ($parsed.cwd) { Get-GuardPath $parsed.cwd } else { Get-GuardPath $PWD.Path }
if ($paths.Count -eq 0) {
  # A payload that names a file the guard cannot read (cut off, or in a shape
  # it does not parse) goes to the user rather than through unchecked.
  if ($raw -notmatch '"(file_path|notebook_path|path)"\s*:|\*\*\* (Add|Update|Delete) File:') { exit 0 }
  # The kind is unknown, so only all three switches off let it through.
  if (-not ($kinds.Keys | Where-Object { (Get-SwitchState $_) -ne 'off' })) { exit 0 }
  $message = 'silverback: the file guard could not read which file this edits. Approve only if you have read it.'
  $kind = ''
} else {
  $hit = $null
  foreach ($path in $paths) {
    $full = if ($path -match '^(/|.:/)') { Get-GuardPath $path } else { "$project/" + ($path -replace '^\./','') }
    $target = $path
    foreach ($base in @($root, $project)) {
      if ($full.StartsWith("$base/", [StringComparison]::OrdinalIgnoreCase) -and
          $full.Substring($base.Length + 1) -match $own -and
          ($base -eq $root -or ([IO.File]::Exists("$base/hooks/guard-files.sh") -and [IO.File]::Exists("$base/rules/INDEX.md")))) {
        $target = ".silverback/$path"
      }
    }
    foreach ($name in $kinds.Keys) {
      if (-not [regex]::IsMatch($target, $kinds[$name], 'IgnoreCase')) { continue }
      if ((Get-SwitchState $name) -ne 'off') { $hit = $path; $kind = $name }
      break
    }
    if ($hit) { break }
  }
  if (-not $hit) { exit 0 }
  $hit = $hit -replace '"', ''
  $what = switch ($kind) {
    'memory' { 'memory the agent keeps between sessions' }
    'git' { 'a file that controls git, its hooks or CI' }
    'agents' { 'a file that steers the agent (instructions, rules, settings, hooks, MCP)' }
  }
  $message = "silverback: this edits $hit, $what. Approve only if you asked for this edit."
}
$decision = 'ask'
if ($raw -match '"client_type"\s*:\s*"kimi') {
  # Kimi Code documents deny and no ask.
  $decision = 'deny'
  $message += ' Kimi Code cannot ask for approval, so the edit is blocked: the user makes it.'
} elseif ($env:DROID_PLUGIN_ROOT) {
  if ($kind -and $env:CLAUDE_CODE_REMOTE -cne 'true') {
    $answer = & "$PSScriptRoot/confirm.ps1" -Kind edit -Payload $raw
    if ($answer -is [string] -and $answer -ceq 'confirmed') { exit 0 }
  }
  $decision = 'deny'
  $message += ' No affirmative Windows confirmation was received. The user makes the edit.'
  if ($kind) { $message = $message.TrimEnd('.') + ", or turns this check off with /silverback:guard $kind off." }
} elseif ($codex) {
  $decision = 'deny'
  $message += " Codex cannot ask for approval, so the edit is blocked: the user makes it."
  if ($kind) { $message = $message.TrimEnd('.') + ", or turns this check off with /silverback:guard $kind off." }
} elseif ($env:CLAUDE_CODE_REMOTE -ceq 'true') {
  # A prompt in a cloud session waits for a user who left (see guard.ps1).
  $decision = 'deny'
  $message += ' Nobody answers prompts in a cloud session, so the edit is blocked: go on without it and name it in the report for the user to make.'
}
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads top-level fields.
if ($env:SILVERBACK_AGENT -eq 'copilot') {
  [Console]::Out.WriteLine((@{ permissionDecision = $decision; permissionDecisionReason = $message } | ConvertTo-Json -Compress))
  exit 0
}
[Console]::Out.WriteLine((@{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'
  permissionDecision = $decision; permissionDecisionReason = $message } } | ConvertTo-Json -Compress))
exit 0
