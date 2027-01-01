# Protocol: the backends check on Vulkan (GlyphRaft #9)

Written before the first run.

**Question.** Do the five rows of `verify/gguf_backends.ps1` (FP32 caches, F16 caches, flash attention with FP32 and with F16 caches, llama.cpp defaults) stay within their declared GPU tolerances (1e-2 with FP32 caches, 2e-2 with F16 caches) and keep an identical greedy continuation when llama.cpp runs on Vulkan0?

**Command.** `pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-vulkan -Backend vulkan -Device Vulkan0`, from a clean checkout of `work/gguf-backends-9` at `57901f4`. The build is `verify/gguf` with `-DGGML_VULKAN=ON`, Vulkan SDK 1.4.370.0, llama.cpp `08b5e678`, Visual Studio 2022 Release.

**Conditions.** This is a correctness check, not a timing. The tolerances are those declared in the script before any GPU run and are not changed. The `gpu` lock is held during the runs. No other build is running. The driver, the clocks and the CPU load are stored in `machine.txt` before and after.

**Expected.** The `fp32-caches` row passes on the CPU at 1.1e-4 and is expected within 1e-2. The F16 rows are unknown: on the CPU they reached 1.25e-2 over all 256 positions, which is inside the 2e-2 GPU bound with a margin of only 1.6, and a GPU's own exp, tanh and GELU may move it further. llama.cpp may refuse flash attention with FP32 caches on Vulkan, which counts as a failed row and is kept.

**Devices.** Only the RTX 3090 is on this machine (`vulkaninfo` lists one device). The Radeon 780M is on the owner's laptop and is not measured here.

**Reporting.** Every run with its full output, repeated 3 times to see whether the distances change. Failed and refused rows are kept.
