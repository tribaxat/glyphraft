# Quantized copies guide

Applies to `verify/quantized/`. Follow the [verification guide](../AGENTS.md). This folder holds the Blood program of `verify/quantized.ps1`. The script also runs `llama_logits` from [`verify/gguf/`](../gguf/AGENTS.md) and llama.cpp's `llama-quantize`, both from the same build under `runs/`.

- The measures and thresholds are declared in `quantized.ps1` and explained in the [GGUF verification guide](../../docs/gguf-verification.md#quantized-copies). Declare a new measure or threshold before its first comparison. Never move one to make a copy pass. Record a failure.
- `main.blood` shares no code with `gguf.blood`. Its `test` blocks run with `.tools\bin\blood.exe test -k "best token"` and the other names of `test --list`, and in CI through `build.ps1`.
- On the recorded machine the small model's `Q5_0` copy fails its declared class and the script ends with exit status 1 ([results](../../docs/gguf-verification.md#results-of-quantized-copies)). That is expected until the owner picks a class for it. Do not move the threshold to hide it.
- Keep the two controls of the script: one changed logit must fail the FP32 class, and the large model's `Q4_0` copy must fail the `Q8_0` class (reported only for the small model).
- Build with the commands of the [verification guide](../AGENTS.md), with `--target llama_logits llama-quantize`, then run `pwsh -NoProfile -File verify/quantized.ps1 -LlamaBuild runs\gguf-check`. Ask the owner before downloading llama.cpp.
