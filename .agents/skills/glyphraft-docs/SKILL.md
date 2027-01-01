---
name: glyphraft-docs
description: Maintain GlyphRaft documentation with every change. Trace changed behavior to supported settings, limits, commands, examples, tests, evidence and agent guides. Explain when the current documentation remains accurate.
---

# Maintain documentation with the change

1. Read the diff against the agreed base, including new files. Identify affected readers and what they need to do differently. Start from the [root guide](../../../AGENTS.md).
2. Update the governing guide in the same change: [GPT-2 import](../../../docs/gpt2.md), [safetensors files](../../../docs/safetensors.md), [GGUF export](../../../docs/gguf.md), [GGUF verification results](../../../docs/gguf-verification.md) or the [verification guide](../../../verify/AGENTS.md). Update the [README](../../../README.md) when the supported models or the project status change, and the [roadmap](../../../ROADMAP.md) when the order of work changes. Keep dated results as they were measured, or replace them with a new run and its date.
3. Check new directories against the root maintenance rule. Repair parent and child links when moving or removing a page. Use relative links and generated inputs. Verify limits, defaults, errors and prerequisites against the actual code and scripts.
4. For example, accepting one more configuration key calls for a test, a row in the configuration table and a check that unknown keys still fail. Renaming a private function may leave every documented rule intact. In that case explain why no documentation edit is needed.

Report updated paths and the checks that support each claim. Check relative links and anchors from the referring page. Run the relevant documented commands. State any unverified results. Route rule changes to [setup review](../glyphraft-setup-review/SKILL.md) and implementation or test changes to [code review](../glyphraft-code-review/SKILL.md).
