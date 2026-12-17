# Manual import notes

Per-agent details for the import table in the [README](../README.md#install-manually).

- Claude Code, Gemini CLI and Qwen Code resolve the `@` import themselves; Claude Code asks once to approve it. opencode and Kilo Code read the file named in `instructions`, so they follow `git pull` too.
- Cursor per project: a rule file `silverback.mdc` in the project's `.cursor/rules/` folder that opens with `alwaysApply: true` frontmatter and holds the contents of `AGENTS.md` loads in every chat of that project, the same as the User Rules paste.
- Copilot CLI expands `@` only for files inside its own instructions folder, so it takes the pasted text. Antigravity also reads `~/.gemini/GEMINI.md`: with the Gemini CLI line in place, skip its row, or the core loads twice.
- Gemini CLI no longer serves free accounts since 2026-06-18; on a free account use the Antigravity row instead.
- A pasted copy does not follow `git pull`: paste again after an update.
- Codex reads [global and project instructions](https://developers.openai.com/codex/guides/agents-md/). Merge the core into your existing global file and include the trusted module path. A bare `@` reference depends on the model following it.
- Per project instead of globally: copy `AGENTS.md` into the repository root. Claude Code reads a project `AGENTS.md` itself since 2.1.277. For Gemini CLI, add `"context": { "fileName": ["GEMINI.md", "AGENTS.md"] }` to `~/.gemini/settings.json`.
- The core asks before the agent writes to its own memory. To turn agent memory off instead: `"autoMemoryEnabled": false` in Claude Code's `settings.json`, `"memory": { "enableManagedAutoMemory": false }` in Qwen Code's, and Copilot Memory off in the GitHub Copilot settings.
- Never copy `rules/` into `.claude/rules/`: Claude Code loads every file there at session start, which turns the on-demand modules into always-on tokens.
- The import gets no hooks. In Claude Code, `"attribution": { "commit": "", "pr": "" }` in `settings.json` stops the default commit trailer.
- Update with `git pull` in the clone; uninstall by deleting the line.

## Checking that it loaded

In Claude Code, `/context` shows the core in the session and how many tokens it takes, and `/doctor` suggests trims. In any agent, prompt "Summarize the instructions you loaded"; to check that the whole file arrived, ask about a rule near its end, such as the Commits section. If a specific rule keeps being ignored, the usual cause is file length: prune before rephrasing.
