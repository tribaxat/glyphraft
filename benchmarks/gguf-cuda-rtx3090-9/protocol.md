# Protocol: the backends check on CUDA (GlyphRaft #9)

Written before the first CUDA run.

**Question.** Do the five rows of `verify/gguf_backends.ps1` (FP32 caches, F16 caches, flash attention with FP32 and with F16 caches, llama.cpp defaults) stay within their declared GPU tolerances (1e-2 with FP32 caches, 2e-2 with F16 caches) and keep an identical greedy continuation when llama.cpp runs on CUDA0?

**Command.** `pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs\gguf-cuda -Backend cuda -Device CUDA0`, from a clean checkout of `work/gguf-backends-9` at `57901f4`. The build is `verify/gguf` with `-DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=86` (the RTX 3090 only, to shorten the build), CUDA Toolkit 13.5.79, llama.cpp `08b5e678`, Visual Studio 2022 Release. The build script and log are in this folder.

**Conditions.** This is a correctness check, not a timing: the script records no timing and none is reported. The tolerances are those declared in the script before any GPU run and are not changed. The `gpu` lock is held during the runs. No other build of this checkout runs. The driver, the clocks and the CPU load are stored in `machine.txt` before and after each run.

**Expected.** Unknown. The Vulkan check on the same device exceeded the bounds on the all-positions distance (3.2e-2 to 3.5e-2). CUDA uses its own kernels and may round matrix products to TF32, so it may pass or fail. llama.cpp may refuse flash attention with FP32 caches, which counts as a failed row and is kept.

**Reporting.** Every run with its full output, repeated 3 times to see whether the distances change. Failed and refused rows and failed builds are kept.
