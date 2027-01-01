# GGUF export

GlyphRaft writes a BloodTorch model as one GGUF file that llama.cpp runs with its GPT-NeoX graph. A byte-level model keeps typed text exact. A model with BPE merges keeps BloodTorch's token IDs, but no llama.cpp rule splits typed text like BloodTorch, so the caller must pass IDs (see [BPE merges](#bpe-merges)). The writer is Blood and needs neither Python nor llama.cpp. llama.cpp appears only in a [verification](#verification) program.

```powershell
.tools\bin\blood.exe build glyphraft_gguf.main --release -o runs\glyphraft-gguf.exe   # after the session setup in AGENTS.md
runs\glyphraft-gguf.exe model.bt03 model.gguf
```

In Blood, `glyphraft.save_gguf(checkpoint, out)` does the same, and `glyphraft.gguf_checkpoint(bytes)` returns the bytes.

## What works

- **Models.** BloodTorch models with rotary positions and no auxiliary memory, of any size BloodTorch trains. The vocabulary is the 256 bytes, token 256 and the learned BPE merges, up to 32,511. BloodTorch v0.6.2 presets have no merges unless a run learns them.
- **Checkpoints.** The inference files BT01, BT02 and BT03 and the training files BTR1, BTR2 and BTR3. BloodTorch writes BT02 for models with memory or merges, and memory is refused. A training file with a moving average exports the average, as BloodTorch's own inference does. BT03 and BTR3 store the context, which becomes `gptneox.context_length`. Older files get 128.
- **Format.** Little-endian GGUF version 3 with FP32 tensors and 32-byte alignment. The file holds 23 metadata keys (24 with merges) and 4+12×layers tensors.

## Command line

