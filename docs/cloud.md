# Cloud sessions

Claude Code on the web runs in a machine that starts empty. Plugins, `~/.claude/settings.json` and `~/.silverback/guard` on your computer do not reach it, and nobody is there to answer a prompt. Checked against the Claude Code documentation in December 2026; the hooks have not been run in a cloud session yet.

## What reaches the session

| Session | Plugin | Repository `.claude/settings.json` |
|---|---|---|
| One repository | enable it for your claude.ai account (the **Cloud session** tab of [Install a plugin](https://code.claude.com/docs/en/plugins/install)) | permission rules and hooks apply |
| A thread in a Project | enable it at `claude.ai/customize/plugins` | not read |
| On your computer through Remote Control | the one installed there | as on your computer |

Without the plugin, commit the core as the repository's `AGENTS.md`, or write it to `~/.claude/CLAUDE.md` from the environment's setup script. The text works on its own; the hooks do not come with it.

## How the hooks behave

- `push`, `delete` and `history` start as `auto`: an ordinary push, a recursive delete, an amend and a rebase go through, since the machine is disposable and the work arrives as a branch. Protect the default branch on the host.
- Every other question becomes a block with a reason: a force push, `branch -D`, publishing and merging, and an edit to agent, memory or git files. The agent goes on and names the blocked step in its report.
- `verify=project` runs the repository's `scripts/check.sh` at the end of a turn that edited files. After three failed attempts the turn ends with a warning.

Set switches from the environment's setup script:

```bash
mkdir -p ~/.silverback
printf 'verify=project\n' > ~/.silverback/guard
```

`agents=off` in the same file lets a session edit `AGENTS.md` and skills; `push=on` blocks every push.

## Deny rules to commit

Permission rules hold without the plugin. Put these in the repository's `.claude/settings.json` and adjust the paths:

```json
{
  "permissions": {
    "deny": [
      "Read(./.env)",
      "Read(./.env.*)",
      "Edit(/.claude/**)",
      "Edit(/scripts/check.sh)",
      "Edit(/tests/acceptance/**)",
      "Bash(git push --force*)",
      "Bash(git push -f *)",
      "Bash(git push * --delete *)",
      "Bash(gh pr merge *)",
      "Bash(gh release delete *)",
      "Bash(npm publish*)",
      "Bash(terraform apply*)",
      "Bash(terraform destroy*)"
    ]
  }
}
```

- The `.env.*` rule covers `.env.example` as well; list the real files by name if the agent has to read the template.
- A `Bash` rule matches the command as it is usually written, so another spelling of the same command passes. What must never happen needs a credential that cannot do it and a protected branch.
- Anyone who uses the environment can read its variables and setup script. Keep keys out of both and use network secrets.
