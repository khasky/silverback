---
description: "A commit body, a series of commits, a type-prefixed commit style, a security fix, a PR title or a branch name."
trigger: model_decision
---

# Commit message prose

Read this when writing a commit body, a series, a typed subject, a security fix, a PR title or a branch name.

- Follow the target repository's enforced format first, then its contribution guide and recent subjects. Use the core default otherwise. Include a type and scope only when the project uses them.
- Describe the behavior or contract changed. Verify the subject against the exact staged paths. Keep a fix separate from unrelated formatting. Order a series so each commit builds with its predecessors and has a coherent purpose.
- In proposals list the included files under each message, each with its status letter and line counts as the core's Commits section shows; in a series, count only the changes that commit carries. Keep that list outside the actual commit text. A proposed commit grants no permission to commit or push.
- Keep explanations in chat while the subject-only rule applies, including for migrations, reverts and security fixes. When the user has disabled that rule and requests a body, explain motivation, compatibility and necessary operator action. Cite only verified issue IDs and results.
- In public security messages describe the new behavior without disclosing sensitive paths, exploit details or private reports. Keep private evidence in the approved reporting channel.
- Keep branch names short and compatible with repository naming rules. Check the base and destination before publishing. Preserve the core authorship requirements.
