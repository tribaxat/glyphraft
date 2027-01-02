# The cause of three batch distances, with a float64 reference (GlyphRaft #35)

The method is in [protocol.md](protocol.md), committed (`bf4cb4a`) before the first float64 run. It fixes every decision rule, and none of them was changed after a number was seen. This record states what the numbers say under those rules.

## What was run

- **Revision.** The four rows ran at GlyphRaft `ed9dff5` (the reference `verify/gguf/float64.blood`, `verify/gguf/main.blood`, `verify/gguf_float64.ps1`, built after that commit). The calibration rows (2x64, 4x128) were not in that log: they were run afterwards with the same scripts at the branch after `6dfc583` and the merge of `origin/main` (which changes none of the files used), so the reference code is the same. The export check ran with `verify/gguf/tensors.blood` (commit `6dfc583`). The tool was built from that source before the commit and run once; the source did not change between the build and the commit.
- **Machine.** One machine, Windows 11, CPU only, 4 threads, one micro-batch. One llama.cpp revision, `08b5e678f2` (CPU build, FP32 caches, flash attention off). BloodTorch v0.6.2 (`694d7033`). One run of each row: the comparison is deterministic, so no repeat was made.
- **Command.** `pwsh -NoProfile -File verify/gguf_float64.ps1 -LlamaBuild <cpu build> -WorkDir <folder>` for the four rows ([raw.txt](raw.txt)), and with `-Rows 2x64,4x128` for the calibration ([raw-calibration.txt](raw-calibration.txt)). The export check is `ggufcheck tensors CHECKPOINT GGUF` ([raw-export.txt](raw-export.txt)).
- **Raw output.** Local folder names were removed from the first two lines of each log and nothing else was changed. SHA-256: `raw.txt` `60fb34d6ebeedc0029a0945ae7cd887698772d3125c62702fe287b2e6eb13e06`, `raw-calibration.txt` `11416e6d5e9e77890fa4925083106590f69597aff2f8927d5c65ad90f6b20477`, `raw-export.txt` `96e72b6b2809c39a78ecac061e84123508d8bd95e8abca0caf77fff8cc725303`.
- **Reproduction of #10.** All three rows gave the position of [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10) and its distance to three digits (3,718: 3.936e-3 against 3.940e-3; 1,927: 1.245e-3 against 1.250e-3; 931: 3.287e-2 against 3.290e-2). `gguf_large.ps1` was not changed, so its three failing rows, tolerances and wrong copies are as before. It was not rerun for this record (the compare step of each row in `raw.txt` exits 1, 1 and 1 for the three rows and 0 for `2x2048-random-weights`).

## Checks of the reference (calibration)

The calibration rows (2x64, 4x128) of the table were run twice. An earlier run happened before `ed9dff5` (the files of `2x64` and `4x128` in the working folder are stamped 14:48 to 14:51, the commit 14:52) and was not logged, and this record does not know its verdict. The run in [raw-calibration.txt](raw-calibration.txt) is a rerun after the four rows (19:02 against 14:53); its numbers are those of the table. So the calibration was not, as the protocol intended, a logged step before the rows. [raw.txt](raw.txt) ends with `float64 reference checks passed` although no calibration row ran in it.

The reverse-order check (2) reverses only the dense layers and the weighted sum of the values. The q·k dot products, the softmax total and the norm sums stay in natural order. [protocol.md](protocol.md) says every dot product and attention sum; its wording overstates what the code reverses, and it was not edited.

| Check | Result |
| --- | --- |
| 1. BloodTorch within 1e-4 of the reference | 2x64: 6.2e-5. 4x128: 5.9e-5. Passed. |
| 2. Reverse-order sums differ by at most 1e-9 | 2.5e-14 (2x64), 3.7e-14 (4x128), 1.3e-13 (4x128 with 4,096 positions), 4.0e-12 (2x2048 trained), 2.7e-14 (random). Passed. |
| 3. `wrong-pairs` and `wrong-scale` move the logits by more than 1e-3 | 2x64: 18.8 and 15.7. 4x128: 20.8 and 24.5. Detected. `wrong-gelu` (reported, not a check): 8.4e-3 and 1.5e-2. |
| 4. llama.cpp within 1e-3 of the reference | 2x64: 9.2e-5. 4x128: 7.5e-5. Passed. |
| Triangle `c <= a + b` at every position | No violation in any row. |

## Outcome per row, at the position `t*` of the largest BloodTorch to llama.cpp distance

`a` is BloodTorch to float64, `b` llama.cpp to float64, `c` BloodTorch to llama.cpp, `L` the largest logit of the reference in the row.

