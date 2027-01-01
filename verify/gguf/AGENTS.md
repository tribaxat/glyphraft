# GGUF check guide

Applies to `verify/gguf/`. Follow the [verification guide](../AGENTS.md). This folder holds the Blood program of `verify/gguf.ps1` and `verify/gguf_merges.ps1`, and `llama_logits.cpp`, a C++ program that links llama.cpp and has no other use.

- llama.cpp is a comparison program, never a dependency. Its source, its build and CMake stay under `runs/`. Ask the owner before downloading them.
- The tested llama.cpp revision is in the [GGUF guide](../../docs/gguf.md#llamacpp). Moving to another revision means running the check again and recording the new result.
- Build with `cmake -S verify/gguf -B runs\gguf-check -G "Visual Studio 17 2022" -A x64 -DLLAMA_CPP="$PWD\runs\llama.cpp"` and `cmake --build runs\gguf-check --config Release --target llama_logits llama-tokenize`, then run `pwsh -NoProfile -File verify/gguf.ps1 -LlamaBuild runs\gguf-check`.
- `main.blood` shares no code with `gguf.blood`. Keep `TOLERANCE`, the generated model and both wrong copies. Keep the generated `CASES` of `gguf_merges.ps1`: removing a case can make a rule look like a match, and its control text must stay. Adding a rule name to that script needs no change here. `gguf_large.ps1` also uses the `shape` and `average` steps and the optional tolerance and variety arguments of `compare`. Its tolerances are declared in that script and in the [GGUF guide](../../docs/gguf.md#larger-and-longer-models). Never loosen one. A change that makes a wrong copy pass is a failure of the check.
