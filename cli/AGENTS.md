# Command-line guide

Applies to `cli/`. Follow the [root guide](../AGENTS.md). This workspace member builds `glyphraft-gguf`, the only executable of GlyphRaft. It parses arguments, calls `glyphraft.save_gguf` and turns errors into messages and exit statuses.

- Build it from the checkout root after the session setup: `.tools\bin\blood.exe build glyphraft_gguf.main --release -o runs\glyphraft-gguf.exe`.
- The release exe is built from a tag by `verify/release_exe.ps1` and must build to the name `glyphraft-gguf.exe`. Its hash, notice and steps are in the [release guide](../docs/release.md). A new import or dependency of this program also changes the [notice](../THIRD-PARTY-NOTICES.md).
- Keep the conversion in the library. A change here must not change the bytes written.
- The exit statuses 0, 1 and 2 are a contract for callers in other languages, listed in the [GGUF guide](../docs/gguf.md#command-line). Ask the owner before changing them or the arguments.
- Standard output carries exactly one JSON line per run, the [status line](../docs/gguf.md#status-line), and is a contract like the exit statuses. A reason keeps its name and meaning. Add the case to `verify/gguf_cli.ps1`, which fails on a missing or extra line, and to the table in the guide. Keep the message on standard error as it is.
- `verify/gguf_cli.ps1` checks every reason with an invalid input and a valid control, and `verify/gguf.ps1` the exit statuses and the bytes against llama.cpp. `verify/gguf_merges.ps1` checks the merges warning and the refusal of two tokens with the same text. Run them after a change here, as the [verification guide](../verify/AGENTS.md) describes.