| Row | t* | a | b | c | L | Rule of the protocol |
| --- | --- | --- | --- | --- | --- | --- |
| `4x128-context-4096` | 3,718 | 2.351e-3 | 1.585e-3 | 3.936e-3 | 19.01 | Neither `a >= 4b` nor `b >= 4a`: two valid FP32 programs that sum differently, neither is off |
| `4x128-past-stored-1024` | 1,927 | 2.426e-4 | 1.002e-3 | 1.245e-3 | 19.01 | `b >= 4a` and `b >= c/2`: llama.cpp's FP32 forward pass is the larger source |
| `2x2048-64-heads` | 931 | 4.562e-2 | 7.818e-2 | 3.287e-2 | 34.16 | Neither: two valid FP32 programs, neither is off |
| `2x2048-random-weights` (control) | 720 | 3.741e-6 | 5.471e-6 | 8.821e-6 | 3.34 | Neither |

In no row is BloodTorch the larger source under the rule. In the third row both sides are farther from the reference (4.6e-2 and 7.8e-2) than from each other (3.3e-2), so their errors point the same way at that position (an inference outside the protocol, supported by the BloodTorch to variant distances below).

## The readings fixed in the protocol

**Rotation rounding (hypothesis 5).** `r` is the distance to the exact float64 of a computation in which only the rotation table is rounded as the FP32 program does it.

| Row | r(bt-rope) | a | r(ggml-rope) | b |
| --- | --- | --- | --- | --- |
| `4x128-context-4096` | 2.367e-3 | 2.351e-3 | 1.583e-3 | 1.585e-3 |
| `4x128-past-stored-1024` | 2.048e-4 | 2.426e-4 | 9.923e-4 | 1.002e-3 |
| `2x2048-64-heads` | 4.817e-2 | 4.562e-2 | 7.624e-2 | 7.818e-2 |
| `2x2048-random-weights` | 1.315e-6 | 3.741e-6 | 3.861e-6 | 5.471e-6 |

In each trained row `r >= a/2` and `r >= b/2`, each `r` compared with its own side (`r(bt-rope)` with `a`, `r(ggml-rope)` with `b`): by the protocol the rotation table explains at least half of each side's distance, and the percentages are descriptive arithmetic beyond the protocol's thresholds: the figures are within 0.7% to 16% of the full distance for BloodTorch's rounding and within 0.1% to 2.5% for ggml's. For the random row `r(bt-rope)` is 0.35 a (between a/10 and a/2) and `r(ggml-rope)` is 0.71 b. The distance of BloodTorch to its own rounded-rotation float64 is 7.6e-5 (4,096 row, largest over all positions) and 2.5e-3 (2x2048 row at 931), against `a` of 2.4e-3 and 4.6e-2: what remains after the rotation table is small next to it. The ggml rounding gives BloodTorch to that variant 3.93e-3 and 3.09e-2, close to `c`. The llama.cpp-side claim rests on the size of `r(ggml-rope)` against `b` and on the distance of BloodTorch to the ggml-rope variant being about `c`, not on a direct distance from llama.cpp to the variant. A statistic for that (`llama_vs_variant`) was written after the numbers were seen and was not run; it is kept as `post-run-extra.patch` in the local work folder and is not committed.

**Scale of the activations (hypothesis 3).** The relative distances of the trained `2x2048-64-heads` are a/L 1.335e-3 and b/L 2.288e-3, and of `2x2048-random-weights` 1.121e-6 and 1.639e-6. The trained row is 1,191 times higher for BloodTorch and 1,396 times higher for llama.cpp, more than the factor 10 that the protocol fixes. **Scale does not explain the distance.** Excluded by the numbers above: the reference itself (reverse-order 4e-12), the export (below), the summation order of the float64 reference itself (the reverse-order variant moves the reference by at most 4e-12, while `a` is 4.6e-2). What the trained weights do that random weights do not is not established here. The one observation is that the rotation table's effect grows from 1.3e-6 to 4.8e-2 (a factor of 3.7e4) with training, against 1.2e4 for `a`; the record does not say why.

**Growth per eighth of the positions.** Largest distance in each eighth (`a`, `b`, `c`, in units of 1e-4):

| Row | a | b | c |
| --- | --- | --- | --- |
| `4x128-context-4096` | 2.5, 4.0, 9.6, 10.7, 15.3, 10.5, 16.9, 23.5 | 2.8, 5.3, 7.6, 14.9, 18.1, 18.8, 24.6, 24.3 | 4.0, 6.8, 10.4, 12.5, 29.1, 22.9, 25.7, 39.4 |
| `4x128-past-stored-1024` | 0.6, 2.5, 2.5, 4.0, 8.9, 9.6, 6.5, 10.7 | 0.7, 2.8, 3.5, 5.3, 7.6, 6.6, 10.4, 14.9 | 1.2, 4.0, 4.5, 6.8, 10.4, 7.7, 10.3, 12.5 |
| `2x2048-64-heads` | 10, 19, 31, 42, 27, 29, 39, 456 | 9, 41, 62, 22, 82, 21, 34, 782 | 3.4, 60, 93, 20, 68, 49, 57, 329 |
| `2x2048-random-weights` | 0.05 to 0.07 | 0.03 to 0.07 | 0.05 to 0.09 |

