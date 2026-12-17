# PowerShell twin of verify.sh for agents that run Windows hooks through
# PowerShell (Codex): the same events, mark, check words and messages.
# scripts/lint.py runs both scripts through the same session.
param([Parameter(Mandatory = $true)][ValidateSet('edit', 'ran', 'prompt', 'stop')][string]$Step)

$ErrorActionPreference = 'Stop'
$raw = [Console]::In.ReadToEnd()
# Copilot CLI documents the field as sessionId.
if ($raw -notmatch '"(session_id|sessionId)"\s*:\s*"([A-Za-z0-9_-]+)"') { exit 0 }
$session = $Matches[2]
$userHome = if ($env:USERPROFILE) { $env:USERPROFILE } else { $env:HOME }
$dir = Join-Path $userHome '.silverback/state'
$mark = Join-Path $dir "$session.edited"

function Test-Check {
  try {
    $parsed = $raw | ConvertFrom-Json
    $toolInput = if ($null -ne $parsed.tool_input) { $parsed.tool_input } else { $parsed.toolArgs }
    if ($toolInput -is [string]) { $toolInput = $toolInput | ConvertFrom-Json }
    $command = [string]$toolInput.command
  } catch {
    return $false
  }
  $check = ([IO.File]::ReadAllLines("$PSScriptRoot/policy.txt") -match '^check=')[0].Substring(6)
  foreach ($segment in ($command -split '[;&|\r\n]+')) {
    $line = $segment.ToLowerInvariant() -replace '^[\s(${]+', '' -replace '^([a-z_][a-z0-9_]*=\S*\s+)+', ''
    $line = $line -replace '\\','/' -replace '^[^ ]*/',''
    if ($line -match $check) { return $true }
  }
  return $false
}

switch ($Step) {
  'edit' {
    $null = New-Item -ItemType Directory -Force -Path $dir
    [IO.File]::WriteAllText($mark, '')
  }
  'ran' {
    if ([IO.File]::Exists($mark) -and (Test-Check)) {
      $eventData = ConvertFrom-Json -InputObject $raw
      $result = $eventData.tool_response, $eventData.toolResult, $eventData.tool_output, $eventData
      $status = 'attempted'
      foreach ($item in $result) {
        if ($null -eq $item) { continue }
        if ($item.is_error -eq $true -or $item.interrupted -eq $true -or $item.status -in 'failed','error' -or $item.success -eq $false) {
          $status = 'failed'
          break
        }
        foreach ($code in $item.exit_code, $item.exitCode, $item.returncode) {
          if ($null -eq $code) { continue }
          if ($code -ne 0) { $status = 'failed'; break }
          $status = 'passed'
        }
        if ($status -eq 'failed') { break }
        if ($item.success -eq $true) { $status = 'passed' }
      }
      if ($status -eq 'passed') { [IO.File]::Delete($mark) }
      else { [IO.File]::WriteAllText($mark, $status) }
    }
  }
  'prompt' {
    Remove-Item -LiteralPath $mark -Force -ErrorAction SilentlyContinue
  }
  'stop' {
    if (-not (Test-Path -LiteralPath $mark)) { exit 0 }
    # A turn the check already sent back ends the second time.
    if ($raw -match '"stop_hook_active"\s*:\s*true') { exit 0 }
    $result = [IO.File]::ReadAllText($mark).Trim()
    Remove-Item -LiteralPath $mark -Force
    . "$PSScriptRoot/switch.ps1"
    $mode = Get-SwitchState 'verify'
    if ($mode -eq 'observe') {
      $stamp = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
      [IO.File]::AppendAllText((Join-Path $userHome '.silverback/verify.log'), "$stamp $session files edited after the last check`n")
    } elseif ($mode -ne 'off' -and $result -eq 'attempted') {
      [Console]::Out.WriteLine('{"systemMessage":"silverback: check attempted, outcome unavailable. Verify its output before claiming success."}')
    } elseif ($mode -ne 'off' -and $raw -match '"client_type"\s*:\s*"kimi') {
      # Kimi Code documents a Stop block as exit 2 with the reason on stderr.
      [Console]::Error.WriteLine('silverback: edits remain unchecked or the last check failed. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line.')
      exit 2
    } elseif ($mode -ne 'off') {
      [Console]::Out.WriteLine('{"decision":"block","reason":"silverback: edits remain unchecked or the last check failed. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line."}')
    }
  }
}
exit 0
