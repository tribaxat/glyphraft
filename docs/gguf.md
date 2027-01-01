# GGUF export

GlyphRaft writes a byte-level BloodTorch model as one GGUF file that llama.cpp runs with its GPT-NeoX graph. The writer is Blood and needs neither Python nor llama.cpp. llama.cpp appears only in a [verification](#verification) program.

```powershell
.tools\bin\blood.exe build glyphraft_gguf.main --release -o runs\glyphraft-gguf.exe   # after the session setup in AGENTS.md
runs\glyphraft-gguf.exe model.bt03 model.gguf
```

In Blood, `glyphraft.save_gguf(checkpoint, out)` does the same, and `glyphraft.gguf_checkpoint(bytes)` returns the bytes.

## What works

- **Models.** BloodTorch models with 257 tokens (the 256 bytes and token 256), rotary positions and no auxiliary memory, of any size BloodTorch trains. BloodTorch v0.6.2 presets have this vocabulary unless a run learns merges.
- **Checkpoints.** The inference files BT01 and BT03 and the training files BTR1, BTR2 and BTR3. BloodTorch writes BT02 only for models with memory or merges, so those are refused. A training file with a moving average exports the average, as BloodTorch's own inference does. BT03 and BTR3 store the context, which becomes `gptneox.context_length`. Older files get 128.
- **Format.** Little-endian GGUF version 3 with FP32 tensors and 32-byte alignment. The file holds 23 metadata keys and 4+12×layers tensors.

## Command line

`glyphraft-gguf CHECKPOINT OUT` reads one checkpoint and writes one GGUF file. Messages go to standard error.

| Exit status | Meaning |
| --- | --- |
| 0 | `OUT` was written. |
| 1 | The model is not supported or the checkpoint is damaged. The message names the cause. |
| 2 | Wrong arguments, `OUT` exists, or a file could not be read or written. |

An existing `OUT` is never replaced, also not one that another process creates during the export. The bytes go to a new temporary file beside `OUT`, named `OUT.<number>.<number>.tmp`, which is synced and then linked as `OUT`. The link fails if `OUT` exists. The temporary file is removed afterwards, but a killed process can leave it behind. `OUT` appears only complete, and the program does not sync its folder.

## Refusals

`GgufError` names the cause. `AbsolutePositions` and `Context` come only from `glyphraft.gguf(state, context)` with a state built in Blood. BloodTorch's checkpoints hold only rotary models with a context it accepts, so a damaged header of that kind gives `Checkpoint`.

| Error | Cause |
| --- | --- |
| `Checkpoint { at }` | The file is not a BloodTorch checkpoint, or is truncated or damaged at byte `at`. |
| `Memory` | The model has auxiliary memory, which llama.cpp has no part for. |
| `AbsolutePositions` | The model uses a learned position table instead of rotary positions. |
| `Merges { count }` | The tokenizer has `count` BPE merges. [GlyphRaft #8](https://github.com/tribaxat/glyphraft/issues/8) covers them. |
| `Context { context }` | The stored context is 0 or above BloodTorch's limit of 4,096. |
| `Unmapped { index }` | Parameter `index` would be left out or written twice, or a state built in Blood has the wrong number of parameters for its shape. A checkpoint never gives this. |

Files go through `std.sys.IoError`, with `IoKind.Exists` for an existing output. A checkpoint larger than BloodTorch's largest training file is refused as a file error, with status 2, before it is read.

## Layout

| BloodTorch | GGUF tensor |
| --- | --- |
| Token table | `token_embd.weight` and `output.weight`. The table is tied, and llama.cpp needs both. |
| Norm before attention, gain and bias | `blk.N.attn_norm.weight`, `.bias` |
| Query, key and value projection | `blk.N.attn_qkv.weight`, `.bias`, with the rows reordered as below |
| Attention output | `blk.N.attn_output.weight`, `.bias` |
| Norm before the MLP | `blk.N.ffn_norm.weight`, `.bias` |
| MLP | `blk.N.ffn_up.weight`, `.bias` and `blk.N.ffn_down.weight`, `.bias` |
| Final norm | `output_norm.weight`, `.bias` |

BloodTorch rotates the channel pairs (2j, 2j+1) of each 32-channel head, and llama.cpp rotates (j, j+16). In the query and key parts of the projection, row j of each head in the file is BloodTorch's row 2j, and row j+16 is row 2j+1. The bias follows its rows, and the value part stays as it is. Attention scores are unchanged, because queries and keys get the same order.

The metadata selects 32-channel heads, rotary positions over the whole head with base 10,000, exact GELU, sequential residuals and BloodTorch's norm epsilon. `tokenizer.ggml.model` is `gpt2` without merges, so every byte of a text is one token. The tokens are in BloodTorch's order and use GPT-2's printable form of each byte. Token 256 is `<|endoftext|>`, a control token that is both the start and the end token, and the file tells llama.cpp to add it at the start.

## What is lost

- **Training state.** Optimizer moments, the step counter, the random state and batch settings stay in the checkpoint. A training file with an average exports only the average.
- **Text that is not UTF-8.** BloodTorch takes any bytes. llama.cpp replaces invalid UTF-8 with U+FFFD before tokenizing, which gives other IDs.
- **The text of token 256.** BloodTorch reads `<|endoftext|>` in a text as 13 bytes. llama.cpp may read it as token 256 when it parses special tokens.
- **Precision at run time.** The file is FP32. llama.cpp's default F16 caches for keys and values round them, so its predictions differ slightly from BloodTorch's. The check below uses FP32 caches. [GlyphRaft #9](https://github.com/tribaxat/glyphraft/issues/9) measures the defaults and GPUs. [Quantized copies](#quantized-copies) are made with llama.cpp, not by GlyphRaft.

## Limits

- The checkpoint, the model and the GGUF bytes are all in memory at once. The file is 4 bytes per parameter plus the token table again and the metadata, which is 6 KB for 2 layers. The generated model below gives 0.5 MB.
- llama.cpp can run more positions than the stored context. Predictions beyond it were not compared. [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10) covers longer contexts and larger models.
- BPE merges, writing quantized types, Hugging Face files, adapters and reading GGUF are not supported. [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) tracks the rest of the export.

## Verification

```powershell
pwsh -NoProfile -File build.ps1    # all tests, no Python
pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check   # needs the llama.cpp build below
```

The tests beside the source read every file with their own GGUF reader. They check the header, sequential aligned offsets, the type and value of every key, the text and type of every token, that each parameter is read once (the token table twice), the shape and values of every tensor with a distinct value in every parameter, the average of the training files BTR1, BTR2 and BTR3, every refusal, and that an existing file is kept and no temporary file stays. One test applies BloodTorch's rotation and llama.cpp's rotation to reordered rows and gets the same attention scores within 1e-4. Without the reordering they differ by more than 0.1.

### llama.cpp

`verify/gguf.ps1` needs a CPU build of llama.cpp and of `verify/gguf/llama_logits.cpp`, which links it and has no other use. It downloads nothing, and `bootstrap.ps1` installs neither llama.cpp nor CMake. Ask the owner before downloading them, as the [verification guide](../verify/AGENTS.md) says. Get the source of [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) at revision `08b5e678f21599aaee453a555ee0007fb18d773e` into `runs\llama.cpp`, then build with CMake 3.14 or later and Visual Studio 2022:

```powershell
cmake -S verify/gguf -B runs\gguf-check -G "Visual Studio 17 2022" -A x64 -DLLAMA_CPP="$PWD\runs\llama.cpp"
cmake --build runs\gguf-check --config Release --target llama_logits llama-tokenize --parallel 8
```

The script trains a model of 2 layers and width 64 for 300 steps on one sentence repeated to 256 tokens, so its predictions depend on the text. It exports the model with the program, then:

1. checks the exit statuses: 2 without arguments, 0 for the export, 2 for an existing output, which stays unchanged, 1 for a damaged and for a memory checkpoint, and 2 for a missing one,
2. checks that `llama-tokenize` turns the sentence into token 256 and one ID per byte,
3. compares llama.cpp's logits with BloodTorch's at the last position of separate runs of 1, 2, 127, 128 and 256 tokens, at every position of one batch of 256 tokens, and the 64 tokens each continues greedily from the first 64,
4. does the same with a copy whose query and key rows are back in BloodTorch's order, and one with `use_parallel_residual` set to true. Both must fail.

The tolerance was set before the first comparison: 1e-3 absolute on every logit, for two FP32 programs that sum in different orders. A NaN or an infinity counts as infinitely far. The continuation must also be identical and hold at least 8 different tokens. llama_logits runs with flash attention off and FP32 caches. The script does not check which llama.cpp revision it was built from.

On 31 December 2026 the check passed on one Windows 11 laptop with GlyphRaft at `eafb153` plus this change, BloodTorch v0.6.2 (`694d7033`), llama.cpp `08b5e678f2`, CMake 4.5.2 and MSVC 14.44:

- **Tokens.** The 71 bytes of a sentence with ASCII and two- and three-byte characters gave token 256 and the 71 byte IDs.
- **Logits.** The largest distance in the runs of 1, 2, 127, 128 and 256 tokens was 9.5e-7, 9.5e-7, 1.9e-6, 9.5e-7 and 4.5e-5. Over all positions of the batch it was 1.1e-4, for logits up to 16.0.
- **Greedy output.** Both continued the sentence with the same 64 tokens.
- **Sensitivity.** Without the reordering the logits moved by up to 18.8, and with parallel residuals by up to 13.8. Both continuations differed from the first token.

Not checked, each with its own issue: llama.cpp's default F16 caches, flash attention and GPU backends ([#9](https://github.com/tribaxat/glyphraft/issues/9)), larger models, longer contexts and training files in llama.cpp ([#10](https://github.com/tribaxat/glyphraft/issues/10)), Linux, macOS and CI ([#11](https://github.com/tribaxat/glyphraft/issues/11)). The [quantized copies](#quantized-copies) were not run against BloodTorch, see there.

## Quantized copies

GlyphRaft writes FP32 only. `llama-quantize` of llama.cpp turns an export into a copy with smaller types, and llama.cpp runs it as it runs the original. `verify/quantized.ps1` measures how far such copies move BloodTorch's predictions. Writing quantized types from GlyphRaft is not planned here.

```powershell
llama-quantize model.gguf model-q8_0.gguf Q8_0
```

### Which types fit which widths

`llama-quantize` quantizes the 2D weights (the token table, `output.weight`, the attention projections and the two MLP matrices) and leaves biases and norms in FP32. Every block type needs each row to be a multiple of its block. A tensor that does not fit gets another type, which `llama-quantize` reports as `falling back to`, and it never stops. BloodTorch's widths are multiples of 32, and a row of `ffn_down` is 4 times the width.

| Type | Block | Fits | Otherwise |
| --- | --- | --- | --- |
| `Q8_0`, `Q5_0`, `Q5_1`, `Q4_0`, `Q4_1` | 32 values | Every BloodTorch width | |
| `Q6_K`, `Q5_K`, `Q4_K`, `Q3_K`, `Q2_K` | 256 values | The rows of `ffn_down` at width 64 and above, every row at width 256 and above | Other tensors fall back to a 32-value type, for example `Q4_K` to `Q5_0` and `Q6_K` to `Q8_0` |

`llama-quantize` also keeps `output.weight` at `Q8_0` or `Q6_K` in the 4- and 5-bit types. So the types of the mixes (`Q4_K_M`, `Q5_K_M`) name the bulk of the tensors only. Only `Q8_0`, `Q6_K`, `Q5_0`, `Q4_0`, `Q4_1` and `Q4_K_M` were run. The other rows follow from llama.cpp's block sizes and were not run. The table of [results](#results-of-quantized-copies) gives the tensors each copy got.

### Measures and thresholds

Declared in `verify/quantized.ps1` before the first comparison with BloodTorch. Each copy runs in llama.cpp (FP32 caches, flash attention off, as in the [check above](#llamacpp)) on the 256 token IDs that the model was trained on. BloodTorch computes the FP32 logits of the same IDs. A copy passes when both hold:

- **Best token.** At least the share `top1` of the 256 positions has the same best token in llama.cpp and in BloodTorch, the lowest ID winning a tie.
- **Largest logit distance.** The largest `|llama.cpp - BloodTorch|` over all positions and logits is at most `relative` times BloodTorch's largest `|logit|`. A NaN or an infinity fails. The relative form lets the same numbers apply to the small and large model.

| Class | Types | `top1` | `relative` |
| --- | --- | --- | --- |
| FP32 export | none | 1.0 | 0.0001 |
| 8 bits | `Q8_0` | 0.99 | 0.02 |
| 5 and 6 bits | `Q6_K`, `Q5_0` | 0.98 | 0.05 |
| 4 bits | `Q4_0`, `Q4_1`, `Q4_K_M` | 0.90 | 0.25 |

The script also reports how many of the first 64 greedy tokens agree, without a threshold, and runs two controls. BloodTorch's own logits must pass the FP32 class and a copy that differs at one logit must fail it, and the `Q4_0` copy must fail the `Q8_0` class. Without the second, thresholds that nothing can fail would pass.

The models are generated and trained briefly on one sentence, as in the [check above](#llamacpp): a **small** one with 2 layers and width 64, and a **large** one with 4 layers and width 256 (3.2 million parameters), both trained until the loss is below 1e-4. A third, untrained model of width 32 is only quantized, to see which types apply. The trained 1B weights that [GlyphRaft #12](https://github.com/tribaxat/glyphraft/issues/12) names for the large comparison do not exist yet ([BloodTorch #139](https://github.com/tribaxat/blood-torch/issues/139)). Quantization error depends on the outliers of trained weights, so the large model here says little about a real 1B model.

```powershell
cmake --build runs\gguf-check --config Release --target llama_logits llama-quantize --parallel 8
pwsh -NoProfile -File verify/quantized.ps1 -LlamaBuild runs\gguf-check
```

### Results of quantized copies

**Comparison with BloodTorch: not run.** The machine of this change had Visual Studio Build Tools and CMake, but not the llama.cpp source at the revision above, and downloading it needs the owner's approval. Nothing below compares with BloodTorch, and the script was run only up to the point where llama.cpp starts: the models, the export, the self-check of the comparison (identical logits pass, one changed logit fails) and the unit tests of the measures. The trained-1B row is blocked by BloodTorch #139.

What ran instead, on 1 January 2027 on one Windows 11 machine, CPU only, is **not** the declared comparison. It used the installed `llama-quantize` and `llama-perplexity` of llama.cpp build 10437 (commit `16d222fc5`, not the pinned revision) on the exports of GlyphRaft at `dbde0b5` plus this change. `llama-perplexity --kl-divergence` compares each quantized copy with the FP32 export in llama.cpp over 8 chunks of 256 bytes of the training sentence (2,048 positions), so it measures the copy against llama.cpp, not against BloodTorch. The FP32 export was within 1e-3 of BloodTorch in the [check above](#llamacpp) on another machine. The thresholds above were written after this run, which is why this run is not counted as the comparison.

| Model | Type | Tensors (count and type) | Same best token | RMS change of probability | Largest KL divergence |
| --- | --- | --- | --- | --- | --- |
| small | `Q8_0` | 10 `Q8_0` | 100% | 0.004% | 5e-5 |
| small | `Q6_K` | 2 `Q6_K`, 8 `Q8_0` | 100% | 0.000% | 2e-6 |
| small | `Q5_0` | 9 `Q5_0`, 1 `Q8_0` | 100% | 0.053% | 5e-3 |
| small | `Q4_0` | 9 `Q4_0`, 1 `Q8_0` | 100% | 0.037% | 8e-3 |
| small | `Q4_1` | 9 `Q4_1`, 1 `Q8_0` | 100% | 0.036% | 8e-3 |
| small | `Q4_K_M` | 1 `Q4_K`, 6 `Q5_0`, 1 `Q6_K`, 2 `Q8_0` | 100% | 0.106% | 2e-2 |
| large | `Q8_0` | 18 `Q8_0` | 100% | 0.109% | 1e-3 |
| large | `Q6_K` | 18 `Q6_K` | 100% | 0.448% | 5e-2 |
| large | `Q5_0` | 17 `Q5_0`, 1 `Q6_K` | 99.90% | 0.720% | 0.25 |
| large | `Q4_0` | 17 `Q4_0`, 1 `Q6_K` | 99.90% | 1.41% | 0.49 |
| large | `Q4_1` | 17 `Q4_1`, 1 `Q6_K` | 100% | 1.03% | 7e-2 |
| large | `Q4_K_M` | 13 `Q4_K`, 5 `Q6_K` | 99.71% | 1.01% | 0.16 |

The small model with width 64 had 7 tensors fall back in `Q4_K_M` (6 to `Q5_0`, 1 to `Q8_0`) and 7 in `Q6_K` (all to `Q8_0`). The large model had none. At width 32, the block-32 types applied to every weight matrix except `output.weight`, which took `Q8_0`, `Q6_K` gave all 6 weight matrices `Q8_0` (5 by fallback) and `Q4_K_M` gave 3 `Q5_0` and 3 `Q8_0` (5 by fallback). Files shrank from 3.54 MB (`Q8_0`) to 1.92 MB (`Q4_0`) for the large model, against 13.2 MB for the FP32 file. Those counts, types and sizes come from the same installed `llama-quantize`.

To finish the criterion, the owner has to allow the llama.cpp source at revision `08b5e678f21599aaee453a555ee0007fb18d773e`. Then build it as above and run `verify/quantized.ps1`, and record its revision, types, commands and output here. Until then the declared thresholds are untested, and a failure of a 4-bit or 5-bit class is possible.
