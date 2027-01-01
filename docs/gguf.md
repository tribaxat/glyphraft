# GGUF export

GlyphRaft writes a BloodTorch model as one GGUF file that llama.cpp runs with its GPT-NeoX graph. A byte-level model keeps typed text exact. A model with BPE merges keeps BloodTorch's token IDs, but no llama.cpp rule splits typed text like BloodTorch, so the caller must pass IDs (see [BPE merges](#bpe-merges)). The writer is Blood and needs neither Python nor llama.cpp. llama.cpp appears only in a [verification](#verification) program.

```powershell
.tools\bin\blood.exe build glyphraft_gguf.main --release -o runs\glyphraft-gguf.exe   # after the session setup in AGENTS.md
runs\glyphraft-gguf.exe model.bt03 model.gguf
```

A tagged Windows build with a SHA-256 file and a notice is described in the [release guide](release.md). In Blood, `glyphraft.save_gguf(checkpoint, out)` does the same, and `glyphraft.gguf_checkpoint(bytes)` returns the bytes.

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

- An existing `OUT` is never replaced, also not one that another process creates during the export.
- No refusal or failed write leaves `OUT` or a temporary file, also not a full disk. The tests check this with a file system that fails after half of the bytes.
- The program writes through Windows calls (`cli/temp_file.blood`). The bytes go to a new temporary file beside `OUT`, named `OUT.<number>.<number>.tmp`.
- The temporary file is opened delete-on-close, so the system removes it when the process ends for any reason, also when it is killed (for example with `Stop-Process`).
- The file is flushed and then hard-linked as `OUT`. The link fails if `OUT` exists.
- A full disk is reported as `disk_full`, for both `ERROR_DISK_FULL` (112) and `ERROR_HANDLE_DISK_FULL` (39) from the write. A write that stores fewer bytes than it was given without an error is reported the same way.
- `cli/write_tests.blood` drives the program's own write with an injected short write and both errors. It checks the whole status line (`{"status":"error","exit":2,"reason":"disk_full"}`), the exit status 2 and that neither `OUT` nor a temporary file remains. A valid control writes, and the test checks its status line and exit status 0.
- The test calls `export_run`, the function `main` uses for the export and its error handling, so it runs the same mapping from error to status line.
- The injection is a private parameter of the write in the `cli` package, not an argument or a variable of the program.
- A real full disk was not tried, because it needs a small volume and an administrator.
- `verify/gguf_cli.ps1` stops the program of a 405 MB export while the temporary file is open and checks that neither `OUT` nor a temporary file remains. Windows lists an open file with length 0, so the script cannot tell the write from the flush.
- The library function `save_gguf` keeps its own write through the standard library, which has no delete-on-close open. A process that is killed while it runs can leave a temporary file.
- The program is Windows only for this reason. `OUT` must be on a volume with hard links (NTFS). On FAT, exFAT or some network shares the link fails and the reason is `file_error`.
- The bytes go to the system in pieces of at most 1 GiB.
- `OUT` appears only complete. The program does not sync its folder.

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
| 2 | `disk_full` | | The standard library reported ENOSPC for the write, or Windows reported error 112 or 39, or a write stored fewer bytes than it was given. Tested with injected faults only, not on a real full disk. |
| 2 | `out_of_memory` | | The operating system reported no memory for a file operation. |
| 2 | `file_error` | | Every other file error: a folder as input, a missing output folder, no permission. |

The keys, the status values and the reasons are a contract for callers in other languages, like the exit statuses. A reason never changes its meaning, and a new reason gets a new name. A damaged checkpoint that merely resembles another kind (an index with one wrong checksum word) is `damaged`. A file is told apart by its first bytes: the tags `BTP1`, `BTA1` and `BTV1`, a `{` for a JSON adapter (best effort: any JSON text counts, its keys are not read), and for an index its first word 1 and BloodTorch's own checks. The tag `BTV1` is reserved here. BloodTorch v0.6.2 writes no paired checkpoint, so only a placeholder file has been refused with it, and the tag follows BloodTorch's format once that exists.

### Memory

