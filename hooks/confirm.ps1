param([string]$RequestKind)
$ErrorActionPreference = 'Stop'

function Get-DesktopAgent([string]$Payload) {
  if ($env:GROK_HOOK_EVENT -eq 'PreToolUse') { return 'Grok Build' }
  if ($env:SILVERBACK_AGENT -eq 'copilot') { return }
  if ($Payload -match '"client_type"\s*:\s*"kimi') { return 'Kimi Code' }
  if ($env:DROID_PLUGIN_ROOT) { return 'Droid' }
  if ($Payload -match '"turn_id"\s*:') { return 'Codex' }
}

function Confirm-Request([string]$Agent, [string]$Kind, [string]$Payload) {
  if (!$Agent -or $env:CLAUDE_CODE_REMOTE -ceq 'true' -or
      $env:OS -ne 'Windows_NT' -or ![Environment]::UserInteractive) { return }
  try {
    $call = ConvertFrom-Json -InputObject $Payload
    if ($Agent -eq 'Grok Build') {
      $eventName = $call.hookEventName
      $tool = $call.toolName
      $details = $call.toolInput
    } else {
      $eventName = $call.hook_event_name
      $tool = $call.tool_name
      $details = $call.tool_input
    }
    if ($eventName -cne 'PreToolUse' -or $call.cwd -isnot [string] -or
        [string]::IsNullOrWhiteSpace($call.cwd) -or $call.cwd -match '[\r\n]' -or
        $tool -isnot [string] -or $details -isnot [pscustomobject]) { return }
    $config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText("$PSScriptRoot/dialog.json"))
    $action = $config.actions.$Kind
    if (!$action) { return }
    if ($Kind -eq 'edit') {
      if ($tool -ceq 'ApplyPatch') {
        $content = $details.input
      } elseif ($tool -ceq 'apply_patch') {
        $content = $details.command
      } elseif ($tool -cin 'Create', 'Edit', 'MultiEdit', 'Write', 'NotebookEdit') {
        $path = if ($details.file_path) { $details.file_path } elseif ($details.notebook_path) { $details.notebook_path } else { $details.path }
        if ($path -isnot [string] -or [string]::IsNullOrWhiteSpace($path)) { return }
        $content = "$path`n`n" + (ConvertTo-Json -InputObject $details -Depth 100)
      } else { return }
    } else {
      if ($Agent -eq 'Droid') {
        if ($tool -cne 'Execute') { return }
      } elseif ($tool -cnotin 'Bash', 'PowerShell') { return }
      $content = $details.command
    }
    if ($content -isnot [string] -or [string]::IsNullOrWhiteSpace($content)) { return }
    $text = "$action`n`nFolder: $($call.cwd)`n`n${tool}:`n$content"
    if ($text -match '[\x00-\x08\x0b\x0c\x0e-\x1f\p{Cf}\uFFFD]') { return }
    . "$PSScriptRoot/dialog.ps1"
    if (Confirm-Dialog "Silverback - $Agent" $text $config) { 'confirmed' }
  } catch {
    # Do not send exceptions containing the operation back to the agent.
    return
  }
}

if ($RequestKind) {
  # Git Bash pipes UTF-8. Windows PowerShell otherwise uses the console code page.
  $reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false, $true))
  try { $payload = $reader.ReadToEnd() } finally { $reader.Dispose() }
  Confirm-Request (Get-DesktopAgent $payload) $RequestKind $payload
}
