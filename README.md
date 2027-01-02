# GlyphRaft

Convert local model weights, configurations and tokenizers into validated BloodTorch artifacts.

**Project status** — Early. The Blood package reads and writes bounded [safetensors files](docs/safetensors.md), reading files of up to 16 GiB one tensor at a time, and [imports GPT-2](docs/gpt2.md) for CPU inference with up to 128 tokens. It [writes BloodTorch models as GGUF files](docs/gguf.md) that llama.cpp runs with matching predictions (logits within 1e-3 with FP32 caches and flash attention off; as [quantized copies](docs/gguf.md#quantized-copies), by measured amounts, with one declared threshold failed; with llama.cpp's default F16 caches and flash attention they moved by up to [1.25e-2 on one model](docs/gguf.md#default-caches-flash-attention-and-gpus), with the same greedy text, and on an RTX 3090 they moved by up to 3.5e-2 with Vulkan and 1.3e-1 with CUDA, outside the tolerances declared for them: 13 of the 15 rows of the backends check fail, and a [heuristic estimate](docs/gguf.md#estimate-for-f16-caches) of 1.38 for the F16 error is information only, not a tolerance), with the `glyphraft-gguf` program, which prints a [machine-readable status line](docs/gguf.md#status-line), or from Blood. The program can be [pinned by tag and hash](docs/release.md) once a release exists.

**Typed text** — A byte-level model gets BloodTorch's token IDs for typed text in llama.cpp only under [two conditions](docs/gguf.md#what-is-lost):

- The text is valid UTF-8. llama.cpp replaces anything else with U+FFFD, which gives other IDs.
- llama.cpp does not parse special tokens in the text. Otherwise it can read a typed `<|endoftext|>` as token 256, where BloodTorch gives its 13 bytes.

With BPE merges the token IDs are kept, but no llama.cpp rule splits text like BloodTorch, so callers pass IDs, and the Blood functions write such a model only with [explicit consent](docs/gguf.md#consent). A host can read all of this from the [compatibility manifest](docs/gguf.md#compatibility-manifest) before anything is written.

**Plans** — [Exporting other BloodTorch models](https://github.com/tribaxat/glyphraft/issues/6) to Hugging Face and GGUF files is planned. For one dense text model, Qwen3-4B, the package [checks the configuration and the sharded tensor inventory](docs/qwen3.md) of a local folder, and [encodes text and conversations with tools](docs/qwen3.md#tokenizer) to its token IDs. It does not run the model yet, and the tokenizer was not compared with the published files. Llama and other Qwen models are not planned, because other Blood projects already run them. For working native GPT training and inference, see [BloodTorch v0.6.2](https://github.com/tribaxat/blood-torch/tree/v0.6.2).

[Roadmap](ROADMAP.md) · [Open issues](https://github.com/tribaxat/glyphraft/issues) · [Ecosystem plan](https://github.com/tribaxat/blood-torch/issues/2)

## First milestone

Round-trip a generated safetensors file, then import a tiny GPT-2 model and compare tokens and logits.

Start with [GlyphRaft #1](https://github.com/tribaxat/glyphraft/issues/1). Check its blocking links before implementation. The work contributes to the [v0.6 ecosystem milestone](https://github.com/tribaxat/blood-torch/issues/20).

## Project boundary

Own format readers, architecture mapping and tokenizer conversion. Keep the runtime and optimizer independent of model hubs and downloads.

BloodTorch owns [adapter training](https://github.com/tribaxat/blood-torch/issues/41). Exported models are meant for other runtimes such as llama.cpp. Hearthwit and Stowfinch, which were to run and package models, were archived on 31 December 2026.

## Name

A glyph represents information. A raft carries it across a boundary, much as this project carries models between formats.

## Related projects

[BloodTorch](https://github.com/tribaxat/blood-torch). Archived: [FuseKiln](https://github.com/tribaxat/fusekiln) · [Hearthwit](https://github.com/tribaxat/hearthwit) · [Stowfinch](https://github.com/tribaxat/stowfinch) · [QueueHelm](https://github.com/tribaxat/queuehelm)

## License

[MIT](LICENSE). Components linked into `glyphraft-gguf.exe`: [third-party notices](THIRD-PARTY-NOTICES.md).
