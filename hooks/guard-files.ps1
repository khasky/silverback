# PowerShell twin of guard-files.sh for agents that run Windows hooks through
# PowerShell (Codex): the same paths, the same messages. scripts/lint.py runs
# both scripts against the same edits.
$ErrorActionPreference = 'Stop'

$raw = [Console]::In.ReadToEnd()
$codex = $raw -match '"turn_id"\s*:'

. "$PSScriptRoot/switch.ps1"
# The edited paths: file_path, notebook_path or (Copilot CLI) path of an edit tool, or every
# "*** Add/Update/Delete File:" and "*** Move to:" line of an apply_patch.
$paths = @()
try {
  $toolInput = ($raw | ConvertFrom-Json).tool_input
  if ($toolInput -is [string]) { $toolInput = $toolInput | ConvertFrom-Json }
  foreach ($name in 'file_path', 'notebook_path', 'path') {
    if ($toolInput.$name) { $paths += [string]$toolInput.$name }
  }
  if ($toolInput.command) {
    foreach ($match in [regex]::Matches([string]$toolInput.command, '(?m)^\*\*\* ((Add|Update|Delete) File|Move to): (.+?)\r?$')) {
      $paths += $match.Groups[3].Value
    }
  }
} catch {
  # Unparsed: decided below from the raw text.
}
$paths = @($paths | ForEach-Object { $_ -replace '\\', '/' })

# Three kinds of protected file, each with its own switch.
# A path belongs to the first kind that matches: memory, git, agents.
$kinds = [ordered]@{
  memory = '(^|/)(MEMORY\.md|memories\.md|copilot-memories\.jsonl)$|(^|/)(memory-bank|agent-memory|agent-memory-local|team-memory)/|(^|/)\.claude/projects/[^/]+/memory/|(^|/)\.(codex|qwen)/(memories|memories_v2|projects/[^/]+/memory)/|(^|/)\.(goose|agents)/memory/|(^|/)\.serena/memories/|(^|/)(\.config/goose|\.local/share/kilo)/memory/|(^|/)\.codeium/windsurf[^/]*/memories/([^g]|g[^l])|(^|/)\.gemini/(tmp/[^/]+/memory|antigravity[^/]*/(brain|knowledge))/'
  git = '(^|/)(\.gitignore|\.gitattributes|\.gitmodules|\.gitconfig|\.mailmap|\.git-blame-ignore-revs|CODEOWNERS|\.pre-commit-config\.ya?ml|lefthook\.ya?ml)$|(^|/)\.(git|husky|githooks)/|(^|/)\.github/workflows/'
  agents = '(^|/)\.silverback/|(^|/)((AGENTS(\.override|\.local)?|AGENT|CLAUDE(\.local)?|GEMINI|QWEN(\.local)?|CRUSH(\.local)?|WARP|replit|copilot-instructions|global_rules)\.md)$|(^|/)(\.mcp\.json|\.claude\.json|managed-settings\.json|\.?crush\.json|\.?crushrc|opencode\.jsonc?|kilo\.jsonc?|\.aider\.conf\.yml|\.aider\.model\.[^/]+|\.goosehints|\.augment-guidelines|\.rules)$|(^|/)\.(cursorrules|windsurfrules|clinerules|roorules|kilocoderules|continuerules)(/|$)|(^|/)(\.roomodes|\.kilocodemodes)$|(^|/)\.(cursor|cursorindexing|gemini|cline|roo|kilocode|aider|devin|codeium)ignore$|(^|/)\.(claude|codex|gemini|qwen|cursor|kimi|kimi-code|devin|windsurf|agent|agents|amazonq|kiro|roo|kilo|kilocode|continue|junie|augment|trae|crush|factory|openhands|opencode|amp|cline|zed|warp|copilot)/(antigravity[^/]*/)?((settings|config)[^/]*\.(json|jsonc|toml|ya?ml)|[^/]*mcp[^/]*\.json|hook[^/]*|permissions[^/]*|trust[^/]*|cli[^/]*\.json|(default|providers|tasks)\.json|tui\.toml|(system|guidelines|playbook|project_rules|user_rules)\.md|(setup|pre-commit)\.sh|\.env$|(rules(-[^/]*)?|agents|policies|skills|commands|output-styles|workflows|steering|plugins|droids|microagents|guidelines|instructions|prompts|cli-agents|mcpServers|mcp|extensions|settings|config|data/settings)/)|(^|/)\.github/(hooks|instructions|prompts|agents|chatmodes|skills|copilot)/|(^|/)\.github/mcp\.json$|(^|/)\.vscode/mcp\.json$|(^|/)(\.config/(devin|goose|opencode|amp|crush|zed|kilo)|\.aws/amazonq|AppData/Roaming/(devin|Zed|Block/goose))/|(^|/)\.codeium/windsurf[^/]*/(mcp_config|hooks)\.json$|(^|/)Documents/Cline/(Rules|Hooks)/'
}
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
    foreach ($name in $kinds.Keys) {
      if (-not [regex]::IsMatch($path, $kinds[$name], 'IgnoreCase')) { continue }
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
} elseif ($codex) {
  $decision = 'deny'
  $message += " Codex cannot ask for approval, so the edit is blocked: the user makes it."
  if ($kind) { $message = $message.TrimEnd('.') + ", or turns this check off with /silverback:guard $kind off." }
}
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads top-level fields.
if ($env:SILVERBACK_AGENT -eq 'copilot') {
  [Console]::Out.WriteLine((@{ permissionDecision = $decision; permissionDecisionReason = $message } | ConvertTo-Json -Compress))
  exit 0
}
[Console]::Out.WriteLine('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"' + $decision + '","permissionDecisionReason":"' + $message + '"}}')
exit 0
