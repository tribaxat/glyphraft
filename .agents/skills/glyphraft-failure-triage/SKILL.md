---
name: glyphraft-failure-triage
description: Find the cause of a failing GlyphRaft build, test or comparison before changing anything, and propose a fix to the owner. Use when a check fails after a change or merge, logits or token IDs differ from a reference program, a moved BloodTorch pin breaks something, or the user asks whether a commit caused a failure.
---

# Find the cause of a failure

Follow the [root guide](../../../AGENTS.md). The failure is evidence. Do not loosen a tolerance, remove or skip a case, or work around it.

1. **Reproduce.** Run the failing command again with `BLOOD_NO_VERDICT_CACHE=1` and save the whole output under `runs/`. Note the system and the revisions of GlyphRaft, BloodTorch and any reference program.
2. **Locate.** Run the same check at the parent of the suspected commit, then bisect between a passing and a failing revision. When the BloodTorch pin moved, run the check at both pins.
3. **Explain.** Trace the failure to the input, the tensor or key and the line that cause it. For a difference from a reference, rule out the reference's settings first, then compare one part at a time. A fault in BloodTorch is fixed there, and the pin moves only after the owner agrees.
4. **Propose.** Show the owner the error, its cause with the evidence and a proposed fix with the test that would have caught it. Wait for approval before changing code that this task did not write.
5. **Fix.** Add the missing test first, and confirm that it fails. Then fix the code and rerun the failed check and the checks of the [verification guide](../../../verify/AGENTS.md) for the changed behavior. Report the commands, their results and what was not tested.
