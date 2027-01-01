# The backends check on Vulkan, RTX 3090 (GlyphRaft #9)

Protocol: [protocol.md](protocol.md). It was written before the runs but committed with them, not before.

## Result

`verify/gguf_backends.ps1 -LlamaBuild runs\gguf-vulkan -Backend vulkan -Device Vulkan0` **fails all five rows** on the NVIDIA GeForce RTX 3090 (exit status 1, "5 of the checks failed"). The greedy continuation of 64 tokens is identical to BloodTorch's in every row. The largest logit is 15.97.

| Row | Length 1 | 2 | 127 | 128 | 256 | All 256 positions | Tolerance | Within | Greedy |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `fp32-caches` | 1.4e-6 | 5.3e-4 | 3.4e-3 | 6.2e-3 | 8.2e-3 | 3.21e-2 | 1e-2 | **no** | identical |
| `f16-caches` | 1.0e-3 | 5.3e-4 | 3.4e-3 | 6.2e-3 | 8.2e-3 | 3.21e-2 | 2e-2 | **no** | identical |
| `flash-fp32-caches` | 8.2e-4 | 3.1e-4 | 4.0e-3 | 5.1e-3 | 6.5e-3 | 3.46e-2 | 1e-2 | **no** | identical |
| `flash-f16-caches` | 8.2e-4 | 3.1e-4 | 4.0e-3 | 5.1e-3 | 6.5e-3 | 3.46e-2 | 2e-2 | **no** | identical |
| `defaults` | 8.2e-4 | 3.1e-4 | 4.0e-3 | 5.1e-3 | 6.5e-3 | 3.46e-2 | 2e-2 | **no** | identical |

- Every per-length figure is inside its tolerance. What fails is the largest distance over all 256 positions of one batch: 3.2 to 3.5 times the 1e-2 bound and 1.6 to 1.7 times the 2e-2 bound. The position was not looked up.
- The three runs gave the same figures to every printed digit, so the result is deterministic on this device, driver and build.
- llama.cpp offloaded 3 of 3 layers to `Vulkan0` in every row. It did not refuse flash attention with FP32 caches (`flash_attn = enabled`, a KV buffer of 0.25 MiB against 0.12 MiB with F16). `defaults` resolved flash attention to enabled (`Flash Attention enabled`) with F16 caches, so it equals `flash-f16-caches`.
- `f16-caches` differs from `fp32-caches` only at length 1, and `flash-fp32-caches` equals `flash-f16-caches` at every length. On this device the cache type moved the logits by much less than the device's own difference from BloodTorch. The cause of the 3e-2 was not investigated.
- The tolerances stay as declared before the run (1e-2 and 2e-2, twice the CPU figures). They are not loosened. Whether to declare new ones from these figures is the owner's decision.
- Sensitivity: both wrong copies failed in every row. Without the reordering the logits moved by up to 18.8 and the continuation differed, with parallel residuals by up to 13.8.

## Conditions and limits

- GlyphRaft `57901f4fbc19f9c41087ba0b3ca175d53da1092e` (`work/gguf-backends-9`), clean checkout when run, with this folder added afterwards. BloodTorch as pinned by `package.lock`.
- llama.cpp `08b5e678f21599aaee453a555ee0007fb18d773e`, Visual Studio 2022 Release, `GGML_VULKAN=ON`, `GGML_NATIVE=ON`, `GGML_OPENMP=OFF`, `GGML_CPU_REPACK=ON`, `GGML_CUDA=OFF`, Vulkan SDK 1.4.370.0. The build folder was made for this record with `verify/gguf/CMakeLists.txt` and `-DGGML_VULKAN=ON`.
- Device: NVIDIA GeForce RTX 3090, Windows driver 32.0.16.2114 (NVIDIA 621.14, Vulkan 1.4.357), CPU AMD Ryzen 7 5700X. Clocks, load and power before and after each run are in `machine.txt`: the GPU idled at 210 MHz before run 1 and was at 1725 MHz after each run. CPU load before the runs was 18 to 22%, from other sessions. The `gpu` lock was held.
- **Not measured: the Radeon 780M.** It is on the owner's laptop, and `vulkaninfo` on this machine lists the RTX 3090 only. CUDA and Metal were not run either.
- One device, one driver, one llama.cpp revision, 3 runs of one generated model.
- Raw output: `run-1.txt` to `run-3.txt`, with two lines each left out (`ok: built ...`, which hold the temporary folder with the user name) and the PowerShell error trace at the end (it holds local paths and only repeats "5 of the checks failed"). Exit statuses: `exits.txt`. The unedited files are kept outside the repository.
