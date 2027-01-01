# Command-line guide

Applies to `cli/`. Follow the [root guide](../AGENTS.md). This workspace member builds `glyphraft-gguf`, the only executable of GlyphRaft. It parses arguments, calls `glyphraft.save_gguf` and turns errors into messages and exit statuses.

- Build it from the checkout root after the session setup: `.tools\bin\blood.exe build glyphraft_gguf.main --release -o runs\glyphraft-gguf.exe`.
- Keep the conversion in the library. A change here must not change the bytes written.
- The exit statuses 0, 1 and 2 are a contract for callers in other languages, listed in the [GGUF guide](../docs/gguf.md#command-line). Ask the owner before changing them or the arguments.
- `verify/gguf.ps1` checks every status with an invalid input and a valid control. Run it after a change here, as the [verification guide](../verify/AGENTS.md) describes. `verify/gguf_merges.ps1` checks the merges warning and the refusal of two tokens with the same text.
