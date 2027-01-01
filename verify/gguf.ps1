# Export a generated BloodTorch model to GGUF, load it in llama.cpp and compare predictions.
# Needs the llama.cpp build of verify/gguf/CMakeLists.txt, see docs/gguf-verification.md. No Python.
# Written for Windows, Linux and macOS; only Windows has been run. Elsewhere it uses `blood` from .tools/bin or the PATH.
param(
    [Parameter(Mandatory)][string]$LlamaBuild,
    [string]$Tools = "$PSScriptRoot/../.tools"
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$exe = if ($IsWindows) { '.exe' } else { '' }
function Find-Program($Name) { Get-ChildItem -LiteralPath $LlamaBuild -Recurse -File -Filter "$Name$exe" | Select-Object -First 1 }
$logits = Find-Program 'llama_logits'
$tokenize = Find-Program 'llama-tokenize'
if (!$logits -or !$tokenize) { throw "llama_logits$exe or llama-tokenize$exe missing below $LlamaBuild" }
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName
Push-Location $root
try {
    if ($IsWindows) {
        $Tools = (Resolve-Path -LiteralPath $Tools).Path
        . "$root\scripts\windows.ps1"
        $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
        $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
        $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    } elseif (Test-Path -LiteralPath "$Tools/bin/blood") {
        $env:Path = "$((Resolve-Path -LiteralPath "$Tools/bin").Path)$([IO.Path]::PathSeparator)$env:Path"
    }
    $export = "$dir/glyphraft-gguf$exe"
    $check = "$dir/ggufcheck$exe"
    blood build glyphraft_gguf.main --release -o $export
    if ($LASTEXITCODE) { throw 'Build of glyphraft-gguf failed' }
    blood build ggufcheck.main --release -o $check
    if ($LASTEXITCODE) { throw 'Build of ggufcheck failed' }
    & $check make $dir
    if ($LASTEXITCODE) { throw 'Generating the models failed' }

    # Exit status: 0 written, 1 refused model or damaged checkpoint, 2 usage or file error.
    function Expect-Status($Status, $Out, [string[]]$Arguments) {
        & $export @Arguments 2>$null | Out-Null
        if ($LASTEXITCODE -ne $Status) { throw "glyphraft-gguf $Arguments returned $LASTEXITCODE, expected $Status" }
        if ($Status -ne 0 -and $Out -and (Test-Path -LiteralPath $Out)) { throw "glyphraft-gguf $Arguments left $Out" }
    }
    $model = "$dir/model.gguf"
    Expect-Status 2 $null @()
    Expect-Status 0 $null @("$dir/model.bt03", $model)
    $hash = (Get-FileHash -LiteralPath $model).Hash
    Expect-Status 2 $null @("$dir/model.bt03", $model)
    if ((Get-FileHash -LiteralPath $model).Hash -ne $hash) { throw 'An existing GGUF file was replaced' }
    Expect-Status 1 "$dir/damaged.gguf" @("$dir/damaged.bt03", "$dir/damaged.gguf")
    Expect-Status 1 "$dir/memory.gguf" @("$dir/memory.bt03", "$dir/memory.gguf")
    Expect-Status 2 "$dir/none.gguf" @("$dir/none.bt03", "$dir/none.gguf")

    # Typed text gets token 256 and then one token per byte.
    $ids = & $tokenize.FullName -m $model -f "$dir/text.txt" --ids --log-disable 2>$null
    if ($LASTEXITCODE) { throw 'llama-tokenize failed' }
    $got = ([regex]::Matches(($ids -join ' '), '\d+') | ForEach-Object Value) -join ' '
    $want = (Get-Content -LiteralPath "$dir/text-ids.txt" | Where-Object { $_ }) -join ' '
    if ($got -ne $want) { throw "Token IDs differ: $got" }
    'token IDs match'

    function Compare-Model($Gguf, $Name) {
        & $logits.FullName $Gguf "$dir/ids.txt" "$dir/$Name.f32" "$dir/$Name-last.f32" 64 64 "$dir/$Name-greedy.txt" 2>$null
        if ($LASTEXITCODE) { throw "llama.cpp could not run $Name" }
        $lines = & $check compare "$dir/model.bt03" "$dir/ids.txt" "$dir/$Name.f32" "$dir/$Name-last.f32" 64 64 "$dir/$Name-greedy.txt"
        $status = $LASTEXITCODE
        if ($status -gt 1 -or $lines.Count -ne 8) { throw "Comparison of $Name could not run" }
        $lines | ForEach-Object { "$Name $_" }
        $status
    }
    $results = Compare-Model $model 'export'
    $results[0..7]
    if ($results[8] -ne 0) { throw 'llama.cpp differs from BloodTorch' }
    foreach ($mode in 'unordered', 'parallel') {
        & $check variant $mode $model "$dir/$mode.gguf"
        if ($LASTEXITCODE) { throw "Writing the $mode copy failed" }
        $results = Compare-Model "$dir/$mode.gguf" $mode
        $results[0..7]
        if ($results[8] -ne 1) { throw "The $mode copy passed the comparison" }
    }
    $global:LASTEXITCODE = 0
    'GGUF export matches llama.cpp, and both wrong copies fail'
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
