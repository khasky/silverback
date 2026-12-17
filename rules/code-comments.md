---
description: "Writing, reviewing or cleaning up comments."
trigger: model_decision
---

# Comment policy

Read this when the task involves writing, reviewing or cleaning up comments.

- Explain constraints a reader cannot recover from the code. Preserve safety invariants, units, compatibility details, workaround removal conditions and links to authoritative contracts.
- Verify factual claims against the current implementation. Flag conflicting requirements before changing a contract. Preserve required API documentation, examples and language-specific directives.
- Keep the explanation close to the code it governs. Use the file's language and conventions. Prefer a clearer name when a comment only restates an expression, provided renaming is in scope.
- Remove obsolete narration introduced by your own change. Leave unrelated wording, TODOs and attribution intact. Never include secrets, transient measurements or tool identities.
- Distinguish prose from compiler annotations, documentation tests, licensing notices, executable templates and embedded languages. Preserve their behavior.

## Comment cleanup

## Never changed by a comment pass

- Behavior. A pass that changes behavior is a failed pass: public API contracts, signatures, exported names, storage keys, message names, request and response shapes, env var names, timeouts, config values, and test expectations stay stable unless the task explicitly requires a functional change.
- Functional directives, wording included, because a tool matches the text or a reviewer needs it verbatim: `biome-ignore`, `eslint-disable`, `@ts-expect-error`, `@ts-check`, `/// <reference>`, `# noqa`, `# type: ignore`, `# shellcheck disable=`, `//go:` directives, `//nolint`, encoding and modeline headers, SPDX headers, shebangs, `nosemgrep`, test-skip reasons, and any other comment a tool parses.
- TODO and FIXME. Flag one that looks obsolete; do not resolve or delete it as part of a comment pass.
- A comment inside a string that is injected as code (an in-page evaluation body, a generated file's template): its prose may be fixed under these rules, but never a line of its code and never a value the surrounding code interpolates. A comment in a template that emits a generated file needs the generator re-run, so leave it.
- Line width — never reflow to satisfy a character limit; the repo's formatter config governs. If a rewrite leaves a ragged short line inside an already-wrapped block, re-wrap that block's own lines and re-read it afterwards to confirm no word was dropped.

## Proving a pass changed nothing

- Compare against the pre-edit state using the language's parser or tokenizer. Preserve directives, significant whitespace, literal contents and token boundaries. Check embedded languages separately. When tooling cannot distinguish comments reliably, review the diff manually and report the limitation.
- Run the applicable repository checks. Report intermittent failures with evidence and investigate their cause. A later pass alone cannot diagnose a flaky test.
- Beyond a few thousand comment lines, split the work into partitions along the repo's own directory boundaries, with no file in two partitions — that disjointness is what makes parallel editing safe without a worktree per agent. Each agent gets its exact file scope, these rules, "do exactly this and nothing else", and "do not run lint or tests" so parallel runs cannot collide; verification runs centrally once they finish. An agent that notices a second wording pattern reports it and does not act on it.
