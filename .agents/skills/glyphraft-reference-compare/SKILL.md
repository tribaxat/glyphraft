---
name: glyphraft-reference-compare
description: Compare GlyphRaft's output with an independent program such as llama.cpp, Hugging Face transformers or the Python references, under a tolerance declared before the first run and with copies that must fail. Use for verify/gguf.ps1 and verify/published.ps1, other llama.cpp settings, GPU backends, systems, model sizes or quantized types, and for a comparison on another machine.
---

# Compare with a reference program

Follow the [verification guide](../../../verify/AGENTS.md). A reference is a comparison program only. It stays in `verify/` and shares no code with the package, and a downloaded source and its build stay under `runs/`. Ask the owner before downloading a reference, packages or a model.

1. **Pin.** Use the revision named in the format's guide. Record the reference, its build tools and the package versions with the result. A new revision is a change for the owner to approve.
2. **Tolerance first.** Declare the tolerance and its reason in the check and the guide before the first comparison, for example 1e-3 on every logit for two FP32 programs that sum in different orders. Count NaN and infinity as infinitely far. Never loosen a tolerance to get a pass.
3. **Settings.** Set every reference setting that changes numbers, such as the cache type, flash attention, threads and backend, instead of relying on defaults. llama.cpp's default F16 caches for keys and values round them, which changes its logits on their own. Compare a default setting in its own run, under its own declared tolerance.
4. **Inputs.** Keep the inputs of an existing check, such as the published model of `published.ps1`. A comparison of an export uses a generated model trained briefly on generated text, so that greedy output follows the text instead of repeating one token, and requires a minimum number of distinct tokens. Check token IDs exactly. Compare logits in separate runs at each length the check or the issue names, such as 1, 2, 127, 128 and the full context, and at every position of one batch.
5. **Wrong copies.** A comparison of an export also runs on copies that must fail, such as rows in the wrong order or a wrong flag, as `gguf.ps1` does. A check that passes them proves nothing. Adding cases to an existing check changes it, so say so in the change.
6. **Differences.** When the logits differ, find the first position and the part where they do, and change one setting or one tensor at a time. Follow [failure triage](../glyphraft-failure-triage/SKILL.md).
7. **Record.** Write the date, the system, every revision, the commands and the numbers of the passing run and of the wrong copies in the verification section of the guide. Say only what this system showed, and list what was not checked with its issue.

## Another machine

For another system or a GPU, give the user one prompt per machine. It names the commit, the guides to read first, the reference revision and its build, the command, the tolerance, the expected failures of the wrong copies and where to record the result. It ends with "Don't push, open a pull request or comment on GitHub until I say so" and asks for the commands, their results and what was not tested.
