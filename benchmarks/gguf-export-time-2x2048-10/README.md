# Export time of the 2x2048 model (GlyphRaft #10)

Protocol: [protocol.md](protocol.md), written and committed before the first run.

## Result

`glyphraft-gguf.exe` exports the 404,987,952 byte checkpoint of `2x2048-64-heads` (101,246,976 parameters, GGUF of 407,099,328 bytes) in **1.3 to 1.5 s, median 1.3 s** over 5 runs.

| Run | Seconds | CPU load before |
| --- | --- | --- |
| 1 | 1.5 | 35% |
| 2 | 1.3 | 8% |
| 3 | 1.3 | 34% |
| 4 | 1.3 | 4% |
| 5 | 1.4 | 3% |

Peak working set 2,063 MiB (5.34 x checkpoint) and peak commit 2,066 MiB in every run. The earlier 3.3 to 6.0 s in [docs/gguf-verification.md](../../docs/gguf-verification.md) came from a machine with other jobs running. It differs by 2.5 to 4 times from the times here, so the disk and the other jobs of that time mattered much.

Raw output: `run-1.log` to `run-5.log` (lines with local paths removed). Load: `load.txt`. Machine: `machine.txt`.

## Conditions and limits

- Revision `7b7f63e833fea1168515ecd6d8455acb484ca1f1` (`work/measure-10-4`), clean checkout apart from this folder. The record was committed after the runs.
- The machine was quiet at runs 2, 4 and 5 (load 3 to 8%). Runs 1 and 3 started at 34 to 35% load from other sessions, and are not slower by more than 0.2 s. The driver has no idle guard and none was added. No build was started by this session during a run.
- The time is the wall clock of one process including the script's 20 ms sampling loop (it can add up to about 20 ms). The checkpoint was written seconds earlier, so it is in the page cache: a cold read is not measured.
- One machine, one disk, one build, 5 runs. No run failed and none was refused. Each run also built and trained the model (about 14 minutes), which is not part of the time.
- No GPU, llama.cpp or `bigmem` (peak about 2 GiB, files 0.4 GB) use, so no lock was taken.
