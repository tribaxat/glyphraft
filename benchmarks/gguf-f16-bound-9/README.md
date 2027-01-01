# The backends check with an F16 estimate for information (GlyphRaft #9)

Protocol: [protocol.md](protocol.md). Estimate, derivation and assumptions: [GGUF guide](../../docs/gguf-verification.md#estimate-for-f16-caches). This is a correctness check: no timing was taken.

## Result

Decision of the owner: the estimate below is **information only**. The F16 rows keep their declared tolerances (1e-2 on the CPU, 2e-2 on a GPU) as the verdict, so they stay recorded failures where they exceed them. No tolerance was widened. GlyphRaft #9 stays open.

**Against the declared tolerances, 2 of 15 rows pass and 13 fail.** The verdicts below were re-derived from the raw run files in this folder. The distances are unchanged and llama.cpp was not run again. The raw files were written by the script version of `01c8f3d`, which judged the F16 rows against the estimate, so their `verdict` lines show a tolerance of 1.380928 or 1.389928 and their `within` answers are not the verdict. The `superseded` lines in them give the answer against the declared tolerance, and the table takes it from there. The script now prints an `estimate` line per F16 row instead. The wrong-copy comparisons in the raw files also ran against that estimate-based tolerance; against the declared tolerances they fail even more easily, so the conclusion holds.

| Backend | Row | Largest distance (256 positions) | Declared tolerance | Verdict | Greedy identical |
| --- | --- | --- | --- | --- | --- |
| CPU | `fp32-caches` | 1.10e-4 | 1e-3 | pass | yes |
| CPU | `f16-caches` | 1.25e-2 | 1e-2 | fail | yes |
| CPU | `flash-fp32-caches` | 1.25e-2 | 1e-3 | fail | yes |
| CPU | `flash-f16-caches` | 1.25e-2 | 1e-2 | fail | yes |
| CPU | `defaults` | 1.25e-2 | 1e-2 | fail | yes |
| Vulkan0 | `fp32-caches` | 3.21e-2 | 1e-2 | fail | yes |
| Vulkan0 | `f16-caches` | 3.21e-2 | 2e-2 | fail | yes |
| Vulkan0 | `flash-fp32-caches` | 3.46e-2 | 1e-2 | fail | yes |
| Vulkan0 | `flash-f16-caches` | 3.46e-2 | 2e-2 | fail | yes |
| Vulkan0 | `defaults` | 3.46e-2 | 2e-2 | fail | yes |
| CUDA0 | `fp32-caches` | 1.80e-2 | 1e-2 | fail | yes |
| CUDA0 | `f16-caches` | 1.27e-1 | 2e-2 | fail | yes |
| CUDA0 | `flash-fp32-caches` | 1.72e-2 | 1e-2 | fail | yes |
| CUDA0 | `flash-f16-caches` | 1.72e-2 | 2e-2 | pass | yes |
| CUDA0 | `defaults` | 1.27e-1 | 2e-2 | fail | yes |

Of the 9 F16 rows, 1 passes (CUDA0 `flash-f16-caches`) and 8 fail. Of the 6 rows with FP32 caches, 1 passes (CPU `fp32-caches`) and 5 fail. Both wrong copies still fail every row of every backend (18.8 and 13.8, against tolerances of at most 2e-2), and the script exits with status 1 on all three backends, as before.

On the CPU `flash-fp32-caches` moves exactly like `f16-caches` (1.25e-2): the flash attention kernel on the CPU has the F16 error even with FP32 caches, which was not investigated. On the GPUs the FP32 rows move 1.7e-2 to 3.5e-2 against 1e-2, the same figures as in the earlier records.

### The estimate, information only

`ggufcheck f16bound` estimates from the model alone an F16 error of **1.380** for 256 positions (`f16_bound all 256 1.379927896815421`), printed at the top of every run. It is a heuristic estimate, not a tolerance, and takes no part in a verdict. It is 11 to 110 times the distances seen: the largest distance of any F16 row (1.27e-1, CUDA0 `f16-caches`) is 9.2% of it. Per length the estimate is 7.39e-3 (1), 1.70e-2 (2), 0.157 (127), 8.61e-2 (128), 0.717 (256), and every per-length distance in the runs is inside its own figure.

Distances of the F16 rows at some lengths (largest of the positions of that length):

| Backend | Row | Length 1 | 2 | 127 | 128 | 256 | All 256 positions |
| --- | --- | --- | --- | --- | --- | --- | --- |
| CPU | `f16-caches`, `flash-f16-caches`, `defaults` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 |
| Vulkan0 | `f16-caches` | 1.0e-3 | 5.3e-4 | 3.4e-3 | 6.2e-3 | 8.2e-3 | 3.21e-2 |
| Vulkan0 | `flash-f16-caches`, `defaults` | 8.2e-4 | 3.1e-4 | 4.0e-3 | 5.1e-3 | 6.5e-3 | 3.46e-2 |
| CUDA0 | `f16-caches`, `defaults` | 1.0e-3 | 3.1e-4 | 1.1e-3 | 6.9e-4 | 9.7e-3 | 1.27e-1 |
| CUDA0 | `flash-f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 6.8e-4 | 1.3e-3 | 1.72e-2 |

## Reading the result

- The estimate was checked against the CPU arithmetic model only ([status](../../docs/gguf-verification.md#estimate-for-f16-caches)). It would not catch a small fault in the F16 path, and it was chosen knowing the wrong copies' distances. It is not a reason to pass a row.
- `defaults` on CUDA0 again resolves flash attention to disabled (`Flash Attention not supported, set to disabled`) and equals `f16-caches`. On Vulkan0 it resolves flash attention to enabled and equals the flash rows. The CPU resolves to the same figures as flash.
- The position of the largest distance and the cause of the GPU figures were not investigated.
- Three runs on each GPU and two on the CPU gave identical figures.

## Not run

Metal on the M1 and Vulkan on the Radeon 780M stay deferred by the owner. The record of Metal is unchanged ([gguf-metal-m1-9](../gguf-metal-m1-9/README.md)). No Linux or macOS run, no other model or context length, no llama.cpp revision other than `08b5e678f21599aaee453a555ee0007fb18d773e`.

## Conditions

- GlyphRaft `01c8f3d96b7b731593c75998de3b5ed9eadda652` (`work/f16-bound-9`), the worktree state while running was not recorded (it was clean at the commit, and this folder was added afterwards). BloodTorch v0.6.2 as pinned. These runs came from the older script of that commit, which printed a line "F16 bound ... plus the FP32 tolerance ... gives the tolerance" at the top; the current script prints an "F16 estimate" line instead.
- llama.cpp `08b5e678f21599aaee453a555ee0007fb18d773e`, Visual Studio 2022 Release. CPU build: `GGML_NATIVE=ON`, `GGML_OPENMP=OFF`, `GGML_CPU_REPACK=ON`, no GPU backend, Ryzen 7 5700X with 4 threads. Vulkan build: `GGML_VULKAN=ON`. CUDA build: `GGML_CUDA=ON`, architecture 86 only, CUDA Toolkit 13.5 with its `bin\x64` on `PATH`. These are the builds of the earlier records, made from the same `verify/gguf` sources (the folders are untouched by this change except for the `f16bound` step in `ggufcheck`, which is a separate program).
- RTX 3090, Windows driver 32.0.16.2114 (NVIDIA 621.14). Clocks, load and power before and after each GPU run: `machine.txt`. The `gpu` lock was held during the GPU runs.
- Raw output: `cpu-run1.txt`, `cpu-run2.txt`, `vulkan-run1.txt` to `vulkan-run3.txt`, `cuda-run1.txt` to `cuda-run3.txt`, with the two `ok: built` lines (they hold the temporary folder with the user name) and the PowerShell error trace at the end (local paths) left out. Exit statuses: `exits.txt`. Every run exited with status 1.
