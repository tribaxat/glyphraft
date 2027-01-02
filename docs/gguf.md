# GGUF export

GlyphRaft writes a BloodTorch model as one GGUF file that llama.cpp runs with its GPT-NeoX graph. A byte-level model keeps typed text exact when the text is UTF-8 and llama.cpp does not parse special tokens in it (see [what is lost](#what-is-lost)). A model with BPE merges keeps BloodTorch's token IDs, but no llama.cpp rule splits typed text like BloodTorch, so the caller must pass IDs (see [BPE merges](#bpe-merges)). The writer is Blood and needs neither Python nor llama.cpp. llama.cpp appears only in a [verification](#verification) program.

```powershell
.tools\bin\blood.exe build glyphraft_gguf.main --release -o runs\glyphraft-gguf.exe   # after the session setup in AGENTS.md
runs\glyphraft-gguf.exe model.bt03 model.gguf
```

A tagged Windows build with a SHA-256 file and a notice is described in the [release guide](release.md). In Blood, `glyphraft.save_gguf(checkpoint, out, request)` writes the same file, `glyphraft.export_gguf(checkpoint, request)` and `glyphraft.gguf_checkpoint(bytes, request)` return the bytes, and `glyphraft.gguf(state, context, request)` does so for a state in memory. Each takes the request described under [consent](#consent) and refuses a base-only export that the request does not accept. A host that wants to know the outcome before anything is written calls `glyphraft.compatibility(bytes, request)`, described under [compatibility manifest](#compatibility-manifest). It never fails and names every predictor component that survives or is lost. The request carries explicit consent to a base-only export and the inventory of companions (an external index, a separate adapter) the host knows are associated with the checkpoint. Without consent, a checkpoint that could otherwise be exported and has BPE merges or a declared companion reports `Unsupported` with reason `needs_consent`. Any other cause is named first, such as `duplicate_token` or `aux_memory`.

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

An existing `OUT` is never replaced, also not one that another process creates during the export. No refusal or failed write leaves `OUT` or a temporary file, also not a full disk, which the tests check with a file system that fails after half of the bytes. The program writes through Windows calls (`cli/temp_file.blood`): the bytes go to a new temporary file beside `OUT`, named `OUT.<number>.<number>.tmp`, opened delete-on-close, so the system removes it when the process ends for any reason, also when it is killed (for example with `Stop-Process`). The file is flushed and then hard-linked as `OUT`, and the link fails if `OUT` exists. A full disk is reported as `disk_full`, for both `ERROR_DISK_FULL` (112) and `ERROR_HANDLE_DISK_FULL` (39) from the write, and so is a write that stores fewer bytes than it was given without an error. `cli/write_tests.blood` drives the program's own write with an injected short write and both errors and checks the whole status line (`{"status":"error","exit":2,"reason":"disk_full"}`), the exit status 2 and that neither `OUT` nor a temporary file remains, with a valid control that writes and is checked for its status line and exit status 0. The test calls `export_run`, the function `main` uses for the export and its error handling, so it runs the same mapping from error to status line. The injection is a private parameter of the write in the `cli` package, not an argument or a variable of the program. A real full disk was not tried, because it needs a small volume and an administrator. `verify/gguf_cli.ps1` stops the program of a 405 MB export while the temporary file is open and checks that neither `OUT` nor a temporary file remains. Windows lists an open file with length 0, so the script cannot tell the write from the flush. The library function `save_gguf` keeps its own write through the standard library, which has no delete-on-close open, so a process that is killed while it runs can leave a temporary file. The program is Windows only for this reason, and `OUT` must be on a volume with hard links (NTFS): on FAT, exFAT or some network shares the link fails and the reason is `file_error`. The bytes go to the system in pieces of at most 1 GiB. `OUT` appears only complete, and the program does not sync its folder.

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
| 1 | `aux_memory` | | The model has auxiliary memory. The checkpoint is complete: a truncated one is `damaged`, also when its header names the memory. |
| 1 | `absolute_positions` | | Learned position table instead of rotary positions. |
| 1 | `imported_tokenizer` | `count`, the merges | The tokenizer of a state built in Blood was imported from another file and has merges. A checkpoint never gives this. |
| 1 | `duplicate_token` | `first`, `second`, the token numbers | Two tokens have the same text, which llama.cpp does not accept. |
| 1 | `context` | `context` | The stored context is 0 or above 4,096. |
| 1 | `unmapped` | `index` | A parameter has no tensor. |
| 1 | `adapter` | | The file is an adapter: a translation readout (`BTA1` with at least one payload byte) or a rank-four adapter in JSON text (a valid object with `rank` 4 and the `model_type` `bloodtorch-adapter`, or with `rank` 4 as its only key). Other JSON text, including an unrecognized `model_type` and any object with `architectures`, is `damaged`. |
| 1 | `document_index` | | The file is a BloodTorch external document index that passes its own checks. |
| 1 | `imported_base` | | The file is a frozen imported base (`BTP1`), which has absolute positions and a GPT-2 vocabulary. |
| 1 | `visual_parts_missing` | | The file is a paired text and visual checkpoint (tag `BTV1`). Only its text core could be exported, and that is a separate file. |
| 1 | `needs_consent` | | The export would be base only and the caller did not accept that, see [consent](#consent). The program accepts it itself, so it never prints this. |
| 1 | `not_enough_memory` | `bytes`, the estimate | See [memory](#memory). |
| 2 | `usage` | | Wrong number of arguments, or a memory budget that is not a number. |
| 2 | `exists` | | `OUT` exists. |
| 2 | `missing_input` | | `CHECKPOINT` does not exist. |
| 2 | `disk_full` | | The standard library reported ENOSPC for the write, or Windows reported error 112 or 39, or a write stored fewer bytes than it was given. Tested with injected faults only, not on a real full disk. |
| 2 | `out_of_memory` | | The operating system reported no memory for a file operation. |
| 2 | `file_error` | | Every other file error: a folder as input, a missing output folder, no permission. |

The keys, the status values and the reasons are a contract for callers in other languages, like the exit statuses. A reason never changes its meaning, and a new reason gets a new name. A damaged checkpoint that merely resembles another kind (an index with one wrong checksum word) is `damaged`. A file is told apart by the tags `BTP1`, `BTA1` and `BTV1` in its first bytes, for a JSON adapter by its metadata, and for an index by its first word 1 and BloodTorch's own checks. `BTA1` requires at least one byte of payload past the tag: a file that is only the four tag bytes is not a confirmed adapter and inspects as `damaged`. The tag `BTV1` is reserved here. BloodTorch v0.6.2 writes no paired checkpoint, so only a placeholder file has been refused with it, and the tag follows BloodTorch's format once that exists.

JSON text is an adapter only when it starts with `{`, is at most 64 MiB, parses completely as one object of at most 16 levels, has exactly one top-level `rank` that is the number 4, and gives evidence of its identity:

- **Named.** Exactly one top-level `model_type` with a supported adapter identity, currently only `"bloodtorch-adapter"`, case sensitive. Other keys are then data and are not checked, except the two below.
- **Rank only.** Without a `model_type`, `rank` must be the only key. `verify/gguf_cli.ps1` fixes `{"rank":4}` as an adapter. Any further key, as in `{"name":"a","rank":4}`, is content that nothing identifies, and the file is `damaged`.
- **Never with an architecture.** A top-level `architectures` or `architecture` names a model. `{"architectures":["UnknownForCausalLM"],"rank":4}` is `damaged`, and so is the same key next to a supported `model_type`.

Malformed or unrelated JSON, such as `{"model_type":"unknown"}` with or without a `rank` or `{"model_type":"unrecognized-arch","rank":4}`, is `damaged`: a new identity is data, not a silent `separate_adapter`. The rule was written without BloodTorch's adapter writer at hand and tested on generated text only, not on a file BloodTorch wrote. An adapter file with other keys and no supported `model_type` is therefore refused as `damaged`, not as `adapter`.

### Memory

A machine without enough memory stops inside the allocator (`arena_out_of_memory`, exit status 101, no status line). The program therefore asks Windows (`GlobalMemoryStatusEx`) for the memory that is available, the larger of the free physical memory and what the commit limit still allows (free memory plus the page file), and refuses with `not_enough_memory` before it reads the file when 6 times the size of the checkpoint is more than that. The line gives the estimate. `GLYPHRAFT_GGUF_MEMORY_BYTES` overrides the figure from the system with a number of bytes the caller can spare. An export that needs more than free memory plus page file is refused. Before this check it stopped in the allocator, or finished slowly by paging on a machine with a large page file, which the check still allows. The variable is the way past a refusal the caller knows to be wrong. The estimate is above the peak of 1.8 GB that a 325 MB BT03 file needed, and above that of a training file, which already holds its moments. If the system does not answer, nothing is checked.

## Refusals

`GgufError` names the cause. `AbsolutePositions` and `Context` come only from `glyphraft.gguf(state, context, request)` with a state built in Blood. BloodTorch's checkpoints hold only rotary models with a context it accepts, so a damaged header of that kind gives `Checkpoint`.

| Error | Cause |
| --- | --- |
| `Checkpoint { at }` | The file is not a BloodTorch checkpoint, or is truncated or damaged at byte `at`. |
| `Memory` | The model has auxiliary memory, which llama.cpp has no part for. A truncated checkpoint of such a model gives `Checkpoint`. |
| `AbsolutePositions` | The model uses a learned position table instead of rotary positions. |
| `Merges { count }` | The tokenizer of a state built in Blood was imported from another file (`external`, as for GPT-2) and has `count` merges. Its splitting differs from a checkpoint's, and it was not compared. A checkpoint never gives this. |
| `DuplicateToken { first, second }` | Tokens `first` and `second` (BloodTorch's IDs) have the same text, for example "abc" built as (ab, c) and as (a, bc), or a merge that spells `<|endoftext|>`. llama.cpp stops the whole program on such a file. BloodTorch accepts it, because it refuses only a repeated pair of parts. |
| `Context { context }` | The stored context is 0 or above BloodTorch's limit of 4,096. |
| `Unmapped { index }` | Parameter `index` would be left out or written twice, or a state built in Blood has the wrong number of parameters for its shape. A checkpoint never gives this. |
| `Adapter`, `DocumentIndex`, `ImportedBase`, `PairedWeights` | The file is recognized as a BloodTorch file of another kind, which is no model to export. They give the [reasons](#status-line) of the same names, and used to be reported as `Checkpoint`. The four variants are new: a Blood caller with an exhaustive `match` on `GgufError` must handle them. |
| `NeedsConsent` | The model has BPE merges or the request declares a companion, and the request does not set `accept_base_only`. Every other cause is named first. This variant is new too, see [consent](#consent). |

Files go through `std.sys.IoError`, with `IoKind.Exists` for an existing output. `glyphraft.io_reason(kind, input_gone)` turns one into the reason of the [status line](#status-line), where a full disk is `IoKind.Other` with the code `ENOSPC`. A checkpoint larger than BloodTorch's largest training file is refused as a file error, with status 2, before it is read.

## Compatibility manifest

`glyphraft.compatibility(bytes, request)` returns a versioned manifest of what a conversion of `bytes` would preserve, without writing anything. It never fails: a file that is not a model, or a model that needs a component llama.cpp has no part for, comes back with `verdict: Unsupported` and a `reason` from the [status line](#status-line) table. The manifest has a stable shape (fields never change meaning; new fields may appear) and `version` 2 in this release.

- **Request.** `CompatibilityRequest { accept_base_only, external_index, separate_adapter }`. `accept_base_only` is explicit consent to an export that drops a named predictor component (typed-text fidelity for BPE merges; a companion's weights for a declared external index or separate adapter). `external_index` and `separate_adapter` declare companions the host knows are associated with this checkpoint. GGUF carries neither, so a declared companion forces a base-only outcome. Defaults are no consent and no companions. The request never changes the bytes of an export. It drives the verdict and the inventory, and decides whether the export runs at all, see [consent](#consent).
- **Source.** `source_kind` is one of `byte_level_checkpoint`, `bpe_merge_checkpoint`, `checkpoint_imported_tokenizer`, `adapter`, `document_index`, `imported_base`, `paired_weights` or `damaged`. For a parsed checkpoint, `architecture` is `bloodtorch-gpt`, and `layers`, `width`, `vocab`, `merges`, `context`, `memory`, `absolute_positions` and `imported_tokenizer` repeat the shape and flags. A foreign or damaged file leaves the shape fields at 0.
- **Weights.** `weight_source` names the weights that the component `weights` stands for, the ones an export writes. `moving_average` is a training file (BTR2 or BTR3) with a moving average: the average is exported, as BloodTorch's own inference uses it, and the final training weights stay in the checkpoint. `stored` is every other checkpoint, which holds one set of weights. The `detail` of `weights` says the same in words. The field is also set when the conversion is refused, and it is empty for a foreign or damaged file. `FullFidelity` refers to the named weights: the final weights next to an average are training state, like the optimizer moments (see [what is lost](#what-is-lost)).
- **Target.** When a conversion would run, `target_graph` is `gptneox` and `precision` is `fp32`; otherwise both are empty.
- **Typed text.** `typed_text_conditions` lists what must hold in llama.cpp for typed text to get BloodTorch's token IDs. For an exported byte-level model it holds two names. `utf8_text`: the text is valid UTF-8, because llama.cpp replaces anything else with U+FFFD before it tokenizes. `special_token_parsing_off`: llama.cpp does not parse special tokens in the text, because it can otherwise read a typed `<|endoftext|>` as token 256, where BloodTorch gives its 13 bytes. Token IDs passed by the host need no condition. The list is empty exactly when `typed_text_input` is not exported, which has two causes that `target_graph` tells apart:
  - **Written, typed text lost.** With BPE merges and consent, `target_graph` is `gptneox` and the file is written. No condition makes typed text exact in it.
  - **Refused.** `target_graph` is empty and nothing is written, so there is no file to put a condition on. The empty list does not say that typed text would be lost. A byte-level checkpoint with a declared index has an empty list without consent, and with consent the same checkpoint keeps typed text under both conditions.
- **Verdict.** `FullFidelity` for a byte-level model with rotary positions and no auxiliary memory, with no host-declared companion: every present component is represented in the target. For typed text the verdict holds only under `typed_text_conditions`, so a host that passes text and not IDs must check them too. `RequestedBaseOnly` when `accept_base_only` is set and the target holds a base without a named component the host accepted to lose; with BPE merges, typed-text input is not exported and the host must pass token IDs; with a declared companion, the external index or separate adapter stays alongside the target. `Unsupported` for any refusal, and for the cases that would otherwise be `RequestedBaseOnly` when consent is missing (reason `needs_consent`).
- **Components.** The canonical list names every predictor component and companion the manifest covers: `weights`, `byte_tokens`, `end_token`, `bpe_merges`, `rotary_positions`, `absolute_positions`, `auxiliary_memory`, `stored_context`, `typed_text_input`, `external_index`, `separate_adapter`. Every manifest lists all eleven. Each carries `present` (the source has it or is it, or the host's declared inventory has it), `exported` (it appears in the target) and a `detail` string that describes the component in the source and names the reason when the two differ. The `detail` speaks of the target only when one is written. In a refused checkpoint a component that only the refusal keeps back keeps its description and ends with the cause, for example `the stored weights, the only set in the checkpoint; not exported, the conversion is refused: needs_consent`. `stored_context` is `present: false` for legacy inference (BT01, BT02) and training (BTR1, BTR2) checkpoints that have no context of their own; the manifest's `context` field is then the 128 default, and the component's `detail` names that default so a host never mistakes it for a stored value. It says that the target uses the default only when there is a target. A component a host does not know is kept as text so it never silently disappears.
- **Reason.** Empty for `FullFidelity` and `RequestedBaseOnly`. For `Unsupported` the reason follows the [status line](#status-line) (`aux_memory`, `absolute_positions`, `imported_tokenizer`, `duplicate_token`, `context`, `unmapped`, `adapter`, `document_index`, `imported_base`, `visual_parts_missing`, `damaged`), plus `needs_consent` when a base-only export is all that is missing. Inspection and conversion both restore the whole checkpoint before they judge the model, so a truncated checkpoint is `damaged` in both, whatever its header says.

The tests beside the source build a manifest, then walk the GGUF bytes with an independent reader and compare the two. For each of the eleven components `exported` must equal what the reader finds in the file, in both directions, and `present` must equal what the checkpoint and the request hold, so a component that is absent and one that is lost stay apart. A file shows a context length but not whether the checkpoint stored it, so that part comes from the checkpoint's tag. The verdict must be `RequestedBaseOnly` when the checkpoint has merges or the request declares a companion, and `FullFidelity` otherwise. The comparison runs for every request that permits an export, for a byte-level, a legacy and a BPE checkpoint. As its counterexample, a test flips `present` and `exported` of each component in turn, then sets each other verdict and a reason, and the comparison must name exactly that declaration.

**Conditions and descriptions.** For every permitted export the tests also compare two more parts of the manifest:

- **Typed text.** Where the reader finds typed-text support in the file, `typed_text_conditions` must be exactly `utf8_text` and `special_token_parsing_off`. Otherwise it must be empty. As counterexamples, each condition is left out alone and both together, a condition is added to lost typed text, and an unknown one is added. This runs for a byte-level checkpoint with and without a declared index, for a legacy one and for one with merges.
- **Descriptions.** The `detail` of every component must be the text that belongs to the checkpoint and the request. The tests write these texts out themselves and choose between them from the restored checkpoint, its header and the request. As counterexamples, the `detail` of each component is replaced in turn, and the descriptions of the stored weights and of the moving average are swapped for all four [training checkpoints](#generated-models), in an export and in a refusal. A changed wording therefore needs the same change in `expected_detail` in `gguf_tests.blood`.

**Source.** For every permitted export the tests also compare the fields that describe the source with the restored checkpoint: `source_kind`, `architecture`, `layers`, `width`, `vocab`, `merges`, `context`, `memory`, `absolute_positions`, `imported_tokenizer` and `weight_source`. The context and the choice of weights come from the checkpoint's header. As counterexamples, one field at a time is made false for each of the 14 permitted requests of a byte-level, a legacy and a BPE checkpoint, for example an empty `architecture` or an imported tokenizer for the three merges. Each must be reported under its name.

**Refusals.** A refused checkpoint has no file to read, so its manifest is compared with the checkpoint and the request alone. The source fields must be right, all eleven components must be listed, `present` must equal what the checkpoint holds or the request declares, and every `detail` must be the expected text with the manifest's `reason` as the cause. Nothing may be `exported`, and there is no target, precision or condition for typed text. This runs for every refused request of the checkpoints under [consent](#consent), so auxiliary memory with a declared index, a declared adapter or both must list each of them. As counterexamples, each source field, each `present` and `exported`, the `detail` of each component, the target, the precision, the conditions and the verdict are made false in turn for five refused checkpoints: auxiliary memory in a BT03 and in a BT02 file, missing consent without and with merges, and two tokens with the same text. A file that gives no checkpoint is checked for all eight requests too: only the component it is by itself and the declared companions are `present`, and nothing is `exported`. These files are an imported base, a `BTA1` adapter, a paired stub, an index, a damaged index, an unknown tag and cut checkpoints.

**Nothing beyond the base model.** An external index, a separate adapter, auxiliary memory and absolute positions are never exported, so every key and tensor name must be on a list of the base model's names, written apart from the writer, and the file must end with its last tensor. This is checked for a declared index, a declared adapter and both, and each of these exports must equal the export without companions bit for bit. As counterexamples, a file with an added adapter or index key, an added tensor or one added byte must be found. Each is written into the bytes of the file, the tensor with its entry, count, padding and values, and read by a new walk of those bytes. A key also moves the end of the header, so the padding before the values is written again, and the test checks the length of the file and the values of every tensor. As the control, a key that a base model may have is added in the same way and must be accepted, so a companion's key is found by its name and not by a broken layout.

**Merges in order.** For every permitted export the reader also compares the contents of `bpe_merges` with the checkpoint. Merge `i` in the file must name the same two parts as merge `i` of the checkpoint, because the order is the rank, and token `257+i` must be the joined text of those parts. The tests build the expected texts from the checkpoint's ranked pairs, not with the writer's code. As counterexamples, the bytes of an export with three merges are changed without changing its length or any count: the first two merges swapped, the same token text split in another way (`a bc` for `ab c`), another part in the last merge, two token texts swapped and one token text changed. Each must be reported with its merge or token number, for all four requests that permit this export. A second checkpoint with the same three token texts in another order has an equal manifest, and the file must be refused as its export.

**Shape and tokenizer settings.** For every permitted export the reader also compares the type and the value of every other key. No key is read by its value alone, because the bits of a UINT32 can be read as another type.

- **Shape.** `general.architecture`, `general.name`, `general.file_type`, `gptneox.context_length`, `gptneox.embedding_length` and `gptneox.block_count` must equal the checkpoint's model. The numbers must be UINT32. The context is the stored one, or 128 for a legacy checkpoint.
- **Tokenizer.** `tokenizer.ggml.model` must be `gpt2`. The tokens and merges must be arrays of strings and the token types an array of INT32. Token 256 must be a control token and every other token a normal one. Both boundary IDs must be the UINT32 256, `add_bos_token` the BOOL true and `add_eos_token` the BOOL false. With merges there must be no `tokenizer.ggml.pre`, and the two `glyphraft.tokenizer` keys must have their values. Without merges those two must be absent.
- **Number of keys.** The file must hold exactly 23 keys, or 24 with merges, so a key that appears twice is found too.
- **Counterexamples.** One setting at a time is changed in the bytes of an export: numbers to another value and to another type with the same bits, strings to another text, token types to another element type, and the type of tokens 0, 97, 255, 256 and every merge token. A key is also added in front of the others. For an array of strings with entries another element type would make the file unreadable, so that change is made in what the reader has read. This runs for all 14 permitted requests of a byte-level, a legacy and a BPE checkpoint. Each change must be reported under its key, token or component, and the unchanged export must pass.

**Rotation and graph settings.** For every permitted export the reader also compares the type and the value of the keys that decide how the weights are used. `rotary_positions` counts as exported only when `gptneox.rope.freq_base` is the FLOAT32 10,000 that the component's `detail` declares, `gptneox.rope.dimension_count` is the UINT32 32, and both head counts are the width divided by 32. The feed-forward length, the norm epsilon, the sequential residuals and the GELU activation belong to `target_graph` and must equal the checkpoint's model. As counterexamples, one key at a time is changed in the bytes of a byte-level export and of an export with three merges: the base to 5,000, to the next FP32 number and to the type UINT32, and each of the other keys to another value. Every change must be reported. For `weights` this comparison looks only for the name and type of every tensor. The values are compared bit for bit by the tests of the [training checkpoints](#generated-models), of the [interchange identity](interchange.md) and of the tensors in `gguf_tests.blood`.

A foreign or damaged file returns the full list with nothing exported. A standalone index that passes BloodTorch's checks is `external_index` with `present: true`, and a recognized adapter (`BTA1`, or JSON text with `rank` 4 and a confirmed identity as described under [status line](#status-line)) is `separate_adapter` with `present: true`, both without a declaration by the host and with a `detail` that says the source file itself is the component. A host-declared companion stays `present` too. The contents of an imported base, a paired checkpoint or a damaged file are not read, so their other components are `present: false` with the `detail` `file contents not read`: that is no statement that the file lacks them. For a file that starts with `{` and is no recognized adapter, `source_kind` is `damaged` and the `detail` says that a confirmed adapter identity is missing. This depends on the first byte only, so it also holds for a text shorter than a file tag, such as `{` or `{}`. Consent does not change the verdict of such a file.

Focused tests cover a byte-level checkpoint (FullFidelity) and its conditions for typed text, the details of refused checkpoints next to the same files when they convert, a legacy checkpoint (stored_context absent, target default of 128), training checkpoints with and without a moving average (`weight_source`, with every tensor of the export compared with the named weights), a BPE checkpoint with and without consent (needs_consent and RequestedBaseOnly), a declared external index and separate adapter (needs_consent without consent, RequestedBaseOnly with), auxiliary memory, truncated checkpoints with auxiliary memory (damaged on both paths), duplicate tokens, a foreign file of each kind, JSON adapters next to malformed and unrelated JSON, JSON with `rank` 4 that names an architecture or unidentified contents, short and cut JSON texts, and corrupted metadata.

### Consent

The export functions take the same `CompatibilityRequest` as the inspection and apply the same rule. Pass the request that was inspected:

```blood
let request = glyphraft.CompatibilityRequest { accept_base_only: true }
let manifest = glyphraft.compatibility(bytes,request)
let file = glyphraft.gguf_checkpoint(bytes,request)?
```

- **Without consent.** A model that could otherwise be exported and has BPE merges or a declared companion fails with `GgufError.NeedsConsent`. A model with another cause of refusal fails with that cause: two tokens with the same text give `DuplicateToken` and auxiliary memory gives `Memory`, also when a companion is declared. No bytes are returned and `save_gguf` leaves no file. `CompatibilityRequest {}` is enough for a byte-level model without companions.
- **Agreement.** For one request the export returns bytes exactly when the verdict is not `Unsupported`, and fails with `NeedsConsent` exactly when the reason is `needs_consent`. Another cause, such as auxiliary memory or two tokens with the same text, is named first in both. The tests compare the `reason` with the error of the conversion for all eight requests of five checkpoints, and for an imported base, a `BTA1` adapter, a paired stub and a standalone index.
- **Changed calls.** `gguf`, `gguf_checkpoint`, `export_gguf` and `save_gguf` have a new last parameter without a default, so an existing Blood caller must state its request. Before #24 there was no inspection and no request, and these functions exported every eligible model with merges without asking.
- **The program.** `glyphraft-gguf CHECKPOINT OUT` sets `accept_base_only` itself. Its arguments are a contract, and that contract writes a model with merges, reports `merges` in the status line and prints the warning, which comes after `OUT` is written. It has no argument for a companion and so cannot report one as lost. A host that wants to decide first uses the library.
- **Owner decision.** The two-argument command stays as it is, with its warning about merges, and [#24](https://github.com/tribaxat/glyphraft/issues/24) adds no argument. Calling it is the request for a base-only export of a model with merges. The export function behind it takes the request like the library, and `cli/write_tests.blood` checks that without consent it gives exit status 1 and `needs_consent` before it creates `OUT` or a temporary file.

The focused selection has four filters. Run them one after another, after the session setup in the [root guide](../AGENTS.md):

```powershell
.tools\bin\blood.exe test -k inspect
.tools\bin\blood.exe test -k consent
.tools\bin\blood.exe test -k companion
.tools\bin\blood.exe test -k stored_context
```

`-k` matches any part of a name, so `inspect` also selects names with `inspects`, such as `a training checkpoint exports its moving average, and inspects with the weights it exports` and `a declared companion inspects as base only and is never silently dropped`. A test can match several filters. The recorded focused run below used the same four and counted each test once.

**Recorded run, 2 January 2027.** GlyphRaft `a47ade3e690fad3f836951630b5bfcb73f135cd9`, BloodTorch v0.6.2. Both llama.cpp checks printed this date and the same system and build:

- **System.** Windows 10.0.26300.0, AMD Ryzen 7 5700X 8-Core Processor.
- **llama.cpp build.** Revision `08b5e678`, CPU build, Visual Studio 17 2022, MSVC 19.44.35229.0, CMake 3.31.6, `GGML_NATIVE=ON`, `GGML_OPENMP=OFF`.

The run includes `weight_source` and its test, the consent tests of the library and of the program's export, the tests of JSON text that names an unknown architecture, `typed_text_conditions`, the details that name a refusal, the comparison of every component for every permitted request with its flipped declarations, the comparison of merges in order, the comparison of the rotation and graph settings, the added tensor written into the bytes of a file, the comparison of the [shape and tokenizer settings](#compatibility-manifest), the comparison of the verdict and of the refusal reasons, the comparisons of the [source and of refusals](#compatibility-manifest), and the explanation for JSON texts shorter than a file tag. Commands and results:

- `pwsh -NoProfile -File build.ps1`, exit 0: `ok listed=0 picked=125 executed=125 passed=125 failed=0 skipped=0 refused=0`.
- The focused tests, run by the coordinator's own script (`focused-tests.ps1 inspect consent companion stored_context`, not in this repository), exit 0: `ok listed=0 picked=23 executed=23 passed=23 failed=0 skipped=0 refused=0`.
- The same script for every test that this work had added or changed, exit 0: `ok listed=0 picked=34 executed=34 passed=34 failed=0 skipped=0 refused=0`. It includes the `model_type` and `architectures` counterexamples and the tests of the program's export and of its adapter refusals in `cli/write_tests.blood`.
- `pwsh -NoProfile -File verify/gguf_cli.ps1`, exit 0: `glyphraft-gguf prints one status line for every case, and no refusal leaves a file`. This is the script's own closing line. What it checks for each case, and that it does not cover `needs_consent`, is under [verification](#cases-of-the-program-check). The focused tests above ran that refusal.
- `verify/gguf.ps1` with the llama.cpp CPU build of `08b5e678`, started by the coordinator's script `glyphraft-llama.ps1`, exit 0: `GGUF export matches llama.cpp, and both wrong copies fail`.
- `verify/gguf_merges.ps1` with the same build and script, exit 0: `predictions match for the same IDs, and both wrong copies fail`. It also printed `no rule of 69 matches every case`.
- The fault runs, by the coordinator's script `glyphraft-faults.ps1` (not in this repository), exit 0: each of 11 faults put into `gguf.blood` made at least one test fail, see the [table below](#fault-runs).
- `verify/gguf_large.ps1` and `verify/gguf_backends.ps1` are not part of this record. Their last results are the dated ones under [larger and longer models](#larger-and-longer-models) and [default caches, flash attention and GPUs](#default-caches-flash-attention-and-gpus).

The largest logit distances to llama.cpp in that run, with a tolerance of 1e-3. The wrong copies must be above it:

| Model | 1, 2, 127, 128 and 256 tokens | All 256 positions | Largest logit | Unordered copy | Parallel copy |
| --- | --- | ---: | ---: | ---: | ---: |
| Byte level, loss 5.571241 to 2.7094036e-5 | 9.536743e-7, 1.9073486e-6, 9.536743e-7, 1.9073486e-6, 4.553795e-5 | 0.0001103878 | 15.974219 | 18.806896 | 13.827806 |
| 219 merges, loss 6.1411505 to 2.0705163e-5 | 2.861023e-6, 9.536743e-7, 2.360344e-5, 5.9604645e-6, 2.861023e-6 | 0.00022995472 | 15.331765 | 21.259745 | 16.63869 |

Both models were trained for 300 steps, and both exports continued greedily with BloodTorch's 64 tokens.

What the run covers:

- **Companions.** The run includes the comparison of the reader's keys, tensors and file length with the base model's list, the exports with a declared adapter and with both companions, and the test of added keys, tensors and bytes, each written into the file and found there by a new walk. That test pads the header again after an added key and checks the file length and the values of every tensor.
- **Merge contents.** The run includes the comparison of [merges in order](#compatibility-manifest) and its test `the reader that inspects an export finds merges or token texts that differ from the checkpoint under the same counts`. At the earlier revision `3ec25072` the comparison checked only the number of merges and the vocabulary size. The review of that revision found the gap.
- **Rotary base.** The run includes the comparison of the [rotation and graph settings](#compatibility-manifest) and its test `the reader that inspects an export finds rotary positions or graph settings that differ from the manifest`. At the earlier revision `fd0a3b8c` the comparison checked only that the key of the rotary base exists, so a file with the base 5,000 would have passed it. The review of that revision found the gap.
- **Verdict and refusal reasons.** The run includes the comparison of the verdict and of the `reason` with the error of the conversion. At the earlier revision `85d8cc04` the tests over all eight requests checked only whether the verdict was `Unsupported`, so a model with merges and a declared companion could have been called `FullFidelity` unnoticed. For a standalone index or adapter they accepted every reason except `needs_consent`. The review of that revision found both gaps.
- **Conditions and descriptions.** At the recorded revision `a47ade3e` the tests compared the conditions for typed text exactly only for a BT03 file, and for every other export only whether there were any. The test of the training checkpoints asked only that the two descriptions of the weights differ, so swapped ones would have passed. The review of that revision found both gaps, and the comparison of [conditions and descriptions](#compatibility-manifest) was added to close them. This record does not cover that comparison.
- **Source and refused inventory.** The run includes the comparisons of [source and refusals](#compatibility-manifest) and their two tests, `an exported checkpoint inspects with the source that the restored checkpoint has, and every false source field is found` and `a refused checkpoint inspects with its whole inventory, and every false declaration in it is found`. At the earlier revision `fae810af` the tests compared the source's architecture and tokenizer flags only for a byte-level checkpoint, and the tests over all eight requests checked only the verdict and the reason of a refusal. A manifest without an architecture for a model with merges, or without the declared companions of a model with auxiliary memory, would have passed. The review of that revision found both gaps.
- **Shape and tokenizer settings.** The run includes the comparison of the [shape and tokenizer settings](#compatibility-manifest) and its test `the reader that inspects an export finds shape or tokenizer metadata of another type or value`. At the earlier revision `efb17a6f` the comparison did not check the tokenizer's model, the boundary flags, the array types or the types of the merge tokens, and it read the context, width and layer count without their type. For a byte-level export these were checked by `a byte-level checkpoint becomes a GGUF file with sequential aligned tensors`, but not for every permitted export. The review of that revision found the gap.
- **Short JSON.** The run includes the explanation for short texts and its test `short or cut JSON text inspects as damaged with the missing adapter identity as the explanation`. At the earlier revision `efb17a6f` a text of one to three bytes that starts with `{` was `damaged` with the `detail` `file contents not read` instead of the missing adapter identity. The same review found this.
- **Unknown architecture.** The run includes the rule that JSON text with `rank` 4 is no adapter when it names an architecture or holds unidentified contents. Its tests passed: `JSON text that names an architecture or unidentified contents next to rank four does not inspect as an adapter` and the refusal by kind in `gguf_tests.blood`, and the program's `damaged` status line in `cli/write_tests.blood`. The earlier recorded revision `efce4a56` did not have this rule and took any object with `rank` 4 and no `model_type` for an adapter.
- **Fixtures.** The 34 tests that this work had added or changed generate every input, and the repository holds no fixture file for them. The models are listed under [generated models](#generated-models). The other inputs are an external index without rows, JSON texts, short texts of no known format, an empty file, and stubs with the tags `BTP1`, `BTA1`, `BTV1` and `BT03`.
- **Tolerances.** Every manifest check is an exact comparison. Only the logits against llama.cpp have a tolerance, 1e-3 absolute.
- **Failures.** None in this run, apart from the tests that the [fault runs](#fault-runs) made fail on purpose. An earlier review had read from the source that at revision `e455a014` the export returned the bytes of a model with merges without consent, although the inspection reported `needs_consent`. The export functions now take the request and refuse, see [consent](#consent), and this recorded run covers that refusal in the focused consent test.
- **Earlier finding.** At `36de833` the conversion judged auxiliary memory from the header before it restored the file, while the inspection restored it first, so the two could disagree on a truncated memory checkpoint. The conversion now restores the file first, so both report `damaged`, and a ninth manifest test cuts a BT03 and a BT02 file at three places with the complete files as controls.
- **Earlier failure of the ninth test.** At `70bf994`, `build.ps1` exited 1 with `picked=112 executed=112 passed=111 failed=1`. The test made its legacy file with `bloodtorch.encode`, which stops the program for a model with auxiliary memory, so none of its checks ran. It now writes the BT02 header through `bloodtorch.Snapshot`.
- **Headers of cut files.** The ninth test does not call `bloodtorch.snapshot_header` on a cut file, because BloodTorch's header reader may refuse such a file itself. It reads the header of the complete file and compares the header bytes of each cut file with a header written alone.

#### Generated models

The models of the 34 added or changed tests in the recorded run above. Where a seed is the only source of the weights, they are BloodTorch's initial weights for that seed.

| Layers × width | Vocabulary | Checkpoint | Seed or weights | Used for |
| --- | --- | --- | --- | --- |
| 2×64 | 257 | BT03, and a legacy file without a stored context | Seeds 3, 5, 7 and 9 | Byte-level exports, manifests, companions and file errors |
| 2×64 | 257 | BTR1 without and BTR2 with a moving average | Set by the test, see below | `weight_source` |
| 1×96 | 257 | BTR3 without and BTR3 with a moving average | Set by the test, see below | `weight_source` |
| 2×64 | 259 (2 merges) | BT03 | Seed 5 | The merge count that saving reports |
| 2×64 | 260 (3 merges) | BT03 | Seed 7 | BPE exports, consent and manifests |
| 2×64 | 261 (4 merges, two with the same text) | BT03 | Seeds 3 and 5 | `duplicate_token` |
| 2×64 with auxiliary memory | 257 | BT03 and BT02 | Seed 3 | `aux_memory` and truncated files |
| 1×512 and 1×2048 | 257 | BT03, context 1,024 and 4,096 | Parameter `i` has the bits `0x3f000000 + i` | The row order of 16 and 64 heads |
| 2×64 | 260 (3 merges) | BT03 | Fixed bits, see [interchange identity](interchange.md) | Token and tensor tables |
| 2×64 | 257 and 260 (3 merges) | BT03 | All zero, in `cli/write_tests.blood` | Status lines of the program's export |

**Training checkpoints.** The test `a training checkpoint exports its moving average, and inspects with the weights it exports` in `gguf_tests.blood` builds both shapes with `TrainingState.configured` and seed 3, then replaces every weight: parameter `i` is the number `i`, and its moving average is `-i`. Each shape is written once before the average is set and once after, which gives four checkpoints:

| Shape | Moving average | Tag | Expected `weight_source` | Exported weights |
| --- | --- | --- | --- | --- |
| 2×64 | no | `BTR1` | `stored` | `i` |
| 2×64 | yes | `BTR2` | `moving_average` | `-i` |
| 1×96 | no | `BTR3` | `stored` | `i` |
| 1×96 | yes | `BTR3` | `moving_average` | `-i` |

The tag of the 1×96 files is the same with and without an average, so only the contents tell them apart. Every tensor of each export is compared bit for bit with the named weights. As the counterexample, the first 8 bytes of each file with an average must inspect as `damaged` with an empty `weight_source`.

#### Fault runs

These belong to the recorded run above, at GlyphRaft `a47ade3e690fad3f836951630b5bfcb73f135cd9`. The script broke `gguf.blood` in one way at a time and ran all 125 tests. A fault counts as found when a test fails. All 11 were found:

| Fault in `gguf.blood` | Failed tests of 125 | First failed test |
| --- | ---: | --- |
| Query and key bias rows stay in place | 4 | `a training checkpoint exports its moving average, and inspects with the weights it exports` |
| Query and key rows swap their halves | 5 | `a training checkpoint exports its moving average, and inspects with the weights it exports` |
| The end token has the type of a normal token | 16 | `a byte-level checkpoint becomes a GGUF file with sequential aligned tensors` |
| A metadata key has a wrong name | 13 | `a byte-level checkpoint becomes a GGUF file with sequential aligned tensors` |
| A context over 4,096 is not refused | 1 | `unsupported models and damaged checkpoints are refused by cause` |
| The export does not ask for consent | 3 | `a checkpoint with BPE merges inspects as needing consent and reports typed text as lost` |
| A declared companion needs no consent | 10 | `a byte-level checkpoint inspects with the conditions for exact typed text` |
| The manifest calls an external index exported | 8 | `a declared companion inspects as base only and is never silently dropped` |
| A legacy default counts as a stored context | 9 | `a legacy checkpoint inspects with stored_context absent and names the 128 default` |
| The manifest hides the moving average | 1 | `a training checkpoint exports its moving average, and inspects with the weights it exports` |
| Typed text with merges counts as exact | 8 | `a byte-level checkpoint inspects with the conditions for exact typed text` |

The file was then restored. `gguf.blood` had the SHA-256 `ab2ce577e6250a354c0d56c7d9bb1055d6784defa3ecbf187d5f3443116d9cc9` before the first fault and again after the last.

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

The metadata selects 32-channel heads, rotary positions over the whole head with base 10,000, exact GELU, sequential residuals and BloodTorch's norm epsilon. `tokenizer.ggml.model` is `gpt2`. Without merges the pre-tokenizer rule is `gpt-2` and every byte of a UTF-8 text is one token while special tokens are not parsed. The tokens are in BloodTorch's order and use GPT-2's printable form of each byte. Token 256 is `<|endoftext|>`, a control token that is both the start and the end token, and the file tells llama.cpp to add it at the start. With merges, see below.

## BPE merges

BloodTorch splits a text into pieces before it applies merges: an optional ASCII space and a run of letters, digits and underscores, or an optional ASCII space and a run of other characters, or one white space character. llama.cpp accepts only pre-tokenizer rules it knows by name, and none of them splits like this (GPT-2's rule, for example, separates letters from digits, so `abc123` can get other tokens). The owner's instruction of 1 January 2027, recorded in [a comment on GlyphRaft #8](https://github.com/tribaxat/glyphraft/issues/8#issuecomment-8278895274), is to compare first, use a rule only if it gives identical IDs on every generated case, and otherwise export for callers that pass token IDs with a warning about typed text, name no rule in the file and refuse two tokens with the same text. This section follows that instruction. The comparison ran at the pinned llama.cpp revision (see the recorded runs in [BPE merges check](#bpe-merges-check)) and the outcome is the second option.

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

- **Training state.** Optimizer moments, the step counter, the random state and batch settings stay in the checkpoint. A training file with an average exports only the average, and the [manifest](#compatibility-manifest) says so in `weight_source`.
- **Typed text with merges.** The IDs of a text differ between BloodTorch and llama.cpp for a model with merges, see [BPE merges](#bpe-merges).
- **Text that is not UTF-8.** BloodTorch takes any bytes. llama.cpp replaces invalid UTF-8 with U+FFFD before tokenizing, which gives other IDs.
- **The text of token 256.** BloodTorch reads `<|endoftext|>` in a text as 13 bytes. llama.cpp may read it as token 256 when it parses special tokens. The manifest names this condition and the one above in `typed_text_conditions`.
- **Precision at run time.** The file is FP32. llama.cpp's default F16 caches for keys and values round them, so its predictions differ slightly from BloodTorch's. The check below uses FP32 caches, and [default caches, flash attention and GPUs](#default-caches-flash-attention-and-gpus) measures the rest: on the CPU the logits of the generated model moved by up to 1.25e-2 with llama.cpp's defaults and the greedy continuation stayed the same. [Quantized copies](#quantized-copies) are made with llama.cpp, not by GlyphRaft.

## Limits

- The checkpoint, the model and the GGUF bytes are all in memory at once. The file is 4 bytes per parameter plus the token table again and the metadata, which is 6 KB for 2 layers. The generated model below gives 0.5 MB.
- **Memory.** The export peaked at 2,063 MiB for a checkpoint of 404,987,952 bytes (101,246,976 parameters), 5.3 times its size, about 20 bytes per parameter. This is the working set of one run on 31 December 2026 and 1 January 2027, sampled every 20 ms. A checkpoint at the 2.4 GB limit below would need about 13 GB if the ratio holds. It was measured at one size only.
- **Size.** BloodTorch v0.6.2 builds no model above 150,000,000 parameters (`GPT.planning_error`), and the export reads no checkpoint above 2.4 GB (`MAX_CHECKPOINT` in `gguf.blood`). `GPT.planning_error` allows a width of 32 to 4,096, so a 1-layer model with 257 tokens can be about 3,500 wide (over 100 heads) and 3,072 passes at about 113 million parameters. The comparison rows and the tensor test cover 64 heads at most, and wider heads were not compared. The widest row, 2 layers of width 2,048, is not the widest model BloodTorch builds. The model of the 1.28-billion row of [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10), 24 layers of width 2,048, cannot be built, trained or written as a checkpoint with this BloodTorch (`ggufcheck shape` refuses it). [BloodTorch #133](https://github.com/tribaxat/blood-torch/issues/133) lifts the limit. Its vocabulary of 32,768 needs BPE merges, which the export writes without a pre-tokenizer rule (see [BPE merges](#bpe-merges)). [GlyphRaft #19](https://github.com/tribaxat/glyphraft/issues/19) covers the export's memory for such a model, once BloodTorch can build one.
- llama.cpp can run more positions than the stored context, and a file never stores more than 4,096. [Larger and longer models](#larger-and-longer-models) has a row that compares positions past the stored context.
- Typed text with BPE merges, writing quantized types, Hugging Face files, adapters and reading GGUF are not supported. [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) tracks the rest of the export.

## Verification

```powershell
pwsh -NoProfile -File build.ps1    # all tests, no Python
pwsh -NoProfile -File verify/gguf_cli.ps1   # status line, reasons and leftovers of the built program, no llama.cpp
pwsh -NoProfile -File verify/release_exe.ps1   # builds the release exe twice, compares hashes and the notice, see release.md
pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check   # needs the llama.cpp build below
pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-check   # F16 caches, flash attention and llama.cpp's defaults
```

The tests beside the source have their own GGUF reader, which reads [some of the exports](#exports-that-the-reader-checks). Together they check the header, sequential aligned offsets, the type and value of every key, the text and type of every token, that each parameter is read once (the token table twice), the shape and values of every tensor with a distinct value in every parameter, the average of the training files BTR1, BTR2 and BTR3, every refusal, the files that are valid but no model (an adapter, an index, a frozen base and a paired stub, with a damaged index and malformed and unrelated JSON as counterexamples), the reason of every file error, a full disk that leaves nothing behind (the library write), and that an existing file is kept and no temporary file stays. For a model with merges they also check the 24 keys without `tokenizer.ggml.pre`, each token and merge text, the token table's 260 rows, the refusal of two tokens with the same text by both numbers with a valid control, an imported tokenizer and that a refused export leaves nothing. One test applies BloodTorch's rotation and llama.cpp's rotation to reordered rows and gets the same attention scores within 1e-4. Without the reordering they differ by more than 0.1.

#### Exports that the reader checks

- **Read.** Bytes that `gguf_checkpoint` returns: the byte-level layout test, the tensor tests with 2, 16 and 64 heads, the training files, the models with three merges, the [interchange identity](interchange.md) model and every export that the [manifest](#compatibility-manifest) tests compare with their manifest. Each test checks the parts it is about, not all of the list above.
- **Not read.** The files of `save_gguf`, the result of `export_gguf` and the files of the program's export in `cli/write_tests.blood`. For the model with two merges the test checks only the merge count that `save_gguf` returns. Other tests check that `export_gguf` returns the bytes `save_gguf` writes, for a byte-level model, and that the program reports the size of its file. The valid controls of the refusal tests only have to convert without an error.

#### Cases of the program check

`verify/gguf_cli.ps1` builds the program and starts it in new processes. It runs the cases listed here, which are not all rows of the [status line](#status-line) table.

**Status line.** For each case whose process ends by itself the script reads standard output and the exit code. It fails when the output is not exactly one line, or has other keys, or another status, exit or reason than the case expects. Two kinds of run have no such check: the export that only prepares the file for the case of an existing output, and the large export that the script stops, including tries that end before the stop.

**Output folder.** What must be in it depends on the case:

| Case | Expected in the output folder |
| --- | --- |
| Refused models and files, a missing input, a folder as input, a missing output folder, wrong arguments, a refused or invalid memory budget, a file above the available memory | Nothing. The two calls with wrong arguments share one check. |
| An existing output | Only that file, with the same SHA-256 as the valid control |
| An existing output and then a missing input, both with non-ASCII paths | Only the file that the non-ASCII export wrote before them, by name. One check follows both calls. |
| The valid control, the export with merges and the large control | Only `OUT`, without a temporary file |
| The text core beside the paired stub and the large enough memory budget | No check of the folder. The text core must have the SHA-256 of the valid control. |
| The large export stopped with its temporary file open | Nothing: neither `OUT` nor the temporary file, within 5 seconds of the stop |

The valid control is the same small model without a fault. The export with merges is the control for two tokens with the same text.

The script covers wrong arguments, a damaged file, auxiliary memory, merges (written with their number and the warning, as the valid control), two tokens with the same text, an adapter of both kinds, an index and one with a wrong checksum, a BTP1 file written by the import, the paired stub (next to which the text core still converts), a missing and an existing output, a missing input, a folder as input, a memory budget below and above the estimate, a file whose estimate is above the available memory reported by the system (the variable is not set; the file is sparse and needs no disk space), a process of a large export stopped as soon as its temporary file shows (repeated up to 20 times when a run ends first), and paths with non-ASCII characters on both arguments.

The script does not cover these rows and cases. The native tests named here run in `build.ps1`:

- **`needs_consent`.** The program always accepts a base-only export, so no arguments lead to this row, and the script sees a checkpoint with merges only as `written` with the warning. The refusal is checked by the test `the program's export refuses a model with merges without consent before any output, and writes it with consent` in `cli/write_tests.blood`. It calls `export_run` without consent and compares the status line, the exit status 1 and the folder, with consent as the control. The library's refusal has its own test in `gguf_tests.blood`, `the export refuses a base-only model without consent, in agreement with the manifest, and writes nothing`.
- **`absolute_positions`, `imported_tokenizer`, `context` and `unmapped`.** No checkpoint file gives them, see [refusals](#refusals). `gguf_tests.blood` checks the `GgufError` of each with a state built in Blood. No test reads their status lines.
- **`disk_full`.** A real full disk needs a volume of a few megabytes and an administrator. `cli/write_tests.blood` checks the program's write and its status line with injected faults.
- **`out_of_memory`.** `gguf_tests.blood` checks only that `io_reason` gives this reason for the system's error code.
- **A real shortage of memory.** It stops the program before it can print. The script checks the refusal `not_enough_memory` with a file length, not with an allocation.

### llama.cpp

`verify/gguf.ps1` needs a CPU build of llama.cpp and of `verify/gguf/llama_logits.cpp`, which links it and has no other use. It downloads nothing, and `bootstrap.ps1` installs neither llama.cpp nor CMake. Ask the owner before downloading them, as the [verification guide](../verify/AGENTS.md) says. Get the source of [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) at revision `08b5e678f21599aaee453a555ee0007fb18d773e` into `runs\llama.cpp`, then build with CMake 3.14 or later and a C++ compiler (Visual Studio 2022 on Windows):

```powershell
cmake -S verify/gguf -B runs\gguf-check -G "Visual Studio 17 2022" -A x64 -DLLAMA_CPP="$PWD\runs\llama.cpp"
cmake --build runs\gguf-check --config Release --target llama_logits llama-tokenize --parallel 8
```

`verify/gguf.ps1` is written to run on Linux and macOS with PowerShell 7 and a Blood toolchain on the PATH or in .tools/bin (`bootstrap.ps1` installs only the Windows one). It picks file names and paths by platform and changes nothing in the export. Build llama.cpp there with a single-configuration generator:

```sh
cmake -S verify/gguf -B runs/gguf-check -DCMAKE_BUILD_TYPE=Release -DLLAMA_CPP="$PWD/runs/llama.cpp"
cmake --build runs/gguf-check --target llama_logits llama-tokenize --parallel 8
pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs/gguf-check
```

Record the operating system, compiler, CMake and llama.cpp revisions with each result. On macOS the CMake file turns Metal, BLAS and Accelerate off so that both sides use the same CPU path. The tolerance stays 1e-3.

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

On 1 January 2027, after the script was made portable for [#11](https://github.com/tribaxat/glyphraft/issues/11), the Windows check passed again on Windows 11 10.0.26300 with GlyphRaft `f94616a` plus this change, BloodTorch v0.6.2 (`694d7033`), the llama.cpp CPU build of `08b5e678f21599aaee453a555ee0007fb18d773e`, CMake 3.31.6 (Visual Studio 2022) and MSVC 14.44 (compiler 19.44.35229). The largest distance over all positions of the batch was 1.1e-4 (`0.0001103878`, logits up to 16.0) and both wrong copies failed. **Not run on Linux or macOS:** the local Linux distribution had no CMake, C++ compiler or PowerShell 7, and no Mac was available, so the portable paths are untested.

Checked apart in [default caches, flash attention and GPUs](#default-caches-flash-attention-and-gpus): llama.cpp's default F16 caches and flash attention on the CPU, and the Vulkan and CUDA backends of an RTX 3090 (records in [benchmarks/gguf-vulkan-rtx3090-9](../benchmarks/gguf-vulkan-rtx3090-9/README.md) and [benchmarks/gguf-cuda-rtx3090-9](../benchmarks/gguf-cuda-rtx3090-9/README.md)). Not checked, each with its own issue: Metal and the Radeon 780M ([#9](https://github.com/tribaxat/glyphraft/issues/9), deferred or not run), larger models, longer contexts and training files in llama.cpp ([#10](https://github.com/tribaxat/glyphraft/issues/10), see below), Linux, macOS and CI ([#11](https://github.com/tribaxat/glyphraft/issues/11)), and trained 1B weights for the [quantized copies](#quantized-copies) ([BloodTorch #139](https://github.com/tribaxat/blood-torch/issues/139)).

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
| `2x2048-random-weights` | 2 layers, width 2,048, random weights | 64 | 1,024 | 1,024 | 0 | 6e-3 | both |
| `24x2048-random-weights` | 24 layers, width 2,048, random weights, only when named | 64 | 4,096 | 4,096 | 0 | 5e-2 | none |
| `average` | 2 layers, width 64, the file BTR2 | 2 | 128 | 128 | 300 | 1e-3 | the final weights |

- **Tolerances.** They were declared in the script before any comparison with llama.cpp. 1e-3 is the tolerance of `gguf.ps1`. A distance between two FP32 programs that sum in different orders grows with the square root of the length of a sum. Width 64 has sums of up to 256 terms (the MLP) and width 2,048 has 2,048 and 8,192, 32 times as many, so the tolerance for width 2,048 is 1e-3 times the square root of 32, 5.7e-3, rounded up to 6e-3. A NaN or an infinity counts as infinitely far, and the greedy continuations must be identical. Never loosen them. A row that fails stays a failure of the export or of the reasoning, and is recorded as it is.
- **Past the stored context.** The row with 2,048 IDs and a stored context of 1,024 runs llama.cpp with 2,048 positions. The file has no rope scaling key, so llama.cpp rotates every position the way BloodTorch does, and the row expects the same tolerance. If llama.cpp refuses or differs there, that is the finding to record.
- **Wrong copies.** Rows of up to 256 IDs also run the copy with the query and key rows in BloodTorch's order and the copy with `use_parallel_residual`. Both must fail, as in `gguf.ps1`. Rows of 1,024 IDs and more skip them, because what they show does not depend on the length. The `2x2048-64-heads` and `2x2048-random-weights` rows run them, so that 64 heads are checked for the same sensitivity.
- **Training file.** `ggufcheck average` trains the 2x64 model for 300 steps while keeping a moving average (2% of the weights per step) and writes the BTR2 file `average.btr2` with the final weights and the average, which differ by up to 0.054 per weight and 1.39 per logit. The export must give llama.cpp the average's predictions. `ggufcheck compare` reads the file as BloodTorch's own inference does, with the average. The same GGUF compared against the final weights `final.bt03` must fail.
- **Export.** For every row the script prints the sizes, the peak working set and peak commit of `glyphraft-gguf`, sampled every 20 ms, and the seconds. A run of a few milliseconds is not sampled well. The seconds are not a result: record a time only from a quiet machine.
- **1.28 billion parameters.** The issue owes a row of random weights with 24 layers and width 2,048. It is `24x2048-random-weights` in the table, and BloodTorch cannot build it yet, see the status below and [Limits](#limits). Its tolerance 5e-2 was declared before any comparison of it: the 2,048-wide tolerance 6e-3 times the square root of 12 for 24 layers instead of 2 (residual sums grow with the square root of their terms) and times the square root of 4 for attention sums of 4,096 terms instead of 1,024, 4.2e-2, rounded up. It is not supported by trained weights, because the trained 2,048-wide row exceeds its own tolerance (see the status). Never loosen it.
- **Other options.** `-Batch N` makes llama.cpp decode the batch of all positions in micro-batches of N tokens, and the `profile` line of every comparison gives the largest distance in each eighth of the positions. Neither changes the verdict.
Status on 1 January 2027, with GlyphRaft at `f94616a` plus this change (the second run below includes the profile output and `-Batch`), BloodTorch v0.6.2 (`694d7033`), llama.cpp `08b5e678f2` (CPU build, FP32, flash attention off), Windows 11. The commands are those of the section above. The complete output of the second full run (`verify/gguf_large.ps1 -LlamaBuild <folder>`, exit 1) was kept in a local log and is not committed. The figures are those of single runs, and the comparison is deterministic: the second run repeated the first one's distances exactly.

**`verify/gguf_large.ps1` currently exits with 1 by design.** Three rows fail the tolerance they declare, and the tolerances stay. The script is not green for [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10) at this revision, and #10 must not be closed on these results: criterion 2 (4,096 positions) is not met, and width 2,048 is not supported. The cause is recorded below (GlyphRaft #35). Treat a failure of exactly these three rows as the known state and any other failure as new.

- **Compared with llama.cpp.** Five rows and the average passed, and three rows failed the tolerance they declare for the batch of all positions. The failed rows stay failures: no tolerance was changed after the run.
- **Rows that passed.** `4x128`, `6x192`, `2x512-16-heads`, `4x128-context-1024` and `2x2048-random-weights` matched at every length and in the batch, with identical greedy continuations. The two wrong copies of the first three gave distances of 2 to 30 and different continuations, and those of `2x2048-random-weights` 1.9 and 4.1. `average` matched at a largest distance of 5.3e-5, and the final weights of the same run were 1.39 away.
- **Rows that failed.** The distance of the last position of each separate run stayed within the tolerance in every row, and every greedy continuation was identical. The maximum over all positions of one batch did not:

  | Row | Positions | Batch distance | At position | Declared tolerance | Last position of the full run |
  | --- | --- | --- | --- | --- | --- |
  | `4x128-context-4096` | 4,096 | 3.94e-3 | 3,718 | 1e-3 | 5.0e-4 |
  | `4x128-past-stored-1024` | 2,048 (1,024 stored) | 1.25e-3 | 1,927 | 1e-3 | 2.1e-4 |
  | `2x2048-64-heads` | 1,024 | 3.29e-2 | 931 | 6e-3 | 6.9e-5 |

  The worst position is not the last one in any of them. The largest distance in each eighth of the positions (printed as `profile`) rises with the position in the 4,096 row: 4.0e-4, 6.8e-4, 1.0e-3, 1.2e-3, 2.9e-3, 2.3e-3, 2.6e-3 and 3.9e-3. So the envelope grows, but single positions vary by a factor of ten or more, and the last position (5.0e-4) is not where the error is. The passing rows show the same: the batch distance was 1.2e-4 at 256 positions and 6.8e-4 at 1,024 (`4x128-context-1024`). The tolerances were derived from the length of a sum and not from the number of positions, so they do not cover this growth. **The cause is recorded under the list of this section** ([#35](https://github.com/tribaxat/glyphraft/issues/35)): the script alone cannot tell BloodTorch's FP32 error from llama.cpp's or from a fault of the export, and `verify/gguf_float64.ps1` can.
- **Width 2,048 and 64 heads.** The trained `2x2048-64-heads` row exceeds its tolerance 5.5 times, at position 931 (largest logit 34.2). What was checked to tell an export fault from numerics, all with this row:
  - llama.cpp's own result does not depend on how it splits the batch. With `-Batch` 64 or the default one micro-batch the distance was 3.29e-2 at position 931 in both runs. With `-Batch 1` (every position decoded alone from the cache) it was 3.41e-2 at the same position. The profile per eighth was [3.4e-4, 6.0e-3, 9.3e-3, 2.0e-3, 6.8e-3, 4.9e-3, 5.7e-3, 3.3e-2] and changed by at most a few percent with the batch size. Splitting the batch is therefore not the cause.
  - The same shape with random weights (`2x2048-random-weights`, largest logit 3.3) matched at 8.8e-6 over all 1,024 positions, with identical continuations, and its two wrong copies failed (1.9 and 4.1). A wrong row order in some of the 64 heads would have moved these logits the same way, so the export of the weights and the reordering of 64 heads are not the cause of a distance of 3e-2.
  - What differs is the trained weights: logits up to 34 and activations that 80 steps of training made larger. The distance of the trained row is about 1e-3 of the largest logit, against 3e-6 for the random row. The float64 reference of the next bullet (#35) found that scale of the activations does not explain it (the relative distance is 1,191 and 1,396 times that of the random row, against a line of 10), and that neither side is off under its rule. The trained row's wrong copies were run there (33.85 and 25.79) and fail as they must.

  The float64 reference (below) says neither side is off, but width 2,048 stays recorded as compared with a failure, not as supported.
- **Past the stored context.** With 2,048 IDs and a stored context of 1,024, llama.cpp ran all positions without refusing, and its greedy continuation equalled BloodTorch's. The batch distance was 1.25e-3 (position 1,927), over the tolerance as in the table, and the last position was 2.1e-4.
- **Export.** Peak working set of the widest row (404,987,952 bytes, 101,246,976 parameters): 2,063 MiB, 5.34 times the checkpoint, peak commit 2,066 MiB. The same in every run. The script printed 3.3 to 6.0 s for this export in the first runs, on a machine with other jobs running: that is not a result. Five runs of `pwsh -NoProfile -File verify/gguf_large.ps1 -ExportOnly -Rows 2x2048-64-heads` on 1 January 2027 took 1.3 to 1.5 s (median 1.3 s), three of them on a quiet machine, with a warm file cache, on one machine: see [the record](../benchmarks/gguf-export-time-2x2048-10/README.md).
- **1.28 billion parameters.** Not compared. The row `24x2048-random-weights` (24 layers, width 2,048, 64 heads, context 4,096, random weights) exists in the script and runs only when named. Its tolerance, 5e-2, and the reason are declared in the script and in the Tolerances note above, before any comparison of it. `ggufcheck shape … 24 2048 4096 0 4096` fails with status 2 ("ggufcheck: failed", checked again on 1 January 2027 with the script) because BloodTorch v0.6.2 and its current main refuse more than 150,000,000 parameters (`MAX_PARAMS` in `gpt.blood`), and the export has the same limit. No file was written and the `bigmem` lock was not needed. The limit lives in BloodTorch: [BloodTorch #133](https://github.com/tribaxat/blood-torch/issues/133) lifts it when the memory plan fits, and its 1B issues (#129) follow. Moving the pin and the export's limit belong to [GlyphRaft #19](https://github.com/tribaxat/glyphraft/issues/19). Results are not yet linked from those issues: the owner posts them.
- **Tests.** `every head of wider models is reordered in the same way` checks the tensors of 16 and 64 heads, and `unsupported models and damaged checkpoints are refused by cause` checks the contexts 4,096 and 4,097.
- **Cause of the three distances ([GlyphRaft #35](https://github.com/tribaxat/glyphraft/issues/35)).** A float64 forward pass of the same checkpoints (`verify/gguf_float64.ps1`, method fixed in [the protocol](../benchmarks/gguf-float64-cause-35/protocol.md) before the first run, numbers in [the record](../benchmarks/gguf-float64-cause-35/README.md)) gives, at the worst position of each row:
  - `4x128-context-4096` (3,718): BloodTorch is 2.35e-3 from float64, llama.cpp 1.59e-3, so two valid FP32 programs that sum differently and neither is off. Each side's distance equals what its FP32 rotation table alone gives (2.37e-3 and 1.58e-3).
  - `4x128-past-stored-1024` (1,927): BloodTorch 2.4e-4, llama.cpp 1.0e-3. llama.cpp's FP32 forward pass is the larger source, and 9.9e-4 of it is its rotation table. The export holds exactly the checkpoint's weights (`ggufcheck tensors`, every element bit for bit, 0 differ).
  - `2x2048-64-heads` (931): BloodTorch 4.6e-2, llama.cpp 7.8e-2 from float64, 3.3e-2 from each other. Neither is off under the rule; both are as far as their rotation tables alone (4.8e-2, 7.6e-2). The largest distance, 3.3e-2, is at one position, and 3 of the 8 eighths of the positions exceed the row's 6e-3 (9.3e-3, 6.8e-3 and 3.3e-2). The relative distance is 1,200 to 1,400 times that of the random-weights row, so scale of the activations does not explain it, and what the trained weights do is not established.
  The reference agrees with BloodTorch to 6e-5 on the small models and detects both wrong copies. The tolerances, rows and wrong copies of `gguf_large.ps1` did not change and the three rows still fail. One machine, llama.cpp `08b5e678f2`, CPU only. Width 2,048 stays recorded as compared with a failure.
- **Owner.** Comments on #10 and #19, and any new tolerance (the record's proposal is not code), are left to the owner.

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
- **F16 rows.** The three rows with F16 caches are judged against the 1e-2 and 2e-2 above. The script also prints a heuristic estimate of their error, for information only and never as a tolerance. See [Estimate for F16 caches](#estimate-for-f16-caches).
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
| Vulkan | NVIDIA GeForce RTX 3090 (driver 32.0.16.2114) | Run on 1 January 2027: all five rows failed the GPU tolerances by 1.6 to 3.5 times, greedy output identical, see below. Rerun with the F16 estimate printed: all five rows still fail their declared tolerances, see [Estimate for F16 caches](#estimate-for-f16-caches) | The Radeon 780M (on the laptop) was not run |
| CUDA | NVIDIA GeForce RTX 3090 (driver 32.0.16.2114, CUDA Toolkit 13.5.79) | Compared, 4 of 5 rows outside their tolerance, see the [record](../benchmarks/gguf-cuda-rtx3090-9/README.md). Rerun with the F16 estimate printed: the verdicts are unchanged, see [Estimate for F16 caches](#estimate-for-f16-caches) | |
| Metal | Apple M1 | Deferred, not run | A Mac, and a build with `-DGGML_METAL=ON`. The owner deferred it behind the other work. A start on the Windows machine was refused, see [the record](../benchmarks/gguf-metal-m1-9/README.md) |

Result of 1 January 2027 on Vulkan0, the RTX 3090 (Windows driver 32.0.16.2114), llama.cpp `08b5e678` built with `-DGGML_VULKAN=ON`, GlyphRaft `57901f4`, three identical runs: the largest distance over all 256 positions was 3.21e-2 for `fp32-caches` and `f16-caches` (tolerances 1e-2 and 2e-2) and 3.46e-2 for the three rows with flash attention (1e-2, 2e-2, 2e-2), so all five rows fail and the script exits with status 1. The distances at each single length stay at 8.2e-3 or less, the greedy continuation is identical in every row, flash attention with FP32 caches was not refused, and both wrong copies failed. The tolerances stay as declared. Record, protocol and raw output: [benchmarks/gguf-vulkan-rtx3090-9](../benchmarks/gguf-vulkan-rtx3090-9/README.md).

CUDA result: `fp32-caches` 1.80e-2 (bound 1e-2), `f16-caches` 1.27e-1 (2e-2), `flash-fp32-caches` 1.72e-2 (1e-2), `flash-f16-caches` 1.72e-2 (2e-2, within) and `defaults` 1.27e-1 (2e-2), all greedy continuations identical. The figures are the largest distance over all 256 positions of one batch. On CUDA `defaults` resolves flash attention to disabled. The script exits 1 and the tolerances are unchanged, for the owner to decide. Three runs gave identical figures.

The devices are the ones planned. Record the device name that llama.cpp prints when a row first runs. The GPU tolerances above were declared before any GPU run. The script refuses a GPU backend whose build folder was not configured for it and a CPU-only build given `-Backend vulkan`, `cuda` or `metal`, and the device selection of `llama_logits` ran on Vulkan0 and CUDA0 only. Metal has not run. Each GPU row must also be read for its log lines, because llama.cpp may refuse a combination such as FP32 caches with flash attention on a given device.

### Estimate for F16 caches

The tolerances of the F16 rows above failed on the CPU and on both GPUs, and their reasoning was a rule of thumb (4.9e-4 of the largest logit). `ggufcheck f16bound` (`verify/gguf/f16_bound.blood`) computes from the generated model and its forward pass in BloodTorch a heuristic estimate of how far F16 key and value caches can move the logits, and `gguf_backends.ps1` prints it and repeats it on a line per F16 row. **It is information only and is not a tolerance.** The owner decided on 1 January 2027 that the F16 rows keep their declared tolerances (1e-2 on the CPU, 2e-2 on a GPU, `$Fp16Declared` in the script) as the verdict, so they stay recorded failures where they exceed them, and that no tolerance is widened. [GlyphRaft #9](https://github.com/tribaxat/glyphraft/issues/9) stays open. No value of the estimate comes from llama.cpp's output.

**Status: a heuristic estimate, not a proven bound.** It has no stated failure probability. It rests on two assumptions that are not proven (4 and 5 below), it was checked against the CPU arithmetic model only, and the choice of its design was made knowing the distances that the wrong copies produce (see assumption 4). The estimate shows that the F16 distances stay far below a wide ceiling. It does not show that the F16 path is tight or that the estimate covers every kernel, and it never decides a pass.

**What is rounded.** llama.cpp's defaults store the key and value cache in F16, so the stored keys k_j and values v_j carry a relative error of at most u = 2^-11 = 4.88e-4 in every element. On the CPU at the tested revision the query and the probabilities stay F32 (the F16 row of ggml-cpu.c has ec_dot_type F32, and the flash attention kernel accumulates F16 values with ggml_vec_mad_f16_f32). Only this CPU arithmetic model was read. The CUDA and Vulkan kernels (flash attention tiles, possible F16 accumulation of scores or outputs, tensor core TF32 or F16 products) were not read. The bound gives the query q_t and the attention probabilities p_tj the same error u on every backend, on the assumption that this is no less than what a GPU kernel adds, and that makes the CPU bound somewhat looser. GPU coverage is an assumption, not a result: a GPU pass shows only that the distances were below the ceiling. An element below 2^-14 is an F16 subnormal, whose absolute error is at most 2^-25. The bound adds 2^-25 per element and per probability. Weights, the residual stream, the feed-forward block, the softmax and the logits stay F32 in both programs.

**Assumptions.**

1. The export is F32 and exact (the `fp32-caches` rows agree to 1.1e-4), so F16 rounding of the cache is the only source of difference that this bound covers. The order of summation is covered by the added FP32 tolerance.
2. The stored keys and values are the ones BloodTorch computes (rotated keys, and the queries) for the same weights: the norms ‖q‖, ‖k‖, ‖v‖ and the attention probabilities p are measured in BloodTorch's forward pass over the 256 generated token IDs, never taken from llama.cpp.
3. First order: the rounding errors are small against the activations, and terms of order u² (about 2e-7 relative) are dropped. The Jacobians are taken at BloodTorch's own activations: the layer normalization row, the GELU slope stored by the forward pass, and the attention probabilities.
4. The 2^-11 errors are independent of the weights. Hoeffding's inequality says that a sum of independent errors e_i with |e_i| ≤ c_i stays within t·√(Σ c_i²) except with probability 2·exp(−t²/2). It applies to the last step only (the logit as a sum over the final stream), with t = 7.5. It does not give a failure probability for the chain: the errors enter each layer as a norm bound, and they are produced by the same weights that the gains are measured on, so they are not random against them. No probability is claimed. **How the design was chosen.** The worst case (every error at full size, in the worst direction, gains taken as spectral norms) gives 716 for 256 positions. That figure was compared with the distances that the wrong copies had already produced (13.8 to 18.8), found useless as a tolerance, and the RMS-gain design (assumption 5) was chosen instead. So the choice of method was informed by those distances, by order of magnitude, even though no value of the bound was fitted to them. The spectral computation was not kept: only its figure, 716, is recorded here, and the code is not in the repository.
5. The error vector in the residual stream has no preferred direction against the weights of the next layers, so a linear map A changes its size by the root-mean-square gain ‖A‖_F/√n_in (n_in its number of inputs) instead of its largest singular value. This is a heuristic, not a proof: the error is produced by the same weights, and nothing was measured against BloodTorch with F16-rounded caches to check the direction. The tail factor 7.5 is applied once at the end and mostly cancels the 1/√64 of the RMS gain of a logit row, so it should not be read as a number of standard deviations of a measured spread. Errors that reach different positions share sources, so they are added as norms (triangle inequality), not in quadrature.
6. Only this generated model (2 layers, width 64, two heads of 32 channels, context 256, rotary positions, GELU) is covered. The bound is not a claim about other models.

**Formula.** Let E_l(t) be the bound on the size of the error of the residual stream at position t after layer l, with E_0 = 0. For layer l, head h and position t, let q, k_j, v_j be the stored vectors of 32 channels, p the attention probabilities of row t, s = 1/√32, K_t and V_t the largest ‖k_j‖ and ‖v_j‖ over j ≤ t, and G_q, G_k, G_v (t, h) the RMS gain of the query, key and value projection after the layer normalization Jacobian J_t (entry (r,k) of W·J is inv·(W_rk γ_k − a_r − unit_k b_r), the exact Jacobian of the normalization at row t). Then

- error of the stored query: δq = G_q E_l-1(t) + u‖q‖ + 2^-25·√32;
- error of the stored keys: δk = max over j ≤ t of (G_k(j) E_l-1(j) + u‖k_j‖ + 2^-25·√32);
- error of a stored value: δv_j = G_v(j) E_l-1(j) + u‖v_j‖ + 2^-25·√32, and δv̄ = Σ_j p_tj δv_j;
- change of every score: δa = s (δq K_t + ‖q‖ δk);
- the softmax part of the change of the head output is Σ_j p_tj (δa_j − mean δa)(v_j − ȳ), at most 2 δa · D with the measured spread D = Σ_j p_tj ‖v_j − ȳ‖ and ȳ = Σ_j p_tj v_j;
- the rounding of the probabilities costs u·Σ_j p_tj ‖v_j‖ + (t+1)·2^-25·V_t;
- head output: δy_h = 2 δa · D + δv̄ + u·Σ_j p_tj ‖v_j‖ + (t+1)·2^-25·V_t;
- E_mid(t) = E_l-1(t) + g_o · √(Σ_h δy_h²), with g_o the RMS gain of the output projection;
- E_l(t) = g_mlp(t) · E_mid(t), with g_mlp(t) the RMS gain of I + W_down diag(GELU′) W_up J_t at row t.

The bound on one logit is `B(t) = 7.5 · g_head(t) · E_L(t)`, with g_head(t) = max over the 257 logits j of ‖J_f,tᵀ h_j‖/√64, h_j the row of the output projection and J_f,t the Jacobian of the final normalization at row t. The estimate printed for all 256 positions is the largest B(t) over the positions. It is not a tolerance. For the prefix of length L the bound is B(L−1), because rows depend only on earlier rows.

**Measured quantities** (the printed `f16_layer` and `f16_head` lines):

| Quantity | Layer 0 | Layer 1 |
| --- | --- | --- |
| Largest ‖q‖, ‖k‖, ‖v‖ of a head | 9.51, 8.91, 2.92 | 10.90, 9.25, 3.77 |
| Largest RMS gain of a QKV projection after the normalization | 4.44 | 2.45 |
| RMS gain of the output projection | 0.157 | 0.224 |
| Largest RMS gain of the feed-forward step | 2.20 | 1.58 |
| Largest attention spread D | 2.32 | 2.39 |
| Largest RMS gain of a logit row (final normalization and output projection) | 1.71 | |

**Estimate per length** (`f16_bound length L`):

| Length | 1 | 2 | 127 | 128 | 256 (last position) | All 256 positions |
| --- | --- | --- | --- | --- | --- | --- |
| Bound | 7.39e-3 | 1.70e-2 | 0.157 | 8.61e-2 | 0.717 | 1.380 |

**Tolerance per row.** Unchanged: the F16 rows use 1e-2 (CPU) and 2e-2 (GPU), the rows `fp32-caches` and `flash-fp32-caches` 1e-3 (CPU) and 1e-2 (GPU). The estimate is a factor of about 11 to 110 above the distances seen (at most 1.27e-1, which is 9.2% of it) and 10 below the smallest distance of a wrong copy (13.8). It is not tightened or changed after a result. The per-length figures (7.4e-3 at length 1) are printed by `ggufcheck` and are not a verdict either. Every per-length distance in the record is inside its own figure.

**Result against the declared tolerances** (1 January 2027, GlyphRaft `01c8f3d`; llama.cpp `08b5e678`, same builds as above; CPU twice, Vulkan0 and CUDA0 of the RTX 3090 three times each, identical figures; record [benchmarks/gguf-f16-bound-9](../benchmarks/gguf-f16-bound-9/README.md), whose verdicts were re-derived from its raw files without running llama.cpp again). The estimate for 256 positions is 1.380. Against the declared tolerances **2 of the 15 rows pass and 13 fail**:

| Backend | Passing rows | Failing rows |
| --- | --- | --- |
| CPU | `fp32-caches` (1.10e-4 of 1e-3) | `f16-caches`, `flash-f16-caches`, `defaults` (1.25e-2 of 1e-2) and `flash-fp32-caches` (1.25e-2 of 1e-3) |
| Vulkan0 | none | `fp32-caches` (3.21e-2 of 1e-2), `flash-fp32-caches` (3.46e-2 of 1e-2), `f16-caches` (3.21e-2 of 2e-2), `flash-f16-caches` and `defaults` (3.46e-2 of 2e-2) |
| CUDA0 | `flash-f16-caches` (1.72e-2 of 2e-2) | `fp32-caches` (1.80e-2 of 1e-2), `flash-fp32-caches` (1.72e-2 of 1e-2), `f16-caches` and `defaults` (1.27e-1 of 2e-2) |

Of the 9 F16 rows 1 passes and 8 fail. The greedy continuation is identical in every row, both wrong copies still fail every row, and the script exits with status 1 on all three backends. Metal on the M1 and Vulkan on the Radeon 780M stay deferred by the owner.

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
- **Not compared.** Logits: `llama_logits` needs CMake and the llama.cpp source, which this machine lacked. `-LlamaSource` was not run. The run below at the pinned revision fills both gaps.

**Recorded run at the pinned revision, 1 January 2027.** GlyphRaft `f94616a` plus this record (the script and the export code are unchanged in the record commit `6f59600`, and a rerun there gave the same results), BloodTorch v0.6.2 (`694d7033`), llama.cpp `08b5e678f2` built for the CPU with the owner-approved CMake build (`llama-tokenize.exe` and `llama_logits.exe`; `llama-server.exe` was not built, so the logits path ran), one Windows 11 machine. Command: `pwsh -NoProfile -File verify/gguf_merges.ps1 -LlamaBuild <build-cpu> -LlamaSource <source>`. It ended with status 0.

- **Export.** 219 merges learned from the 15 texts (loss 6.14 to 2.1e-5 in 300 steps). Status 0 with the warning. The checkpoint with tokens 258 and 260 both "abc" gave status 1, `duplicate_token` and no file.
- **Rules.** `-LlamaSource` gave 104 names (`default` and 103 in `src/llama-vocab.cpp`). A made-up name failed to load, so "unknown" means something. None was unknown to this revision. Cases out of 15 with BloodTorch's IDs: 12 for 22 rules, 10 for 61, 9 for 9, 8 for 3 (`default` among them), 7 for 2 (`chameleon` among them) and 1 for 7 (`soprano`, `sarvam-moe` and 5 more). The 22 rules with 12 are `gpt-2`, `mpt`, `phi-2`, `olmo`, `jais`, the six `jina` rules, `roberta-bpe`, `modern-bert`, `exaone4`, `gigachat`, `a.x-4.0`, `mellum`, `trillion` and `granite-docling`, which differ on letters next to digits, underscores and the mix, and `poro-chat`, `gpt3-finnish` and `bloom`, which differ on punctuation, emoji and the mix. The `gpt-2` control matched. No rule of 104 matches every case, so the export names none.
- **Missing rule.** llama.cpp printed "missing pre-tokenizer type, using: 'default'" for the exported file.
- **Logits and greedy.** For 256 IDs the largest logit distance was 2.3e-4 (tolerance 1e-3, largest logit 15.33), and the greedy continuation of the first 64 IDs by 64 tokens was identical, with 12 different tokens. The copy with rows in BloodTorch's order had a distance of 21.3 and a different continuation, and the copy with parallel residuals had 16.6 and a continuation that alternates two tokens. Both failed as they must.
- **Not tested.** Typed text was never expected to match. `llama-server` (`-GreedyOnly`) was not run at this revision. Other operating systems, CUDA and models above the comparison's size were not compared.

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

`llama-quantize` also keeps `output.weight` at `Q8_0` or `Q6_K` in the 4- and 5-bit types. So the types of the mixes (`Q4_K_M`, `Q5_K_M`) name the bulk of the tensors only. Only `Q8_0`, `Q6_K`, `Q5_0`, `Q4_0`, `Q4_1` and `Q4_K_M` were run, at widths 32, 64 and 256. The other rows (`Q5_1`, `Q5_K`, `Q4_K`, `Q3_K`, `Q2_K`) and the widths in between, such as 128, follow from llama.cpp's block sizes and were not run. The fallback types of `Q3_K` and `Q2_K` were not observed. The position table stays FP32: the counts below (10 quantized tensors for 2 layers, 18 for 4) leave it out. The script prints the types each copy got.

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

The script also reports how many of the first 64 greedy tokens agree, without a threshold, and runs two controls. BloodTorch's own logits must pass the FP32 class and a copy that differs at one logit must fail it, and the `Q4_0` copy must fail the `Q8_0` class. Without the second, thresholds that nothing can fail would pass. Only the logit distance is exercised by it: the best-token share was 1.0 for every copy and the bent logit moved it by 1 of 256 positions, so the `top1` values 0.90, 0.98 and 0.99 were never tested and no run shows that they would catch a wrong copy. The second gates only the large model. On the small one a pass is reported and does not stop the run, because its 4-bit copy may lie inside the 8-bit thresholds.

The models are generated and trained briefly on one sentence, as in the [check above](#llamacpp): a **small** one with 2 layers and width 64, and a **large** one with 4 layers and width 256 (3.2 million parameters), both trained until the loss is below 1e-4. A third, untrained model of width 32 is only quantized, to see which types apply. The trained 1B weights that [GlyphRaft #12](https://github.com/tribaxat/glyphraft/issues/12) names for the large comparison do not exist yet ([BloodTorch #139](https://github.com/tribaxat/blood-torch/issues/139)). Quantization error depends on the outliers of trained weights, so the large model here says little about a real 1B model.

```powershell
cmake --build runs\gguf-check --config Release --target llama_logits llama-quantize --parallel 8
pwsh -NoProfile -File verify/quantized.ps1 -LlamaBuild runs\gguf-check
```

### Results of quantized copies

**Recorded run, 1 January 2027, one Windows 11 machine, CPU only.** GlyphRaft `cb54c86` plus the fix of the tensor-type report in `verify/quantized.ps1` (the same run gave the same numbers before it), BloodTorch v0.6.2 (`694d7033`), llama.cpp `08b5e678f21599aaee453a555ee0007fb18d773e` built with Visual Studio 2022 Build Tools for CPU (`llama_logits` and `llama-quantize`). Command: `pwsh -NoProfile -File verify/quantized.ps1 -LlamaBuild <build folder>`, which calls `llama-quantize <export>.gguf <copy>.gguf <type> 1` and `llama_logits <copy>.gguf ids.txt ... 64 64 ...` for each copy. The thresholds above were committed before this run. The run was repeated once with the same numbers.

**The declared thresholds failed once: the `Q5_0` copy of the small model.** Its largest logit distance was 0.100 of the largest logit against the declared 0.05, and the script stopped with "Outside the declared thresholds: small Q5_0". The thresholds were not changed. **The script therefore ends with exit status 1 on this machine, and that is expected until the owner picks a class for this row.** Giving it its own class would be a change made after a failure, and the text would say so. Every other copy passed, and the best token was the same at all 256 positions for all copies of both models, with all 64 greedy tokens equal.

| Model | Type | Tensors (count and type) | Fallbacks | File bytes | Largest logit distance | Relative | Class |
| --- | --- | --- | --- | --- | --- | --- | --- |
| small | FP32 | all | 0 | 538,048 | 1.1e-4 | 6.9e-6 | pass |
| small | `Q8_0` | 10 `Q8_0` | 0 | 153,344 | 0.275 | 0.017 | pass |
| small | `Q6_K` | 2 `Q6_K`, 8 `Q8_0` | 7 | 145,408 | 0.256 | 0.016 | pass |
| small | `Q5_0` | 9 `Q5_0`, 1 `Q8_0` | 1 | 110,304 | 1.603 | 0.100 | **fail** (0.05) |
| small | `Q4_0` | 9 `Q4_0`, 1 `Q8_0` | 1 | 95,968 | 1.873 | 0.117 | pass |
| small | `Q4_1` | 9 `Q4_1`, 1 `Q8_0` | 1 | 103,136 | 1.249 | 0.078 | pass |
| small | `Q4_K_M` | 1 `Q4_K`, 6 `Q5_0`, 1 `Q6_K`, 2 `Q8_0` | 7 | 115,040 | 1.421 | 0.089 | pass |
| large | FP32 | all | 0 | 13,171,936 | 1.1e-4 | 5.3e-6 | pass |
| large | `Q8_0` | 18 `Q8_0` | 0 | 3,546,016 | 0.143 | 0.007 | pass |
| large | `Q6_K` | 18 `Q6_K` | 0 | 2,752,288 | 0.461 | 0.023 | pass |
| large | `Q5_0` | 17 `Q5_0`, 1 `Q6_K` | 0 | 2,325,760 | 0.721 | 0.036 | pass |
| large | `Q4_0` | 17 `Q4_0`, 1 `Q6_K` | 0 | 1,924,320 | 1.847 | 0.093 | pass |
| large | `Q4_1` | 17 `Q4_1`, 1 `Q6_K` | 0 | 2,125,024 | 0.789 | 0.040 | pass |
| large | `Q4_K_M` | 13 `Q4_K`, 5 `Q6_K` | 0 | 2,160,864 | 1.277 | 0.064 | pass |

Controls: BloodTorch's own logits passed the FP32 class with distance 0, and a copy with one logit set to 100 failed it (the best token differed at 1 of 256 positions and the distance was 5 to 6 times the largest logit). The `Q4_0` copy failed the `Q8_0` class for both models (relative 0.117 and 0.093 against 0.02). The small model's `Q5_0` copy is worse than its 4-bit `Q4_1` copy, so the declared class of 5 bits was too tight for a model of 2 layers and width 64 trained on one sentence, and its outliers decide more than the bit count. Whether to give it its own class is the owner's decision.

Width 32 (untrained, quantized only): `Q8_0` gave 6 `Q8_0`. `Q6_K` gave 6 `Q8_0` with 5 fallbacks, `Q5_0`, `Q4_0` and `Q4_1` gave 5 weight matrices the named type and `output.weight` `Q8_0` with 1 fallback, and `Q4_K_M` gave 3 `Q5_0` and 3 `Q8_0` with 5 fallbacks. So at width 32 the 256-value types do not apply at all, at width 64 they apply to `ffn_down` only (2 `Q6_K` tensors in the small model), and at width 256 they apply to every matrix. Each copy's size shrank from 13.2 MB (FP32) to 3.5 MB (`Q8_0`) and 1.9 MB (`Q4_0`) for the large model.

What this says: on these models the best token stayed the same for every type at the 256 training positions, which cannot separate types (see above), so 4-bit copies kept the greedy text on that text, and the logits moved by up to 2 of 20 for `Q4_0`. It does not say how a real model behaves. Both models are tiny, trained on one sentence, and their weights have few outliers, and the text is the training text. The trained-1B row **is blocked** by [BloodTorch #139](https://github.com/tribaxat/blood-torch/issues/139): no such weights exist yet.

Before the thresholds were written, a quick look with a different installed `llama-quantize` and `llama-perplexity` on exports of these two models was made. It compared copies with llama.cpp, not with BloodTorch, its commands, input and numbers were not recorded, so **no figure from it is given here** and it does not count as the comparison. The 4-bit and 5-bit thresholds were informed by data on the same models and are not blind.
