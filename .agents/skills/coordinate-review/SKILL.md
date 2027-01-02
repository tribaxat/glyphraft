---
name: coordinate-review
description: Independently assess a claimed review of an exact pull request revision using the optional coord CLI and repository verification rules.
---

# Review the claimed revision

Require a fresh review session assigned through coordinate-work. Inspect `coord session REPO#NUMBER`, the issue, the exact head, base, applicable guides, test evidence and complete diff. Respect local exclusions. Review without changing files. Reject missing evidence, stale commits, unsafe behavior, hidden skips or weakened checks.

Report progress every five minutes with `coord beat REPO#NUMBER`. If the head or authority changes, stop. Report actionable findings with `coord revise REPO#NUMBER "finding with file and line"`. When every requirement is supported, use `coord approve REPO#NUMBER "evidence summary"`. For unavailable verification or owner decisions use `coord park REPO#NUMBER "reason"`.

The verdict is evidence for the integrator. Only the authorized integrator may merge or close. Keep messages scoped to this project.
