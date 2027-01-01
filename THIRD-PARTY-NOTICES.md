# Third-party notices for glyphraft-gguf.exe

Ship this file next to `glyphraft-gguf.exe`. `verify/release_exe.ps1` compares the two tables below with the build inputs (`package.blood`, `package.lock`, `bootstrap.ps1` and the import table of the built exe) and fails when they differ. Change a table in the same commit as the input.

## Components

Linked into the exe. The column Verified says whether the licence was read at the source, not whether it is believed to be right. A row with `no` blocks a release (`verify/release_exe.ps1 -Release`).

| Component | Version | Licence | Verified | Source |
| --- | --- | --- | --- | --- |
| GlyphRaft | 0.1.0 | MIT | yes | <https://github.com/tribaxat/glyphraft>, file `LICENSE` of the revision |
| BloodTorch | 0.6.2 (694d7033dfac85b91abb4c4384dd9415a11e2520) | MIT | yes | <https://github.com/tribaxat/blood-torch>, file `LICENSE` of that commit |
| Blood runtime and standard library | 0.0.25 | MIT | yes | <https://github.com/anomalyco/blood>, file `LICENSE` in the release archive, which `bootstrap.ps1` pins by SHA-256 |
| LLVM toolchain | 20261215 | Apache-2.0 WITH LLVM-exception | no | llvm-mingw 20261215 (<https://github.com/mstorsjo/llvm-mingw>). It compiles and links the exe. Whether any compiler-rt code is linked in was not established, and the licence files of the archive were not read |
| Microsoft C runtime start-up objects | from the installed MSVC x64 libraries | Microsoft Visual Studio licence terms | no | `msvcrt.lib` of the Visual Studio 2022 Build Tools. The exe imports `VCRUNTIME140.dll` and the universal C runtime, and the linker takes the start-up code from this library. Microsoft's list of distributable code for Visual Studio 2022 names the redistributable runtime DLLs and merge modules, not the `.lib` files, and limits distribution to licensed Visual Studio users. Whether the Build Tools licence lets us ship the objects was not established |

The three MIT components are under the text below, with these notices:

- Copyright (c) 2026 tribaxat and GlyphRaft contributors
- Copyright (c) 2026 tribaxat and BloodTorch contributors
- Copyright (c) 2026 Anomaly

```text
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Works in Blood's notices that are not linked

Blood's own `THIRD-PARTY-NOTICES.md` lists Unicode data, FDLIBM and musl derived math, Żmij and Dragonbox float formatting, Zstandard, libdeflate, Brotli and others. `verify/release_exe.ps1` emits the LLVM IR of the build and fails when it holds a function of the Blood modules `std.math`, `std.unicode`, `std.compress`, `std.crypto` or `std.brotli`, or of float formatting. When it fails, add the matching notice here. On 1 January 2027 none of them was linked. That scan covers those module names only.

## System libraries

Imported by name at run time, not shipped. The host needs them on the machine.

| Library | Provided by | Shipped |
| --- | --- | --- |
| KERNEL32.dll | Windows | no |
| WS2_32.dll | Windows | no |
| api-ms-win-core-synch-l1-2-0.dll | Windows | no |
| api-ms-win-crt-environment-l1-1-0.dll | Windows (universal C runtime) | no |
| api-ms-win-crt-heap-l1-1-0.dll | Windows (universal C runtime) | no |
| api-ms-win-crt-locale-l1-1-0.dll | Windows (universal C runtime) | no |
| api-ms-win-crt-math-l1-1-0.dll | Windows (universal C runtime) | no |
| api-ms-win-crt-runtime-l1-1-0.dll | Windows (universal C runtime) | no |
| api-ms-win-crt-stdio-l1-1-0.dll | Windows (universal C runtime) | no |
| api-ms-win-crt-string-l1-1-0.dll | Windows (universal C runtime) | no |
| bcrypt.dll | Windows | no |
| VCRUNTIME140.dll | Microsoft Visual C++ Redistributable 14 for x64, installed by the user | no |
