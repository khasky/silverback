# PowerShell twin of guard.sh for agents that run Windows hooks through
# PowerShell (Codex): the same rule tables, the same messages, exit 2 to block.
# scripts/lint.py runs both scripts against the same commands.
$ErrorActionPreference = 'Stop'

$raw = [Console]::In.ReadToEnd()

# Codex sends a turn_id with every tool call and Claude Code does not. Codex
# parses "ask" but runs the call anyway. Confirm pushes and publish actions locally on Windows.
$codex = $raw -match '"turn_id"\s*:'
# Kimi Code documents deny and no ask, so there ask rules deny too.
$kimi = $raw -match '"client_type"\s*:\s*"kimi'
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads the decision from
# top-level fields and denies an exit-2 call without showing the reason. It
# asks the user before a shell call itself, so there the block rules run, which
# hold under --allow-all-tools too, and of the ask rules only the co-author
# one, which Copilot's own prompt does not single out.
$copilot = $env:SILVERBACK_AGENT -eq 'copilot'
# Droid sets DROID_PLUGIN_ROOT for plugin hooks and reads "ask" as no decision
# (see guard.sh), so there ask rules deny too.
$droid = [bool]$env:DROID_PLUGIN_ROOT
# A Claude Code cloud session keeps running after the user closes the laptop,
# and a prompt there holds it until they return: an ask rule denies instead.
$remote = $env:CLAUDE_CODE_REMOTE -ceq 'true'
# In auto mode Claude Code's classifier reviews every call the guard lets
# through, so a switch set to auto leaves the call to it.
$reviewed = $remote -or (-not $codex -and -not $kimi -and $raw -match '"permission_mode"\s*:\s*"auto"')
function Write-Decision([string]$message, [string]$switch) {
  $message = "silverback: $message"
  if ($copilot) {
    [Console]::Out.WriteLine((@{ permissionDecision = 'ask'; permissionDecisionReason = $message } | ConvertTo-Json -Compress))
    return
  }
  $decision = 'ask'
  if ($kimi) {
    $decision = 'deny'
    $message += ' Kimi Code cannot ask for approval, so the call is blocked: the user runs it.'
  } elseif ($droid) {
    $decision = 'deny'
    $message += ' Droid cannot ask for approval from a hook, so the call is blocked: the user runs it'
    if ($switch) { $message += ", or turns this check off with /silverback:guard $switch off" }
    $message += '.'
  } elseif ($codex) {
    $decision = 'deny'
    if ($switch -in 'push', 'publish') {
      $message = "silverback: $switch blocked. No affirmative Windows confirmation was received for this command."
    } else {
      $message += ' Codex PreToolUse cannot prompt for confirmation, so the call is blocked: the user runs it'
      if ($switch) { $message += ", or turns this check off with /silverback:guard $switch off" }
      $message += '.'
    }
  } elseif ($remote) {
    $decision = 'deny'
    $message += ' Nobody answers prompts in a cloud session, so the call is blocked: go on without it and name it in the report for the user to run.'
  }
  [Console]::Out.WriteLine('{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"' + $decision + '","permissionDecisionReason":"' + $message + '"}}')
}

try {
  # Copilot CLI documents the tool's arguments as toolArgs.
  $parsed = $raw | ConvertFrom-Json
  $toolInput = if ($null -ne $parsed.tool_input) { $parsed.tool_input } else { $parsed.toolArgs }
  if ($toolInput -is [string]) { $toolInput = $toolInput | ConvertFrom-Json }
} catch {
  # A payload that names a command the guard cannot read (cut off, or in a
  # shape it does not parse) goes to the user rather than through unchecked.
  if (-not $copilot -and $raw -match '"command"\s*:') {
    Write-Decision 'the guard could not read this command. Approve only if you have read it.' ''
  }
  exit 0
}
$command = [string]$toolInput.command
if (-not $command) { exit 0 }
# A newline separates commands the way ; does. Known ceiling: a command
# assembled at run time (a variable, a script file, git commit -F) is not seen.
$command = $command -replace "`r?`n", '; '

# A pattern starting with (?-i) is matched case-sensitively (git branch -D
# deletes unmerged work, -d does not); every other pattern ignores case.
function Test-Command([string]$pattern) {
  return [regex]::IsMatch($command, $pattern, 'IgnoreCase')
}

