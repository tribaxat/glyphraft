# Protocol: export time of the 2x2048 model (GlyphRaft #10)

Written before the first run.

**Question.** How long does `glyphraft-gguf.exe` take to export the 404,987,952 byte BT03 checkpoint of the row `2x2048-64-heads` (101,246,976 parameters) to GGUF on a quiet machine?

**Command.** `pwsh -NoProfile -File verify/gguf_large.ps1 -ExportOnly -Rows 2x2048-64-heads`, run 5 times one after another. The time is the seconds the script prints on its `export checkpoint` line. It is the wall clock of one process from start to exit, including the 20 ms memory sampling loop of the script, and excludes the build and the generation of the checkpoint.

**Conditions.** Clean checkout, revision recorded. Nothing else started by this session while a run is going. CPU load and the busiest processes are read before and after and stored in `machine.txt`. The script has no idle guard and none is added. Page cache is not flushed, so the checkpoint is freshly written and warm. No GPU and no llama.cpp is used, so no `gpu` lock is needed. The peak working set is about 2 GiB, far below 12 GB, and no file exceeds 4 GB, so no `bigmem` lock is needed.

**Expected.** Between 3 and 6 s, as in the earlier unquiet runs of docs/gguf.md (now docs/gguf-verification.md). Spread between runs of up to 20%.

**Reporting.** All five times, minimum, median and maximum. A failed run is kept with its output. One machine, one disk, one build.
