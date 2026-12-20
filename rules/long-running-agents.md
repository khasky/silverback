---
description: "Unattended runs across many iterations."
trigger: model_decision
---

# Long-running and unattended agent runs

Read this when the agent works unattended across many iterations: a loop, a scheduled routine, a daemon-driven session, or work handed from one session to the next.

- Before launch, four things exist, because nobody is there to add them later:
  - One command that decides "done" from a fresh clone, starts its own services and exits non-zero on any failure (`scripts/check.sh`, for example). See it fail on a broken tree once, or it has proven nothing.
  - Deny rules in the agent's permission settings for what must not happen, since a question has no one to answer it: force pushes, publishing, reading secrets, and edits to the check, the acceptance tests and the settings themselves.
  - Credentials that can do only this job: short-lived, scoped to one repository or test account, no production access. A deny rule matches command text and misses a rephrased command; a key without the permission does not.
  - A protected default branch, so the run ends in a pull request that a person merges.
- One state file carries everything between iterations, with a fixed section skeleton the next iteration can rely on. It lives in the working directory or the run's own folder, not in the agent's persistent memory, which is a core Ask-first write. An iteration that ends without rewriting it produced nothing its successor can use.
- Each iteration starts from an empty context: no decision, dead end, or open question survives except what the state file records. Anything worth not rediscovering goes in the file, including the options already ruled out and why.
- Every entry in the state file names its source: a command this run executed and its result, the user's instruction, or an assumption. A measured fact and a guess written in the same sentence shape look alike to the next iteration, which then builds on both (core Verification: an inherited claim is not evidence).
- Check the exit status, required state fields and observed task outcome together. Treat inconsistent evidence as unresolved and inspect it before advancing.
- A turn that ends in text with no tool call is a report, not completion: current models post progress that way mid-task. Keep the task's parts in a checklist the agent updates; when a turn ends with items open and no blocker named, send a continuation naming those items and asking for the blocker if one exists.
- Cap automatic continuations of one task at 2–3, separate from the failure counter below, so a run that is really stuck ends and gets reviewed.
- A background command or subagent still running means the task is not done: wait for it and hand its output back as the next message.
- The run's prompt names the early stops it forbids, from its first request: a summary that announces the next step without taking it, an offer to carry on unless told otherwise, a list of decisions none of which blocks the work, a report because the turn got long or a milestone landed. Status notes and recommendations go in the same message as the next tool call.
- The stops that stay are the ones where nothing can move without the user, plus the gates on outward and destructive actions (last bullet); leave this block out of runs where a human answers.
- Nobody answers a question in an unattended run. A direction or branch choice asked before the first edit (`rules/workflow.md`, steps 2 and 5) resolves to the run's configured setting or the recommended default, recorded in the state file as an assumption, the way `rules/planning.md` resolves an unanswered optional question. The Ask-first actions of the core stay blocked: the run proposes them in its report instead.
- Snapshot the state file before the iteration and restore it when the iteration fails hard, so a crash cannot leave a half-written baton for the next one to build on.
- Record a timeout as an interrupted attempt. Verify durable effects and reconcile pending operations before resuming. A changed state file alone proves no progress.
- Separate quota exhaustion from agent errors. Bound waits by the remaining budget and deadline. Stop on exhausted credit or a persistent rate limit.
- Bound attempts per item by time, cost and observable progress. Record unresolved failures with evidence before moving to independent work.
- Stop after a fixed number of consecutive failures (5 is a workable default) and cool down before resuming, instead of retrying at full speed against a condition that is not going to change this second.
- The same next action two iterations running is a stall, not an error: change direction, narrow the scope, or ship what exists. Repeated from the When-stuck rule of `rules/workflow.md` because a loop can stall without ever producing an error.
- Record verified progress or a specific blocker each iteration. Never create commits, deploy or change files solely to demonstrate activity.
- Declare the budget before the first iteration in two numbers, per iteration and total, and record actual spend per iteration in the log (the open-ended-task rule in `rules/workflow.md`). Unattended runs bill for every iteration, including the ones that produced nothing.
- Guard what the loop itself reads: the prompt, the state skeleton, ignore rules, gate configuration. Snapshot them, compare after each iteration, restore and log on change. Repeated from core Boundaries because an unattended agent edits its own constraints with nobody in the room to notice.
- Preload the state into the prompt and say that it is preloaded, so the iteration spends no tool call re-reading a file the runner already holds.
- Fail at startup when a required binary, engine, or credential is missing, and never substitute a different one. A silent fallback changes what ran without changing what the log says ran.
- A monitoring run is quiet by default: notify on completion, failure, a material state change, or something the user has to decide, and stay silent while the watched thing is pending, queued, running or healthy. The timer firing is not news, and neither is an iteration that did its work and found nothing.
- Pending, unchanged or inconclusive is not the stopping condition. Stop when the outcome the run was started to establish is established, when the user cancels it, or when the observation window it was scoped to ends — never at a convenient-looking intermediate state.
- A watch whose reason is gone gets torn down, not left running: delete or update the schedule and say that you did, so nobody debugs the silence later.
- Keep per-iteration logs, rotated by both count and size, so a failure from days ago is still readable when someone finally looks (`rules/observability.md`).
- Treat the loop's own outward actions under core Boundaries: an unattended iteration proposes commits, publishes, and outward messages behind the same gates an interactive one does, and an approval given once is not an approval for every later iteration (`rules/llm-agents.md` for tool least privilege and the kill switch).
