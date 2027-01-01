# Backends check on Metal, Apple M1 (GlyphRaft #9): not run

Result: no measurement. The command in [protocol.md](protocol.md) was started once on 1 January 2027 on the Windows 11 machine that hosts the other records, from `work/gguf-backends-9` at `57901f4` with a clean checkout. It stopped with exit status 1 because `runs/gguf-metal` does not exist: the script looks for `llama_logits` in the build folder before anything runs ([run-1.txt](run-1.txt)). This machine has no Metal device, and the MacBook Air M1 is not reachable from it.

- **What was not done.** No Metal build, no `MTL0` row, no distance, no continuation, no driver or clock reading, no `gpu` lock (no GPU process ran). The raw output has its checkout path removed.
- **What stays.** The Metal row in [the GGUF guide](../../docs/gguf-verification.md#default-caches-flash-attention-and-gpus) remains "Deferred, not run". To fill it, run the command of the protocol on the Mac after a build with `-DGGML_METAL=ON`, and record the chip, macOS version, llama.cpp revision and the output of three runs.
