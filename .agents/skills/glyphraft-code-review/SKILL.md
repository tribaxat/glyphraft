---
name: glyphraft-code-review
description: Independently review GlyphRaft implementation, build and test changes for correctness, untrusted input and evidence. Use for Blood modules, PowerShell builds, reference programs and verification scripts.
---

# Review code and tests

Start with the requested behavior, the [root guide](../../../AGENTS.md), relevant local guides and the actual changes against the agreed base. Include new files and compare tests with their previous versions. Review independently before relying on the implementation summary.

1. Trace a real file through reading, validation, conversion and output. Check counts, offsets, shapes and allocation limits, the order of checks and which error is returned. Nothing may be returned or written before every check has passed. Compare with the documented rules for [GPT-2](../../../docs/gpt2.md), [safetensors](../../../docs/safetensors.md) and [GGUF](../../../docs/gguf.md).
2. Choose a counterexample. For example, a missing transpose of a square weight matrix keeps every shape valid and changes only the predictions. Shape checks alone miss it, so look for a comparison of logits with the reference.
3. Use the [verification guide](../../../verify/AGENTS.md). Verify that the tests exercise the changed path and would fail for the counterexample. Check discovery, exit codes, actual counts and fresh results on the reviewed tree.
4. Check exact results where required, such as token IDs, exported bytes and the round trip. For logits, require the documented tolerance. Check that reference programs still share no code with the package. Trace performance claims to measurements, including noise and failures.

Return findings in severity order with file and line, failing input, impact and supporting evidence. Report checks run or missing. Keep the review read-only and leave fixes and reruns to the implementer. Use [setup review](../glyphraft-setup-review/SKILL.md) for policy changes and [documentation](../glyphraft-docs/SKILL.md) on every change.
