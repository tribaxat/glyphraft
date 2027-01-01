---
name: coordinate-work
description: Join an owner-enabled multi-session run, claim one ready issue and work in a dedicated checkout with the optional coord CLI.
---

# Claim a task

Use this workflow only in an explicitly authorized coordination window. Follow the active checkout's AGENTS.md and narrower guides. The coordinator grants no new permission. Stop if it is unavailable, your provider is excluded or a claim fails.

1. Run `coord claim REPO#NUMBER --provider codex` with the current repository, real issue number and actual client identity. Claude Code uses `--provider claude` where allowed. Never impersonate a different client. Use only the returned worktree. A review assignment goes to coordinate-review.
2. Run `coord session REPO#NUMBER` to inspect scoped messages and handoff. Recheck current requirements, blockers, applicable tests and ownership. Do not read the private global inbox or a different project's context.
3. Report actual progress with `coord beat REPO#NUMBER` at least every five minutes and before any delivery step. Stop edits on a failed check, lost connection, expiry or drain request. Use coordinate-handoff at a safe boundary. Never stop a different process or claim another resource while waiting.
4. Commit only intended files. Use `coord submit REPO#NUMBER "short summary"` to request the host's verification and delivery path. Long checks need a live supervisor. Report failures and retain incomplete work. Never directly push, merge, publish or close issues as a worker.
