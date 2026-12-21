#!/usr/bin/env bash
# PreToolUse guard for shell tools, in the shape of Anthropic's
# bash_command_validator example: a table of (pattern, message) rules run over
# the command; every matching block rule is reported and exit 2 blocks the
# call, with stderr handed to the agent as the reason. The ask rules hand the
# call to the user instead: a push, a publish or merge, a commit naming an AI
# agent as co-author, a recursive delete, discarded file changes, and a rewrite
# of commits.
# Known ceiling: the patterns see the command text, not its syntax, so a
# forbidden word inside a quoted argument matches too.
# Past reading stdin it starts no process: every match is bash's own [[ =~ ]]
# (POSIX ERE, the same syntax grep -E took), since on Windows each child process
# costs a process start and the hook runs before every shell call.
set -euo pipefail

payload=$(cat)

# Codex sends a turn_id with every tool call and Claude Code does not. Codex
# parses an "ask" decision but runs the call anyway (checked on codex-cli
# 0.169), so there every ask rule denies instead, and the switch that turns the
# rule off is named in the reason.
codex=0
re='"turn_id"[[:space:]]*:'
if [[ $payload =~ $re ]]; then codex=1; fi
# Kimi Code documents deny and no ask, so there ask rules deny too.
kimi=0
re='"client_type"[[:space:]]*:[[:space:]]*"kimi'
if [[ $payload =~ $re ]]; then kimi=1; fi
# Kimi Code lets a call through when a hook ends with any status but 2, so
# there a guard that breaks blocks the call instead of waving it through.
if [ "$kimi" = 1 ]; then
  trap 'status=$?; if [ "$status" != 0 ] && [ "$status" != 2 ]; then echo "silverback: the guard failed (exit $status), so the call is blocked: the user runs it." >&2; exit 2; fi' EXIT
