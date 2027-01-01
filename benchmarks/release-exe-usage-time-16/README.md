# Usage-line time of glyphraft-gguf.exe (#16), preliminary

Protocol: [protocol.md](protocol.md), written before the run.

## Result

| Source | Starts | Median | Others |
| --- | --- | --- | --- |
| `release_exe.ps1 -Time` (release notes line) | 11 | 10 ms (rounded by `N0`) | not printed |
| `raw_starts.ps1` on the same exe, run straight after | 11 | 10.59 ms | first start 29.22 ms, the other ten 9.97 to 11.64 ms |

Raw times: [raw_starts.txt](raw_starts.txt).

## Conditions

- Revision `0a2c639b3df8bbcea39a06205eb1c4a290cf4cc5` (`work/measure-16-3`), clean checkout, `-Ref HEAD`. Its exe is byte-identical to the one of `b935604` in [the release guide](../../docs/release.md#reproducibility): SHA-256 `9dc4d4a9f5d1a9d04c4e7c3494266561434a76e7fbcfa72e9aab61f8ed50677e`, 299,008 bytes.
- AMD Ryzen 7 5700X, 8 cores, 3.4 GHz (`machine.txt`), Windows 11 Pro. Blood 0.0.25, llvm-mingw 20261215.
- The machine was not idle: CPU load read 32% when the protocol was written and 23% just before the run (other sessions, a VPN client and background processes are listed in `machine.txt`). The driver has no idle guard, and none was added.
- One machine, one run, warm file cache. The PowerShell call is part of the time.

## Differences from the requested command

- The requested `-Ref vX.Y.Z -Release -Time` cannot run yet: no tag exists, and `-Release` fails while the LLVM toolchain and the Microsoft C runtime start-up objects are `no` under Verified (the run printed this as a warning). The number above is therefore for an untagged commit. Because the exe has the same hash, it applies to the release exe as long as the hash stays the same. Repeat the run with the tag for the final notes.

## Files

`driver-filtered.log` is the driver output without the lines that hold local paths (temporary build folders). `machine.txt` had its path lines removed too.
