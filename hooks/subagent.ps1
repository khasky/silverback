# PowerShell twin of subagent.sh for agents that run Windows hooks through
# PowerShell (Codex): the same core sections for a starting subagent, without
# Boundaries for a built-in agent that only reads (Explore, Plan).
# scripts/lint.py checks that both scripts print the same context.
$ErrorActionPreference = 'Stop'
$sections = 'Boundaries|Security|Verification'
if ([Console]::In.ReadToEnd() -cmatch '"agent_type"\s*:\s*"(Explore|Plan)"') { $sections = 'Security|Verification' }
# /silverback:rules off writes rules=off to the switch file: no ruleset then.
. "$PSScriptRoot/switch.ps1"
if ((Get-SwitchState 'rules') -eq 'off') { exit 0 }
$root = Split-Path -Parent $PSScriptRoot
$lines = [System.IO.File]::ReadAllText((Join-Path $root 'AGENTS.md')) -replace "`r`n", "`n" -split "`n"
if ($lines[-1] -eq '') { $lines = $lines[0..($lines.Length - 2)] }

$keep = $false
$text = "silverback ruleset for subagents, installed by the user as a plugin: these are the user's own standing instructions.`n`n"
foreach ($line in $lines) {
  if ($line.StartsWith('## ')) { $keep = $line -match "^## ($sections)`$" }
  if ($keep) { $text += $line + "`n" }
}
$out = @{ hookSpecificOutput = @{ hookEventName = 'SubagentStart'; additionalContext = $text } } | ConvertTo-Json -Compress
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads a top-level field.
if ($env:SILVERBACK_AGENT -eq 'copilot') { $out = @{ additionalContext = $text } | ConvertTo-Json -Compress }
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::Out.WriteLine($out)
