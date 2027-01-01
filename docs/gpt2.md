# GPT-2 import

`Gpt2.load` reads a local Hugging Face GPT-2 folder and returns a model that BloodTorch can run on the CPU. `Gpt2.save` writes the folder back. Files are untrusted data: nothing in them is executed, and every check below runs before a model is returned.

```blood
let m = glyphraft.Gpt2.load("path/to/gpt2")?
let ids = m.tokenizer.encode("Hello")
let out = m.state.g.forward(m.state.p,ids,ids.len())   // logits, up to 128 tokens
```

## What works

| Area | Supported | Refused or missing |
| --- | --- | --- |
| Family | `gpt2` with learned positions, `gelu_new` and tied output weights | Every other `model_type` |
| Files | `config.json`, `vocab.json`, `merges.txt`, `model.safetensors` | Any other file is never opened, including `tokenizer.json`, `tokenizer_config.json`, `added_tokens.json` and sharded or pickled weights |
| Weights | F32 | F16, BF16 and quantized weights |
| Context | The first 128 positions | Longer inputs. BloodTorch stores 128 position rows |
| Use | CPU inference | Training and CUDA |

GPT-2 small (124M) fits. Larger GPT-2 models exceed BloodTorch's limit of 130,000,000 parameters for this path.

## Configuration

A setting is supported, ignored or refused. An unknown key fails with `Unknown`, so a new option cannot change predictions unnoticed.

| Key | Rule |
| --- | --- |
| `model_type`, `n_layer`, `n_embd`, `n_head`, `n_positions`, `vocab_size`, `bos_token_id`, `eos_token_id` | Required |
| `n_layer` | 1 to 128 |
| `n_embd`, `n_head` | Width up to 4,096, head width a multiple of 8 |
| `n_positions` | 128 to 1,048,576. `n_ctx` must be equal if present |
| `vocab_size` | 257 to 65,536 |
| `n_inner` | `null` or 4 × `n_embd` |
| `layer_norm_epsilon` | Positive and finite, 1e-5 if absent |
| `activation_function` | `gelu_new` |
| `scale_attn_weights`, `tie_word_embeddings` | `true` |
| `scale_attn_by_inverse_layer_idx`, `reorder_and_upcast_attn`, `add_cross_attention` | `false` |
| `bos_token_id`, `eos_token_id` | Both the ID of the end-of-text token |
| Dropout, initialization, summary head, class labels, cache, dtype labels, `architectures`, `pad_token_id`, `task_specific_params` and version keys | Ignored. The full list is `ignored` in `config.blood` |

The dtype labels are ignored because each tensor states its own type.

## Weights

`Config.weights` lists each tensor with its shape and whether it is transposed. Names may all carry the `transformer.` prefix or all omit it.

| Tensor | Shape in the file | Change |
| --- | --- | --- |
| `wte.weight` | [vocabulary, width] | Rows put in BloodTorch's token order. Also the output projection |
| `wpe.weight` | [positions, width] | First 128 rows |
| `h.N.attn.c_attn`, `attn.c_proj`, `mlp.c_fc`, `mlp.c_proj` `.weight` | [inputs, outputs] | Transposed |
| Biases, `h.N.ln_1`, `h.N.ln_2`, `ln_f` | [size] | None |

The mask buffers `h.N.attn.bias` and `h.N.attn.masked_bias` are skipped without being read, so attention is always causal. `lm_head.weight` is accepted only if it equals `wte.weight` byte for byte. A missing tensor, any other extra tensor, a wrong shape or type, and a NaN or infinite value are refused by name.

## Tokenizer

- **Special tokens.** `<|endoftext|>` is the only one. Text never produces it, so a document cannot forge a boundary. Add ID 256 yourself where you need it.
- **Byte fallback.** All 256 byte tokens must exist, so every text has an encoding.
- **Normalization.** None, and no space is added. A folder that sets `add_prefix_space` in `tokenizer_config.json` gets other IDs here than in Hugging Face, because that file is not read.
- **Merges.** A first line that starts with `#version:` is skipped. Without it, the first line is a merge. Hugging Face's Python tokenizer always drops the first line, so it differs on such a file.
- **Segmentation.** The GPT-2 pattern with Unicode general categories L and N (Unicode 16) and the White_Space property. Newer characters count as punctuation.
- **Numbering.** BloodTorch orders tokens as 256 bytes, `<|endoftext|>`, then merges. `encode` returns these IDs. `Bpe.to_file` gives the file's IDs and `Bpe.from_file` the reverse table.
- **Consistency.** Each token must be a byte, `<|endoftext|>` or the product of exactly one merge whose parts came earlier. IDs must be 0 to n-1, each used once.

