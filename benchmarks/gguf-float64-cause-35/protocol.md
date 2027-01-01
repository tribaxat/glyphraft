# Protocol: the cause of three batch distances, with a float64 reference (GlyphRaft #35)

Written and committed before the first float64 run. Nothing below was chosen after seeing a float64 number. The three distances of [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10) were seen before (they are in [docs/gguf-verification.md](../../docs/gguf-verification.md#larger-and-longer-models)), the float64 values were not.

## Question

For `4x128-context-4096` (worst position 3,718), `4x128-past-stored-1024` (1,927) and `2x2048-64-heads` (931): does the batch distance between BloodTorch and llama.cpp come from BloodTorch's FP32 forward pass, from llama.cpp's, from both as two valid FP32 programs, or from a fault of the export?

## Setup

- GlyphRaft `origin/main` `e0006e0` plus the files of this branch, BloodTorch v0.6.2 (`694d7033`), llama.cpp `08b5e678f2`, CPU build in `runs/llama.cpp-08b5e678/build-cpu`, FP32 caches, flash attention off, 4 threads, one micro-batch. Windows 11, one machine.
- The models are generated and trained exactly as `verify/gguf_large.ps1` does (`ggufcheck shape` with the row's layers, width, stored context, steps and length), so the checkpoints are those of #10 if training is deterministic. The first comparison of each row must reproduce the #10 batch distance and position of BloodTorch against llama.cpp; a difference is recorded, and the analysis uses the values of this run.
- The float64 reference is `ggufcheck float64` (`verify/gguf/float64.blood`). It reads the same BT03 checkpoint as BloodTorch and the IDs file of both programs, converts every weight exactly to f64, and computes all positions of one batch in f64: layer norm, the 32-channel heads with adjacent-pair rotation and base 10,000 computed in f64, causal softmax, exact GELU (`erf`), sequential residuals. Sums run in natural order. It uses `std.f64` functions and shares no code with BloodTorch except reading the checkpoint.
- The llama.cpp side reads the GGUF that `glyphraft-gguf` wrote from the same checkpoint. The export is therefore part of what the llama.cpp side measures.

## Quantities

For each position `t` of a row: `a(t)` = largest `|BloodTorch - f64|` over the vocabulary, `b(t)` = the same for llama.cpp, `c(t)` = `|BloodTorch - llama.cpp|` (the quantity of #10). `t*` is the position of the largest `c`. `L` is the largest `|logit|` of f64 in the row. All are reported at `t*` and at the named position and its neighbours (three on each side), at 16 evenly spaced positions, as the largest value in each eighth of the positions, and as the median, 90th and 99th percentile and maximum over all positions.

## Checks of the reference before it is used

Run on `2x64` (the model of `verify/gguf.ps1`) and `4x128`, both with 256 IDs, and llama.cpp's FP32 output of the same files.

1. **Agrees with BloodTorch.** `max a(t) <= 1e-4` over all positions. This is a tenth of the 1e-3 that two FP32 programs must keep on these models, because each program carries part of the distance. A failure means the reference or BloodTorch has a fault, and no row is interpreted until it is understood.
2. **Own accuracy.** The same computation with every dot product and attention sum run from the last term to the first (`reverse-order`) differs from the natural order by at most 1e-9 at every logit.
3. **Detects wrong copies.** Three deliberately wrong copies of the reference are compared with BloodTorch: `wrong-pairs` (rotation pairs channels `j` and `j+16` instead of neighbours), `wrong-scale` (attention scaled by 1/32 instead of 1/sqrt(32)), and `wrong-gelu` (the tanh approximation instead of `erf`). `wrong-pairs` and `wrong-scale` must give `max a(t) > 1e-3`. `wrong-gelu` is a small defect and is reported with its value, whatever it is; it is not used to claim detection.
4. **llama.cpp on these models.** `max b(t) <= 1e-3` (the tolerance of `gguf.ps1`). It is reported, and not used to pick a side.

## Decision, per row, at `t*`

Let `a`, `b`, `c` and `L` be the values at `t*`.

| Outcome | Condition |
| --- | --- |
| BloodTorch's FP32 forward pass is the larger source (hypothesis 2) | `a >= 4b` and `a >= c/2` |
| llama.cpp's FP32 forward pass is the larger source (hypothesis 1, or an export fault, hypothesis 4, see below) | `b >= 4a` and `b >= c/2` |
| Two valid FP32 programs that sum differently; neither is off (hypothesis 1 for both sides) | neither condition above holds |

The triangle inequality `c <= a + b` is checked at every position and a violation is a fault of the program.

Further quantities, each with the reading fixed in advance:

- **Scale of the activations (hypothesis 3).** The relative distances `a/L` and `b/L` of the trained `2x2048-64-heads` row against the same shape with random weights (`2x2048-random-weights`, the same three numbers). If the relative distances are within a factor of 3 of each other, activation scale alone explains the absolute distance. If the trained row is more than 10 times higher, scale does not explain it, and the cause is something the trained weights do that random weights do not; the record then says what was excluded and does not guess.
- **Growth with position.** The largest `a` and `b` in each eighth of the positions. If both grow with position the same way as `c`, the growth is in the accumulation of both programs. If only one grows, that side carries it.
- **Rotation rounding (hypothesis 5).** Two more f64 computations in which only the rotation table is rounded as the FP32 program does it: `bt-rope` (angle `t / 10000^(j/16)` in f32, cos and sin in f32, as BloodTorch does) and `ggml-rope` (angle of pair `j` is the f32 position multiplied `j` times by `powf(10000, -1/16)` in f32, then `cosf` and `sinf`, as ggml's `ggml_rope_cache_init` does at this revision). Their distance `r` to the exact f64 at `t*` is compared with the distance of the corresponding program (`r(bt-rope)` with `a`, `r(ggml-rope)` with `b`): `r >= a/2` means the rotation table explains at least half of that side's distance, `r <= a/10` means it is a minor part.
- **Layer of the error.** If one side is the larger source, the logits of the prefix after each block (final norm and output head applied after block `k`) of BloodTorch and of f64 are compared at `t*`. llama.cpp's hidden states are not read (that needs a change to `llama_logits` and the decision is taken after the first numbers).
- **Export fault (hypothesis 4).** If llama.cpp is the far side, the next check is whether the GGUF holds exactly the checkpoint's weights (every tensor element, the query and key rows put back in BloodTorch's order, compared bit for bit). It is not run when BloodTorch is the larger source or both are comparable.
- **Wrong copies of the trained row.** For `2x2048-64-heads` the two wrong GGUF copies of `gguf_large.ps1` (`unordered`, `parallel`) are compared with llama.cpp and BloodTorch as in `gguf_large.ps1` with the row's own tolerance 6e-3, and their distance to f64 is reported. Both must fail.

Nothing is changed to get a pass: the tolerances, rows and wrong copies of `gguf_large.ps1` stay as they are, and the script must still exit 1 for exactly the three rows. Any new tolerance is a separate proposal, written after the numbers and labelled as such.

## Not covered

Other machines and operating systems, GPU backends and F16 caches, quantized copies, llama.cpp's hidden states, the 1.28 billion row (it needs BloodTorch #133 and GlyphRaft #19), widths above 2,048 and more than 64 heads. One machine, one llama.cpp revision, one CPU build.