A machine without enough memory stops inside the allocator (`arena_out_of_memory`, exit status 101, no status line). The program therefore asks Windows (`GlobalMemoryStatusEx`) for the memory that is available, the larger of the free physical memory and what the commit limit still allows (free memory plus the page file), and refuses with `not_enough_memory` before it reads the file when 6 times the size of the checkpoint is more than that. The line gives the estimate. `GLYPHRAFT_GGUF_MEMORY_BYTES` overrides the figure from the system with a number of bytes the caller can spare. An export that needs more than free memory plus page file is refused. Before this check it stopped in the allocator, or finished slowly by paging on a machine with a large page file, which the check still allows. The variable is the way past a refusal the caller knows to be wrong. The estimate is above the peak of 1.8 GB that a 325 MB BT03 file needed, and above that of a training file, which already holds its moments. If the system does not answer, nothing is checked.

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

BloodTorch splits a text into pieces before it applies merges: an optional ASCII space and a run of letters, digits and underscores, or an optional ASCII space and a run of other characters, or one white space character. llama.cpp accepts only pre-tokenizer rules it knows by name, and none of them splits like this (GPT-2's rule, for example, separates letters from digits, so `abc123` can get other tokens). The owner's instruction of 1 January 2027, recorded in [a comment on GlyphRaft #8](https://github.com/tribaxat/glyphraft/issues/8#issuecomment-8278895274), is to compare first, use a rule only if it gives identical IDs on every generated case, and otherwise export for callers that pass token IDs with a warning about typed text, name no rule in the file and refuse two tokens with the same text. This section follows that instruction. The comparison ran at the pinned llama.cpp revision (see the recorded runs in [BPE merges check](gguf-verification.md#bpe-merges-check)) and the outcome is the second option.

**Result.** On 1 January 2027 no rule matched at llama.cpp `08b5e678f2`, the pinned revision: all 104 rule names of its `src/llama-vocab.cpp` loaded, and each gave other IDs than BloodTorch on at least 3 of 15 generated cases (an earlier run on build 13723 agreed: no match among 69 loaded names). The logits and the greedy continuation match BloodTorch for the same IDs. The closest, such as `gpt-2` and `mpt`, differ on letters next to digits, on underscores and on a mix of them. `poro-chat` and `bloom` agree there and differ on punctuation, emoji and the mix. GPT-2's rule agrees on words, contractions, runs of spaces, tabs, line breaks, non-ASCII letters, the control characters 28 to 31 and empty input. A control case of plain words must match under `gpt-2`, or the comparison fails.

**What the file holds.**

- The tokens: the 256 bytes, `<|endoftext|>` and one token per merge in order, so token 257+i is merge i. Each is the merge's bytes in GPT-2's printable form. The merges array lists each merge as its two parts, in rank order.
- No `tokenizer.ggml.pre` key, so the file names no rule. llama.cpp loads it, prints "missing pre-tokenizer type, using: 'default'" and uses its default rule, which gives other IDs for typed text.
- Two keys for programs that read the file, which llama.cpp ignores: `glyphraft.tokenizer.pre_split` is `bloodtorch` and `glyphraft.tokenizer.typed_text` is false.
- A byte-level model is unchanged: same bytes as before, rule `gpt-2`.

**What a caller does.** Take the IDs from BloodTorch's tokenizer (`Tokenizer.encode` in Blood) and pass them to llama.cpp as tokens, for example as the prompt array of `llama-server`'s `/completion`. Do not pass typed text: it is tokenized by llama.cpp's default rule into other IDs without any error. Typing text directly needs a pre-tokenizer rule in llama.cpp that splits like BloodTorch, which is a proposal to llama.cpp and not part of this export. `glyphraft-gguf` prints a warning for every export with merges.

**Two tokens with the same text.** The export refuses with `DuplicateToken` before any byte is written, since llama.cpp stops the whole program at the second token. BloodTorch itself only refuses the same pair of parts twice, so this is checked here.

**Other differences for typed text.** The comparison also tried a piece that is a token by a route other than its merges take: "abc" as (ab, c), while BloodTorch merges (b, c) first because its rank is lower. Under rule `gpt-2` both gave 97 and 257, so llama.cpp did not take the whole piece as one token, at build 13723 and at `08b5e678f2`. The script only reports this.

## What is lost

- **Training state.** Optimizer moments, the step counter, the random state and batch settings stay in the checkpoint. A training file with an average exports only the average.
- **Typed text with merges.** The IDs of a text differ between BloodTorch and llama.cpp for a model with merges, see [BPE merges](#bpe-merges).
- **Text that is not UTF-8.** BloodTorch takes any bytes. llama.cpp replaces invalid UTF-8 with U+FFFD before tokenizing, which gives other IDs.
- **The text of token 256.** BloodTorch reads `<|endoftext|>` in a text as 13 bytes. llama.cpp may read it as token 256 when it parses special tokens.
- **Precision at run time.** The file is FP32. llama.cpp's default F16 caches for keys and values round them, so its predictions differ slightly from BloodTorch's. The check below uses FP32 caches, and [default caches, flash attention and GPUs](gguf-verification.md#default-caches-flash-attention-and-gpus) measures the rest: on the CPU the logits of the generated model moved by up to 1.25e-2 with llama.cpp's defaults and the greedy continuation stayed the same. [Quantized copies](gguf-verification.md#quantized-copies) are made with llama.cpp, not by GlyphRaft.

## Limits

- The checkpoint, the model and the GGUF bytes are all in memory at once. The file is 4 bytes per parameter plus the token table again and the metadata, which is 6 KB for 2 layers. The generated model below gives 0.5 MB.
- **Memory.** The export peaked at 2,063 MiB for a checkpoint of 404,987,952 bytes (101,246,976 parameters), 5.3 times its size, about 20 bytes per parameter. This is the working set of one run on 31 December 2026 and 1 January 2027, sampled every 20 ms. A checkpoint at the 2.4 GB limit below would need about 13 GB if the ratio holds. It was measured at one size only.
- **Size.** BloodTorch v0.6.2 builds no model above 150,000,000 parameters (`GPT.planning_error`), and the export reads no checkpoint above 2.4 GB (`MAX_CHECKPOINT` in `gguf.blood`). `GPT.planning_error` allows a width of 32 to 4,096, so a 1-layer model with 257 tokens can be about 3,500 wide (over 100 heads) and 3,072 passes at about 113 million parameters. The comparison rows and the tensor test cover 64 heads at most, and wider heads were not compared. The widest row, 2 layers of width 2,048, is not the widest model BloodTorch builds. The model of the 1.28-billion row of [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10), 24 layers of width 2,048, cannot be built, trained or written as a checkpoint with this BloodTorch (`ggufcheck shape` refuses it). [BloodTorch #133](https://github.com/tribaxat/blood-torch/issues/133) lifts the limit. Its vocabulary of 32,768 needs BPE merges, which the export writes without a pre-tokenizer rule (see [BPE merges](#bpe-merges)). [GlyphRaft #19](https://github.com/tribaxat/glyphraft/issues/19) covers the export's memory for such a model, once BloodTorch can build one.
- llama.cpp can run more positions than the stored context, and a file never stores more than 4,096. [Larger and longer models](gguf-verification.md#larger-and-longer-models) has a row that compares positions past the stored context.
- Typed text with BPE merges, writing quantized types, Hugging Face files, adapters and reading GGUF are not supported. [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) tracks the rest of the export.

## Verification

The checks, the tested llama.cpp revision and every recorded result are in [GGUF verification](gguf-verification.md).

- [Commands and coverage](gguf-verification.md#verification) of the tests and `verify/gguf_cli.ps1`.
- [llama.cpp](gguf-verification.md#llamacpp) build and comparison.
- [Larger and longer models](gguf-verification.md#larger-and-longer-models).
- [Default caches, flash attention and GPUs](gguf-verification.md#default-caches-flash-attention-and-gpus).
- [Estimate for F16 caches](gguf-verification.md#estimate-for-f16-caches).
- [BPE merges check](gguf-verification.md#bpe-merges-check).
- [Quantized copies](gguf-verification.md#quantized-copies).
