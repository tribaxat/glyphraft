# The backends check on CUDA, RTX 3090 (GlyphRaft #9)

Protocol: [protocol.md](protocol.md). It was written after the CUDA build and before the first measured run. This is a correctness check: the script records no timing, and none is reported here.

## Result

`verify/gguf_backends.ps1 -LlamaBuild runs\gguf-cuda -Backend cuda -Device CUDA0` **fails 4 of 5 rows** on the NVIDIA GeForce RTX 3090 (exit status 1, "4 of the checks failed"). The greedy continuation of 64 tokens is identical to BloodTorch's in every row. The largest logit is 15.97. The three runs gave the same figures to every printed digit.

| Row | Length 1 | 2 | 127 | 128 | 256 | All 256 positions | Tolerance | Within | Greedy |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `fp32-caches` | 1.1e-6 | 9.5e-7 | 2.3e-4 | 7.9e-4 | 2.8e-3 | 1.80e-2 | 1e-2 | **no** | identical |
| `f16-caches` | 1.0e-3 | 3.1e-4 | 1.1e-3 | 6.9e-4 | 9.7e-3 | 1.27e-1 | 2e-2 | **no** | identical |
| `flash-fp32-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 6.8e-4 | 1.3e-3 | 1.72e-2 | 1e-2 | **no** | identical |
| `flash-f16-caches` | 1.0e-3 | 2.1e-4 | 1.3e-4 | 6.8e-4 | 1.3e-3 | 1.72e-2 | 2e-2 | yes | identical |
| `defaults` | 1.0e-3 | 3.1e-4 | 1.1e-3 | 6.9e-4 | 9.7e-3 | 1.27e-1 | 2e-2 | **no** | identical |

- The per-length figures are at most 9.7e-3. What fails is the largest distance over all 256 positions of one batch, as on Vulkan (see the [GGUF guide](../../docs/gguf-verification.md#default-caches-flash-attention-and-gpus)). The position was not looked up.
- `f16-caches` is the worst row: 1.27e-1, 6.4 times its 2e-2 bound and ten times the CPU's 1.25e-2 for the same row. FP32 caches stay 1.8 times over their bound, and flash attention brings the distance down to 1.72e-2, inside 2e-2 only for the F16 bound. So `flash-f16-caches` is the only passing row, with a margin of 1.16.
- `defaults` does **not** enable flash attention on this device: llama.cpp logged `Flash Attention not supported, set to disabled` (`layer 0 is assigned to device CUDA0 but Flash Attention is assigned to device CPU`), although `flash_attn = enabled` ran on CUDA0 when forced by the flash rows. `defaults` therefore equals `f16-caches`, not `flash-f16-caches`, and a user of the defaults gets the worst figure. The cause was not investigated.
- llama.cpp offloaded 3 of 3 layers to CUDA0 in every row and did not refuse flash attention with FP32 caches (`flash-fp32-caches` ran with a KV buffer of 0.25 MiB against 0.12 MiB with F16).
- The tolerances stay as declared before any GPU run (1e-2 and 2e-2). They are not loosened. Whether to declare new ones is the owner's decision.
- Sensitivity: both wrong copies (without the reordering, with parallel residuals) moved the logits by up to 18.8 and 13.8 in every row and the continuation differed, so the check still notices them.

## Conditions and limits

- GlyphRaft `57901f4fbc19f9c41087ba0b3ca175d53da1092e` (`work/gguf-backends-9`), clean checkout when run, with this folder added afterwards. BloodTorch as pinned by `package.lock`.
- llama.cpp `08b5e678f21599aaee453a555ee0007fb18d773e`, Visual Studio 2022 Release, `GGML_CUDA=ON`, `GGML_CUDA_FA=ON`, `GGML_NATIVE=ON`, `GGML_OPENMP=OFF`, `GGML_CPU_REPACK=ON`, `GGML_VULKAN=OFF`, CUDA Toolkit 13.5.79. The build folder was made with `cmake -S verify/gguf -B runs/gguf-cuda -G "Visual Studio 17 2022" -A x64 -T cuda=<toolkit folder> -DLLAMA_CPP=<source> -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=86` and built with `--target llama_logits llama-tokenize`. **Only the architecture 86 (the RTX 3090) was compiled**, to shorten the build. The CUDA Toolkit's `bin\x64` folder was put on `PATH` for the run so that `cublas64_13.dll` is found.
- Device: NVIDIA GeForce RTX 3090, Windows driver 32.0.16.2114 (NVIDIA 621.14), CPU AMD Ryzen 7 5700X. Clocks, load and power before and after each run are in `machine.txt`: the GPU idled at 210 MHz before run 1 and was at 1725 MHz after each run. CPU load before the runs was 6 to 12%. The `gpu` lock was held during the runs, not during the build.
- **Failed attempts, kept outside the repository** (they hold local paths): the first configure failed because MSBuild found no CUDA Toolkit directory (`-T cuda=` fixed it, no code changed), and a first measured set of three runs failed every row with "llama.cpp could not run" because `llama_logits.exe` exited with `0xC0000135` (`cublas64_13.dll` not found on `PATH`). Neither produced a comparison.
- One device, one driver, one toolkit, one llama.cpp revision, 3 runs of one generated model. Not measured: Vulkan on this branch (see its own record), the Radeon 780M, Metal.
- Raw output: `run-1.txt` to `run-3.txt`, with two lines each left out (`ok: built ...`, which hold the temporary folder with the user name) and the PowerShell error trace at the end (it holds local paths and only repeats "4 of the checks failed"). Exit statuses: `exits.txt`. The unedited files are in `runs/` of the worktree, outside the repository.