In the two 4x128 rows `a`, `b` and `c` all grow with the position about tenfold over the eighths (a 9 times, b 9 times and c 10 times in the first row, a 18 times, b 20 times and c 10 times in the second), so the growth is in the accumulation of both programs and neither side carries it alone. In the 2x2048 row `c` per eighth is 3.4e-4, 6.0e-3, 9.3e-3, 2.0e-3, 6.8e-3, 4.9e-3, 5.7e-3 and 3.3e-2, and `b` reaches 8.2e-3 in the fifth. Three of eight eighths exceed the row's 6e-3. The maximum is at one position (931), with p99 of `a` 2.3e-3 and its maximum 4.6e-2.

**Layer of the error** (computed for every row, an extra beyond the protocol, which asks for it only when one side is the larger source). The logits after each block (final norm and head applied), BloodTorch against float64, at `t*`: `4x128-context-4096` 4.3e-4, 6.4e-4, 8.8e-4, 2.35e-3 (the last block adds most); `4x128-past-stored-1024` 6.2e-5, 9.2e-5, 1.2e-4, 2.4e-4; `2x2048-64-heads` 1.8e-3 after block 1 and 4.56e-2 after block 2 (the second block); random weights 3.6e-6 and 3.7e-6. llama.cpp's hidden states were not read.

**Wrong copies of the trained row.** The `unordered` copy is 33.85 from the reference (largest over positions, at 724) and the `parallel` copy 25.79 (at 40). Both fail the tolerance 6e-3 as they must. The control `2x2048-random-weights` passes (8.8e-6).

## Export check (hypothesis 4)

For `4x128-past-stored-1024` the rule names llama.cpp, so the check the protocol prescribes ran. It was also run on the other five files, an extra beyond the protocol: does the GGUF hold exactly the checkpoint's weights? `ggufcheck tensors` ([tensors.blood](../../verify/gguf/tensors.blood)) reads the checkpoint, takes the layout from BloodTorch's `GPT`, and compares every element of every tensor bit for bit with the parameter it must come from, with the query and key rows put back in BloodTorch's order. It shares no code with `gguf.blood`. No comparison of a real GGUF file against a checkpoint existed (the tests read generated models with their own reader), so this is new code. It was committed after its first run, not before (the build and the run came first), and it was run on the six files of the runs.

| File | Tensors | Elements compared | Different |
| --- | --- | --- | --- |
| 2x64 | 28 | 132,992 | 0 |
| 4x128 (same weights as the 4,096 and 1,024 rows) | 52 | 859,136 | 0 |
| `4x128-context-4096` | 52 | 859,136 | 0 |
| `4x128-past-stored-1024` | 52 | 859,136 | 0 |
| `2x2048-64-heads` | 28 | 101,773,312 | 0 |
| `2x2048-random-weights` | 28 | 101,773,312 | 0 |

Control: the `unordered` wrong copy of `2x2048-64-heads` gives 15,736,320 differing elements in the four query-key-value tensors and exit 1. The control exercises only the query and key reorder path (3,840 of 6,144 bias rows and 7,864,320 of 12,582,912 weight elements differ per tensor); no control flips a bit in another tensor. **The export is exact: no tensor of the export is the cause of any of the distances.** The metadata (head count, rotary dimension, base 10,000, epsilon) was not compared by this check. It is covered by the comparison of the small models, the wrong copies and the random-weights row.

## Reading

- `4x128-past-stored-1024`: llama.cpp is the larger source, 1.0e-3 of 1.25e-3. By descriptive arithmetic beyond the protocol's thresholds, almost all of it (9.9e-4) is what ggml's FP32 rotation table alone gives (`ggml-rope`, the angle of pair `j` as `j` multiplications of `powf(10000,-1/16)` in FP32). The export is exact.
- `4x128-context-4096`: no side is off. Each side's distance (2.35e-3 and 1.59e-3) is, by descriptive arithmetic beyond the protocol's thresholds, equal to what its FP32 rotation table gives alone (2.37e-3 and 1.58e-3).
- `2x2048-64-heads`: no side is off under the rule, and both are far from the reference (4.6e-2, 7.8e-2), each within 6% and 3% (descriptive arithmetic) of what its rotation table gives (4.8e-2, 7.6e-2). Its maximum is at one position (931) of 1,024, and 3 of 8 eighths exceed the row's 6e-3. Scale does not explain why the trained row is 1,000 times worse than the random one.

These are numbers from one machine, one llama.cpp revision and a CPU build. They say nothing about GPU backends, F16 caches, other revisions, quantized copies, widths above 2,048 or more than 64 heads.

## Not done

- llama.cpp's hidden states were not read, so the layer of llama.cpp's error is unknown.
- Whether the rotation table is also the cause of the growth with the position in the two 4x128 rows was not tested beyond the `r` figures above.
- A second run on another machine or llama.cpp revision.

## Proposal, not part of any check (labelled as such)

A tolerance that grows with the position, or a comparison of the two FP32 programs only within a fixed number of positions, could be discussed once the owner has read the above. It is not implemented, and no tolerance in `gguf_large.ps1` changed. Whether BloodTorch should compute its rotation table differently is BloodTorch's decision and is not proposed here.
