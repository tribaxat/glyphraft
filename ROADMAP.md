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
| [GlyphRaft #4](https://github.com/tribaxat/glyphraft/issues/4) | Qualify one named Llama variant with a generated fixture | [GlyphRaft #3](https://github.com/tribaxat/glyphraft/issues/3) |
| [GlyphRaft #5](https://github.com/tribaxat/glyphraft/issues/5) | Qualify one named Qwen variant with a generated fixture | [GlyphRaft #3](https://github.com/tribaxat/glyphraft/issues/3) |

The links above show direct prerequisites, including completed work. GitHub tracks current status and blocking relationships. Downstream work includes [BloodTorch #41](https://github.com/tribaxat/blood-torch/issues/41), [Hearthwit #1](https://github.com/tribaxat/hearthwit/issues/1), [Hearthwit #3](https://github.com/tribaxat/hearthwit/issues/3), [BloodTorch #46](https://github.com/tribaxat/blood-torch/issues/46), [Stowfinch #1](https://github.com/tribaxat/stowfinch/issues/1), [Hearthwit #4](https://github.com/tribaxat/hearthwit/issues/4).

## Validation

Compare IDs, logits and greedy output for a generated GPT-2 fixture before qualifying each Llama or Qwen variant separately.

Use generated or redistributable fixtures and keep the required path Python-free. Include the exact revision, commands, dependency versions, tests and failure cases. For performance claims record hardware, input hashes, timing boundaries, individual trials and quality checks. Keep private data, weights and local paths out of commits.

[All ecosystem milestones](https://github.com/tribaxat/blood-torch/milestones) · [Contribution guide](https://github.com/tribaxat/blood-torch/blob/v0.6.1/CONTRIBUTING.md)
