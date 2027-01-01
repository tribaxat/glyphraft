# Protocol: the backends check on Metal (GlyphRaft #9)

Written before the run.

**Question.** Do the five rows of `verify/gguf_backends.ps1` stay within the declared GPU tolerances (1e-2 with FP32 caches, 2e-2 with F16 caches) with an identical greedy continuation when llama.cpp runs on Metal (`MTL0`) of an Apple M1?

**Command.** `pwsh -NoProfile -File verify/gguf_backends.ps1 -LlamaBuild runs/gguf-metal -Backend metal -Device MTL0`, from a clean checkout of `work/gguf-backends-9` at `57901f4`. The build needs macOS and `-DGGML_METAL=ON`.

**Conditions.** Correctness check, no timing. Tolerances are those declared in the script. The `gpu` lock applies while llama.cpp runs on a GPU.

**Expected.** The run cannot start on this Windows machine: it has no Metal device and no `runs/gguf-metal` build. The script should stop at its build folder check. Any other result would be a finding.

**Reporting.** The refusal is kept. No Metal number exists.
