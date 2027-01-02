# Qwen3-4B import

`Qwen3.open` checks a local folder that holds the dense text model Qwen3-4B in sharded safetensors files. It returns an inventory: the place of every tensor, with its name, type and shape confirmed. `Qwen3.entry` then reads one tensor at a time. Files are untrusted data, and nothing in them is executed.

```blood
let m = glyphraft.Qwen3.open("path/to/qwen3-4b")?
let table = m.entry(0)?   // model.embed_tokens.weight as BF16 bytes
```

## What works

| Area | Supported | Refused or missing |
| --- | --- | --- |
| Model | The one configuration below | Every other size and family, including mixture-of-experts and vision models |
| Files | `config.json`, `model.safetensors.index.json` and the shards it names | An unsharded `model.safetensors`. Any other file is never opened, also an extra shard that the index does not name |
| Weights | BF16, returned as stored | F16, F32 and quantized weights. BF16 is not converted to F32 |
| Prompts | Token IDs of text and of [conversations with tools](#chat-template), from `tokenizer_config.json`, `vocab.json` and `merges.txt` | Another chat template, [text that NFC could change](#text-that-is-refused), and a `tokenizer.json` or `chat_template.jinja` that [says something else](#other-definitions-in-the-folder) |
| Use | Checking and reading tensors, and building prompts | Inference and training. The pinned BloodTorch v0.6.2 has no runtime for this model |

General Qwen support ([#5](https://github.com/tribaxat/glyphraft/issues/5)) stays closed. The tensor inventory belongs to [#21](https://github.com/tribaxat/glyphraft/issues/21), the tokenizer and the chat template to [#22](https://github.com/tribaxat/glyphraft/issues/22).

## Configuration

`qwen3_4b()` in `qwen3.blood` is the pinned configuration. Each setting must be present with exactly this value.

| Key | Value | Key | Value |
| --- | --- | --- | --- |
| `model_type` | `qwen3` | `rms_norm_eps` | 1e-6, compared as F32 |
| `num_hidden_layers`, `max_window_layers` | 36 | `rope_theta` | 1000000, as an integer |
| `hidden_size` | 2560 | `hidden_act` | `silu` |
| `intermediate_size` | 9728 | `torch_dtype` | `bfloat16` |
| `num_attention_heads` | 32 | `tie_word_embeddings` | `true` |
| `num_key_value_heads` | 8 | `attention_bias`, `use_sliding_window` | `false` |
| `head_dim` | 128 | `rope_scaling`, `sliding_window` | `null` |
| `max_position_embeddings` | 40960 | `bos_token_id` | 151643 |
| `vocab_size` | 151936 | `eos_token_id` | 151645 |
| `architectures` | `["Qwen3ForCausalLM"]` | | |

`attention_dropout`, `initializer_range`, `transformers_version` and `use_cache` are ignored. Any other key fails with `Unknown`, for example `num_experts` or `vision_config` under the dense `model_type`.

The family is judged before all other settings, from `model_type` and from every class in `architectures`. The first one that is not the dense model fails with `Architecture`, which carries the declared name and the reason. A dense `model_type` therefore does not excuse a class of another family, and the dense class does not excuse a second one.

The reason follows from the declared name. The same rules apply to `model_type` and to a class, upper and lower case count, and the first matching row decides. `qwen3_vl_moe` is therefore `Vision`.

| Reason | The name contains | Examples |
| --- | --- | --- |
| `Vision` | `_vl`, `VL`, `omni` or `Omni` | `qwen3_vl`, `Qwen3VLForConditionalGeneration` |
| `MixtureOfExperts` | `moe`, `Moe`, `qwen3_next` or `Qwen3Next` | `qwen3_moe`, `Qwen3MoeForCausalLM` |
| `OtherFamily` | None of these | `qwen2`, `llama`, `Qwen3ForSequenceClassification` |

An `architectures` value that is no list of names, is empty or repeats the dense class fails with `Unsupported`.

The tests hold the same values as text. They show that the parser enforces the table, not that the table equals a published file. Compare it with the `config.json` of the model you use.

## Tensors

The model has 398 tensors. Matrices are stored as [outputs, inputs], the order BloodTorch uses for its own weights, so none is transposed.

| Tensor | Shape | Note |
| --- | --- | --- |
| `model.embed_tokens.weight` | [151936, 2560] | Also the output projection |
| `model.layers.N.self_attn.q_proj.weight` | [4096, 2560] | 32 heads of 128 channels |
| `model.layers.N.self_attn.k_proj.weight`, `v_proj.weight` | [1024, 2560] | 8 heads, each shared by 4 query heads |
| `model.layers.N.self_attn.o_proj.weight` | [2560, 4096] | |
| `model.layers.N.self_attn.q_norm.weight`, `k_norm.weight` | [128] | One gain per channel of a head, the same for all heads |
| `model.layers.N.mlp.gate_proj.weight`, `up_proj.weight` | [9728, 2560] | |
| `model.layers.N.mlp.down_proj.weight` | [2560, 9728] | |
| `model.layers.N.input_layernorm.weight`, `post_attention_layernorm.weight` | [2560] | |
| `model.norm.weight` | [2560] | |

The shapes give 4,022,468,096 parameters and 8,044,936,192 bytes. The token table counts once. A `lm_head.weight` is refused with `TiedOutput` even if it is a copy, because checking that would mean reading both tables.

## Order of the checks

Every step finishes before the next one starts. Payload memory is allocated only by `Qwen3.entry`. Each file must pass the [link check](#links) before it is opened.

1. `config.json`, at most 1 MiB and 16 levels deep.
2. `model.safetensors.index.json`, at most 1 MiB and 2 levels deep. It has exactly `metadata` with `total_size` and `weight_map`.
3. Each path is a plain file name of ASCII letters, digits, `-`, `_` and `.`. Separators, drives, streams, `..` and a leading dot fail with `UnsafePath`.
4. The names are exactly the 398 tensors, once each, and `total_size` is the sum from the shapes.
5. The shards are `model-I-of-N.safetensors` with every I from 1 to N, otherwise `ShardName`. Both numbers have five decimal digits, padded on the left with zeros. The last of ten shards is `model-00010-of-00010.safetensors`.
6. For each shard, the [safetensors rules](safetensors.md#validation-order): ranges without gap or overlap that end exactly at the end of the file, at most 16 GiB for each file and 4 GiB for each tensor.
7. Each shard holds exactly the tensors that the index places there, in BF16 and with the shapes above.

| Error | Cause |
| --- | --- |
| `Architecture` | `model_type` or `architectures` declares another model family |
| `LinkedFile` | A file of the folder is a link |
| `IndexJson`, `IndexNotObject` | The index is no JSON object |
| `IndexTooLong` | Index text over 1 MiB. `Qwen3.open` already refuses such a file with `IoError` |
| `IndexField` | A missing, repeated, unknown or mistyped field of the index |
| `UnsafePath`, `ShardName` | A path outside the folder or an irregular set of shards |
| `TotalSize` | `total_size` differs from the size of the model |
| `Missing`, `Unknown` | A tensor is absent from the index or its shard, or is not part of the model |
| `Duplicate` | The index names a tensor twice |
| `Misplaced` | A shard holds a tensor that the index places in another one. A second copy in another shard ends here |
| `Type`, `Shape`, `TiedOutput` | The tensor does not fit the model |

Settings fail with `ConfigError`, damaged shards with `SafetensorsError`, and a missing file or an oversized `config.json` or index with `IoError`. A tensor twice in one shard is a `Duplicate` of `SafetensorsError`.

### Links

`config.json`, the index and each shard must be files of the folder itself. Before one is opened, the filesystem resolves the folder and the file. The result must be the same name directly in the resolved folder, otherwise the file is refused with `LinkedFile`. `Qwen3.entry` repeats this before it reads a tensor.

- Every link is refused, also one that stays inside the folder. A model folder made of links, such as a download cache, must be copied to real files first.
- The folder itself may be reached through a link.
- A hard link is an ordinary file of the folder and is not noticed.
- A backslash separates folders only on Windows, recognized by a resolved folder that starts with a drive or a backslash. Elsewhere it is part of a name, so a link from `/models/config.json` to the file `/models\config.json` is refused.
- On Windows the file name on disk must have the same case as in the index if the system resolves it to the stored case.

### Changes while in use

The files must not change while the inventory is in use. A link that replaces a file between the check and the opening is not noticed. `Qwen3.entry` refuses a shard whose size changed and does not notice other changes, see [streaming](safetensors.md#streaming). It does not search for NaN or infinite values.

## Tokenizer

`Qwen3Tokenizer.load` reads `tokenizer_config.json` (at most 1 MiB), `vocab.json` and `merges.txt` (at most 16 MiB each). It then compares [other definitions in the folder](#other-definitions-in-the-folder) with them. The [link check](#links) applies to every file it opens. The IDs are the model's own, so an ID is the row of `model.embed_tokens.weight`.

```blood
let t = glyphraft.Qwen3Tokenizer.load("path/to/qwen3-4b")?
let ids = t.encode("Hello")?        // plain text, never a control token
let bytes = t.decode(ids)?
```

| Function | Meaning |
| --- | --- |
| `encode` | Plain text. A spelled `<\|im_end\|>` gives the tokens of its characters |
| `encode_control` | Text in which a spelled added token is that token, as most other programs read it by default. Do not use it for text from someone else |
| `chat` | Renders a conversation and encodes it, see [below](#chat-template) |
| `decode` | The bytes of the tokens. Added tokens are spelled out. IDs after the last added token are padding rows and fail with `TokenId` |

- **Vocabulary and merges.** 151,643 tokens: 256 bytes and 151,387 merge products. Four things are as for the [GPT-2 files](gpt2.md#tokenizer): the byte alphabet, the syntax of `merges.txt`, the check that each token is a byte or the product of exactly one earlier merge, and the [limits](gpt2.md#limits) for these two files and their decoded bytes. They fail with the same `TokenizerError`. The rest of that guide does not apply: Qwen3 splits text in another way, requires NFC, keeps `<|endoftext|>` out of `vocab.json`, and `encode` returns the file's IDs without a second numbering.
- **Added tokens.** The 26 tokens from `<|endoftext|>` (151643) to `</think>` (151668) must each have their ID, text and flags. Otherwise `AddedToken` names the ID. All 26 are control tokens here, also `<think>`, `<tool_call>` and `<tool_response>`, which the file does not mark as special. That mark changes only what a decoder hides.
- **Split.** The pattern of Qwen3, which differs from GPT-2's: any single mark or space joins the word after it, every digit is a piece, line breaks end white space, and contractions count in upper case too. BloodTorch's encoder has only GPT-2's pattern, so the split and the merge loop are in `qwen3_tokenizer.blood`. Which characters are letters and numbers is still BloodTorch's answer.
- **Limit.** 1 MiB for one text, one rendered prompt, and the given text of one tool or `.Json` argument, otherwise `TooLong`. Each part of a prompt is checked before it is copied, so a long conversation stops at the first part that does not fit. `length` then counts up to that place and not the whole prompt. The time for one unbroken word grows with the square of its length.

`tokenizer_class` must be `Qwen2Tokenizer`. That name stands for the split, NFC and the byte alphabet. `chat_template` and `eos_token` (`<|im_end|>`) are required too. `pad_token`, `bos_token`, `unk_token`, `errors`, `add_bos_token`, `add_prefix_space`, `clean_up_tokenization_spaces` and `split_special_tokens` may be absent and have one accepted value each. `additional_special_tokens` may be absent, empty or list any of the 26 added tokens. `model_max_length` is ignored. Any other key fails with `Unknown`.

### Other definitions in the folder

Other programs may read the tokenizer and the template from files that repeat them. `Qwen3Tokenizer.load` compares these files if they exist, so the same folder cannot give other IDs or another prompt there.

| File | Rule | Error |
| --- | --- | --- |
| `chat_template.jinja`, at most 1 MiB | The supported template, character by character, without a line feed at the end | `Template` |
| `additional_chat_templates` | Refused, because a template for prompts with tools can replace the checked one | `Definition` |
| `tokenizer.json`, at most 16 MiB | The same tokenizer, see below | `Definition` with the part that differs, for example `pre_tokenizer` or `model.merges` |

`tokenizer.json` must have the NFC normalizer, the split by `QWEN3_SPLIT` followed by the byte alphabet, the 26 added tokens in ID order, and a BPE model with the same vocabulary and the same merges in the same order. A merge may be one string or a pair. Truncation, padding, dropout, an unknown token, byte fallback and ignored merges must be off. The post-processor must be absent, `null` or `ByteLevel`, and the decoder `ByteLevel`. Their flags and `trim_offsets` change no ID and are not compared. An unknown or repeated key is refused. Damaged JSON gives the part `syntax`.

No other file is opened. `Qwen3Tokenizer.parse` takes the three main files as bytes and sees nothing else, so a caller who uses it must check the other files.

### Text that is refused

Qwen3's tokenizer normalizes text to NFC first. The package has no normalizer, so it accepts only text that NFC returns unchanged and refuses the rest with `Normalization` and the place of the first doubtful byte. Nothing is encoded differently in silence. Normalize the text to NFC before the call.

- **Accepted.** Latin, Greek, Cyrillic, Armenian, Georgian, Hebrew letters, Arabic with vowel signs in canonical order, Devanagari, Thai, Chinese, Japanese, Yi, Hangul syllables, punctuation, symbols and emoji. Accented letters must be single characters.
- **Refused although NFC.** Scripts that are not on the list, such as Bengali and Tamil, Hebrew vowel points, and every separate accent from U+0300 to U+036F. The list is `combining_class` in `qwen3_tokenizer.blood`.
- **Long s.** `ſ` (U+017F) after an apostrophe fails with `CaseFold`, because regex engines disagree whether it is the contraction `'s`.

## Chat template

`chat` renders messages as the chat template of Qwen3 does. The template in the file is compared with `qwen3_template()` character by character and never executed. Any other text fails with `Template` and the CRC32 of what was found, so a changed prompt format cannot pass as this one.

```blood
let messages = [glyphraft.ChatMessage { role: .User, content: "Hi" }]
let p = t.chat(messages,[],glyphraft.ChatOptions { thinking: false })?
// p.text, p.ids and p.text_is_exact
```

- **Messages.** Roles are system, user, assistant and tool. An assistant message may have `reasoning` and `calls`. In another role they fail with `Dropped`, because the template would leave them out. An empty conversation fails with `NoMessages`.
- **Reasoning.** As in the template, the reasoning of answers before the last question is left out. A `<think>` block in the text of an assistant counts as reasoning if `reasoning` is absent. With several blocks, the reasoning ends at the first `</think>` and the answer starts after the last one. The text between them is left out. A block without `</think>` is answer text.
- **Written tool results.** The last question is the last user message. The template makes one exception: it takes a user message that starts with `<tool_response>` and ends with `</tool_response>` for a tool result and keeps the reasoning before it. Typed text would then decide which reasoning enters the prompt, so such a message fails with `ToolResult`. Use the role tool for a result. The tags anywhere else in a message are ordinary text.
- **Tools.** Each tool is the text of one JSON object. An empty list gives a prompt without tools. Tools and `.Json` arguments are written as Python's `json.dumps` writes them, with the keys in their order. `.Raw` arguments are written as they are.
- **JSON that is refused.** Syntax errors (`Json`), a repeated key (`JsonKey`), more than 64 levels (`JsonDepth`), and numbers that Python may write in another way (`JsonNumber`), such as `1e5` or `1.50`.

### Control tokens and literal text

Control tokens come from the template only. Message text, tool descriptions, call names and arguments are always literal: a user who writes `<|im_end|>` gets ten ordinary characters and cannot end the turn. Template and message text between two control tokens are still split together, so the IDs of ordinary messages are those of the whole rendered text.

Programs that take the rendered text and parse control tokens in it read such a message differently. `text_is_exact` says whether `p.text` gives the same IDs there. If it is false, pass `p.ids`, or refuse the message.

## Verification

```powershell
pwsh -NoProfile -File build.ps1          # all tests, no Python
.tools\bin\blood.exe test -k qwen3       # these tests, after the session setup in AGENTS.md
```

### Tokenizer and chat

The tests in [qwen3_tokenizer_tests.blood](../qwen3_tokenizer_tests.blood) and [qwen3_chat_tests.blood](../qwen3_chat_tests.blood) generate their files in memory and need no download, Python or PyTorch. All comparisons are exact, so no tolerance applies.

- **Small fixtures.** `qwen3_files(merges)` is the byte alphabet in GPT-2's order followed by the given merges. `SAMPLE` has five merges and 261 tokens. `qwen3_tokenizer_config(first)` is the configuration with the added tokens from ID `first`. A list apart from the package names them. `qwen3_tokenizer_json(files)` is the matching `tokenizer.json`.
- **Template.** `qwen3_fixture_template()` holds the accepted template a second time, apart from `qwen3_template()`. A change of only one of them fails the tests.
- **Real size.** `qwen3_full_files()` has all 65,536 byte pairs and 85,851 pairs followed by a byte as merges, 151,643 tokens in total. It passes the public function and confirms the IDs 151643 to 151668 of the control tokens that the template uses. Its words are generated, so the IDs of ordinary text are not those of the published model.
- **Split.** Pieces for words, marks, contractions, digits, white space, line breaks, Chinese, Japanese, Devanagari, non-ASCII numbers and emoji, worked out by hand from the pattern.
- **Conversations.** Full expected texts for prompts with and without tools, system messages, tool calls, grouped results, reasoning and multilingual text. The expected IDs come from a separate count of one ID for each byte and each control token. Tags that a message, a tool or a call spells are marked in the expected text and count as bytes, so every ID of a forged prompt is compared too.
- **Refusals.** Changed settings, added tokens, one changed character of the template, damaged vocabularies, a folder with another `tokenizer.json` or template file, text outside NFC, doubtful JSON and written tool results, each beside a valid control.
- **Size.** Prompts at 1 MiB and one byte above it, conversations, answers, reasoning, tools and calls that pass the limit before their end, and about 1 MiB of repeated `<think>` tags as control text and as a message.

The [recorded runs](#recorded-runs) belong to the commits named there.

Not verified: the template text, the split pattern and the settings against the published files of Qwen3-4B, and the IDs and rendered texts against transformers or llama.cpp. That needs the files of the model. If the published template differs in any character, the import refuses it with `Template`.

### Configuration and tensors

The tests in [qwen3_tests.blood](../qwen3_tests.blood) generate all Qwen3 configurations, indexes and shards, and need no download, Python or PyTorch. One case uses a file of the repository: the link check of a relative folder resolves `fixtures/gpt2-tiny/config.json` and fails if it is absent. Every check is exact, so no tolerance applies.

- **Sharded fixture.** `qwen3_source()` builds 24 tensors in 3 shards: 2 layers, width 20, 4 query heads, 2 shared heads of width 8, hidden width 24 and 40 tokens. Its 7,652 BF16 values have the bits 0, 1, 2 and so on in file order, 15,304 bytes in total. That formula and the table `qwen3_tiny_table()` identify the fixture. Each tensor is read back from its shard and compared byte by byte.
- **Refusals.** Missing, repeated, misplaced and unknown tensors, out-of-range offsets, cut and extended files, unsafe paths, irregular shard names, wrong types and wrong shapes, each beside a valid control. The shapes include keys without grouping, a norm over all heads and a transposed projection.
- **Links.** The package cannot create a symbolic link, so the filesystem layer in [safetensors_files_tests.blood](../safetensors_files_tests.blood) simulates one: the second shard resolves to and opens a file in another folder. That target is a valid shard with one changed byte. The same folder with the regular file is the control. A link made by the operating system is not tested. The comparison of resolved paths is also tested on text alone, with Windows and POSIX paths, for the same name in the folder, for other folders and names, and for a POSIX file beside the folder whose name contains a backslash.
- **Real dimensions.** Headers for all 398 tensors in 3 shards are built as text, without payload, and pass the same functions with the pinned configuration. The names and shapes come from a separate table in the tests.

The small fixture passes through the private function behind `Qwen3.open`, which takes the expected configuration. The public function accepts the pinned model only, and a test confirms that it refuses the fixture.

### Recorded runs

All with the sharded fixture described above and exact comparisons. `e6c3d78` also has the tokenizer and chat tests with `SAMPLE` and `qwen3_full_files()`. The older commits have no tokenizer.

| Commit | Command | Exit code | Time | Result |
| --- | --- | ---: | ---: | --- |
| `e6c3d78ab2f658f890db0ac9e3226e1cb59e867c` | `pwsh -NoProfile -File build.ps1` | 0 | 24.7 s | 168 tests executed, 168 passed, 0 failed, 0 skipped |
| `e5184613aa840f21b2fc942a4864c5d6e4e59904` | `pwsh -NoProfile -File build.ps1` | 0 | 71.2 s | 142 tests executed, 142 passed, 0 failed, 0 skipped |
| `375af182a3982542a8c9c5697a47db755661e88d` | `pwsh -NoProfile -File build.ps1` | 0 | 86.4 s | 142 tests executed, 142 passed, 0 failed, 0 skipped |
| `ea9ef9442e58269d823fedceff006e0c17f0b138` | `pwsh -NoProfile -File build.ps1` | 0 | 85.5 s | 139 tests executed, 139 passed, 0 failed, 0 skipped |
| `ea9ef9442e58269d823fedceff006e0c17f0b138` | The tests this import added, run alone by the project's coordinator | 0 | 5.0 s | 14 tests executed, 14 passed, 0 failed, 0 skipped |

Reviews found faults that these passing runs did not show:

- In `ea9ef94` a linked shard was followed and a class of another family in `architectures` was ignored. `375af18` has both checks.
- In `375af18` the link check took a backslash for a separator on every system. On POSIX it therefore accepted a link to a file beside the folder, such as `/models\config.json`. `e518461` has the separator rule [above](#links) and its tests.
- In `e6c3d78` a user message written as a tool result kept old reasoning, a different `tokenizer.json` or `chat_template.jinja` went unnoticed, the prompt limit came after all copies, and the search for control tokens read the rest of the text again for each name. The tests did not compare every ID of a forged prompt and took the template fixture from the package. The commit after it has the rules in this guide.

Not verified: the configuration, tensor names and shapes against the published model files. That needs the files of the model, and no test here downloads them.