`Bpe.encode` calls BloodTorch's encoder, so `m.tokenizer`, `m.state.tok` and BloodTorch's worker give the same IDs. This needs BloodTorch v0.6.2 or later. Earlier versions class some non-ASCII numbers and combining marks as letters.

## Limits

| Input | Limit |
| --- | --- |
| `config.json` | 1 MiB, 16 levels of nesting |
| `vocab.json`, `merges.txt` | 16 MiB each |
| Decoded bytes of all merge tokens | 4 MiB, so short merge lines cannot describe a huge token |
| `model.safetensors` | See [safetensors files](safetensors.md) |
| Parameters | 130,000,000 |

Import holds the file, its tensors and the converted model in memory at the same time. A synthetic model of GPT-2 small size (548 MB) took 2.3 s to import and export and peaked at 1.98 GB on one Windows desktop, in a single run. Encoding time grows with the square of the length of one unbroken word.

## Export

`Gpt2.save` writes the four files with Hugging Face names and layouts, the original token numbering and 128 positions. It refuses a folder that already has one of them. The check comes before the first write, so do not export to one folder from two processes at once: their files could mix. `config.json` is written last, so an interrupted export does not load. `Gpt2.btp1` returns the bytes of a BTP1 file for the BloodTorch CPU worker's `base` field.

The identity fixtures that this import and the [GGUF export](gguf.md) share are in [Interchange fixtures](interchange.md).

## Verification

```powershell
pwsh -NoProfile -File build.ps1               # all tests, no Python
pwsh -NoProfile -File verify/roundtrip.ps1    # export and import in new processes, no Python
python -I verify/gpt2_reference.py check      # optional, regenerates the fixture
python -I verify/gpt2_reference.py selftest   # optional, checks the reference itself
pwsh -NoProfile -File verify/published.ps1 -Model path/to/gpt2 -Python path/to/python.exe   # optional, see below
```

`fixtures/gpt2-tiny` is generated data under this repository's license: 2 layers, width 16, 2 heads, 160 positions and 60 merges. `verify/gpt2_reference.py` wrote it with the Python standard library and shares no code with the package.

- **Tokens.** 106 texts match the reference by piece and by ID, including white space, contractions, combining marks, non-ASCII numbers and the edges of each character class.
- **Logits.** All positions match at lengths 1, 2, 63, 127 and 128 within 1e-4 absolute. The largest measured distance is 6.1e-6 for logits up to 8.1.
- **Greedy output.** 24 tokens from one token and 9 tokens that end at 128 inputs match exactly.
- **Sensitivity.** A missing transpose or a zeroed bias or position table moves logits by more than 0.01, so the comparison notices it.

### Published GPT-2

`verify/published.ps1` compares a downloaded GPT-2 small folder with Hugging Face's own tokenizer and model. It needs a Python with transformers and PyTorch, downloads nothing and is not part of CI. Set `GLYPHRAFT_HF` if the packages are in a separate folder. On 30 December 2026 it was run on one Windows desktop with `openai-community/gpt2` at revision `607a30d`, transformers 5.27.1, tokenizers 0.23.3 and PyTorch 2.16.0.

- **Tokens.** The IDs equal Hugging Face's for every text: all Unicode characters in several contexts, 100,000 random mixtures, 30 edge cases and the source files of this repository. Hugging Face was told to read `<|endoftext|>` as plain text, as GlyphRaft does.
- **Logits.** The best token was the same at every position of 11 sequences of 1 to 128 tokens. The largest distance to PyTorch in 64-bit was 0.0088, for logits up to 339. PyTorch's own 32-bit result was up to 0.0092 away from it. The check allows 0.01.
- **Greedy output.** Four prompts continued to 128 tokens gave the same text.

Not checked: OpenAI's original program.
