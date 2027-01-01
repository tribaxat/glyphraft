# Quantize GGUF exports of two generated models with llama-quantize, run the copies in
# llama.cpp and compare their predictions with BloodTorch's. See docs/gguf-verification.md.
# Needs the llama.cpp build of verify/gguf/CMakeLists.txt with llama_logits and llama-quantize. No Python.
param(
    [Parameter(Mandatory)][string]$LlamaBuild,
    [string]$Tools = "$PSScriptRoot\..\.tools"
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
$logits = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama_logits.exe | Select-Object -First 1
$quantize = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama-quantize.exe | Select-Object -First 1
if (!$logits -or !$quantize) { throw "llama_logits.exe or llama-quantize.exe missing below $LlamaBuild" }

# Declared before the first comparison. Each copy runs in llama.cpp on the 256 token IDs of
# the text the models were trained on. It passes when its best token matches BloodTorch's
# FP32 best token at TOP1 of the 256 positions or more, and its largest logit distance
# from BloodTorch is at most RELATIVE of BloodTorch's largest logit. Classes by size of
# the weights: the FP32 export, 8 bits, 5 and 6 bits, and 4 bits.
$classes = @{
    'F32'    = @{ Top1 = '1.0';  Relative = '0.0001' }
    'Q8_0'   = @{ Top1 = '0.99'; Relative = '0.02' }
    'Q6_K'   = @{ Top1 = '0.98'; Relative = '0.05' }
    'Q5_0'   = @{ Top1 = '0.98'; Relative = '0.05' }
    'Q4_0'   = @{ Top1 = '0.90'; Relative = '0.25' }
    'Q4_1'   = @{ Top1 = '0.90'; Relative = '0.25' }
    'Q4_K_M' = @{ Top1 = '0.90'; Relative = '0.25' }
}
$prompt = 64
$steps = 64

. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName
Push-Location $root
try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $export = "$dir\glyphraft-gguf.exe"
    $check = "$dir\quantcheck.exe"
    blood build glyphraft_gguf.main --release -o $export
    if ($LASTEXITCODE) { throw 'Build of glyphraft-gguf failed' }
    blood build quantcheck.main --release -o $check
    if ($LASTEXITCODE) { throw 'Build of quantcheck failed' }
    & $check make $dir
    if ($LASTEXITCODE) { throw 'Generating the models failed' }

    # Runs a GGUF file in llama.cpp and compares it with the checkpoint. Returns the exit status
    # of the comparison: 0 within the thresholds, 1 outside them. Any other status is an error.
    function Compare-Copy($Model, $Gguf, $Label, $Class) {
        $out = "$dir\$Label"
        & $logits.FullName $Gguf "$dir\ids.txt" "$out.f32" "$out-last.f32" $prompt $steps "$out-greedy.txt" 2>$null
        if ($LASTEXITCODE) { throw "llama.cpp could not run $Label" }
        Compare-Files $Model $Label $Class
    }
    function Compare-Files($Model, $Label, $Class) {
        $out = "$dir\$Label"
        $line = & $check compare "$dir\$Model.bt03" "$dir\ids.txt" "$out.f32" "$out-greedy.txt" $prompt $steps $classes[$Class].Top1 $classes[$Class].Relative
        $status = $LASTEXITCODE
        if ($status -gt 1 -or $line.Count -ne 1) { throw "Comparison of $Label could not run" }
        "$Label $line"
        $global:LASTEXITCODE = 0
        $status
    }

    # Returns the path of a copy of the model's GGUF file quantized to $Type and prints which types the
    # tensors got: llama-quantize falls back to another type when a row is not a multiple of the block.
    function Quantize-Copy($Model, $Type) {
        $copy = "$dir\$Model-$Type.gguf"
        $log = & $quantize.FullName "$dir\$Model.gguf" $copy $Type 1 2>&1 | Out-String
        if ($LASTEXITCODE -or !(Test-Path -LiteralPath $copy)) { throw "llama-quantize $Type failed for $Model" }
        $used = [regex]::Matches($log, 'converting to\s+(\w+)') | ForEach-Object { $_.Groups[1].Value.ToUpper() } | Group-Object | Sort-Object Name | ForEach-Object { "$($_.Count)x$($_.Name)" }
        if (!$used) { Write-Host "WARNING: no 'converting to' lines in the llama-quantize log of $Model-$Type" }
        $fell = ([regex]::Matches($log, 'falling back to')).Count
        "$Model-$Type tensors $($used -join ' ') fallbacks $fell size $((Get-Item -LiteralPath $copy).Length)" | Write-Host
        $copy
    }

    # The comparison on its own, with BloodTorch on both sides: it must pass identical logits and
    # fail logits that differ at one position.
    foreach ($model in 'small', 'large') {
        & $check logits "$dir\$model.bt03" "$dir\ids.txt" "$dir\self-$model.f32" "$dir\self-$model-greedy.txt" $prompt $steps
        if ($LASTEXITCODE) { throw "BloodTorch logits of $model failed" }
        $r = Compare-Files $model "self-$model" 'F32'
        $r[0..($r.Count - 2)]
        if ($r[-1] -ne 0) { throw "BloodTorch differs from itself for $model" }
        $bytes = [IO.File]::ReadAllBytes("$dir\self-$model.f32")
        [BitConverter]::GetBytes([single]100.0).CopyTo($bytes, 4 * 257 * 100 + 4 * 65)
        [IO.File]::WriteAllBytes("$dir\bent-$model.f32", $bytes)
        Copy-Item -LiteralPath "$dir\self-$model-greedy.txt" -Destination "$dir\bent-$model-greedy.txt"
        $r = Compare-Files $model "bent-$model" 'F32'
        $r[0..($r.Count - 2)]
        if ($r[-1] -ne 1) { throw "A changed logit passed the comparison for $model" }
    }

    $failed = @()
    $controlFailed = @()
    foreach ($model in 'small', 'large') {
        & $export "$dir\$model.bt03" "$dir\$model.gguf"
        if ($LASTEXITCODE) { throw "Export of $model failed" }
        $r = Compare-Copy $model "$dir\$model.gguf" "$model-F32" 'F32'
        $r[0..($r.Count - 2)]
        if ($r[-1] -ne 0) { $failed += "$model F32" }
        $moved = @{}
        foreach ($type in 'Q8_0', 'Q6_K', 'Q5_0', 'Q4_0', 'Q4_1', 'Q4_K_M') {
            $copy = Quantize-Copy $model $type
            $r = Compare-Copy $model $copy "$model-$type" $type
            $r[0..($r.Count - 2)]
            if ($r[-1] -ne 0) { $failed += "$model $type" }
            $moved[$type] = $copy
        }
        # Control: the 4-bit copy must lie outside the 8-bit thresholds, or the measures cannot tell types apart.
        $r = Compare-Copy $model $moved['Q4_0'] "$model-Q4_0-under-Q8_0" 'Q8_0'
        $r[0..($r.Count - 2)]
        # Only the large model gates: the small one may lie inside the 8-bit thresholds. A gate failure is
        # thrown after every result is printed.
        if ($r[-1] -ne 1) {
            if ($model -eq 'large') { $controlFailed += "$model Q4_0 passed the Q8_0 thresholds" }
            else { "Control not separating at $model size: the Q4_0 copy passed the Q8_0 thresholds" }
        }
    }
    # Width 32 is the smallest BloodTorch width. Its copies are only quantized, to show which types apply.
    & $export "$dir\tiny.bt03" "$dir\tiny.gguf"
    if ($LASTEXITCODE) { throw 'Export of tiny failed' }
    foreach ($type in 'Q8_0', 'Q6_K', 'Q5_0', 'Q4_0', 'Q4_1', 'Q4_K_M') { $null = Quantize-Copy 'tiny' $type }
    $global:LASTEXITCODE = 0
    if ($controlFailed) { throw "Control failed: $($controlFailed -join ', ')" }
    if ($failed) { throw "Outside the declared thresholds: $($failed -join ', ')" }
    'Every quantized copy is within its declared thresholds, and the control fails'
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
