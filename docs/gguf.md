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

`glyphraft-gguf CHECKPOINT OUT` reads one checkpoint and writes one GGUF file. Messages go to standard error.

| Exit status | Meaning |
| --- | --- |
| 0 | `OUT` was written. With BPE merges the program also prints one line starting `warning:` to standard error. |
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
| `Merges { count }` | The tokenizer of a state built in Blood was imported from another file (`external`, as for GPT-2) and has `count` merges. Its splitting differs from a checkpoint's, and it was not compared. A checkpoint never gives this. |
| `DuplicateToken { first, second }` | Tokens `first` and `second` (BloodTorch's IDs) have the same text, for example "abc" built as (ab, c) and as (a, bc), or a merge that spells `<|endoftext|>`. llama.cpp stops the whole program on such a file. BloodTorch accepts it, because it refuses only a repeated pair of parts. |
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
- **Precision at run time.** The file is FP32. llama.cpp's default F16 caches for keys and values round them, so its predictions differ slightly from BloodTorch's. The check below uses FP32 caches. [GlyphRaft #9](https://github.com/tribaxat/glyphraft/issues/9) measures the defaults and GPUs, and [GlyphRaft #12](https://github.com/tribaxat/glyphraft/issues/12) quantized copies.

## Limits

- The checkpoint, the model and the GGUF bytes are all in memory at once. The file is 4 bytes per parameter plus the token table again and the metadata, which is 6 KB for 2 layers. The generated model below gives 0.5 MB.
- llama.cpp can run more positions than the stored context. Predictions beyond it were not compared. [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10) covers longer contexts and larger models.
- Typed text with BPE merges, quantized types, Hugging Face files, adapters and reading GGUF are not supported. [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) tracks the rest of the export.

## Verification

```powershell
pwsh -NoProfile -File build.ps1    # all tests, no Python
pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check   # needs the llama.cpp build below
```

The tests beside the source read every file with their own GGUF reader. They check the header, sequential aligned offsets, the type and value of every key, the text and type of every token, that each parameter is read once (the token table twice), the shape and values of every tensor with a distinct value in every parameter, the average of the training files BTR1, BTR2 and BTR3, every refusal, and that an existing file is kept and no temporary file stays. For a model with merges they also check the 24 keys without `tokenizer.ggml.pre`, each token and merge text, the token table's 260 rows, the refusal of two tokens with the same text by both numbers with a valid control, an imported tokenizer and that a refused export leaves nothing. One test applies BloodTorch's rotation and llama.cpp's rotation to reordered rows and gets the same attention scores within 1e-4. Without the reordering they differ by more than 0.1.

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

Not checked, each with its own issue: llama.cpp's default F16 caches, flash attention and GPU backends ([#9](https://github.com/tribaxat/glyphraft/issues/9)), larger models, longer contexts and training files in llama.cpp ([#10](https://github.com/tribaxat/glyphraft/issues/10)), Linux, macOS and CI ([#11](https://github.com/tribaxat/glyphraft/issues/11)), and quantized copies ([#12](https://github.com/tribaxat/glyphraft/issues/12)).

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