# A segment starts at the line start or after ; & | ( or $( and runs to the
# next separator, so [^;&|]* keeps a flag tied to the git call it belongs to.
$start = '(^|[;&|(]|\$\()\s*'
$secret = '[A-Za-z0-9_]*(KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL)[A-Za-z0-9_]*'
$gitcall = 'git\s[^;&|]*'
$end = '(\s|$|[;&|)])'
# git at the start of a segment with its global options, up to the subcommand.
$gitsub = $start + 'git(\s+-[cC]\s+[^\s;&|]+|\s+-[^\s;&|]+)*\s+'
$secretFile = '(\.env(\.[A-Za-z0-9_-]+)?|credentials|\.netrc|\.npmrc|\.pypirc|\.git-credentials|\.pgpass|id_(rsa|ed25519|ecdsa|dsa))'

# Block rules: pattern, exception pattern (a match lets the command through),
# message.
$blockRules = @(
  # Printing the environment, from the shell or from an interpreter one-liner.
  # A listing reduced to variable names prints no value, and it is how an agent
  # finds a missing variable, so it goes through.
  @{ Pattern = "(^|[^A-Za-z0-9_-])printenv([^A-Za-z0-9_-]|$)|$start(env|set)\s*($|[;&|)])|declare\s+-[A-Za-z0-9]*p|/proc/\S*/environ|(Get-ChildItem|gci|dir|ls|Get-Item|gi)\s+(-Path\s+)?env:(\*|[\s;|]|$)|(print|pprint|dumps)\s*\(\s*(dict\()?os\.environ\s*\)|console\.(log|dir|table)\s*\(\s*process\.env\s*\)|stringify\(\s*process\.env\s*[),]|GetEnvironmentVariables\(\s*\)"
     Unless = '[|]\s*(select(-object)?\s+(-expandproperty\s+)?name|%\s*[{]\s*[$]_\.name|cut\s+-d\s*.?=.?\s*-f\s*1)\s*($|[|;&)])'
     Message = 'printing the environment. Its output enters the transcript with every credential in it: read the one value the task needs, or send both streams to the null device.' },
  # Printing one variable whose name marks a secret: a bare PowerShell $env:X
  # statement, or echo/printf/Write-* of it. Testing that it is set, or
  # passing it to a command, prints nothing.
  @{ Pattern = "$start\`$env:$secret\s*($|[;|)])|(echo|printf|print|Write-Host|Write-Output)\s[^;&|]*\`$(env:)?\{?$secret"
     Unless = ''
     Message = 'printing a secret variable. Its value enters the transcript: test that it is set ([ -n "$X" ], Test-Path env:X) instead of printing it.' },
  # Printing a file whose whole content is secrets. A template (.env.example)
  # holds none and goes through.
  @{ Pattern = $start + '(sudo\s+)?(cat|type|Get-Content|gc|less|more|head|tail|bat|nl|strings|xxd|od)\s([^;&|]*[\s/\\"''])?(\.env(\.[A-Za-z0-9_-]+)?|credentials|\.netrc|\.npmrc|\.pypirc|\.git-credentials|\.pgpass|id_(rsa|ed25519|ecdsa|dsa))' + $end
     Unless = '\.env\.(example|sample|template|dist|defaults)'
     Message = 'printing a secrets file (.env, credentials, a private key). Its content enters the transcript: list the variable names (cut -d= -f1 .env) or test that the one the task needs is set.' },
  # The same file through a search or a stream editor, as its last argument.
  # A search that answers with a count, a file name or an exit code prints no
  # value, and sed -i prints nothing.
  @{ Pattern = $start + '(sudo\s+)?([ef]?grep|rg|awk|sed|Select-String|sls)\s+(-[^\s;&|]+\s+)*[^-\s;&|>][^;&|>]*\s([^\s;&|>]*[/\\])?' + $secretFile + '\s*($|[;&|)]|[0-9]*>)'
     Unless = '(?-i)\.env\.(example|sample|template|dist|defaults)|(grep|rg)\s+(-[A-Za-z0-9]*[clq][A-Za-z0-9]*|--quiet|--count|--files-with-matches)\s|sed\s+(-[A-Za-z0-9]*i|--in-place)'
     Message = 'printing lines of a secrets file (.env, credentials, a private key). Its values enter the transcript: list the variable names (cut -d= -f1 .env) or test for the one the task needs with grep -q.' },
  # A CLI printing its own stored credential.
  @{ Pattern = 'gh\s+auth\s+(token|status[^;&|]*(--show-token|\s-t))|print-(access|identity)-token|az\s+account\s+get-access-token|aws\s[^;&|]*(get-session-token|export-credentials)|heroku\s+auth:token'
     Unless = ''
     Message = 'printing a stored CLI credential. Its value enters the transcript: a status command (gh auth status) shows whether one is set.' },
  # A recursive delete of the root, home, working directory or .git.
  # rm -rf build stays ordinary work.
  @{ Pattern = $start + '(sudo\s+)?(rm|Remove-Item)\s([^;&|]*\s)?(-[dfirv]*r[dfirv]*|--recursive|-rec[A-Za-z]*)\s([^;&|]*\s)?(/|/\*|~/?|\.{1,2}/?|\*|\.git/?|\$HOME/?)(\s|$|[;&|)])'
     Unless = ''
     Message = 'recursively deleting the root, the home or working directory, or .git.' },
  # Overwriting a disk or a filesystem.
  @{ Pattern = 'dd\s[^;&|]*of=/dev/|(^|[^A-Za-z0-9_-])mkfs(\.[A-Za-z0-9]+)?\s|Format-Volume|Clear-Disk'
     Unless = ''
     Message = 'overwriting a disk or a filesystem.' },
  # Discarding uncommitted work or stashed work. Unstaging (restore --staged)
  # keeps the changes and goes through.
  @{ Pattern = $gitcall + '(reset[^;&|]*\s--hard|clean[^;&|]*\s(-[A-Za-z0-9]*f|--force)|checkout[^;&|]*\s(--\s+)?(\.|:/|\*)' + $end + '|(checkout|switch)[^;&|]*\s(-f|--force|--discard-changes)' + $end + '|restore[^;&|]*\s(\.|:/|\*)' + $end + '|stash\s+(drop|clear))'
     Unless = 'restore[^;&|]*--staged'
     Message = 'discarding uncommitted or stashed work for good (git reset --hard, git checkout -- ., git restore ., git clean -f, git stash drop).' },
  # Rewriting what a remote already has: a deleted remote branch, a mirror
  # push, or a rewrite of the whole history. A force push is an ask rule below.
  @{ Pattern = $gitcall + 'push[^;&|]*(\s(-[A-Za-z0-9]*d[A-Za-z0-9]*|--mirror|--delete|--prune)' + $end + '|\s:[^\s;&|]+)|' + $gitcall + 'filter-(branch|repo)'
     Unless = ''
     Message = 'deleting a remote branch, or rewriting the whole history. These change what others already have.' },
  # Skipping git hooks: the flag, a hooks path override, or a hook manager's
  # off switch in the environment. Reading core.hooksPath goes through: only a
  # value after it (a redirect is none) or an unset changes which hooks run.
  @{ Pattern = $gitcall + '(--no-verify|core\.hooksPath[\\''"]*(=|\s+([^\s0-9;&|)}<>]|[0-9]+([^0-9<>]|$)))|unset[^;&|]*core\.hooksPath)|' + $gitcall + 'commit[^;&|]*\s-[A-Za-z0-9]*n[A-Za-z0-9]*' + $end + '|(^|[\s;&|])(HUSKY=0|HUSKY_SKIP_HOOKS=1|LEFTHOOK=0|SKIP=\S+)\s[^;&|]*git\s|\$env:(HUSKY|LEFTHOOK)\s*=\s*[''"]?0'
     Unless = '(?-i)^\s*git -c core\.hooksPath=\.git/hooks lfs update\s*$'
     Message = 'skipping git hooks. A failing hook is a check: fix what it reports.' },
  @{ Pattern = '(drop\s+(table|database|schema)|truncate\s+(table\s+)?[A-Za-z_])'
     Unless = ''
     Message = 'dropping or emptying a table or database.' },
  @{ Pattern = 'delete\s+from\s'
     Unless = 'delete\s+from\s[^;]*\swhere\s'
     Message = 'deleting every row of a table (DELETE without WHERE).' },
  @{ Pattern = '(curl|wget|iwr|irm|Invoke-WebRequest|Invoke-RestMethod)\s[^;&|]*[|]\s*(sudo\s+)?((ba|z|da)?sh|iex|Invoke-Expression|pwsh|powershell)(\s|$|[;&|)])|(iex|Invoke-Expression)\s*[(]\s*(irm|iwr|Invoke-RestMethod|Invoke-WebRequest)|(^|[^A-Za-z0-9_-])(ba|z)?sh\s+(-c\s+)?\S{0,3}(<|[$])[(]\s*(curl|wget)'
     Unless = ''
     Message = 'running a script downloaded from the network without reading it.' },
  # The switch file turns ask rules off. Only the user changes it, with /silverback:guard or /silverback:rules.
  @{ Pattern = '[/\\]\.silverback([/\\\s"'']|$)'
     Unless = ''
     Message = 'touching the guard switch file. Only the user changes it, with /silverback:guard or /silverback:rules.' }
)

