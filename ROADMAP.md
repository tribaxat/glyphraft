# GlyphRaft roadmap

This is the [v0.6.0 planning milestone](https://github.com/tribaxat/glyphraft/milestone/1) in the BloodTorch ecosystem. The milestone describes integration goals. Independent releases have no scheduled date.

## Planned interface

- **Inputs** — Local tensor files, model configuration, vocabulary, special tokens and license metadata.
- **Output** — Validated tensors, explicit layout mappings and a reproducible tokenizer identity for the native runtime.
- **Constraint** — Never execute code supplied by a model. Keep external weights out of the repository.

## Implementation order

| Issue | Deliverable | Direct prerequisites |
| --- | --- | --- |
| [GlyphRaft #1](https://github.com/tribaxat/glyphraft/issues/1) | Read and write bounded safetensors files in Blood | [BloodTorch #24](https://github.com/tribaxat/blood-torch/issues/24) |
| [GlyphRaft #2](https://github.com/tribaxat/glyphraft/issues/2) | Map external model configurations and tokenizer identities | [BloodTorch #25](https://github.com/tribaxat/blood-torch/issues/25), [GlyphRaft #1](https://github.com/tribaxat/glyphraft/issues/1) |
| [GlyphRaft #3](https://github.com/tribaxat/glyphraft/issues/3) | Import a tiny GPT-2 fixture and prove prediction parity | [BloodTorch #32](https://github.com/tribaxat/blood-torch/issues/32), [GlyphRaft #2](https://github.com/tribaxat/glyphraft/issues/2) |
| [GlyphRaft #6](https://github.com/tribaxat/glyphraft/issues/6) | Export BloodTorch models to Hugging Face and GGUF files | [GlyphRaft #1](https://github.com/tribaxat/glyphraft/issues/1), [GlyphRaft #3](https://github.com/tribaxat/glyphraft/issues/3) |
| [GlyphRaft #7](https://github.com/tribaxat/glyphraft/issues/7) | Write a byte-level BloodTorch model as GGUF and match llama.cpp | [GlyphRaft #3](https://github.com/tribaxat/glyphraft/issues/3) |
| [GlyphRaft #8](https://github.com/tribaxat/glyphraft/issues/8) | Keep token IDs identical in llama.cpp for models with BPE merges | [GlyphRaft #7](https://github.com/tribaxat/glyphraft/issues/7) |
| [GlyphRaft #9](https://github.com/tribaxat/glyphraft/issues/9) | Check GGUF exports with llama.cpp's default settings and on GPUs | [GlyphRaft #7](https://github.com/tribaxat/glyphraft/issues/7) |
| [GlyphRaft #10](https://github.com/tribaxat/glyphraft/issues/10) | Compare larger and longer GGUF exports with llama.cpp | [GlyphRaft #7](https://github.com/tribaxat/glyphraft/issues/7) |
| [GlyphRaft #11](https://github.com/tribaxat/glyphraft/issues/11) | Run the GGUF check on Linux and macOS and decide about CI | [GlyphRaft #7](https://github.com/tribaxat/glyphraft/issues/7) |
| [GlyphRaft #12](https://github.com/tribaxat/glyphraft/issues/12) | Compare quantized copies of GGUF exports with BloodTorch | [GlyphRaft #7](https://github.com/tribaxat/glyphraft/issues/7) |

[GlyphRaft #4](https://github.com/tribaxat/glyphraft/issues/4) (Llama) and [#5](https://github.com/tribaxat/glyphraft/issues/5) (Qwen) were closed as not planned on 31 December 2026. Other Blood projects already run those models, and BloodTorch v0.6.2 has no runtime for them.

Both stay closed. The [Qwen3 Model Interchange milestone](https://github.com/tribaxat/glyphraft/milestone/4) covers one pinned dense model instead. Its first step, [GlyphRaft #21](https://github.com/tribaxat/glyphraft/issues/21), validates the [Qwen3-4B configuration and sharded tensor inventory](docs/qwen3.md). Its listed prerequisites are [BloodTorch #155](https://github.com/tribaxat/blood-torch/issues/155) and [GlyphRaft #17](https://github.com/tribaxat/glyphraft/issues/17). The next step, [GlyphRaft #22](https://github.com/tribaxat/glyphraft/issues/22), requires #21 and adds the [tokenizer and the chat template](docs/qwen3.md#tokenizer).

The links above show direct prerequisites, including completed work. GitHub tracks current status and blocking relationships. Downstream work includes [BloodTorch #41](https://github.com/tribaxat/blood-torch/issues/41) and [BloodTorch #46](https://github.com/tribaxat/blood-torch/issues/46). The Hearthwit and Stowfinch issues that depended on this work were archived with their repositories.

## Validation

Compare IDs, logits and greedy output with an independent reference: for GPT-2 import against the generated fixture, and for export against Hugging Face transformers and llama.cpp running the exported files.

Use generated or redistributable fixtures and keep the required path Python-free. Include the exact revision, commands, dependency versions, tests and failure cases. For performance claims record hardware, input hashes, timing boundaries, individual trials and quality checks. Keep private data, weights and local paths out of commits.

[All ecosystem milestones](https://github.com/tribaxat/blood-torch/milestones) · [Contribution guide](https://github.com/tribaxat/blood-torch/blob/v0.6.2/CONTRIBUTING.md)
