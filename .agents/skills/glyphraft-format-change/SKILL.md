---
name: glyphraft-format-change
description: Add or change how GlyphRaft reads or writes a model format, such as safetensors, GPT-2 configurations and tokenizers or GGUF, with typed refusals, a complete weight mapping and an independent reader in the tests. Use for new import or export paths, tensors, metadata keys or token rules, including BPE merges in GGUF.
---

# Add or change a format

Follow the [root guide](../../../AGENTS.md) and the guide of the format: [safetensors](../../../docs/safetensors.md), [GPT-2](../../../docs/gpt2.md) or [GGUF](../../../docs/gguf.md). A new format, a changed file layout, a new public name or a downloaded model needs the owner's approval first.

1. **Untrusted bytes.** Check every size, count and offset against a stated limit before allocating or slicing. Finish every check before returning a model or writing a byte. Refuse with a typed error that names the cause, and refuse every unsupported setting instead of ignoring it.
2. **Writing.** Keep the documented contract of each writer for an existing output. The safetensors `save` replaces it durably with `Fs.write_durable`. `save_gguf` never replaces it, also not one that appears during the write, and links a synced temporary file into place. A new writer needs the owner's choice. A reader never sees a partly written file.
3. **Mapping.** Account for every source value. Each weight is read exactly once and a tied table as often as the target needs it. A weight left over or missing is an error. Move rows only where the target computes differently, and move a bias with its rows.
4. **Tests.** Give every parameter a distinct value, such as its index. Zero or repeated values hide a missing reorder, such as a bias left in place while its rows move. Read the output with a reader in the tests that shares no code with the writer. Check the type and value of every key, every token and every tensor with its shape. Test each refusal with one invalid input and a valid control.
5. **Wrong versions.** Break the writer once for each likely fault, such as a row order, a token type, a key name or a skipped size check. Confirm that a test fails each time, then restore the file and compare its hash.
6. **Reference.** Compare the result with the program that defines the format, as in [reference compare](../glyphraft-reference-compare/SKILL.md).
7. **Documentation.** Write what works, the refusals, the layout, what is lost and the limits in the format's guide. Apply [code review](../glyphraft-code-review/SKILL.md) and [documentation](../glyphraft-docs/SKILL.md).
