#!/usr/bin/env bash
# PreToolUse guard for file-editing tools (Edit, Write, MultiEdit,
# NotebookEdit, Codex apply_patch): an edit to a file that constrains the
# agent or to its persistent memory goes to the user to confirm. The shell
# guard sees only shell commands, and an edit tool reaches these files without
# one.
# Known ceiling: a file written through the shell (echo > AGENTS.md) is not seen.
set -euo pipefail

payload=$(cat)

# Codex sends a turn_id and cannot ask (see guard.sh), so there the edit is
# denied and the reason names the switch that turns this check off.
codex=0
if printf '%s' "$payload" | grep -q '"turn_id"[[:space:]]*:'; then codex=1; fi

# The edited paths: file_path, notebook_path or (Copilot CLI) path of an edit tool, or every
# "*** Add/Update/Delete File:" and "*** Move to:" line of an apply_patch.
# JSON-escaped backslashes become forward slashes.
paths=$(printf '%s' "$payload" |
  grep -oE '"(file_path|notebook_path|path)"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"|\*\*\* (Add|Update|Delete) File: ([^"\\]|\\[^n])*|\*\*\* Move to: ([^"\\]|\\[^n])*' |
  sed -E 's/^"(file_path|notebook_path|path)"[[:space:]]*:[[:space:]]*"//; s/"$//; s/^\*\*\* ((Add|Update|Delete) File|Move to): //; s/\\\\/\//g; s/\\\//\//g') || true
. "$(dirname "${BASH_SOURCE[0]}")/switch.sh"

# Three kinds of protected file, each with its own switch.
# A path belongs to the first kind that matches: memory, git, agents.
memory_files='(^|/)(MEMORY\.md|memories\.md|copilot-memories\.jsonl)$|(^|/)(memory-bank|agent-memory|agent-memory-local|team-memory)/|(^|/)\.claude/projects/[^/]+/memory/|(^|/)\.(codex|qwen)/(memories|memories_v2|projects/[^/]+/memory)/|(^|/)\.(goose|agents)/memory/|(^|/)\.serena/memories/|(^|/)(\.config/goose|\.local/share/kilo)/memory/|(^|/)\.codeium/windsurf[^/]*/memories/([^g]|g[^l])|(^|/)\.gemini/(tmp/[^/]+/memory|antigravity[^/]*/(brain|knowledge))/'
git_files='(^|/)(\.gitignore|\.gitattributes|\.gitmodules|\.gitconfig|\.mailmap|\.git-blame-ignore-revs|CODEOWNERS|\.pre-commit-config\.ya?ml|lefthook\.ya?ml)$|(^|/)\.(git|husky|githooks)/|(^|/)\.github/workflows/'
agents_files='(^|/)((AGENTS(\.override|\.local)?|AGENT|CLAUDE(\.local)?|GEMINI|QWEN(\.local)?|CRUSH(\.local)?|WARP|replit|copilot-instructions|global_rules)\.md)$|(^|/)(\.mcp\.json|\.claude\.json|managed-settings\.json|\.?crush\.json|\.?crushrc|opencode\.jsonc?|kilo\.jsonc?|\.aider\.conf\.yml|\.aider\.model\.[^/]+|\.goosehints|\.augment-guidelines|\.rules)$|(^|/)\.(cursorrules|windsurfrules|clinerules|roorules|kilocoderules|continuerules)(/|$)|(^|/)(\.roomodes|\.kilocodemodes)$|(^|/)\.(cursor|cursorindexing|gemini|cline|roo|kilocode|aider|devin|codeium)ignore$|(^|/)\.(claude|codex|gemini|qwen|cursor|kimi|kimi-code|devin|windsurf|agent|agents|amazonq|kiro|roo|kilo|kilocode|continue|junie|augment|trae|crush|factory|openhands|opencode|amp|cline|zed|warp|copilot)/(antigravity[^/]*/)?((settings|config)[^/]*\.(json|jsonc|toml|ya?ml)|[^/]*mcp[^/]*\.json|hook[^/]*|permissions[^/]*|trust[^/]*|cli[^/]*\.json|(default|providers|tasks)\.json|tui\.toml|(system|guidelines|playbook|project_rules|user_rules)\.md|(setup|pre-commit)\.sh|\.env$|(rules(-[^/]*)?|agents|policies|skills|commands|output-styles|workflows|steering|plugins|droids|microagents|guidelines|instructions|prompts|cli-agents|mcpServers|mcp|extensions|settings|config|data/settings)/)|(^|/)\.github/(hooks|instructions|prompts|agents|chatmodes|skills|copilot)/|(^|/)\.github/mcp\.json$|(^|/)\.vscode/mcp\.json$|(^|/)(\.config/(devin|goose|opencode|amp|crush|zed|kilo)|\.aws/amazonq|AppData/Roaming/(devin|Zed|Block/goose))/|(^|/)\.codeium/windsurf[^/]*/(mcp_config|hooks)\.json$|(^|/)Documents/Cline/(Rules|Hooks)/'

if [ -z "$paths" ]; then
  # A payload that names a file the guard cannot read (cut off, or in a shape
  # it does not parse) goes to the user rather than through unchecked.
  printf '%s' "$payload" |
    grep -qE '"(file_path|notebook_path|path)"[[:space:]]*:|\*\*\* (Add|Update|Delete) File:' || exit 0
  # The kind is unknown, so only all three switches off let it through.
  if [ "$(switch_state memory)$(switch_state git)$(switch_state agents)" = offoffoff ]; then exit 0; fi
  message="silverback: the file guard could not read which file this edits. Approve only if you have read it."
  kind=''
else
  shopt -s nocasematch
  hit=''
  while IFS= read -r path; do
    for kind in memory git agents; do
      pattern="${kind}_files"
      [[ $path =~ ${!pattern} ]] || continue
      if [ "$(switch_state "$kind")" != off ]; then hit=$path; fi
      break
    done
    if [ -n "$hit" ]; then break; fi
  done <<< "$paths"
  shopt -u nocasematch
  if [ -z "$hit" ]; then exit 0; fi
  hit=${hit//\"/}
  case $kind in
    memory) what='memory the agent keeps between sessions' ;;
    git) what='a file that controls git, its hooks or CI' ;;
    agents) what='a file that steers the agent (instructions, rules, settings, hooks, MCP)' ;;
  esac
  message="silverback: this edits $hit, $what. Approve only if you asked for this edit."
fi
decision=ask
if printf '%s' "$payload" | grep -q '"client_type"[[:space:]]*:[[:space:]]*"kimi'; then
  # Kimi Code documents deny and no ask.
  decision=deny
  message="$message Kimi Code cannot ask for approval, so the edit is blocked: the user makes it."
elif [ "$codex" = 1 ]; then
  decision=deny
  message="$message Codex cannot ask for approval, so the edit is blocked: the user makes it."
  if [ -n "$kind" ]; then message="${message%.}, or turns this check off with /silverback:guard $kind off."; fi
fi
# Copilot CLI (its hooks file sets SILVERBACK_AGENT) reads top-level fields.
if [ "${SILVERBACK_AGENT:-}" = copilot ]; then
  printf '{"permissionDecision":"%s","permissionDecisionReason":"%s"}\n' "$decision" "$message"
  exit 0
fi
printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' \
  "$decision" "$message"
exit 0
