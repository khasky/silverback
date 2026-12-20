---
description: "Writing a PR title or description, or packaging a change for review."
trigger: model_decision
---

# Pull request descriptions

Read this when writing a PR title or description, or packaging a change for review.

- Read the target branch's template, contribution guide and title checks. Compare the full branch against the intended base and include only claims supported by that diff.
- One PR carries one logical change. Where the diff holds independent ones, propose the split and the files of each part before opening it, because a reviewer cannot approve, revert or bisect one without the others.
- Name the user-visible outcome and why it matters. Describe relevant scope limits, compatibility, rollout or rollback steps and reviewer decisions. Link confirmed issues only.
- Report the exact checks run and their outcomes. Name skipped or unavailable environments. Include visual evidence for visible changes where appropriate, after removing private content.
- Preserve required checkboxes, disclosure fields and review routing. Leave unverified items unchecked. Keep security-sensitive details in the approved private channel.
- Use the project's title convention (see `rules/commit-messages.md`). Drafting a description does not authorize opening, posting or merging the PR.
