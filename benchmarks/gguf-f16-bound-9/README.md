# The backends check against a derived F16 bound (GlyphRaft #9)

Protocol: [protocol.md](protocol.md). Bound, derivation and assumptions: [GGUF guide](../../docs/gguf.md#error-bound-for-f16-caches). This is a correctness check: no timing was taken.

## Result

The derived bound for all 256 positions is **1.380** (`f16_bound all 256 1.379927896815421`), from the generated model alone. The tolerance of the F16 rows is that bound plus the FP32 tolerance of the backend: **1.380928** on the CPU, **1.389928** on a GPU. **All three F16 rows pass it on the CPU, Vulkan0 and CUDA0**, with an identical greedy continuation, and **both wrong copies still fail every row of every backend** (18.8 and 13.8 against at most 1.39). The script still exits with status 1 on all three backends, because the rows with FP32 caches keep their declared tolerances and some of them still fail:

| Backend | Rows within their tolerance | Rows outside |
| --- | --- | --- |
| CPU | `fp32-caches` (1.1e-4 of 1e-3), `f16-caches`, `flash-f16-caches`, `defaults` (1.25e-2 of 1.380928) | `flash-fp32-caches` 1.25e-2 of 1e-3 |
| Vulkan0 | `f16-caches` (3.21e-2), `flash-f16-caches` and `defaults` (3.46e-2), all of 1.389928 | `fp32-caches` 3.21e-2 of 1e-2, `flash-fp32-caches` 3.46e-2 of 1e-2 |
| CUDA0 | `f16-caches` and `defaults` (1.27e-1), `flash-f16-caches` (1.72e-2), all of 1.389928 | `fp32-caches` 1.80e-2 of 1e-2, `flash-fp32-caches` 1.72e-2 of 1e-2 |

Count: 10 of the 15 rows are within their tolerance and 5 are outside. Before, 13 of 15 were outside (2 within).

The five rows outside are all rows with **FP32 caches**. Their tolerances are the ones declared before the first run and were not touched. On the CPU `flash-fp32-caches` moves exactly like `f16-caches` (1.25e-2), as before: the flash attention kernel on the CPU has the F16 error even with FP32 caches, which this task did not investigate. On the GPUs the FP32 rows move 1.7e-2 to 3.5e-2 against 1e-2, the same figures as in the earlier records (identical to every printed digit), so the FP32 GPU tolerance of 1e-2 is too small for these devices' own arithmetic; that is a finding, not changed.

Distances (largest over all 256 positions), bound and previously declared tolerance, for the F16 rows:

| Backend | Row | Length 1 | 2 | 127 | 128 | 256 | All 256 positions | New tolerance | Within | Declared before | Within that |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| CPU | `f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1.380928 | yes | 1e-2 | no |
| CPU | `flash-f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1.380928 | yes | 1e-2 | no |
| CPU | `defaults` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1.380928 | yes | 1e-2 | no |
| Vulkan0 | `f16-caches` | 1.0e-3 | 5.3e-4 | 3.4e-3 | 6.2e-3 | 8.2e-3 | 3.21e-2 | 1.389928 | yes | 2e-2 | no |
| Vulkan0 | `flash-f16-caches` | 8.2e-4 | 3.1e-4 | 4.0e-3 | 5.1e-3 | 6.5e-3 | 3.46e-2 | 1.389928 | yes | 2e-2 | no |
| Vulkan0 | `defaults` | 8.2e-4 | 3.1e-4 | 4.0e-3 | 5.1e-3 | 6.5e-3 | 3.46e-2 | 1.389928 | yes | 2e-2 | no |
| CUDA0 | `f16-caches` | 1.0e-3 | 3.1e-4 | 1.1e-3 | 6.9e-4 | 9.7e-3 | 1.27e-1 | 1.389928 | yes | 2e-2 | no |
| CUDA0 | `flash-f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 6.8e-4 | 1.3e-3 | 1.72e-2 | 1.389928 | yes | 2e-2 | yes |
| CUDA0 | `defaults` | 1.0e-3 | 3.1e-4 | 1.1e-3 | 6.9e-4 | 9.7e-3 | 1.27e-1 | 1.389928 | yes | 2e-2 | no |

Per length the bound is 7.39e-3 (1), 1.70e-2 (2), 0.157 (127), 8.61e-2 (128), 0.717 (256), so every per-length distance is also inside its own bound, not only the largest figure. The largest distance of any F16 row (1.27e-1, CUDA0 `f16-caches`) is 9.2% of the bound (9.1% of the GPU tolerance 1.389928).

## Reading the result

- The bound is a heuristic estimate, not a proven bound, and it was checked against the CPU arithmetic model only ([status](../../docs/gguf.md#error-bound-for-f16-caches)). A GPU pass shows that the distances stayed below a wide ceiling, not that the ceiling covers the GPU kernels. The design of the bound was chosen knowing the wrong copies' distances. The uniform tolerance cannot see a fault smaller than about 10% of those distances. Whether it counts as loosening is the owner's decision.
- The bound passes everything because it is loose: a factor of 11 above the worst distance seen, 110 above the CPU figure. It was not fitted to these distances and is not tightened. A bound this wide would not catch a small fault in the F16 path. Its use is to separate F16 rounding, which it covers, from the wrong copies (13.8 and above), which it does not.
- `defaults` on CUDA0 again resolves flash attention to disabled (`Flash Attention not supported, set to disabled`) and equals `f16-caches`. On Vulkan0 it resolves flash attention to enabled and equals the flash rows. The CPU resolves to the same figures as flash.
- The declared 1e-2 and 2e-2 are still printed for the F16 rows as `superseded ...` lines: all F16 rows except CUDA0 `flash-f16-caches` are outside them.
- The position of the largest distance and the cause of the GPU figures were not investigated.
- Three runs on each GPU and two on the CPU gave identical verdicts and identical figures.

## Not run

Metal on the M1 and Vulkan on the Radeon 780M stay deferred by the owner. The record of Metal is unchanged ([gguf-metal-m1-9](../gguf-metal-m1-9/README.md)). No Linux or macOS run, no other model or context length, no llama.cpp revision other than `08b5e678f21599aaee453a555ee0007fb18d773e`.

## Conditions

- GlyphRaft `01c8f3d96b7b731593c75998de3b5ed9eadda652` (`work/f16-bound-9`), the worktree state while running was not recorded (it was clean at the commit, and this folder was added afterwards). BloodTorch v0.6.2 as pinned. The F16 bound is printed at the top of every run.
- llama.cpp `08b5e678f21599aaee453a555ee0007fb18d773e`, Visual Studio 2022 Release. CPU build: `GGML_NATIVE=ON`, `GGML_OPENMP=OFF`, `GGML_CPU_REPACK=ON`, no GPU backend, Ryzen 7 5700X with 4 threads. Vulkan build: `GGML_VULKAN=ON`. CUDA build: `GGML_CUDA=ON`, architecture 86 only, CUDA Toolkit 13.5 with its `bin\x64` on `PATH`. These are the builds of the earlier records, made from the same `verify/gguf` sources (the folders are untouched by this change except for the `f16bound` step in `ggufcheck`, which is a separate program).
- RTX 3090, Windows driver 32.0.16.2114 (NVIDIA 621.14). Clocks, load and power before and after each GPU run: `machine.txt`. The `gpu` lock was held during the GPU runs.
- Raw output: `cpu-run1.txt`, `cpu-run2.txt`, `vulkan-run1.txt` to `vulkan-run3.txt`, `cuda-run1.txt` to `cuda-run3.txt`, with the two `ok: built` lines (they hold the temporary folder with the user name) and the PowerShell error trace at the end (local paths) left out. Exit statuses: `exits.txt`. Every run exited with status 1.
