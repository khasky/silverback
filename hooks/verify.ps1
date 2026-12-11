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

# Words that name a check, and the first words of a segment that only reads,
# moves or commits files (cat test.log, grep -r lint, git commit -m "tests").
$checks = 'test|tests|spec|specs|check|checks|lint|build|typecheck|verify|compile|vet|selftest|pytest|unittest|jest|vitest|mocha|tsc|eslint|ruff|mypy|pyright|tox|nox|make|ctest|phpunit|rspec|shellcheck|clippy|pester'
$readers = 'test|[[]|cat|less|more|head|tail|grep|egrep|fgrep|rg|ls|dir|tree|find|echo|printf|type|gc|get-content|get-childitem|select-string|sls|sed|awk|wc|sort|diff|git|mkdir|touch|cp|mv|rm|cd|write-host|write-output|set-content|out-file|new-item|copy-item|move-item|remove-item'

# True when a segment of the shell command (split at ; & | and newlines) is a
# check: it names one of the checks and does not start with a reader.
function Test-Check {
  try {
    $parsed = $raw | ConvertFrom-Json
    $toolInput = if ($null -ne $parsed.tool_input) { $parsed.tool_input } else { $parsed.toolArgs }
    if ($toolInput -is [string]) { $toolInput = $toolInput | ConvertFrom-Json }
    $command = [string]$toolInput.command
  } catch {
    return $false
  }
  foreach ($segment in ($command -split '[;&|\r\n]+')) {
    $line = $segment.ToLowerInvariant() -replace '^[\s(${]+', '' -replace '^([a-z_][a-z0-9_]*=\S*\s+)+', ''
    $first = ($line -split '\s+')[0] -replace '.*[/\\]', ''
    if (-not $first -or $first -match "^($readers)$") { continue }
    if ($line -match "(^|[^a-z0-9])($checks)([^a-z0-9]|$)") { return $true }
  }
  return $false
}

switch ($Step) {
  'edit' {
    $null = New-Item -ItemType Directory -Force -Path $dir
    [IO.File]::WriteAllText($mark, '')
  }
  'ran' {
    if (Test-Check) { Remove-Item -LiteralPath $mark -Force -ErrorAction SilentlyContinue }
  }
  'prompt' {
    Remove-Item -LiteralPath $mark -Force -ErrorAction SilentlyContinue
  }
  'stop' {
    if (-not (Test-Path -LiteralPath $mark)) { exit 0 }
    # A turn the check already sent back ends the second time.
    if ($raw -match '"stop_hook_active"\s*:\s*true') { exit 0 }
    Remove-Item -LiteralPath $mark -Force
    . "$PSScriptRoot/switch.ps1"
    $mode = Get-SwitchState 'verify'
    if ($mode -eq 'observe') {
      $stamp = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
      [IO.File]::AppendAllText((Join-Path $userHome '.silverback/verify.log'), "$stamp $session files edited after the last check`n")
    } elseif ($mode -ne 'off' -and $raw -match '"client_type"\s*:\s*"kimi') {
      # Kimi Code documents a Stop block as exit 2 with the reason on stderr.
      [Console]::Error.WriteLine('silverback: files were edited after the last test, build, lint or type check ran. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line.')
      exit 2
    } elseif ($mode -ne 'off') {
      [Console]::Out.WriteLine('{"decision":"block","reason":"silverback: files were edited after the last test, build, lint or type check ran. Run the check that exercises the change and cite its result, or say in the reply which check did not run and why. A change with nothing to run (prose, a comment) says so in one line."}')
    }
  }
}
exit 0
