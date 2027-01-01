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

`glyphraft-gguf CHECKPOINT OUT` reads one checkpoint and writes one GGUF file. Messages for people go to standard error. Standard output gets exactly one line for programs, described under [status line](#status-line). Paths with characters outside ASCII work for both arguments.

| Exit status | Meaning |
| --- | --- |
| 0 | `OUT` was written. |
| 1 | The model is not supported or the checkpoint is damaged. The message names the cause. |
| 2 | Wrong arguments, `OUT` exists, or a file could not be read or written. |

An existing `OUT` is never replaced, also not one that another process creates during the export. No refusal or failed write leaves `OUT` or a temporary file, also not a full disk, which the tests check with a file system that fails after half of the bytes. The bytes go to a new temporary file beside `OUT`, named `OUT.<number>.<number>.tmp`, which is synced and then linked as `OUT`. The link fails if `OUT` exists. The temporary file is removed afterwards, but a process that is killed (for example with `Stop-Process`) cannot remove it, so a killed run can leave `OUT.<number>.<number>.tmp` behind. No check stops a process during the write, so this is not tested. `OUT` appears only complete, and the program does not sync its folder.

## Status line

Every run prints one line of JSON to standard output and ends with a line feed. It has the keys `status`, `exit`, `reason` and, for some reasons, one more number. `status` follows the exit status: `ok` for 0, `refused` for 1 and `error` for 2. A caller needs no text from standard error.

```json
{"status":"ok","exit":0,"reason":"written","bytes":538048}
{"status":"refused","exit":1,"reason":"adapter"}
{"status":"error","exit":2,"reason":"exists"}
```

| Exit | Reason | Number | Cause |
| ---: | --- | --- | --- |
| 0 | `written` | `bytes`, the size of `OUT` | `OUT` was written. |
| 1 | `damaged` | `at`, the byte | Not a BloodTorch checkpoint, truncated or damaged. |
| 1 | `aux_memory` | | The model has auxiliary memory. |
| 1 | `absolute_positions` | | Learned position table instead of rotary positions. |
| 1 | `merges` | `count` | The tokenizer has BPE merges. |
| 1 | `context` | `context` | The stored context is 0 or above 4,096. |
| 1 | `unmapped` | `index` | A parameter has no tensor. |
| 1 | `adapter` | | The file is an adapter: a translation readout (`BTA1`) or a rank-four adapter in JSON text. |
| 1 | `document_index` | | The file is a BloodTorch external document index that passes its own checks. |
| 1 | `imported_base` | | The file is a frozen imported base (`BTP1`), which has absolute positions and a GPT-2 vocabulary. |
| 1 | `visual_parts_missing` | | The file is a paired text and visual checkpoint (tag `BTV1`). Only its text core could be exported, and that is a separate file. |
| 1 | `not_enough_memory` | `bytes`, the estimate | See [memory](#memory). |
| 2 | `usage` | | Wrong number of arguments, or a memory budget that is not a number. |
| 2 | `exists` | | `OUT` exists. |
| 2 | `missing_input` | | `CHECKPOINT` does not exist. |
| 2 | `disk_full` | | The standard library reported ENOSPC for the write. A real full disk was not tried, so it may arrive as `file_error`. |
| 2 | `out_of_memory` | | The operating system reported no memory for a file operation. |
| 2 | `file_error` | | Every other file error: a folder as input, a missing output folder, no permission. |

The keys, the status values and the reasons are a contract for callers in other languages, like the exit statuses. A reason never changes its meaning, and a new reason gets a new name. A damaged checkpoint that merely resembles another kind (an index with one wrong checksum word) is `damaged`. A file is told apart by its first bytes: the tags `BTP1`, `BTA1` and `BTV1`, a `{` for a JSON adapter (best effort: any JSON text counts, its keys are not read), and for an index its first word 1 and BloodTorch's own checks. The tag `BTV1` is reserved here. BloodTorch v0.6.2 writes no paired checkpoint, so only a placeholder file has been refused with it, and the tag follows BloodTorch's format once that exists.

### Memory

A machine without enough memory stops inside the allocator (`arena_out_of_memory`, exit status 101, no status line), because Blood has no way to ask how much memory is free. The caller can set `GLYPHRAFT_GGUF_MEMORY_BYTES` to a number of bytes it can spare. The program then refuses with `not_enough_memory` before it reads the file when 6 times the size of the checkpoint is more than that number, and the line gives the estimate. The estimate is above the peak of 1.8 GB that a 325 MB BT03 file needed, and above that of a training file, which already holds its moments. Without the variable nothing is checked and the behavior is as before.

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
| `Adapter`, `DocumentIndex`, `ImportedBase`, `PairedWeights` | The file is a valid BloodTorch file of another kind, which is no model to export. They give the [reasons](#status-line) of the same names, and used to be reported as `Checkpoint`. The four variants are new: a Blood caller with an exhaustive `match` on `GgufError` must handle them. |

Files go through `std.sys.IoError`, with `IoKind.Exists` for an existing output. `glyphraft.io_reason(kind, input_gone)` turns one into the reason of the [status line](#status-line), where a full disk is `IoKind.Other` with the code `ENOSPC`. A checkpoint larger than BloodTorch's largest training file is refused as a file error, with status 2, before it is read.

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
- **Precision at run time.** The file is FP32. llama.cpp's default F16 caches for keys and values round them, so its predictions differ slightly from BloodTorch's. The check below uses FP32 caches. [GlyphRaft #9](https://github.com/tribaxat/glyphraft/issues/9) measures the defaults and GPUs, and [GlyphRaft #12](https://github.com/tribaxat/glyphraft/issues/12) quantized copies.

## Limits

- The checkpoint, the model and the GGUF bytes are all in memory at once. The file is 4 bytes per parameter plus the token table again and the metadata, which is 6 KB for 2 layers. The generated model below gives 0.5 MB.
- **Memory.** The export peaked at 2,063 MiB for a checkpoint of 404,987,952 bytes (101,246,976 parameters), 5.3 times its size, about 20 bytes per parameter. This is the working set of one run on 31 December 2026 and 1 January 2027, sampled every 20 ms. A checkpoint at the 2.4 GB limit below would need about 13 GB if the ratio holds. It was measured at one size only.
- **Size.** BloodTorch v0.6.2 builds no model above 150,000,000 parameters (`GPT.planning_error`), and the export reads no checkpoint above 2.4 GB (`MAX_CHECKPOINT` in `gguf.blood`). `GPT.planning_error` allows a width of 32 to 4,096, so a 1-layer model with 257 tokens can be about 3,500 wide (over 100 heads) and 3,072 passes at about 113 million parameters. The comparison rows and the tensor test cover 64 heads at most, and wider heads were not compared. The widest row, 2 layers of width 2,048, is not the widest model BloodTorch builds. The model of the 1.28-billion row of [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10), 24 layers of width 2,048, cannot be built, trained or written as a checkpoint with this BloodTorch (`ggufcheck shape` refuses it). Its vocabulary of 32,768 also needs the BPE merges that the export refuses. [GlyphRaft #19](https://github.com/tribaxat/glyphraft/issues/19) covers the export's memory for such a model, once BloodTorch can build one.
- llama.cpp can run more positions than the stored context, and a file never stores more than 4,096. [Larger and longer models](#larger-and-longer-models) has a row that compares positions past the stored context.
- BPE merges, quantized types, Hugging Face files, adapters and reading GGUF are not supported. [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) tracks the rest of the export.

## Verification

```powershell
pwsh -NoProfile -File build.ps1    # all tests, no Python
pwsh -NoProfile -File verify/gguf_cli.ps1   # status line, reasons and leftovers of the built program, no llama.cpp
pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check   # needs the llama.cpp build below
```

The tests beside the source read every file with their own GGUF reader. They check the header, sequential aligned offsets, the type and value of every key, the text and type of every token, that each parameter is read once (the token table twice), the shape and values of every tensor with a distinct value in every parameter, the average of the training files BTR1, BTR2 and BTR3, every refusal, the files that are valid but no model (an adapter, an index, a frozen base and a paired stub, each next to a damaged copy), the reason of every file error, a full disk that leaves nothing behind, and that an existing file is kept and no temporary file stays. One test applies BloodTorch's rotation and llama.cpp's rotation to reordered rows and gets the same attention scores within 1e-4. Without the reordering they differ by more than 0.1.

`verify/gguf_cli.ps1` builds the program and starts it in new processes. For every case in the table it reads standard output and the exit code, and fails when the output is not exactly one line, has other keys than the table, or has another status, exit or reason. Each refusal has one invalid input and the valid control that converts, and after each one the output folder must be empty. It covers a damaged file, auxiliary memory, merges, an adapter of both kinds, an index and one with a wrong checksum, a BTP1 file written by the import, the paired stub (next to which the text core still converts), a missing and an existing output, a missing input, a folder as input, a memory budget below and above the estimate, and paths with non-ASCII characters on both arguments. Not covered at this level: a real full disk, which needs a volume of a few megabytes and an administrator, and a real shortage of memory, which stops the program before it can print.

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

Not checked, each with its own issue: llama.cpp's default F16 caches, flash attention and GPU backends ([#9](https://github.com/tribaxat/glyphraft/issues/9)), larger models, longer contexts and training files in llama.cpp ([#10](https://github.com/tribaxat/glyphraft/issues/10), see below), Linux, macOS and CI ([#11](https://github.com/tribaxat/glyphraft/issues/11)), and quantized copies ([#12](https://github.com/tribaxat/glyphraft/issues/12)).

### Larger and longer models

```powershell
pwsh -NoProfile -File verify/gguf_large.ps1 -LlamaBuild runs\gguf-check   # needs the llama.cpp build above
pwsh -NoProfile -File verify/gguf_large.ps1 -ExportOnly                   # no llama.cpp: generates, exports and measures
pwsh -NoProfile -File verify/gguf_large.ps1 -ExportOnly -Rows 4x128,average
```

`verify/gguf_large.ps1` uses the same `llama_logits` and `ggufcheck` programs, the same lengths (1, 2, 127, 128 and the full length of separate runs, every position of one batch, and 64 tokens of greedy continuation after 64 of prompt) and the same FP32, flash-attention-off settings as `gguf.ps1`. Each model is trained on the sentence of the first check, repeated, and its continuation must hold at least 8 different tokens. `gguf.ps1` is unchanged.

| Row | Shape | Heads | Stored context | IDs compared | Steps | Tolerance | Wrong copies |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `4x128` | 4 layers, width 128 | 4 | 256 | 256 | 300 | 1e-3 | both |
| `6x192` | 6 layers, width 192 | 6 | 256 | 256 | 300 | 1e-3 | both |
| `2x512-16-heads` | 2 layers, width 512 | 16 | 256 | 256 | 100 | 1e-3 | both |
| `4x128-context-1024` | 4 layers, width 128 | 4 | 1,024 | 1,024 | 300 | 1e-3 | none |
| `4x128-context-4096` | 4 layers, width 128 | 4 | 4,096 | 4,096 | 300 | 1e-3 | none |
| `4x128-past-stored-1024` | 4 layers, width 128 | 4 | 1,024 | 2,048 | 300 | 1e-3 | none |
| `2x2048-64-heads` | 2 layers, width 2,048 | 64 | 1,024 | 1,024 | 80 | 6e-3 | both |
| `average` | 2 layers, width 64, the file BTR2 | 2 | 128 | 128 | 300 | 1e-3 | the final weights |

- **Tolerances.** They were declared in the script before any comparison with llama.cpp. 1e-3 is the tolerance of `gguf.ps1`. A distance between two FP32 programs that sum in different orders grows with the square root of the length of a sum. Width 64 has sums of up to 256 terms (the MLP) and width 2,048 has 2,048 and 8,192, 32 times as many, so the tolerance for width 2,048 is 1e-3 times the square root of 32, 5.7e-3, rounded up to 6e-3. A NaN or an infinity counts as infinitely far, and the greedy continuations must be identical. Never loosen them. A row that fails stays a failure of the export or of the reasoning, and is recorded as it is.
- **Past the stored context.** The row with 2,048 IDs and a stored context of 1,024 runs llama.cpp with 2,048 positions. The file has no rope scaling key, so llama.cpp rotates every position the way BloodTorch does, and the row expects the same tolerance. If llama.cpp refuses or differs there, that is the finding to record.
- **Wrong copies.** Rows of up to 256 IDs also run the copy with the query and key rows in BloodTorch's order and the copy with `use_parallel_residual`. Both must fail, as in `gguf.ps1`. Rows of 1,024 IDs and more skip them, because what they show does not depend on the length. The `2x2048-64-heads` row runs them, so that 64 heads are checked for the same sensitivity.
- **Training file.** `ggufcheck average` trains the 2x64 model for 300 steps while keeping a moving average (2% of the weights per step) and writes the BTR2 file `average.btr2` with the final weights and the average, which differ by up to 0.054 per weight and 1.39 per logit. The export must give llama.cpp the average's predictions. `ggufcheck compare` reads the file as BloodTorch's own inference does, with the average. The same GGUF compared against the final weights `final.bt03` must fail.
- **Export.** For every row the script prints the sizes, the peak working set and peak commit of `glyphraft-gguf`, sampled every 20 ms, and the seconds. A run of a few milliseconds is not sampled well. The seconds are not a result: record a time only from a quiet machine.
- **1.28 billion parameters.** Not checked, see [Limits](#limits).

Status on 1 January 2027, with GlyphRaft at `dbde0b5` plus this change, BloodTorch v0.6.2 (`694d7033`), Windows 11:

- **Not compared with llama.cpp.** The machine that wrote the script had no llama.cpp build, and downloading and building one needs the owner's approval. No row has been compared, and no distance, continuation or wrong-copy result exists yet. The script, its tolerances and its rows were written and run without llama.cpp, so the first run may find faults in the script itself.
- **BloodTorch side.** `ggufcheck compare`, run by hand with llama.cpp's output files replaced by zeros (no committed command, so not reproducible from the script), ran each model, which checks generation, every length up to 4,096 and 2,048 past a stored 1,024, and that BloodTorch's greedy continuation holds at least 8 different tokens. A model of width 2,048 trained for 20 steps had 3 and was replaced by one trained for 80 steps.
- **Open before closing the issue.** The average row's final-weights counterexample needs at least 8 different tokens in the continuation of the final weights, or `compare` exits 2 instead of 1. That count is not confirmed and must be read in the first real run. The first run also needs the owner's approval to build the pinned llama.cpp.
- **Export only.** `gguf_large.ps1 -ExportOnly` generated and exported every row with exit status 0. The export of the widest row peaked at 2,063 MiB, see [Limits](#limits).
- **Tests.** `every head of wider models is reordered in the same way` checks the tensors of 16 and 64 heads, and `unsupported models and damaged checkpoints are refused by cause` checks the contexts 4,096 and 4,097.
