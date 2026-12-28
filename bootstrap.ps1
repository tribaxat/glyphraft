# Optional local Windows x64 toolchain, same pinned versions and digests as BloodTorch. Use -Archives for an offline install.
param([string]$Archives = '')
$ErrorActionPreference = 'Stop'
$tools = Join-Path $PSScriptRoot '.tools'
New-Item -Force -ItemType Directory -Path "$tools\llvm" | Out-Null
function Get-PinnedArchive([string]$Name, [string]$Url, [string]$Hash) {
    if ($Archives) {
        $file = Join-Path $Archives $Name
    } else {
        $file = Join-Path $tools $Name
        if (!(Test-Path -LiteralPath $file)) {
            curl.exe --fail --silent --show-error --location --retry 2 $Url --output $file
            if ($LASTEXITCODE) { throw "Download failed for $Name" }
        }
    }
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash -ne $Hash) {
        throw "Digest mismatch for $Name"
    }
    return $file
}
$blood = Get-PinnedArchive 'blood.zip' 'https://github.com/anomalyco/blood/releases/download/v0.0.25/blood-0.0.25-windows-x86_64.zip' '5a1b0c39c73243f5371d05e60f9f9880255f1d8e3b5069a86c4c77f4bf81b914'
$llvm = Get-PinnedArchive 'llvm.zip' 'https://github.com/mstorsjo/llvm-mingw/releases/download/20261215/llvm-mingw-20261215-ucrt-x86_64.zip' '3a8a99a53ba23f48e8f9c41214e3170a97aeb1b0b7d9dd2eb4e2c514669a2797'
tar.exe -xf $blood -C $tools bin/blood.exe share/blood/std-store LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
if ($LASTEXITCODE) { throw 'Blood extraction failed' }
$prefix = 'llvm-mingw-20261215-ucrt-x86_64'
$paths = @('clang-23.exe','ld.lld.exe','libc++.dll','libclang-cpp.dll','libLLVM-23.dll','libffi-8.dll','libunwind.dll','libwinpthread-1.dll') | ForEach-Object { "$prefix/bin/$_" }
tar.exe -xf $llvm -C "$tools\llvm" --strip-components 1 @paths "$prefix/lib/clang"
if ($LASTEXITCODE) { throw 'LLVM extraction failed' }
Copy-Item -LiteralPath "$tools\llvm\bin\ld.lld.exe" -Destination "$tools\llvm\bin\lld-link.exe" -Force
& "$tools\bin\blood.exe" --version
if ($LASTEXITCODE) { throw 'Compiler unavailable' }
