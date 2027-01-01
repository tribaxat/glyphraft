---
name: coordinate-handoff
description: Checkpoint a claimed task during a machine reservation, provider interruption or planned transfer using the optional coord CLI.
---

# Transfer a task safely

Use only in an owner-enabled run. Read the current project's working agreements. Check `coord session REPO#NUMBER` and review the exact worktree status. Do not touch a live training job.

- Commit only reviewed intended changes. Record tests, failures and next action in a short single-line note. Omit credentials, prompts, private inputs and local paths.
- For a clean implementation checkout use `coord handoff REPO#NUMBER "summary"`. The coordinator publishes the authorized checkpoint and records its immutable revision before releasing ownership.
- If a checkpoint is unsafe, dirty or needs owner authority, use `coord park REPO#NUMBER "reason"`. Keep local files. On a lost reply, reconcile status before retrying. Never continue work after release.
- A successor claims a fresh worktree and checks the recorded revision and remaining requirements. Handoffs carry evidence only. They cannot delegate permissions.
