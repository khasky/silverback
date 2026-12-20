# PowerShell twin of verify.sh for agents that run Windows hooks through
# PowerShell (Codex): the same events, mark, check words and messages.
# verify=project reads as on here: it runs only in a Claude Code cloud session,
# which is Linux and runs verify.sh.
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

# The recognized check in the command: its matched words, and whether the exit
# status belongs to something after it (a pipe, ; or ||) and so says nothing
# about it. Null without one.
function Get-Check {
  try {
    $parsed = $raw | ConvertFrom-Json
    $toolInput = if ($null -ne $parsed.tool_input) { $parsed.tool_input } else { $parsed.toolArgs }
    if ($toolInput -is [string]) { $toolInput = $toolInput | ConvertFrom-Json }
    $command = [string]$toolInput.command
  } catch {
    return $null
  }
  $check = ([IO.File]::ReadAllLines("$PSScriptRoot/policy.txt") -match '^check=')[0].Substring(6)
  foreach ($segment in [regex]::Matches($command, '[^;&|\r\n]+')) {
    $line = $segment.Value.ToLowerInvariant() -replace '^[\s(${]+', '' -replace '^([a-z_][a-z0-9_]*=\S*\s+)+', ''
    $line = $line -replace '\\','/' -replace '^[^ ]*/',''
    $match = [regex]::Match($line, $check, 'IgnoreCase')
    if (-not $match.Success) { continue }
    $tail = $command.Substring($segment.Index + $segment.Length) -replace '[;\s]+$', ''
    if ($segment.Value.EndsWith('>')) { $tail = ">$tail" }
    $tail = $tail.Replace('&&', '').Replace('>&', '').Replace('&>', '')
    return @{ Name = $match.Value -replace '[ :]$', ''; Masked = $tail -match '[;&|\r\n]' }
  }
  return $null
}

switch ($Step) {
  'edit' {
    $null = New-Item -ItemType Directory -Force -Path $dir
    [IO.File]::WriteAllText($mark, '')
  }
  'ran' {
    if (-not [IO.File]::Exists($mark)) { exit 0 }
    $check = Get-Check
    if (-not $check) { exit 0 }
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
    # Claude Code sends no exit code: PostToolUse runs after a command that
    # succeeded and PostToolUseFailure after one that did not. Its shell result
    # carries "interrupted"; the other fields mark a command still running or a
    # non-zero exit it does not count as an error.
    $response = $eventData.tool_response
    if ($eventData.hook_event_name -eq 'PostToolUseFailure') {
      $status = 'failed'
    } elseif ($status -eq 'attempted' -and $eventData.hook_event_name -eq 'PostToolUse' -and $response.interrupted -eq $false -and
        -not ($response.PSObject.Properties.Name | Where-Object { $_ -in 'backgroundTaskId','returnCodeInterpretation','exitMeaning','hiddenRunFailure' })) {
      $status = 'passed'
    }
    if ($status -eq 'passed' -and $check.Masked) { $status = 'attempted' }
    $current = [IO.File]::ReadAllText($mark).Trim()
    if ($status -eq 'failed') {
      $status = "failed $($check.Name)"
    } else {
      # Another check passing does not answer for the one that failed.
      if ($current -like 'failed*' -and $current -ne "failed $($check.Name)") { exit 0 }
      if ($status -eq 'attempted' -and $current -eq 'passed') { exit 0 }
    }
    [IO.File]::WriteAllText($mark, $status)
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
    if ($result -eq 'passed') { exit 0 }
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
