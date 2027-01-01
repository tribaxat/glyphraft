# Verification guide

Applies to `verify/`. Follow the [root guide](../AGENTS.md). Run `bootstrap.ps1` once first. `build.ps1` covers the tests beside the source. The checks here need new processes, an independent reference or a downloaded model.

## Pick a check

| Changed behavior | Check | Needs | In CI |
| --- | --- | --- | --- |
| Import, export, the BTP1 bytes or refusals seen by a program | `roundtrip.ps1` | Pinned tools | Yes |
| The output, reasons, exit statuses or leftovers of `glyphraft-gguf` | `gguf_cli.ps1` | Pinned tools | Yes |
| The file embedded in `safetensors_tests.blood` | `reference.ps1` | Python 3 | Yes |
| `open_index`, `Index.entry` or the safetensors limits | `safetensors_stream.ps1` | Pinned tools and 7 GB of disk | No |
| `fixtures/gpt2-tiny` or its generator | `python -I verify/gpt2_reference.py check` | Python 3 | Yes |
| The GPT-2 reference itself | `python -I verify/gpt2_reference.py selftest` | Python 3 | Yes |
| Tokenizer, weight mapping or the BloodTorch pin | `published.ps1 -Model <folder> -Python <python.exe>` | A downloaded GPT-2 small, transformers and PyTorch | No |
| GGUF export, `glyphraft-gguf` or the BloodTorch pin | `gguf.ps1 -LlamaBuild <folder>` | The [llama.cpp build](../docs/gguf.md#llamacpp) at the pinned revision | No |
| GGUF export of larger models, longer contexts and training files, and the memory of the export | `gguf_large.ps1 -LlamaBuild <folder>`, or `gguf_large.ps1 -ExportOnly` without llama.cpp | The same build. `-ExportOnly` needs only the pinned tools and about 25 minutes of training | No |
| GGUF predictions with F16 caches, flash attention, llama.cpp's defaults or on a GPU | `gguf_backends.ps1 -LlamaBuild <folder> [-Backend vulkan -Device Vulkan0]` | The same build. A GPU backend needs a build with it on and its SDK: the CUDA Toolkit, the Vulkan SDK or macOS. The shared `gpu` lock while a GPU runs | No |
| BPE merges in the GGUF export, or its token texts and rule | `gguf_merges.ps1 -LlamaBuild <folder>` | The same build. `-GreedyOnly` needs only `llama-tokenize` and `llama-server` of any build, and compares less | No |

`roundtrip/`, `stream/`, `published/` and `gguf/` are workspace members with one small program each for the script of the same name. `gguf/` serves `gguf.ps1`, `gguf_backends.ps1`, `gguf_large.ps1` and `gguf_merges.ps1`, and holds a C++ comparison program with [its own guide](gguf/AGENTS.md). See the [GPT-2 guide](../docs/gpt2.md#verification), the [safetensors guide](../docs/safetensors.md#verification) and the [GGUF guide](../docs/gguf.md#verification) for inputs, tolerances and recorded results.

## Rules

- Run `build.ps1`, `roundtrip.ps1`, `safetensors_stream.ps1`, `published.ps1`, `gguf.ps1`, `gguf_backends.ps1`, `gguf_large.ps1` and `gguf_cli.ps1` one after another in a checkout. Each one builds, and a second build stops the first. The Python checks can run beside them.
- `published.ps1` downloads nothing. Ask the owner before downloading a model or packages. Set `GLYPHRAFT_HF` if the packages are in a separate folder. Record the model revision and package versions with the result.
- Say so when a change to the tokenizer, weights or pin was not checked with `published.ps1`, or a change to the GGUF export with `gguf.ps1`, `gguf_backends.ps1` and `gguf_large.ps1` (and `gguf_merges.ps1` for merges, token texts or the rule). Say which llama.cpp revision a result used. `gguf_merges.ps1` fails when a rule matches every case: then change the export to name that rule, as the [GGUF guide](../docs/gguf.md#bpe-merges) says.
- `gguf_cli.ps1` needs only the pinned tools and runs in CI. Say so when a change to `cli/main.blood` or to the GGUF refusals was not checked with it.
- `safetensors_stream.ps1` writes a 6.4 GB file to the temporary folder and removes it at the end. Hold the shared `bigmem` lock while it runs if other jobs share the machine, and make sure the disk has 7 GB free. Its small cases run in CI as `safetensors_stream_tests.blood`.
- Keep llama.cpp, its build and CMake under `runs/`. Never commit them or make the package depend on them.
- A reference program must share no code with the package. Otherwise both can be wrong in the same way.
- `selftest` prints `FAIL: fixtures differ` while it proves that a damaged fixture is noticed. Its exit code and the last line `selftest ok` decide.
- Test a refusal with one invalid input and a valid control. Check the specific error. A crash is not a refusal.
- A script must fail on a missing reply, a wrong reply count or a nonzero exit code. Check `$LASTEXITCODE` after native commands.
- Write to a new temporary folder and remove it afterwards. Only `gpt2_reference.py write` may change `fixtures/`.
- Keep tolerances and fixed inputs.
- Change the [workflow](../.github/workflows/cpu.yml) only after the owner agrees.
- `gguf_backends.ps1` keeps the tolerances it declares per row, and exits with status 1 while a row is outside them, as the [GGUF guide](../docs/gguf.md#default-caches-flash-attention-and-gpus) records. Say which backend and device a result used, and that a GPU row was not run when it was not. Hold the `gpu` lock while llama.cpp runs on a GPU.
