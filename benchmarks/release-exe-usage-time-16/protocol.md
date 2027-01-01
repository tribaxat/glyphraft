# Protocol: time to print the usage line of glyphraft-gguf.exe (#16)

Written before the first measurement.

- **Question.** How long does one start of `glyphraft-gguf.exe` with no arguments take until it has printed its usage line and exited? The number goes into the release notes.
- **Driver.** `verify/release_exe.ps1 -Time`. It builds the exe twice from clean exports, then starts the exe 11 times and reports the median (element 6 of 11 sorted) of `Measure-Command { & $exe 2>$null | Out-Null }`.
- **Asked for.** `-Ref vX.Y.Z -Release -Time`. No tag exists yet and two notice components are still `no` under Verified, so `-Release` must fail. This run therefore uses `-Ref HEAD` without `-Release`. It is a preliminary number for a non-tagged commit, not the final value for the notes. Repeat with the tag once it exists.
- **Control for the driver.** After the driver, the 11 starts are repeated by `raw_starts.ps1` on the kept exe so every individual time is recorded.
- **Expectation.** A small native exe with no work: tens of milliseconds, dominated by process creation and the PowerShell call. No expectation of a failure case.
- **Idle guard.** The driver has none. Other processes on the machine are listed in `machine.txt` before the run; the run is not delayed or filtered.
- **Limits.** One machine, one toolchain, warm file cache, antivirus state unknown, 11 starts of one run.
- **Not measured.** Other machines, cold cache, the time of real conversions.
