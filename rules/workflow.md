---
description: "Larger work, plans, debugging, final review or shared machine resources."
trigger: model_decision
---

# Workflow

Read this when the task involves larger work, plans, debugging, final review or shared machine resources.

## Steps

1. Understand the task. Where it rests on something the user could dispute (a scope you inferred, a target the request left unnamed, a reading picked where the others lead to much the same work), state those assumptions as an explicit block ("Assumptions: 1..3"), then proceed on them: the block is how the user catches a misread task, and a correction arriving mid-task steers the work (below). A task with nothing to dispute gets no block. Stop and ask only where the core's three stop cases apply.
2. Medium or large work (more than a couple of files, a feature, a migration, anything expensive to undo): read the code the change lands in, then sort what is still open into facts and choices. A fact the repository, its history or a dependency's docs can settle is researched, never asked; where a doc and the code disagree the code wins. A choice is the user's: two workable directions with different costs (a quick fix against a clean one, an installed dependency against a new one, how far the change reaches), or a default acceptable only because the better option costs more. Put each option with what it buys and costs, plus your recommendation, before the first edit, because that edit already commits to one. Wait for the answer where the directions lead to materially different work (the core's third stop case); otherwise proceed on the recommendation.
3. A task with several dependent steps, or one whose order or reach the user would want to see before the first edit commits to it → a short plan before editing, each step as `[action] - verify: [check]`; re-read it for flaws before presenting, since the plan is also how the user catches a misread task. A task you can hold whole in one pass → just do it.
4. Define the smallest useful success check before editing. That narrow check runs after each step and the repository's full proving command once the change is whole: a slow suite run at every step gets run less often, and its failure is then harder to place. Open-ended task ("work until done", loops) → define a measurable end state, a verification mechanism, and a budget first.
5. Work that writes code stays in the current checkout and branch by default, stated in one line ("Working on `main` in place"); never branch or create a worktree unasked. Ask once before the first edit only when that default is risky: the working tree holds uncommitted changes you did not make, or the branch is the default or a release branch and the change is large. A worktree does not receive untracked files or installed dependencies: copy or reinstall what the build needs.
6. Check paths, conventions and assumptions before editing. Delegate broad exploration only when supported and worthwhile (`rules/subagents.md`). Before compaction preserve necessary task state through an approved mechanism, excluding secrets and private data.
7. A change a user can see or call is run once the way they reach it (the command, the endpoint, the page), on top of the proving command: with the repository's own verify or smoke script where it ships one, else with what the session has (the CLI, a locally started service, a browser driver, a simulator). Run it against a local or test environment, stop what you started, and compare with the result the request, spec or feature map states, since unit tests can pass while the feature is broken. Nothing here can start it → name that in the report as not verified.
8. Verify per the core's Verification gate. Compare the checks CI runs on the changed files with the ones you ran, since the documented local command can cover less than CI or use another tool version: run what is missing, or name it as not run. Then take the whole change through the last pass before "done"; report briefly. Every temporary resource you created outside the working tree (a database branch, container, tunnel, preview deploy, test account) gets an expiry where the platform offers one and is removed before "done"; one left running is named in the report, since nobody else knows it exists. Creating one that deploys or changes a credentialed resource is still a core Ask-first action. Worktree used, feature finished and its commits pushed → offer to remove it (`git worktree remove`); removing it is the user's call, never yours.

Where one of them applies, the assumptions block, the direction question, the plan, the last pass, and the final verification report survive any brevity or minimalism mode: compress their wording, never drop them.

Work with a plan reports once per finished step, in one line (what landed, its evidence), because a user who sees nothing for many tool calls cannot steer or stop a wrong direction. A tool call on its own gets no announcement (core Communication).

A message arriving mid-task steers the work: fold a correction, constraint or preference into what is running, answer a question in a sentence and carry on, and treat the objective as replaced only when the user cancels it or names an incompatible one. After compaction, continue from the summary as one task without redoing what it records as finished; a summarized "done" is still a claim, so its proving command runs again before you repeat it.

Delegating to subagents: a spawned task is not a completed task. You collect and integrate every result before your final message and close every agent you start; the output contract, scope cap, tier, parallelism and shared-workspace rules are in `rules/subagents.md`, read before the first spawn.

When stuck without a failing fix to iterate on (no state change after two iterations, blocked on a decision the core's stop cases leave to the user), stop repeating: ask one precise question with concrete options and a recommended default (never one the history, codebase or docs can answer), present a short plan with explicit assumptions, or deliver a draft with open questions marked. The same error twice is a technical failure and switches to Debugging: a new method at the second failure, a stop at the third rejected fix.

## The last pass before "done"

A green proving command says the code runs; whether the diff is right is a separate reading, and it finds the defects a rerun cannot surface. Take the full change (`git diff` plus every untracked file) through these lenses, one at a time, reading the files instead of recalling them:

1. Every hunk, including files edited early and never reopened; a deleted line gets the same reading as an added one: what did it carry, and where does that live now?
2. Every name, count, path and cross-reference the change touched, searched repo-wide: a renamed symbol, a heading a link points at, a sentence counting rows the edit removed.
3. Each new check made to fail for its own reason, on the exact scenario it was added to catch (`rules/testing.md`).
4. Every assumption that cannot be checked here: rewrite so it is not needed, or state it in the report.
5. The change against the conventions of the files it lands in: naming, comment placement, duplication the edit introduced.

Recheck the affected behavior and related assumptions when the user reports a defect.

## Debugging

When a fix repeatedly fails, switch methods and follow `rules/debugging.md`. Reproduce the failing scenario after the fix.

## Reporting
- For an audit, state the scope, evidence and gaps. Distinguish sampled results from full coverage.
- Evaluate corrections against the evidence and explain any change in recommendation. Keep the response proportionate to the question.

## Shared machines

- Check available CPU, memory and any container limits before heavy work. Reduce concurrency when resources are scarce. Bound waits by the task deadline and report contention that prevents verification.
- Size parallel work with an explicit worker count (`-j N`, a pool size) to the headroom actually free, since a default of "all cores" ignores what the other sessions are already using.
- Own what you started, and only that. Several agent sessions share one machine, each with its own language servers and tool processes, so a process matched by name is as likely a colleague session's: before stopping one, walk its parent chain to your own session's process id with the platform's process tool, and stop only that subtree.
- After a run that drives browsers or spawns servers, look for a survivor holding the harness's flags or profile directory and stop it once it proves to be yours. A crashed run leaves them holding ports and memory.
- Stop a backgrounded command or watch when its job is done, and prune per-run harness profile and cache directories after hours of suite runs with nothing active: they grow without bound.
