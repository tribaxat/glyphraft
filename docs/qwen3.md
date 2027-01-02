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
| Use | Checking and reading tensors | Tokenizer, inference and training. The pinned BloodTorch v0.6.2 has no runtime for this model |

General Qwen support ([#5](https://github.com/tribaxat/glyphraft/issues/5)) stays closed. This import belongs to [#21](https://github.com/tribaxat/glyphraft/issues/21).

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

## Verification

```powershell
pwsh -NoProfile -File build.ps1          # all tests, no Python
.tools\bin\blood.exe test -k qwen3       # these tests, after the session setup in AGENTS.md
```

The tests in [qwen3_tests.blood](../qwen3_tests.blood) generate all Qwen3 configurations, indexes and shards, and need no download, Python or PyTorch. One case uses a file of the repository: the link check of a relative folder resolves `fixtures/gpt2-tiny/config.json` and fails if it is absent. Every check is exact, so no tolerance applies.

- **Sharded fixture.** `qwen3_source()` builds 24 tensors in 3 shards: 2 layers, width 20, 4 query heads, 2 shared heads of width 8, hidden width 24 and 40 tokens. Its 7,652 BF16 values have the bits 0, 1, 2 and so on in file order, 15,304 bytes in total. That formula and the table `qwen3_tiny_table()` identify the fixture. Each tensor is read back from its shard and compared byte by byte.
- **Refusals.** Missing, repeated, misplaced and unknown tensors, out-of-range offsets, cut and extended files, unsafe paths, irregular shard names, wrong types and wrong shapes, each beside a valid control. The shapes include keys without grouping, a norm over all heads and a transposed projection.
- **Links.** The package cannot create a symbolic link, so the filesystem layer in [safetensors_files_tests.blood](../safetensors_files_tests.blood) simulates one: the second shard resolves to and opens a file in another folder. That target is a valid shard with one changed byte. The same folder with the regular file is the control. A link made by the operating system is not tested. The comparison of resolved paths is also tested on text alone, with Windows and POSIX paths, for the same name in the folder, for other folders and names, and for a POSIX file beside the folder whose name contains a backslash.
- **Real dimensions.** Headers for all 398 tensors in 3 shards are built as text, without payload, and pass the same functions with the pinned configuration. The names and shapes come from a separate table in the tests.

The small fixture passes through the private function behind `Qwen3.open`, which takes the expected configuration. The public function accepts the pinned model only, and a test confirms that it refuses the fixture.

### Recorded runs

All with the sharded fixture described above and exact comparisons.

| Commit | Command | Exit code | Time | Result |
| --- | --- | ---: | ---: | --- |
| `e5184613aa840f21b2fc942a4864c5d6e4e59904` | `pwsh -NoProfile -File build.ps1` | 0 | 71.2 s | 142 tests executed, 142 passed, 0 failed, 0 skipped |
| `375af182a3982542a8c9c5697a47db755661e88d` | `pwsh -NoProfile -File build.ps1` | 0 | 86.4 s | 142 tests executed, 142 passed, 0 failed, 0 skipped |
| `ea9ef9442e58269d823fedceff006e0c17f0b138` | `pwsh -NoProfile -File build.ps1` | 0 | 85.5 s | 139 tests executed, 139 passed, 0 failed, 0 skipped |
| `ea9ef9442e58269d823fedceff006e0c17f0b138` | The tests this import added, run alone by the project's coordinator | 0 | 5.0 s | 14 tests executed, 14 passed, 0 failed, 0 skipped |

Reviews found faults that these passing runs did not show:

- In `ea9ef94` a linked shard was followed and a class of another family in `architectures` was ignored. `375af18` has both checks.
- In `375af18` the link check took a backslash for a separator on every system. On POSIX it therefore accepted a link to a file beside the folder, such as `/models\config.json`. `e518461` has the separator rule [above](#links) and its tests.

Not verified: the configuration, tensor names and shapes against the published model files. That needs the files of the model, and no test here downloads them.
