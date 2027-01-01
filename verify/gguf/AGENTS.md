# GGUF check guide

Applies to `verify/gguf/`. Follow the [verification guide](../AGENTS.md). This folder holds the Blood program of `verify/gguf.ps1`, `verify/gguf_backends.ps1`, `verify/gguf_merges.ps1`, `verify/gguf_float64.ps1` and `verify/gguf_large.ps1`, and `llama_logits.cpp`, a C++ program that links llama.cpp and has no other use.

- llama.cpp is a comparison program, never a dependency. Its source, its build and CMake stay under `runs/`. Ask the owner before downloading them.
- The tested llama.cpp revision is in the [GGUF verification guide](../../docs/gguf-verification.md#llamacpp). Moving to another revision means running the check again and recording the new result.
- Build on Windows with `cmake -S verify/gguf -B runs\gguf-check -G "Visual Studio 17 2022" -A x64 -DLLAMA_CPP="$PWD\runs\llama.cpp"`.
- Then build the programs with `cmake --build runs\gguf-check --config Release --target llama_logits llama-tokenize`.
- Then run `pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check`.
- On Linux and macOS use `cmake -S verify/gguf -B runs/gguf-check -DCMAKE_BUILD_TYPE=Release -DLLAMA_CPP="$PWD/runs/llama.cpp"` and the same build and script commands with `/`.
- `gguf.ps1` is the only script made portable so far. The others still load `scripts/windows.ps1`.
- `main.blood` shares no code with `gguf.blood`. Keep `TOLERANCE`, the generated model and both wrong copies.
- Keep the generated `CASES` of `gguf_merges.ps1`. Removing a case can make a rule look like a match, and its control text must stay.
- Adding a rule name to that script needs no change here.
- `gguf_large.ps1` also uses the `shape` and `average` steps and the optional tolerance and variety arguments of `compare`. With a tolerance, `compare` also prints the `profile` line.
- `gguf_large.ps1` passes `llama_logits` its optional micro-batch size.
- The tolerances of `gguf_large.ps1` are declared in that script and in the [GGUF verification guide](../../docs/gguf-verification.md#larger-and-longer-models). Never loosen one.
- A change that makes a wrong copy pass is a failure of the check.
- `float64.blood` and `tensors.blood` (steps `float64` and `tensors`) serve `gguf_float64.ps1`. They share no code with the package.
- Keep the protocol's modes and the wrong copies of the reference.
- Never loosen their checks (agreement 1e-4, own accuracy 1e-9, detection 1e-3).
- `tensors` compares a GGUF with its checkpoint bit for bit and exits 1 on any difference. Run it on an `unordered` copy as control.
- The protocol and record are in `benchmarks/gguf-float64-cause-35/`.
- `llama_logits` without its optional `KV`, `FLASH`, `DEVICE` and `UBATCH` arguments keeps FP32 caches and flash attention off, the settings of `gguf.ps1` and `gguf_large.ps1`. Keep that.
- `gguf_backends.ps1` passes the first three. `gguf_large.ps1 -Batch` passes all four (`default` for `DEVICE` chooses none).
- A GPU build adds `-DGGML_CUDA=ON`, `-DGGML_VULKAN=ON` or `-DGGML_METAL=ON` to the build command. Its folder belongs under `runs/` like the CPU one.
- Never loosen the tolerances declared in `gguf_backends.ps1`.
- The heuristic estimate that `ggufcheck f16bound` prints (`f16_bound.blood`, see the [GGUF verification guide](../../docs/gguf-verification.md#estimate-for-f16-caches)) is information only and never a tolerance.
- Never drop a row or a wrong copy to get a pass.
- `compare` with a tolerance prints nine lines, the `profile` line among them. `gguf_backends.ps1` counts the nine lines and leaves the `profile` line out of the largest distance.
