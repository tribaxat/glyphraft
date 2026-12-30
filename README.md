# GlyphRaft

Convert local model weights, configurations and tokenizers into validated BloodTorch artifacts.

**Project status** — Early. The Blood package reads and writes bounded [safetensors files](docs/safetensors.md) and [imports GPT-2](docs/gpt2.md) for CPU inference with up to 128 tokens. Llama and Qwen are planned. No executable is available yet. For working native GPT training and inference, see [BloodTorch v0.6.2](https://github.com/tribaxat/blood-torch/tree/v0.6.2).

[Roadmap](ROADMAP.md) · [Open issues](https://github.com/tribaxat/glyphraft/issues) · [Ecosystem plan](https://github.com/tribaxat/blood-torch/issues/2)

## First milestone

Round-trip a generated safetensors file, then import a tiny GPT-2 model and compare tokens and logits.

Start with [GlyphRaft #1](https://github.com/tribaxat/glyphraft/issues/1). Check its blocking links before implementation. The work contributes to the [v0.6 ecosystem milestone](https://github.com/tribaxat/blood-torch/issues/20).

## Project boundary

Own format readers, architecture mapping and tokenizer conversion. Keep the runtime and optimizer independent of model hubs and downloads.

BloodTorch owns [adapter training](https://github.com/tribaxat/blood-torch/issues/41). [Hearthwit](https://github.com/tribaxat/hearthwit) consumes validated models for local inference. [Stowfinch](https://github.com/tribaxat/stowfinch) packages the result.

## Name

A glyph represents information. A raft carries it across a boundary, much as this project carries models between formats.

## Related projects

[BloodTorch](https://github.com/tribaxat/blood-torch) · [FuseKiln](https://github.com/tribaxat/fusekiln) · [Hearthwit](https://github.com/tribaxat/hearthwit) · [Stowfinch](https://github.com/tribaxat/stowfinch) · [QueueHelm](https://github.com/tribaxat/queuehelm)

## License

[MIT](LICENSE)