# A force push goes to the user. An agent that cannot ask from a hook blocks it.
$forcePush = $gitcall + 'push[^;&|]*(\s(-[A-Za-z0-9]*f[A-Za-z0-9]*|--force[^\s;&|]*)' + $end + '|\s[+][^\s;&|]+)'
if ($codex -or $kimi -or $copilot -or $droid) {
  $blockRules += @{ Pattern = $forcePush; Unless = ''; Message = 'force-pushing. It changes what others already have.' }
}

$search = ([IO.File]::ReadAllLines("$PSScriptRoot/policy.txt") -match '^search=')[0].Substring(7)
$issues = @()
foreach ($rule in $blockRules) {
  if ($rule.Pattern -match '^(\(drop|delete)' -and $command -match $search) { continue }
  if ((Test-Command $rule.Pattern) -and (-not $rule.Unless -or -not (Test-Command $rule.Unless))) {
    $issues += $rule.Message
  }
}
if ($issues.Count -gt 0) {
  if ($copilot) {
    $reason = ($issues | ForEach-Object { "Blocked by the silverback guard: $_" }) -join ' '
    [Console]::Out.WriteLine((@{ permissionDecision = 'deny'; permissionDecisionReason = $reason } | ConvertTo-Json -Compress))
    exit 0
  }
  foreach ($issue in $issues) { [Console]::Error.WriteLine("Blocked by the silverback guard: $issue") }
  exit 2
}

