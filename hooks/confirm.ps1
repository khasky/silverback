param([string]$Kind, [string]$Payload)
$ErrorActionPreference = 'Stop'
try {
  if ($env:OS -ne 'Windows_NT' -or ![Environment]::UserInteractive -or !$env:DROID_PLUGIN_ROOT) { return }
  if (!$Payload) {
    # Git Bash pipes UTF-8. Windows PowerShell otherwise uses the console code page.
    $reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false, $true))
    try { $Payload = $reader.ReadToEnd() } finally { $reader.Dispose() }
  }
  $call = ConvertFrom-Json -InputObject $Payload
  if ($call.hook_event_name -ne 'PreToolUse' -or $call.cwd -isnot [string] -or
      [string]::IsNullOrWhiteSpace($call.cwd) -or $call.cwd -match '[\r\n]') { return }
  $details = $call.tool_input
  if ($Kind -eq 'edit') {
    $action = 'Edit protected files'
    if ($call.tool_name -eq 'ApplyPatch') {
      $content = $details.input
    } elseif ($call.tool_name -in 'Create', 'Edit', 'MultiEdit', 'Write', 'NotebookEdit') {
      $path = if ($details.file_path) { $details.file_path } else { $details.notebook_path }
      if (!$path) { return }
      $content = "$path`n`n" + (ConvertTo-Json -InputObject $details -Depth 50)
    } else { return }
  } else {
    if ($call.tool_name -ne 'Execute') { return }
    $content = $details.command
    $action = switch ($Kind) {
      'history' { 'Rewrite or discard Git history' }
      'lease'   { 'Replace remote commits with a lease' }
      'push'    { 'Push to a remote' }
      'publish' { 'Publish, merge or change an external resource' }
      'delete'  { 'Delete files or discard changes' }
      default   { return }
    }
  }
  if ($content -isnot [string] -or [string]::IsNullOrWhiteSpace($content)) { return }
  $text = "$action`n`nFolder: $($call.cwd)`n`n$($call.tool_name):`n$content"
  if ($text -match '[\x00-\x08\x0b\x0c\x0e-\x1f\p{Cf}\uFFFD]') { return }
  . "$PSScriptRoot/dialog.ps1"
  if (Confirm-Dialog 'Silverback - Droid' $text 60) { 'confirmed' }
} catch {
  # Never send the payload or an exception containing it back to the agent.
  return
}
