---
description: "A fix failed twice, the same error keeps returning, or a regression needs locating."
trigger: model_decision
---

# Debug escalation ladder

Read this when a fix has failed twice, the same error keeps returning, a debugging session is going in circles, or a regression needs locating. `rules/workflow.md` carries the short form; this is the full ladder.

- Read the exact error message and the logs before guessing — the answer is usually printed. Quote the decisive line, not the whole dump.
- List plausible causes supported by the evidence and run the cheapest check that distinguishes them. A conclusive reproduction can settle a single cause.
- Trace backward to where the bad value originates, not where it surfaces; diff against the nearest working case (last green commit, the sibling endpoint that works, the passing test).
- For a regression with a known-good revision, consider automated bisection in an authorized isolated checkout with a deterministic reproducer. Protect the user's working tree.
- Before the fix, search history for the symptom (`git log -S<symbol>`, `git log --grep=<error>`): an earlier fix of the same symptom, a reverted one above all, says what was already tried and why it failed.
- Search for an error by its exact text, without your suspected cause appended: "<error> <my theory>" returns the threads where that theory was the answer and hides the ones where it was not.
- Two fixes that failed the same check usually share an assumption. Before a third attempt, write in one sentence what both took for granted (the value is fresh here, this handler runs once, the fault is in this module) and test that sentence directly with a probe or a search. A third fix built on the same untested assumption fails for the same reason as the first two.
- Repeated failures call for a different diagnostic method. Stop when the next step requires authorization, unavailable evidence or a material design decision. Report what each attempt ruled out.
- For unattended work, record the blocker, preserve the remaining budget and continue independent tasks.
- Use available tools instead of asking the user to debug manually; no "environment issue" claims without evidence.
- A fix that can't explain the original symptom is a coincidence, not a fix: state the mechanism ("X returned null because Y") before claiming resolution.
- A failing test is a report about the test as much as about the code: before editing the implementation, check the fixture, the environment it needs and the assumption the assertion encodes (`rules/testing.md`). The probe that settles it prints the real state — the final URL, the computed value, the response headers — rather than asserting what you expect to see.
- An edit to a config file, environment variable, secret or certificate is not yet the value the running process uses: most runtimes read these at startup or on an explicit reload. Before trusting a re-test after such an edit, confirm the process picked it up with a restart, a reload log line, or a probe of the live value.
- Close the loop: re-run the original failing scenario and show it passing (core Verification gate).
