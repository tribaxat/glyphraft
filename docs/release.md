# Release executable

A host program can pin `glyphraft-gguf.exe` by tag and SHA-256 and copy the notice that goes with it. Windows x64 only. There is no installer and no signing. The arguments, exit statuses and status line are in the [GGUF guide](gguf.md#command-line).

## What a release holds

| File | Content |
| --- | --- |
| `glyphraft-gguf.exe` | The program, built with `blood build glyphraft_gguf.main --release` |
| `glyphraft-gguf.exe.sha256` | One line, `<64 hex digits> *glyphraft-gguf.exe`, as `sha256sum` writes it |
| `THIRD-PARTY-NOTICES.md` | The [notice](../THIRD-PARTY-NOTICES.md): every component linked into the exe, its version, licence and source. Ship it next to the exe |
| Release notes | The GlyphRaft and BloodTorch revisions, the exe size, the SHA-256, the time to print the usage line and what the host needs |

The exe imports only Windows libraries and `VCRUNTIME140.dll`, so the host needs the Microsoft Visual C++ Redistributable 14 for x64. It needs no llama.cpp, Python or BloodTorch install.

## Build and check

```powershell
pwsh -NoProfile -File verify/release_exe.ps1 [-Ref v0.1.0] [-Out runs\release] [-Release] [-Time]   # about 5 minutes
```

The script:

1. exports the revision (`-Ref`, default `HEAD`) with `git archive` into two new folders in the temporary folder and builds `glyphraft-gguf.exe` in each. The hashes must be equal,
2. writes the exe, its `.sha256` file, the notice and draft release notes to `-Out`,
3. checks the hash file: the exe passes, and a copy with one changed byte (in the middle and the last byte) is refused,
4. runs [`gguf_cli.ps1`](../verify/AGENTS.md) with `-Program` against a copy of the exe alone in a new folder, which checks the exit statuses 0, 1 and 2 and the [status-line cases it covers](gguf.md#verification) without llama.cpp,
5. compares the notice with the build inputs: the versions in `package.blood`, `package.lock` and `bootstrap.ps1`, and the DLLs in the exe's import table. It also feeds six changed notices or inputs (another commit, another version, a library left out, an unused library, an import missing from the notice, a removed row) and requires a finding for each,
6. scans the LLVM IR of the build for Blood modules that have a third-party notice (math, Unicode, compression, cryptography, Brotli, float formatting) and fails when one is linked,
7. with `-Release`, also fails while a component of the notice has `no` under Verified. `-Time` adds the median time of 11 starts that print the usage line to the notes.

## Reproducibility

Two builds of one revision from clean exports in different folders gave the same hash (`9dc4d4a9…0677e` for `b935604`, 1 January 2027). Conditions found:

- **The output name is part of the bytes.** A build to `a.exe` and one to `b.exe` differed in 11 bytes (the PE timestamp field and the debug directory). Always build to `glyphraft-gguf.exe`, as the script does. The folder does not matter: the second build runs in a folder with a longer path, on the same machine.
- **The toolchain must match.** The hash was seen with Blood 0.0.25, llvm-mingw 20261215, MSVC 14.44.35207 and Windows SDK 10.0.26100.0. `bootstrap.ps1` pins the first two and checks their digests. The MSVC libraries and the SDK come from the installed Visual Studio, so another version can give other bytes. A different machine with other versions is not covered: compare the hash there before relying on it.

## Tag and publish

Each step needs the owner's yes. Nothing here is automatic.

1. Merge the work to `main` and wait for CI.
2. Run `verify/release_exe.ps1 -Release` on the release commit. It fails while a component of the notice has `no` under Verified. CI runs the script on every commit without `-Release`. Its IR scan sees only function names of Blood modules with a notice, not data tables or other code, so also read Blood's own notice list for the pinned version before the yes.
3. Tag the commit: `git tag -a vX.Y.Z -m "glyphraft-gguf vX.Y.Z"` and `git push origin vX.Y.Z`.
4. Build from the tag: `verify/release_exe.ps1 -Ref vX.Y.Z -Release -Time`. A preliminary run on an untagged commit gave 10 ms (11 starts, [record](../benchmarks/release-exe-usage-time-16/README.md)). Use the files and `release-notes.md` from `-Out`. A run without `-Time` writes "not measured" as the usage-line time; only this run gives the final value.
5. `gh release create vX.Y.Z runs\release\glyphraft-gguf.exe runs\release\glyphraft-gguf.exe.sha256 runs\release\THIRD-PARTY-NOTICES.md --title "glyphraft-gguf vX.Y.Z" --notes-file runs\release\release-notes.md`.

A host checks a download with `(Get-FileHash -Algorithm SHA256 glyphraft-gguf.exe).Hash` against the `.sha256` file.