# An AI coding agent named as co-author: a GitHub app ([bot]), the address an
# agent signs with, or the agent's name. A human co-author passes. Sources:
# the agent-dora and CHAOSS disclosure detection lists and the tools' own
# commits; an entry is an address or a product name, never a company domain
# a person could write from.
$agent = '\[bot\]|@(anthropic\.com|openai\.com|cursor\.com|aider\.chat|all-hands\.dev|ampcode\.com|charm\.land|factory\.ai|opencode\.ai|windsurf\.(ai|com)|continue\.dev|kiro\.dev|cline\.bot|roocode\.com|kilocode\.ai|kilo\.ai|block\.xyz|aaif\.ai|augmentcode\.com|warp\.dev|zed\.dev|air\.dev|mistral\.ai|charlielabs\.ai|x\.ai|muse\.dev)|(copilot@github|gemini-code-assist@google|junie@jetbrains|qwen-coder@alibabacloud|it\+v0agent@vercel|noreply@meta)\.com|[0-9]+\+copilot@|(^|[^A-Za-z0-9])(claude|anthropic|copilot|codex|chatgpt|openai|cursor|gemini|jules|devin|aider|openhands|amp|crush|opencode|droid|windsurf|cascade|kiro|amazon-q|cline|roo code|roomote|kilo code|goose|augment|junie|mistral vibe|qwen-coder|v0agent|lovable|gpt-engineer|codegen|grok|muse code|coderabbit|mentat|sweep|greptile|cody|codium|replit)([^A-Za-z0-9]|$)'

