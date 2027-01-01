# GlyphRaft

Convert local model weights, configurations and tokenizers into validated BloodTorch artifacts.

**Project status** — Early. The Blood package reads and writes bounded [safetensors files](docs/safetensors.md), reading files of up to 16 GiB one tensor at a time, and [imports GPT-2](docs/gpt2.md) for CPU inference with up to 128 tokens. It [writes BloodTorch models as GGUF files](docs/gguf.md) that llama.cpp runs with matching predictions (logits within 1e-3 with FP32 caches and flash attention off; as [quantized copies](docs/gguf-verification.md#quantized-copies), by measured amounts, with one declared threshold failed; with llama.cpp's default F16 caches and flash attention they moved by up to [1.25e-2 on one model](docs/gguf-verification.md#default-caches-flash-attention-and-gpus), with the same greedy text, and on an RTX 3090 they moved by up to 3.5e-2 with Vulkan and 1.3e-1 with CUDA, outside the tolerances declared for them: 13 of the 15 rows of the backends check fail, and a [heuristic estimate](docs/gguf-verification.md#estimate-for-f16-caches) of 1.38 for the F16 error is information only, not a tolerance), with the `glyphraft-gguf` program, which prints a [machine-readable status line](docs/gguf.md#status-line), or from Blood. The program can be [pinned by tag and hash](docs/release.md) once a release exists. Byte-level models keep typed text exact. With BPE merges the token IDs are kept, but no llama.cpp rule splits text like BloodTorch, so callers pass IDs. [Exporting other BloodTorch models](https://github.com/tribaxat/glyphraft/issues/6) to Hugging Face and GGUF files is planned. Llama and Qwen are not planned, because other Blood projects already run them. For working native GPT training and inference, see [BloodTorch v0.6.2](https://github.com/tribaxat/blood-torch/tree/v0.6.2).

[Roadmap](ROADMAP.md) · [Open issues](https://github.com/tribaxat/glyphraft/issues) · [Ecosystem plan](https://github.com/tribaxat/blood-torch/issues/2)

## First milestone

Round-trip a generated safetensors file, then import a tiny GPT-2 model and compare tokens and logits.

The first three issues are done. [GlyphRaft #1](https://github.com/tribaxat/glyphraft/issues/1) (safetensors files), [#2](https://github.com/tribaxat/glyphraft/issues/2) (configurations and tokenizers) and [#3](https://github.com/tribaxat/glyphraft/issues/3) (GPT-2 import with prediction parity) are merged. The work now follows the [roadmap](ROADMAP.md): the GGUF export and its checks, [#7](https://github.com/tribaxat/glyphraft/issues/7) to [#12](https://github.com/tribaxat/glyphraft/issues/12). The work contributes to the [v0.6 ecosystem milestone](https://github.com/tribaxat/blood-torch/issues/20).

## Project boundary

Own format readers, architecture mapping and tokenizer conversion. Keep the runtime and optimizer independent of model hubs and downloads.

BloodTorch owns [adapter training](https://github.com/tribaxat/blood-torch/issues/41). Exported models are meant for other runtimes such as llama.cpp. Hearthwit and Stowfinch, which were to run and package models, were archived on 31 December 2026.

## Name

A glyph represents information. A raft carries it across a boundary, much as this project carries models between formats.

## Related projects

[BloodTorch](https://github.com/tribaxat/blood-torch). Archived: [FuseKiln](https://github.com/tribaxat/fusekiln) · [Hearthwit](https://github.com/tribaxat/hearthwit) · [Stowfinch](https://github.com/tribaxat/stowfinch) · [QueueHelm](https://github.com/tribaxat/queuehelm)

## License

[MIT](LICENSE). Components linked into `glyphraft-gguf.exe`: [third-party notices](THIRD-PARTY-NOTICES.md).
