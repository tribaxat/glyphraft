# Protocol: the backends check with an F16 estimate (GlyphRaft #9)

**Superseded by the owner's decision.** The owner kept the estimate as information only. The verdict of every F16 row is taken against the declared tolerances (1e-2 on the CPU, 2e-2 on a GPU), and the [README](README.md) re-derives it from the raw files. The text below is the protocol as it was when the runs were made, when the F16 rows were judged against the estimate plus the FP32 tolerance.

**Question.** Do the rows with F16 caches (`f16-caches`, `flash-f16-caches`, `defaults`) of `verify/gguf_backends.ps1` stay within an error bound that is derived from F16 rounding and the model, on the CPU, on Vulkan0 and on CUDA0 of the RTX 3090, with an identical greedy continuation and both wrong copies still failing?

**Order.** The bound was derived, written into `docs/gguf.md#estimate-for-f16-caches` (now in `docs/gguf-verification.md`), wired into the script (`ggufcheck f16bound`) and committed as `01c8f3d96b7b731593c75998de3b5ed9eadda652` (2027-01-01T11:57:23+01:00) before any run here. No comparison with llama.cpp was run between the first line of the derivation and that commit. The first run started after it (the output files and `machine.txt` are later than the commit time). This protocol file itself was written after the runs and is committed with them.

**What the order does not show.** The design of the bound (RMS gains instead of spectral norms) was chosen after its worst-case figure, 716, had been compared with the distances that the wrong copies had already produced (13.8 to 18.8). No value was fitted, but the method choice was informed by those distances. The discarded spectral computation was not kept. The bound is a heuristic estimate with no stated failure probability (see the [GGUF guide](../../docs/gguf-verification.md#estimate-for-f16-caches)).

**Commands.** From a worktree at `01c8f3d`: `verify/gguf_backends.ps1 -LlamaBuild <build>` (CPU), with `-Backend vulkan -Device Vulkan0` and `-Backend cuda -Device CUDA0` for the GPU. The `gpu` lock was held for the GPU runs. The builds are those of the earlier records (same llama.cpp revision and the same `verify/gguf` sources).

**Rules.** The bound is not changed after a result. The tolerances of the rows with FP32 caches stay as declared (1e-3 on the CPU, 1e-2 on a GPU). Rows and wrong copies are not removed. Failed rows are kept. Runs: 2 on the CPU, 3 on each GPU, to see whether the figures move.