# A command that publishes, merges or takes down something other people use.
$lead = $start + '([A-Za-z_][A-Za-z0-9_]*=\S*\s+)*((sudo|npx|bunx|uvx)\s+)?'
$outward = $lead + '((npm|pnpm|yarn|bun|cargo|poetry|uv|lerna|changeset)\s([^;&|]*\s)?publish|twine\s+upload|gem\s+push|dotnet\s+nuget\s+push|docker\s+push|gh\s+pr\s+merge|glab\s+mr\s+merge|gh\s+release\s+(create|delete)|gh\s+repo\s+(delete|archive)|gh\s+api\s[^;&|]*/merge|(terraform|tofu|pulumi)\s([^;&|]*\s)?(apply|up|destroy)|kubectl\s([^;&|]*\s)?delete|helm\s([^;&|]*\s)?(uninstall|delete))' + $end + '|' + $lead + 'gh\s+api\s[^;&|]*(mergePullRequest|enablePullRequestAutoMerge)'

# Ask rules: pattern, second pattern that must match too (a trailer sits in
# the message body, past the segment the commit call is in), exception
# pattern, message, the switch the user turns the rule off with
# (/silverback:guard <switch> off, written to the switch file by
# guard-switch), and Auto where that switch set to auto leaves the call to the
# auto-mode classifier or to a disposable cloud machine. Whether a prompt asked for the push or the rewrite cannot be
# read from its words in every language, so the user confirms the call itself.
$askRules = @(
  # No switch: turning the push prompt off does not cover a force push.
  @{ Pattern = $forcePush
     Message = 'this force-pushes and replaces commits the remote already has. Approve only if you asked for it.'
     Switch = '' },
  @{ Pattern = $outward
     Unless = '--dry-run|\s--help'
     Message = 'this publishes, merges or deletes something outside this machine, and that cannot be taken back. Approve only if you asked for it.'
     Switch = 'publish' },
  @{ Pattern = $gitcall + 'commit'
     Also = "co-authored-by\s*:[^;]*($agent)"
     Message = 'this commit names an AI agent as co-author. Commits carry no assistant trace: approve only if you asked for it.'
     Switch = 'attribution' },
  @{ Pattern = $gitcall + 'push(\s|$)'
     Unless = '^\s*git\s+remote\s+get-url\s+--push\s+(--all\s+)?[A-Za-z0-9_./-]+\s*$'
     Message = 'this pushes to a remote. Approve only if you asked for it.'
     Switch = 'push'
     Auto = $true },
  # Any other recursive delete: what it removes is not in git or any remote.
  @{ Pattern = $start + '(sudo\s+)?(rm|rmdir|rd|del|erase|ri|Remove-Item)\s([^;&|]*\s)?(-[dfirv]*r[dfirv]*|--recursive|-rec[A-Za-z]*|/s)(\s|$|[;&|)])|(^|[^A-Za-z0-9_-])find\s[^;&|]*\s(-delete|-exec\s+rm)(\s|$)'
     Message = 'this deletes a directory and everything in it. Approve only if you asked for it.'
     Switch = 'delete'
     Auto = $true },
  # Discarding the uncommitted changes of named files; the whole tree is a
  # block rule. Known ceiling: git checkout <file> without -- reads as a branch.
  @{ Pattern = $gitsub + '(checkout\s([^;&|]*\s)?--\s+[^\s;&|]|restore\s)'
     Unless = '(?-i)restore[^;&|]*\s(--staged|-S)(\s|$)'
     Message = 'this discards the uncommitted changes in those files for good. Approve only if you asked for it.'
     Switch = 'delete'
     Auto = $true },
  # Rewriting local commits: an amend, a rebase, a forced branch delete. The
  # steps that finish or abandon a rebase already under way pass. So does an
  # amend on Codex, which would turn the prompt into a block of the one
  # rewrite a user asks for by name.
  @{ Pattern = $(if ($codex) { '' } else { $gitcall + 'commit[^;&|]*--amend|' }) + 'git\s([^;&|]*\s)?rebase' + $end
     Unless = 'rebase\s+--(abort|continue|skip|quit|edit-todo|show-current-patch)'
     Message = 'this rewrites or discards commits (amend, rebase). Approve only if you asked for it.'
     Switch = 'history'
     Auto = $true },
  @{ Pattern = '(?-i)' + $gitcall + 'branch[^;&|]*\s(-[A-Za-z0-9]*D|--delete[^;&|]*--force|--force[^;&|]*--delete)' + $end
     Message = 'this deletes a branch whether or not it was merged. Approve only if you asked for it.'
     Switch = 'history' }
)
. "$PSScriptRoot/switch.ps1"
$pendingDialog = $null
foreach ($rule in $askRules) {
  if ($copilot -and $rule.Switch -ne 'attribution') { continue }
  $state = if ($rule.Switch) { Get-SwitchState $rule.Switch } else { 'on' }
  if ($state -eq 'off' -or ($state -eq 'auto' -and $reviewed -and $rule.Auto)) { continue }
  if ((Test-Command $rule.Pattern) -and (-not $rule.Also -or (Test-Command $rule.Also)) -and
      (-not $rule.Unless -or -not (Test-Command $rule.Unless))) {
    # Finish evaluating the other rules before offering to run a compound command.
    if ($codex -and !$kimi -and !$copilot -and $rule.Switch -in 'push', 'publish') {
      if (!$pendingDialog) { $pendingDialog = $rule }
      continue
    }
    Write-Decision $rule.Message $rule.Switch
    exit 0
  }
}
function Confirm-LongCommand([string]$text) {
  Add-Type -AssemblyName System.Windows.Forms
  $form = [System.Windows.Forms.Form]::new()
  $timer = [System.Windows.Forms.Timer]::new()
  try {
    $form.Text = $dialogTitle
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true
    $form.ClientSize = [System.Drawing.Size]::new(720, 450)
    $box = [System.Windows.Forms.TextBox]::new()
    $box.Multiline = $true
    $box.ReadOnly = $true
    $box.ScrollBars = 'Vertical'
    $box.Dock = 'Fill'
    $text = $text -replace "\r\n?|\n", "`r`n"
    $box.Text = $text
    $form.Controls.Add($box)

    $buttons = [System.Windows.Forms.FlowLayoutPanel]::new()
    $buttons.Dock = 'Bottom'
    $buttons.FlowDirection = 'RightToLeft'
    $buttons.AutoSize = $true
    $form.Controls.Add($buttons)
    foreach ($label in 'Yes', 'No') {
      $button = [System.Windows.Forms.Button]::new()
      $button.Text = $label
      $button.DialogResult = $label
      $buttons.Controls.Add($button)
    }
    $no = $buttons.Controls[1]
    $form.CancelButton = $no
    $form.ActiveControl = $no
    $timer.Interval = 45000
    $timer.Add_Tick({ $form.Close() })
    if ($box.Text -cne $text) { return $false }
    $elapsed = [System.Diagnostics.Stopwatch]::StartNew()
    $timer.Start()
    return $form.ShowDialog() -eq [System.Windows.Forms.DialogResult]::Yes -and $elapsed.ElapsedMilliseconds -lt $timer.Interval
  } finally {
    $timer.Dispose()
    $form.Dispose()
  }
}

if ($pendingDialog) {
  $dialogTitle = if ($pendingDialog.Switch -eq 'publish') { 'Silverback - External action' } else { 'Silverback - Git push' }
  try {
    $text = "$($pendingDialog.Message)`n`nAllow this entire command once? (45 seconds)`n`nFolder: $($parsed.cwd)`n`n$($toolInput.command)"
    if ($parsed.hook_event_name -eq 'PreToolUse' -and $parsed.cwd -and
        $text -notmatch '[\x00-\x08\x0b\x0c\x0e-\x1f\p{Cf}]') {
      if ($text.Length -gt 900) {
        if (Confirm-LongCommand $text) { exit 0 }
      } else {
        # Yes/No, warning icon, No selected, foreground. Only IDYES permits this call.
        $shell = New-Object -ComObject WScript.Shell
        $answer = $shell.Popup($text, 45, $dialogTitle, (4 -bor 48 -bor 256 -bor 65536))
        if ($answer -eq 6) { exit 0 }
      }
    }
  } catch {
    # No desktop, unavailable COM or a failed dialog must leave the command blocked.
  }
  Write-Decision $pendingDialog.Message $pendingDialog.Switch
}
exit 0