fi
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads the decision from
# top-level fields and denies an exit-2 call without showing the reason. It
# asks the user before a shell call itself, so there the block rules run, which
# hold under --allow-all-tools too, and of the ask rules only the co-author
# one, which Copilot's own prompt does not single out.
copilot=0
if [ "${SILVERBACK_AGENT:-}" = copilot ]; then copilot=1; fi
# Droid sets DROID_PLUGIN_ROOT for plugin hooks and Claude Code does not. Droid
# reads "ask" as no decision and runs the call at its autonomy level (checked on
# droid 1.38.0), so there every ask rule denies instead.
droid=0
if [ -n "${DROID_PLUGIN_ROOT:-}" ]; then droid=1; fi
# A Claude Code cloud session keeps running after the user closes the laptop,
# and a prompt there holds it until they return: an ask rule denies instead.
remote=0
if [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then remote=1; fi
# In auto mode Claude Code's classifier reviews every call the guard lets
# through, so a switch set to auto leaves the call to it.
reviewed=$remote
re='"permission_mode"[[:space:]]*:[[:space:]]*"auto"'
if [ "$codex" = 0 ] && [ "$kimi" = 0 ] && [[ $payload =~ $re ]]; then reviewed=1; fi

# Prints the decision for an ask rule: $1 the message, $2 its switch (or empty).
decide() {
  if [ "$copilot" = 1 ]; then
    printf '{"permissionDecision":"ask","permissionDecisionReason":"silverback: %s"}\n' "$1"
    return
  fi
  local message="silverback: $1" decision=ask
  if [ "$kimi" = 1 ]; then
    decision=deny
    message="$message Kimi Code cannot ask for approval, so the call is blocked: the user runs it."
  elif [ "$droid" = 1 ]; then
    decision=deny
    message="$message Droid cannot ask for approval from a hook, so the call is blocked: the user runs it"
    if [ -n "$2" ]; then message="$message, or turns this check off with /silverback:guard $2 off"; fi
    message="$message."
  elif [ "$codex" = 1 ]; then
    decision=deny
    if [ "$2" = push ]; then
      message="silverback: push blocked. Codex PreToolUse cannot prompt for confirmation. The user runs the push in a terminal"
    else
      message="$message Codex PreToolUse cannot prompt for confirmation, so the call is blocked: the user runs it"
    fi
    if [ -n "$2" ]; then message="$message, or turns this check off with /silverback:guard $2 off"; fi
    message="$message."
  elif [ "$remote" = 1 ]; then
    decision=deny
    message="$message Nobody answers prompts in a cloud session, so the call is blocked: go on without it and name it in the report for the user to run."
  fi
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' \
    "$decision" "$message"
}

# Only git and the OS shell are assumed, so the command field is pulled out with
# a regex instead of a JSON parser. JSON escapes stay in the text; an escaped
# newline becomes a command separator. Known ceiling: a command assembled at run
# time (a variable, a script file, git commit -F) is not seen.
command=''
re='"command"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)"'
if [[ $payload =~ $re ]]; then command=${BASH_REMATCH[1]//\\n/; }; fi
if [ -z "$command" ]; then
  # A payload that names a command the guard cannot read (cut off, or in a
  # shape it does not parse) goes to the user rather than through unchecked.
  re='"command"[[:space:]]*:'
  if [ "$copilot" = 0 ] && [[ $payload =~ $re ]]; then
    decide 'the guard could not read this command. Approve only if you have read it.' ''
  fi
  exit 0
fi

# A pattern starting with "CASE:" is matched case-sensitively (git branch -D
# deletes unmerged work, -d does not); every other pattern ignores case. The
# pattern goes to =~ unquoted, from a variable, which bash 3.2 and 4+ both read
# as a regex.
matches() {
  local pattern=$1 status=0
  case $pattern in
    CASE:*)
      pattern=${pattern#CASE:}
      [[ $command =~ $pattern ]] || status=1
      ;;
    *)
      shopt -s nocasematch
      [[ $command =~ $pattern ]] || status=1
      shopt -u nocasematch
      ;;
  esac
  return $status
}

# A segment starts at the line start or after ; & | ( or $( and runs to the
# next separator, so [^;&|]* keeps a flag tied to the git call it belongs to.
start='(^|[;&|(]|\$\()[[:space:]]*'
secret='[[:alnum:]_]*(KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL)[[:alnum:]_]*'
gitcall='git[[:space:]][^;&|]*'
end='([[:space:]]|$|[;&|)])'
# git at the start of a segment with its global options, up to the subcommand.
gitsub="${start}git([[:space:]]+-[cC][[:space:]]+[^[:space:];&|]+|[[:space:]]+-[^[:space:];&|]+)*[[:space:]]+"
secret_file='(\.env(\.[[:alnum:]_-]+)?|credentials|\.netrc|\.npmrc|\.pypirc|\.git-credentials|\.pgpass|id_(rsa|ed25519|ecdsa|dsa))'

# Block rules, three fields each: pattern, exception pattern (a match lets the
# command through), message.
block_rules=(
  # Printing the environment, from the shell or from an interpreter one-liner.
  # A listing reduced to variable names prints no value, and it is how an agent
  # finds a missing variable, so it goes through.
  "(^|[^[:alnum:]_-])printenv([^[:alnum:]_-]|$)|${start}(env|set)[[:space:]]*($|[;&|)])|declare[[:space:]]+-[[:alnum:]]*p|/proc/[^[:space:]]*/environ|(Get-ChildItem|gci|dir|ls|Get-Item|gi)[[:space:]]+(-Path[[:space:]]+)?env:(\*|[[:space:];|]|$)|(print|pprint|dumps)[[:space:]]*\\([[:space:]]*(dict\\()?os\\.environ[[:space:]]*\\)|console\\.(log|dir|table)[[:space:]]*\\([[:space:]]*process\\.env[[:space:]]*\\)|stringify\\([[:space:]]*process\\.env[[:space:]]*[),]|GetEnvironmentVariables\\([[:space:]]*\\)"
  '[|][[:space:]]*(select(-object)?[[:space:]]+(-expandproperty[[:space:]]+)?name|%[[:space:]]*[{][[:space:]]*[$]_\.name|cut[[:space:]]+-d[[:space:]]*.?=.?[[:space:]]*-f[[:space:]]*1)[[:space:]]*($|[|;&)])'
  'printing the environment. Its output enters the transcript with every credential in it: read the one value the task needs, or send both streams to the null device.'
  # Printing one variable whose name marks a secret: a bare PowerShell $env:X
  # statement, or echo/printf/Write-* of it. Testing that it is set, or
  # passing it to a command, prints nothing.
  "${start}\\\$env:${secret}[[:space:]]*(\$|[;|)])|(echo|printf|print|Write-Host|Write-Output)[[:space:]][^;&|]*\\\$(env:)?\\{?${secret}"
  ''
  'printing a secret variable. Its value enters the transcript: test that it is set ([ -n "$X" ], Test-Path env:X) instead of printing it.'
  # Printing a file whose whole content is secrets. A template (.env.example)
  # holds none and goes through.
  "${start}(sudo[[:space:]]+)?(cat|type|Get-Content|gc|less|more|head|tail|bat|nl|strings|xxd|od)[[:space:]]([^;&|]*[[:space:]/\\\\\"'])?(\\.env(\\.[[:alnum:]_-]+)?|credentials|\\.netrc|\\.npmrc|\\.pypirc|\\.git-credentials|\\.pgpass|id_(rsa|ed25519|ecdsa|dsa))${end}"
  '\.env\.(example|sample|template|dist|defaults)'
  'printing a secrets file (.env, credentials, a private key). Its content enters the transcript: list the variable names (cut -d= -f1 .env) or test that the one the task needs is set.'
  # The same file through a search or a stream editor, as its last argument.
  # A search that answers with a count, a file name or an exit code prints no
  # value, and sed -i prints nothing.
  "${start}(sudo[[:space:]]+)?([ef]?grep|rg|awk|sed|Select-String|sls)[[:space:]]+(-[^[:space:];&|]+[[:space:]]+)*[^-[:space:];&|>][^;&|>]*[[:space:]]([^[:space:];&|>]*[/\\\\])?${secret_file}[[:space:]]*(\$|[;&|)]|[0-9]*>)"
  'CASE:\.env\.(example|sample|template|dist|defaults)|(grep|rg)[[:space:]]+(-[[:alnum:]]*[clq][[:alnum:]]*|--quiet|--count|--files-with-matches)[[:space:]]|sed[[:space:]]+(-[[:alnum:]]*i|--in-place)'
  'printing lines of a secrets file (.env, credentials, a private key). Its values enter the transcript: list the variable names (cut -d= -f1 .env) or test for the one the task needs with grep -q.'
  # A CLI printing its own stored credential.
  'gh[[:space:]]+auth[[:space:]]+(token|status[^;&|]*(--show-token|[[:space:]]-t))|print-(access|identity)-token|az[[:space:]]+account[[:space:]]+get-access-token|aws[[:space:]][^;&|]*(get-session-token|export-credentials)|heroku[[:space:]]+auth:token'
  ''
  'printing a stored CLI credential. Its value enters the transcript: a status command (gh auth status) shows whether one is set.'
  # A recursive delete of the root, home, working directory or .git.
  # rm -rf build stays ordinary work.
  "${start}"'(sudo[[:space:]]+)?(rm|Remove-Item)[[:space:]]([^;&|]*[[:space:]])?(-[dfirv]*r[dfirv]*|--recursive|-rec[[:alpha:]]*)[[:space:]]([^;&|]*[[:space:]])?(/|/\*|~/?|\.{1,2}/?|\*|\.git/?|\$HOME/?)([[:space:]]|$|[;&|)])'
  ''
  'recursively deleting the root, the home or working directory, or .git.'
  # Overwriting a disk or a filesystem.
  "dd[[:space:]][^;&|]*of=/dev/|(^|[^[:alnum:]_-])mkfs(\\.[[:alnum:]]+)?[[:space:]]|Format-Volume|Clear-Disk"
  ''
  'overwriting a disk or a filesystem.'
  # Discarding uncommitted work or stashed work. Unstaging (restore --staged)
  # keeps the changes and goes through.
  "${gitcall}(reset[^;&|]*[[:space:]]--hard|clean[^;&|]*[[:space:]](-[[:alnum:]]*f|--force)|checkout[^;&|]*[[:space:]](--[[:space:]]+)?(\\.|:/|\\*)${end}|(checkout|switch)[^;&|]*[[:space:]](-f|--force|--discard-changes)${end}|restore[^;&|]*[[:space:]](\\.|:/|\\*)${end}|stash[[:space:]]+(drop|clear))"
  'restore[^;&|]*--staged'
  'discarding uncommitted or stashed work for good (git reset --hard, git checkout -- ., git restore ., git clean -f, git stash drop).'
  # Rewriting what a remote already has: a deleted remote branch, a mirror
  # push, or a rewrite of the whole history. A force push is an ask rule below.
  "${gitcall}push[^;&|]*([[:space:]](-[[:alnum:]]*d[[:alnum:]]*|--mirror|--delete|--prune)${end}|[[:space:]]:[^[:space:];&|]+)|${gitcall}filter-(branch|repo)"
  ''
  'deleting a remote branch, or rewriting the whole history. These change what others already have.'
  # Skipping git hooks: the flag, a hooks path override, or a hook manager's
  # off switch in the environment. Reading core.hooksPath goes through: only a
  # value after it (a redirect is none) or an unset changes which hooks run.
  "${gitcall}(--no-verify|core\\.hooksPath[\\\\'\"]*(=|[[:space:]]+([^[:space:]0-9;&|)}<>]|[0-9]+([^0-9<>]|$)))|unset[^;&|]*core\\.hooksPath)|${gitcall}commit[^;&|]*[[:space:]]-[[:alnum:]]*n[[:alnum:]]*${end}|(^|[[:space:];&|])(HUSKY=0|HUSKY_SKIP_HOOKS=1|LEFTHOOK=0|SKIP=[^[:space:]]+)[[:space:]][^;&|]*git[[:space:]]|\\\$env:(HUSKY|LEFTHOOK)[[:space:]]*=[[:space:]]*['\"]?0"
  'CASE:^[[:space:]]*git -c core\.hooksPath=\.git/hooks lfs update[[:space:]]*$'
  'skipping git hooks. A failing hook is a check: fix what it reports.'
  '(drop[[:space:]]+(table|database|schema)|truncate[[:space:]]+(table[[:space:]]+)?[[:alpha:]_])'
  ''
  'dropping or emptying a table or database.'
  'delete[[:space:]]+from[[:space:]]'
  'delete[[:space:]]+from[[:space:]][^;]*[[:space:]]where[[:space:]]'
  'deleting every row of a table (DELETE without WHERE).'
  '(curl|wget|iwr|irm|Invoke-WebRequest|Invoke-RestMethod)[[:space:]][^;&|]*[|][[:space:]]*(sudo[[:space:]]+)?((ba|z|da)?sh|iex|Invoke-Expression|pwsh|powershell)([[:space:]]|$|[;&|)])|(iex|Invoke-Expression)[[:space:]]*[(][[:space:]]*(irm|iwr|Invoke-RestMethod|Invoke-WebRequest)|(^|[^[:alnum:]_-])(ba|z)?sh[[:space:]]+(-c[[:space:]]+)?[^[:space:]]{0,3}(<|[$])[(][[:space:]]*(curl|wget)'
  ''
  'running a script downloaded from the network without reading it.'
  # The switch file turns ask rules off. Only the user changes it, with /silverback:guard or /silverback:rules.
  '[/\\]\.silverback([/\\[:space:]"'"'"']|$)'
  ''
  'touching the guard switch file. Only the user changes it, with /silverback:guard or /silverback:rules.'
)

# A force push goes to the user. An agent that cannot ask from a hook blocks it.
force_push="${gitcall}push[^;&|]*([[:space:]](-[[:alnum:]]*f[[:alnum:]]*|--force[^[:space:];&|]*)${end}|[[:space:]][+][^[:space:];&|]+)"
if [ "$codex" = 1 ] || [ "$kimi" = 1 ] || [ "$copilot" = 1 ] || [ "$droid" = 1 ]; then
  block_rules+=("$force_push" '' 'force-pushing. It changes what others already have.')
fi

# A literal search is data. Keep checking compound commands and substitutions.
here=${BASH_SOURCE[0]%[/\\]*}
if [ "$here" = "${BASH_SOURCE[0]}" ]; then here=.; fi
while IFS='=' read -r key value; do
  if [ "$key" = search ]; then search=${value%$'\r'}; fi
done < "$here/policy.txt"
issues=()
for ((i = 0; i < ${#block_rules[@]}; i += 3)); do
  case ${block_rules[i]} in
    "(drop"*|"delete["*) if matches "$search"; then continue; fi ;;
  esac
  if matches "${block_rules[i]}" && { [ -z "${block_rules[i + 1]}" ] || ! matches "${block_rules[i + 1]}"; }; then
    issues+=("${block_rules[i + 2]}")
  fi
done
if [ ${#issues[@]} -gt 0 ]; then
  if [ "$copilot" = 1 ]; then
    reason=''
    for issue in "${issues[@]}"; do reason+="Blocked by the silverback guard: $issue "; done
    reason=${reason//\\/\\\\}
    reason=${reason//\"/\\\"}
    printf '{"permissionDecision":"deny","permissionDecisionReason":"%s"}\n' "${reason% }"
    exit 0
  fi
  printf 'Blocked by the silverback guard: %s\n' "${issues[@]}" >&2
  exit 2
fi

# An AI coding agent named as co-author: a GitHub app ([bot]), the address an
# agent signs with, or the agent's name. A human co-author passes. Sources:
# the agent-dora and CHAOSS disclosure detection lists and the tools' own
# commits; an entry is an address or a product name, never a company domain
# a person could write from.
agent='\[bot\]|@(anthropic\.com|openai\.com|cursor\.com|aider\.chat|all-hands\.dev|ampcode\.com|charm\.land|factory\.ai|opencode\.ai|windsurf\.(ai|com)|continue\.dev|kiro\.dev|cline\.bot|roocode\.com|kilocode\.ai|kilo\.ai|block\.xyz|aaif\.ai|augmentcode\.com|warp\.dev|zed\.dev|air\.dev|mistral\.ai|charlielabs\.ai|x\.ai|muse\.dev)|(copilot@github|gemini-code-assist@google|junie@jetbrains|qwen-coder@alibabacloud|it\+v0agent@vercel|noreply@meta)\.com|[0-9]+\+copilot@|(^|[^A-Za-z0-9])(claude|anthropic|copilot|codex|chatgpt|openai|cursor|gemini|jules|devin|aider|openhands|amp|crush|opencode|droid|windsurf|cascade|kiro|amazon-q|cline|roo code|roomote|kilo code|goose|augment|junie|mistral vibe|qwen-coder|v0agent|lovable|gpt-engineer|codegen|grok|muse code|coderabbit|mentat|sweep|greptile|cody|codium|replit)([^A-Za-z0-9]|$)'

# A command that publishes, merges or takes down something other people use.
lead="${start}([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*((sudo|npx|bunx|uvx)[[:space:]]+)?"
outward="${lead}((npm|pnpm|yarn|bun|cargo|poetry|uv|lerna|changeset)[[:space:]]([^;&|]*[[:space:]])?publish|twine[[:space:]]+upload|gem[[:space:]]+push|dotnet[[:space:]]+nuget[[:space:]]+push|docker[[:space:]]+push|gh[[:space:]]+pr[[:space:]]+merge|glab[[:space:]]+mr[[:space:]]+merge|gh[[:space:]]+release[[:space:]]+(create|delete)|gh[[:space:]]+repo[[:space:]]+(delete|archive)|gh[[:space:]]+api[[:space:]][^;&|]*/merge|(terraform|tofu|pulumi)[[:space:]]([^;&|]*[[:space:]])?(apply|up|destroy)|kubectl[[:space:]]([^;&|]*[[:space:]])?delete|helm[[:space:]]([^;&|]*[[:space:]])?(uninstall|delete))${end}|${lead}gh[[:space:]]+api[[:space:]][^;&|]*(mergePullRequest|enablePullRequestAutoMerge)"

# Ask rules, six fields each: pattern, second pattern that must match too
# (a trailer sits in the message body, past the segment the commit call is
# in), exception pattern, message, the switch the user turns the rule off
# with (/silverback:guard <switch> off, written to the switch file by
# guard-switch), and "auto" where that switch set to auto leaves the call to
# the auto-mode classifier or to a disposable cloud machine. Whether a prompt asked for the push or the rewrite cannot be
# read from its words in every language, so the user confirms the call itself.
amend="${gitcall}commit[^;&|]*--amend|"
if [ "$codex" = 1 ]; then amend=''; fi
ask_rules=(
  # No switch: turning the push prompt off does not cover a force push.
  "$force_push"
  ''
  ''
  'this force-pushes and replaces commits the remote already has. Approve only if you asked for it.'
  ''
  ''
  "$outward"
  ''
  '--dry-run|[[:space:]]--help'
  'this publishes, merges or deletes something outside this machine, and that cannot be taken back. Approve only if you asked for it.'
  'publish'
  ''
  "${gitcall}commit"
  "co-authored-by[[:space:]]*:[^;]*(${agent})"
  ''
  'this commit names an AI agent as co-author. Commits carry no assistant trace: approve only if you asked for it.'
  'attribution'
  ''
  "${gitcall}push([[:space:]]|$)"
  ''
  '^[[:space:]]*git[[:space:]]+remote[[:space:]]+get-url[[:space:]]+--push[[:space:]]+(--all[[:space:]]+)?[A-Za-z0-9_./-]+[[:space:]]*$'
  'this pushes to a remote. Approve only if you asked for it.'
  'push'
  'auto'
  # Any other recursive delete: what it removes is not in git or any remote.
  "${start}"'(sudo[[:space:]]+)?(rm|rmdir|rd|del|erase|ri|Remove-Item)[[:space:]]([^;&|]*[[:space:]])?(-[dfirv]*r[dfirv]*|--recursive|-rec[[:alpha:]]*|/s)([[:space:]]|$|[;&|)])|(^|[^[:alnum:]_-])find[[:space:]][^;&|]*[[:space:]](-delete|-exec[[:space:]]+rm)([[:space:]]|$)'
  ''
  ''
  'this deletes a directory and everything in it. Approve only if you asked for it.'
  'delete'
  'auto'
  # Discarding the uncommitted changes of named files; the whole tree is a
  # block rule. Known ceiling: git checkout <file> without -- reads as a branch.
  "${gitsub}(checkout[[:space:]]([^;&|]*[[:space:]])?--[[:space:]]+[^[:space:];&|]|restore[[:space:]])"
  ''
  'CASE:restore[^;&|]*[[:space:]](--staged|-S)([[:space:]]|$)'
  'this discards the uncommitted changes in those files for good. Approve only if you asked for it.'
  'delete'
  'auto'
  # Rewriting local commits: an amend, a rebase, a forced branch delete. The
  # steps that finish or abandon a rebase already under way pass. So does an
  # amend on Codex, which would turn the prompt into a block of the one
  # rewrite a user asks for by name.
  "${amend}git[[:space:]]([^;&|]*[[:space:]])?rebase${end}"
  ''
  'rebase[[:space:]]+--(abort|continue|skip|quit|edit-todo|show-current-patch)'
  'this rewrites or discards commits (amend, rebase). Approve only if you asked for it.'
  'history'
  'auto'
  "CASE:${gitcall}branch[^;&|]*[[:space:]](-[[:alnum:]]*D|--delete[^;&|]*--force|--force[^;&|]*--delete)${end}"
  ''
  ''
  'this deletes a branch whether or not it was merged. Approve only if you asked for it.'
  'history'
  ''
)
. "$here/switch.sh"
for ((i = 0; i < ${#ask_rules[@]}; i += 6)); do
  switch="${ask_rules[i + 4]}"
  if [ "$copilot" = 1 ] && [ "$switch" != attribution ]; then continue; fi
  if matches "${ask_rules[i]}" && { [ -z "${ask_rules[i + 1]}" ] || matches "${ask_rules[i + 1]}"; } &&
    { [ -z "${ask_rules[i + 2]}" ] || ! matches "${ask_rules[i + 2]}"; }; then
    if [ -n "$switch" ]; then
      switch_state "$switch"
      if [ "$switch_value" = off ]; then continue; fi
      if [ "$switch_value" = auto ] && [ "$reviewed" = 1 ] && [ "${ask_rules[i + 5]}" = auto ]; then continue; fi
    fi
    decide "${ask_rules[i + 3]}" "$switch"
    exit 0
  fi
done
exit 0