`glyphraft-gguf CHECKPOINT OUT` reads one checkpoint and writes one GGUF file. Messages for people go to standard error. Standard output gets exactly one line for programs, described under [status line](#status-line). Paths with characters outside ASCII work for both arguments.

| Exit status | Meaning |
| --- | --- |
| 0 | `OUT` was written. With BPE merges the program also prints one line starting `warning:` to standard error. |
| 1 | The model is not supported or the checkpoint is damaged. The message names the cause. |
| 2 | Wrong arguments, `OUT` exists, or a file could not be read or written. |

An existing `OUT` is never replaced, also not one that another process creates during the export. No refusal or failed write leaves `OUT` or a temporary file, also not a full disk, which the tests check with a file system that fails after half of the bytes. The bytes go to a new temporary file beside `OUT`, named `OUT.<number>.<number>.tmp`, which is synced and then linked as `OUT`. The link fails if `OUT` exists. The temporary file is removed afterwards, but a process that is killed (for example with `Stop-Process`) cannot remove it, so a killed run can leave `OUT.<number>.<number>.tmp` behind. No check stops a process during the write, so this is not tested. `OUT` appears only complete, and the program does not sync its folder.

## Status line

Every run prints one line of JSON to standard output and ends with a line feed. It has the keys `status`, `exit`, `reason` and, for some reasons, one or more numbers. `status` follows the exit status: `ok` for 0, `refused` for 1 and `error` for 2. A caller needs no text from standard error.

```json
{"status":"ok","exit":0,"reason":"written","bytes":538048}
{"status":"refused","exit":1,"reason":"adapter"}
{"status":"error","exit":2,"reason":"exists"}
```

| Exit | Reason | Number | Cause |
| ---: | --- | --- | --- |
| 0 | `written` | `bytes`, the size of `OUT`, and `merges`, the number of BPE merges, when there are any | `OUT` was written. With merges the program also prints the `warning:` line. |
| 1 | `damaged` | `at`, the byte | Not a BloodTorch checkpoint, truncated or damaged. |
| 1 | `aux_memory` | | The model has auxiliary memory. |
| 1 | `absolute_positions` | | Learned position table instead of rotary positions. |
| 1 | `imported_tokenizer` | `count`, the merges | The tokenizer of a state built in Blood was imported from another file and has merges. A checkpoint never gives this. |
| 1 | `duplicate_token` | `first`, `second`, the token numbers | Two tokens have the same text, which llama.cpp does not accept. |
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
| `Merges { count }` | The tokenizer of a state built in Blood was imported from another file (`external`, as for GPT-2) and has `count` merges. Its splitting differs from a checkpoint's, and it was not compared. A checkpoint never gives this. |
| `DuplicateToken { first, second }` | Tokens `first` and `second` (BloodTorch's IDs) have the same text, for example "abc" built as (ab, c) and as (a, bc), or a merge that spells `<|endoftext|>`. llama.cpp stops the whole program on such a file. BloodTorch accepts it, because it refuses only a repeated pair of parts. |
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

The metadata selects 32-channel heads, rotary positions over the whole head with base 10,000, exact GELU, sequential residuals and BloodTorch's norm epsilon. `tokenizer.ggml.model` is `gpt2`. Without merges the pre-tokenizer rule is `gpt-2` and every byte of a text is one token. The tokens are in BloodTorch's order and use GPT-2's printable form of each byte. Token 256 is `<|endoftext|>`, a control token that is both the start and the end token, and the file tells llama.cpp to add it at the start. With merges, see below.

## BPE merges

BloodTorch splits a text into pieces before it applies merges: an optional ASCII space and a run of letters, digits and underscores, or an optional ASCII space and a run of other characters, or one white space character. llama.cpp accepts only pre-tokenizer rules it knows by name, and none of them splits like this (GPT-2's rule, for example, separates letters from digits, so `abc123` can get other tokens). The owner's instruction of 1 January 2027, given to the delivery of [GlyphRaft #8](https://github.com/tribaxat/glyphraft/issues/8) and not yet written in that issue, is to compare first, use a rule only if it gives identical IDs on every generated case, and otherwise export for callers that pass token IDs with a warning about typed text, name no rule in the file and refuse two tokens with the same text. This section follows that instruction and awaits its record in the issue.

**Result.** On 1 January 2027 no rule matched on llama.cpp build 13723 only. That is not the pinned revision, 2 of the 71 names were never tried, and the logits were not compared (see [Verification](#verification)). 69 rule names loaded, and each gave other IDs than BloodTorch on at least 3 of 15 generated cases. The closest, such as `gpt-2` and `mpt`, differ on letters next to digits, on underscores and on a mix of them. `poro-chat` and `bloom` agree there and differ on punctuation, emoji and the mix. GPT-2's rule agrees on words, contractions, runs of spaces, tabs, line breaks, non-ASCII letters, the control characters 28 to 31 and empty input. A control case of plain words must match under `gpt-2`, or the comparison fails.

**What the file holds.**

- The tokens: the 256 bytes, `<|endoftext|>` and one token per merge in order, so token 257+i is merge i. Each is the merge's bytes in GPT-2's printable form. The merges array lists each merge as its two parts, in rank order.
- No `tokenizer.ggml.pre` key, so the file names no rule. llama.cpp loads it, prints "missing pre-tokenizer type, using: 'default'" and uses its default rule, which gives other IDs for typed text.
- Two keys for programs that read the file, which llama.cpp ignores: `glyphraft.tokenizer.pre_split` is `bloodtorch` and `glyphraft.tokenizer.typed_text` is false.
- A byte-level model is unchanged: same bytes as before, rule `gpt-2`.

**What a caller does.** Take the IDs from BloodTorch's tokenizer (`Tokenizer.encode` in Blood) and pass them to llama.cpp as tokens, for example as the prompt array of `llama-server`'s `/completion`. Do not pass typed text: it is tokenized by llama.cpp's default rule into other IDs without any error. Typing text directly needs a pre-tokenizer rule in llama.cpp that splits like BloodTorch, which is a proposal to llama.cpp and not part of this export. `glyphraft-gguf` prints a warning for every export with merges.

**Two tokens with the same text.** The export refuses with `DuplicateToken` before any byte is written, since llama.cpp stops the whole program at the second token. BloodTorch itself only refuses the same pair of parts twice, so this is checked here.

**Other differences for typed text.** The comparison also tried a piece that is a token by a route other than its merges take: "abc" as (ab, c), while BloodTorch merges (b, c) first because its rank is lower. Under rule `gpt-2` both gave 97 and 257, so llama.cpp did not take the whole piece as one token at build 13723. The script only reports this.

## What is lost

- **Training state.** Optimizer moments, the step counter, the random state and batch settings stay in the checkpoint. A training file with an average exports only the average.
- **Typed text with merges.** The IDs of a text differ between BloodTorch and llama.cpp for a model with merges, see [BPE merges](#bpe-merges).
- **Text that is not UTF-8.** BloodTorch takes any bytes. llama.cpp replaces invalid UTF-8 with U+FFFD before tokenizing, which gives other IDs.
- **The text of token 256.** BloodTorch reads `<|endoftext|>` in a text as 13 bytes. llama.cpp may read it as token 256 when it parses special tokens.
- **Precision at run time.** The file is FP32. llama.cpp's default F16 caches for keys and values round them, so its predictions differ slightly from BloodTorch's. The check below uses FP32 caches, and [default caches, flash attention and GPUs](#default-caches-flash-attention-and-gpus) measures the rest: on the CPU the logits of the generated model moved by up to 1.25e-2 with llama.cpp's defaults and the greedy continuation stayed the same. [GlyphRaft #12](https://github.com/tribaxat/glyphraft/issues/12) quantized copies.

## Limits

- The checkpoint, the model and the GGUF bytes are all in memory at once. The file is 4 bytes per parameter plus the token table again and the metadata, which is 6 KB for 2 layers. The generated model below gives 0.5 MB.
- **Memory.** The export peaked at 2,063 MiB for a checkpoint of 404,987,952 bytes (101,246,976 parameters), 5.3 times its size, about 20 bytes per parameter. This is the working set of one run on 31 December 2026 and 1 January 2027, sampled every 20 ms. A checkpoint at the 2.4 GB limit below would need about 13 GB if the ratio holds. It was measured at one size only.
- **Size.** BloodTorch v0.6.2 builds no model above 150,000,000 parameters (`GPT.planning_error`), and the export reads no checkpoint above 2.4 GB (`MAX_CHECKPOINT` in `gguf.blood`). `GPT.planning_error` allows a width of 32 to 4,096, so a 1-layer model with 257 tokens can be about 3,500 wide (over 100 heads) and 3,072 passes at about 113 million parameters. The comparison rows and the tensor test cover 64 heads at most, and wider heads were not compared. The widest row, 2 layers of width 2,048, is not the widest model BloodTorch builds. The model of the 1.28-billion row of [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10), 24 layers of width 2,048, cannot be built, trained or written as a checkpoint with this BloodTorch (`ggufcheck shape` refuses it). Its vocabulary of 32,768 needs BPE merges, which the export writes without a pre-tokenizer rule (see [BPE merges](#bpe-merges)). [GlyphRaft #19](https://github.com/tribaxat/glyphraft/issues/19) covers the export's memory for such a model, once BloodTorch can build one.
- llama.cpp can run more positions than the stored context, and a file never stores more than 4,096. [Larger and longer models](#larger-and-longer-models) has a row that compares positions past the stored context.
- Typed text with BPE merges, quantized types, Hugging Face files, adapters and reading GGUF are not supported. [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) tracks the rest of the export.

## Verification

```powershell
pwsh -NoProfile -File build.ps1    # all tests, no Python
pwsh -NoProfile -File verify/gguf_cli.ps1   # status line, reasons and leftovers of the built program, no llama.cpp
pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check   # needs the llama.cpp build below
pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-check   # F16 caches, flash attention and llama.cpp's defaults
```

The tests beside the source read every file with their own GGUF reader. They check the header, sequential aligned offsets, the type and value of every key, the text and type of every token, that each parameter is read once (the token table twice), the shape and values of every tensor with a distinct value in every parameter, the average of the training files BTR1, BTR2 and BTR3, every refusal, the files that are valid but no model (an adapter, an index, a frozen base and a paired stub, each next to a damaged copy), the reason of every file error, a full disk that leaves nothing behind, and that an existing file is kept and no temporary file stays. For a model with merges they also check the 24 keys without `tokenizer.ggml.pre`, each token and merge text, the token table's 260 rows, the refusal of two tokens with the same text by both numbers with a valid control, an imported tokenizer and that a refused export leaves nothing. One test applies BloodTorch's rotation and llama.cpp's rotation to reordered rows and gets the same attention scores within 1e-4. Without the reordering they differ by more than 0.1.

`verify/gguf_cli.ps1` builds the program and starts it in new processes. For every case in the table it reads standard output and the exit code, and fails when the output is not exactly one line, has other keys than the table, or has another status, exit or reason. Each refusal has one invalid input and the valid control that converts, and after each one the output folder must be empty. It covers a damaged file, auxiliary memory, merges (written with their number and the warning, as the valid control), two tokens with the same text, an adapter of both kinds, an index and one with a wrong checksum, a BTP1 file written by the import, the paired stub (next to which the text core still converts), a missing and an existing output, a missing input, a folder as input, a memory budget below and above the estimate, and paths with non-ASCII characters on both arguments. Not covered at this level: a real full disk, which needs a volume of a few megabytes and an administrator, and a real shortage of memory, which stops the program before it can print.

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
- **Piece that is a token.** BloodTorch and llama.cpp both gave 97 and 257 for "abc".
- **Greedy output.** Both continued the sentence with the same 64 tokens.
- **Sensitivity.** Without the reordering the logits moved by up to 18.8, and with parallel residuals by up to 13.8. Both continuations differed from the first token.

Checked apart in [default caches, flash attention and GPUs](#default-caches-flash-attention-and-gpus): llama.cpp's default F16 caches and flash attention on the CPU. Not checked, each with its own issue: GPU backends ([#9](https://github.com/tribaxat/glyphraft/issues/9), blocked or deferred there), larger models, longer contexts and training files in llama.cpp ([#10](https://github.com/tribaxat/glyphraft/issues/10), see below), Linux, macOS and CI ([#11](https://github.com/tribaxat/glyphraft/issues/11)), and quantized copies ([#12](https://github.com/tribaxat/glyphraft/issues/12)).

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

### Default caches, flash attention and GPUs

```powershell
pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-check                       # the CPU, five rows
pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-vulkan -Backend vulkan -Device Vulkan0
pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-cuda -Backend cuda -Device CUDA0
pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-metal -Backend metal -Device MTL0
```

`gguf.ps1` runs llama.cpp with FP32 caches and flash attention off. `verify/gguf_backends.ps1` exports the same generated model and compares it with BloodTorch at the same lengths (1, 2, 127, 128 and the full context of 256, every position of one batch, and 64 tokens of greedy continuation after 64 of prompt) under the settings a user gets without asking for anything. `-Rows` picks rows by name.

| Row | Caches | Flash attention | Tolerance on the CPU | On a GPU |
| --- | --- | --- | --- | --- |
| `fp32-caches` | FP32 | off | 1e-3 | 1e-2 |
| `f16-caches` | F16 | off | 1e-2 | 2e-2 |
| `flash-fp32-caches` | FP32 | on | 1e-3 | 1e-2 |
| `flash-f16-caches` | F16 | on | 1e-2 | 2e-2 |
| `defaults` | llama.cpp's own (F16) | llama.cpp's own (auto) | 1e-2 | 2e-2 |

- **Tolerances.** They were written into the script and committed before the first comparison, and are never loosened. FP32 caches keep the 1e-3 of `gguf.ps1`, because two FP32 programs sum in different orders. F16 caches round every cached key and value with a relative error of up to 2^-11 = 4.9e-4. The model's largest logit is 16.0, and 4.9e-4 of 16 is 7.8e-3, so 7.8e-3 plus 1e-3 for the order, rounded up, gave 1e-2. A GPU gets twice that, because its matrix units may round the FP32 inputs of a product to TF32 or F16, which is the same relative error again, and it has its own `exp` and GELU. A NaN or an infinity counts as infinitely far, and the greedy continuations must be identical and hold at least 8 different tokens.
- **Settings.** `llama_logits` takes the optional arguments `KV`, `FLASH` and `DEVICE`. `defaults` leaves both settings to llama.cpp, which resolves flash attention on its own. The script prints the lines of llama.cpp's log that say what it resolved: `flash_attn`, the size of the KV buffer and, on a GPU, the offloaded layers. A GPU row runs every layer on the named device, and `llama_logits` fails when no device matches.
- **Wrong copies.** Every row runs the copy with the query and key rows in BloodTorch's order and the copy with `use_parallel_residual`. Both must fail the comparison, on every backend.
- **Verdict.** Each row prints whether every logit is within its tolerance and whether the greedy continuation is identical, as two answers, and the script fails when either is no. A file that llama.cpp refuses to run under a setting is a failure of its own kind.
- **Record.** The script prints the llama.cpp revision, the backend, the device, the processor or the video controllers with their drivers, and the build options from `CMakeCache.txt` before the first row. Copy them with the result.
- **Build.** The GPU backends are off in `verify/gguf/CMakeLists.txt` unless the build asks for them with `-DGGML_CUDA=ON`, `-DGGML_VULKAN=ON` or `-DGGML_METAL=ON`. CUDA needs the CUDA Toolkit (`nvcc`), Vulkan needs the Vulkan SDK (headers and `glslc`), and Metal needs macOS.

Result of 1 January 2027 on the CPU, with GlyphRaft at `f94616a` plus this change, BloodTorch v0.6.2 (`694d7033`), llama.cpp `08b5e678f21599aaee453a555ee0007fb18d773e` built with Visual Studio 2022 in Release, `GGML_NATIVE=ON`, `GGML_OPENMP=OFF`, `GGML_CPU_REPACK=ON`, no GPU backend, an AMD Ryzen 7 5700X with 4 threads:

| Row | Length 1 | 2 | 127 | 128 | 256 | All 256 positions | Tolerance | Within | Greedy |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `fp32-caches` | 9.5e-7 | 1.9e-6 | 9.5e-7 | 1.9e-6 | 4.6e-5 | 1.1e-4 | 1e-3 | yes | identical |
| `f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1e-2 | **no** | identical |
| `flash-fp32-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1e-3 | **no** | identical |
| `flash-f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1e-2 | **no** | identical |
| `defaults` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 7.4e-5 | 7.1e-4 | 1.25e-2 | 1e-2 | **no** | identical |

- **What it means.** The export passes with FP32 caches and fails the declared tolerance with F16 caches and with flash attention, by 1.25e-2 against 1e-2 and 1e-3. The failing figure is the largest distance over all 256 positions of one batch, for logits up to 16.0. The separate runs at the last position stay at 1.0e-3 or less at every length. The tolerances stay as declared, so the script exits with status 1 on the CPU, and the numbers are the finding. The F16 bound above was too small by 25%, and the reasoning that flash attention with FP32 caches keeps FP32 precision was wrong. Whether to declare new tolerances from these figures is the owner's decision, see [GlyphRaft #9](https://github.com/tribaxat/glyphraft/issues/9).
- **Flash attention.** On the CPU it moves the logits exactly as F16 caches do, with FP32 caches as well: the distances agree to two significant digits at every length (for example 2.1e-4 at length 2, 2.0992756e-4 against 2.1016598e-4, and they differ from the third digit on), and the all-positions maximum is identical, 1.2523651e-2. The position that holds that maximum was not looked up, and the per-length runs at the last position stay at 1.0e-3 or less, so it lies at an earlier position of the batch. The first position is off by 1.0e-3 in every row but `fp32-caches`, and with one position the attention output is the value vector itself. The cause was not investigated in llama.cpp's source.
- **`defaults`.** llama.cpp resolved flash attention to enabled on this CPU (`Flash Attention enabled` in its log) and kept F16 caches (a KV buffer of 0.12 MiB, half of the 0.25 MiB with FP32). The row gives the same figures as `flash-f16-caches`.
- **Greedy output.** All five rows continued the sentence with the same 64 tokens as BloodTorch. The settings keep the greedy output on this model, whose continuation has large margins between tokens (it was trained to repeat one sentence). The check does not show the same for a model with closer top logits.
- **Sensitivity.** In every row both wrong copies failed. Without the reordering the logits moved by up to 18.8 and the continuation differed from the first token, with parallel residuals by up to 13.8, the same in every row to three digits.
- **Time.** The script records no timing.

GPU backends, status on 1 January 2027:

| Backend | Planned device | Status | What is needed |
| --- | --- | --- | --- |
| CPU | AMD Ryzen 7 5700X | Compared, see above | |
| Vulkan | NVIDIA GeForce RTX 3090 (driver 32.0.16.2114) | Run on 1 January 2027: all five rows fail the GPU tolerances by 1.6 to 3.5 times, greedy output identical, see below | The Radeon 780M (on the laptop) was not run |
| CUDA | NVIDIA GeForce RTX 3090 | Blocked, not run | The CUDA Toolkit with `nvcc`, which this machine lacks, then the build with `-DGGML_CUDA=ON` and `-Device CUDA0` |
| Metal | Apple M1 | Deferred, not run | A Mac, and a build with `-DGGML_METAL=ON`. The owner deferred it behind the other work |

Result of 1 January 2027 on Vulkan0, the RTX 3090 (Windows driver 32.0.16.2114), llama.cpp `08b5e678` built with `-DGGML_VULKAN=ON`, GlyphRaft `57901f4`, three identical runs: the largest distance over all 256 positions was 3.21e-2 for `fp32-caches` and `f16-caches` (tolerances 1e-2 and 2e-2) and 3.46e-2 for the three rows with flash attention (1e-2, 2e-2, 2e-2), so all five rows fail and the script exits with status 1. The distances at each single length stay at 8.2e-3 or less, the greedy continuation is identical in every row, flash attention with FP32 caches was not refused, and both wrong copies failed. The tolerances stay as declared. Record, protocol and raw output: [benchmarks/gguf-vulkan-rtx3090-9](../benchmarks/gguf-vulkan-rtx3090-9/README.md).

The devices are the ones planned. Record the device name that llama.cpp prints when a row first runs. The GPU tolerances above were declared before any GPU run. The script refuses a GPU backend whose build folder was not configured for it and a CPU-only build given `-Backend vulkan`, `cuda` or `metal`, and the device selection of `llama_logits` ran on Vulkan0 only. CUDA and Metal have not run. Each GPU row must also be read for its log lines, because llama.cpp may refuse a combination such as FP32 caches with flash attention on a given device.

### BPE merges check

```powershell
pwsh -NoProfile -File verify/gguf_merges.ps1 -LlamaBuild runs\gguf-check [-LlamaSource runs\llama.cpp]   # needs llama-tokenize and llama_logits
pwsh -NoProfile -File verify/gguf_merges.ps1 -LlamaBuild <folder> -GreedyOnly    # llama-tokenize and llama-server, no logits
```

The script learns 219 merges from 15 generated texts (plain words, letters next to digits, underscores, contractions, runs of spaces, tabs, line breaks, punctuation, non-ASCII letters and numbers, emoji, the control characters 28 to 31, a code-like mix and empty input), writes a model with them and checks:

1. The export gives status 0 and a warning. A checkpoint with "abc" built two ways gives status 1, the message "same text" and no file.
2. For every rule name, a copy of the GGUF file with that `tokenizer.ggml.pre` is tokenized by `llama-tokenize --ids --no-bos --no-parse-special` for each text and compared with BloodTorch's IDs. A name the build does not know fails to load and is reported. A made-up name must fail, so that "unknown" means something. Rule `gpt-2` must match the plain-words control. The script fails if any rule matches every case, because the export should then name that rule. With `-LlamaSource` the names come from `src/llama-vocab.cpp`, otherwise from a list in the script that has 71 names.
3. The file has no rule, and llama.cpp reports a missing pre-tokenizer type when it loads it.
4. With `llama_logits`, the logits for 256 IDs and the greedy continuation of the first 64 match at the tolerance above, as for a byte-level model. The two wrong copies (rows in BloodTorch's order, parallel residuals) must fail. With `-GreedyOnly`, `llama-server` on the CPU continues the first 64 IDs by 64 tokens, which must equal BloodTorch's, and both wrong copies must continue differently. The IDs for this step are a fixed cycle of 48 draws from 12 merge tokens: a text in learned tokens is predicted from the previous token alone, and a wrong rotation did not change the continuation of such a model (tried first, the copy with unordered rows passed).

**Recorded run, 1 January 2027.** GlyphRaft `dbde0b5` plus this change, BloodTorch v0.6.2 (`694d7033`), llama.cpp version 1.2.0-dev, build 13723 (`a08d6ab72`, a prebuilt Windows x64 build found on this machine, not built here), not the revision pinned above (`08b5e678f2`). `-GreedyOnly` on one Windows 11 machine, CPU only.

- **Export.** Status 0 with the warning for 219 merges. The checkpoint with tokens 258 and 260 both "abc" gave status 1 and no file.
- **Rules.** 71 names tried, 2 unknown to the build (`deepseek3-llm`, `jais2`), 69 loaded. Cases with BloodTorch's IDs under each of them, out of 15: 12 for 19 rules (among them `gpt-2`, `mpt`, `phi-2`, `olmo`, `jais`, the `jina` rules, `poro-chat` and `bloom`), 10 for 38, 9 for 6, `default` and 2 others 8, 2 rules 7 (among them `chameleon`), `sarvam-moe` 1. No rule matched every case. `gpt-2` matched the plain-words control.
- **Missing rule.** llama.cpp printed "missing pre-tokenizer type, using: 'default'" for the exported file.
- **Greedy output.** BloodTorch and llama-server continued 64 IDs with the same 64 tokens, 12 of them different. The copy with unordered rows and the copy with parallel residuals continued differently.
- **Not compared.** Logits: `llama_logits` needs CMake and the llama.cpp source, which this machine lacked. `-LlamaSource` was not run. Run the first command above at the pinned revision to fill both gaps.
