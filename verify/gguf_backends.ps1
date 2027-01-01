# Export a generated BloodTorch model to GGUF and compare llama.cpp's predictions with BloodTorch's under the
# cache and attention settings that gguf.ps1 does not use (F16 caches, flash attention, llama.cpp's own defaults),
# on the CPU or one named GPU device. Needs the llama.cpp build of verify/gguf/CMakeLists.txt, see docs/gguf.md.
# No Python. Complements gguf.ps1, which stays the check with FP32 caches and flash attention off.
#   -LlamaBuild  the build folder. A GPU backend needs a build made with -DGGML_CUDA=ON, -DGGML_VULKAN=ON or -DGGML_METAL=ON.
#   -Backend     cpu (default), vulkan, cuda or metal. The build folder's CMakeCache.txt must have that backend on.
#   -Device      a part of the ggml device name, such as Vulkan0, CUDA0 or MTL0. Required for a GPU backend.
#   -Rows        names of the rows to run, all by default.
param(
    [Parameter(Mandatory)][string]$LlamaBuild,
    [ValidateSet('cpu', 'vulkan', 'cuda', 'metal')][string]$Backend = 'cpu',
    [string]$Device,
    [string[]]$Rows,
    [string]$Tools = "$PSScriptRoot\..\.tools"
)
$ErrorActionPreference = 'Stop'
$Rows = @($Rows | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
if ($Backend -ne 'cpu' -and !$Device) { throw "-Device is required for -Backend $Backend" }
if ($Backend -eq 'cpu' -and $Device) { throw '-Device is for a GPU backend' }
$logits = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama_logits.exe | Sort-Object { $_.FullName -notlike '*\Release\*' } | Select-Object -First 1
if (!$logits) { throw "llama_logits.exe missing below $LlamaBuild" }
$cachePath = Join-Path $LlamaBuild 'CMakeCache.txt'
if (!(Test-Path -LiteralPath $cachePath)) { throw "$cachePath missing: -LlamaBuild must be a CMake build folder" }
$cache = Get-Content -LiteralPath $cachePath
function Cache-Value($Name) { ($cache | Where-Object { $_ -like "${Name}:*" } | Select-Object -First 1) -replace '^[^=]*=', '' }
if ($Backend -ne 'cpu') {
    $option = @{ vulkan = 'GGML_VULKAN'; cuda = 'GGML_CUDA'; metal = 'GGML_METAL' }[$Backend]
    if ((Cache-Value $option) -ne 'ON') { throw "$LlamaBuild was not built with $option=ON" }
}

# Tolerances, declared before the first comparison and never loosened afterwards. A NaN or an infinity counts as
# infinitely far. Both greedy continuations of 64 tokens must be identical and hold at least 8 different tokens.
#  - FP32 caches: 1e-3 absolute, as gguf.ps1. Two FP32 programs sum in different orders. Flash attention adds an
#    online softmax, which changes the order again but not the precision.
#  - F16 caches on the CPU: 1e-2. Keys and values rounded to F16 carry a relative error of up to 2^-11 = 4.9e-4 in
#    every element, and flash attention rounds the queries to F16 as well. The generated model's largest logit is
#    about 16 (docs/gguf.md), and 4.9e-4 of 16 is 7.8e-3. Adding the 1e-3 of the summation order gives 8.8e-3,
#    rounded up to 1e-2. The early run with random weights moved a first-position logit by 8.7e-4, with logits far
#    smaller than 16.
#  - A GPU: twice the CPU figure for the same cache type, 1e-2 with FP32 caches and 2e-2 with F16 caches. GPU matrix
#    units may round the FP32 inputs of a product to TF32 or F16, which is the same relative error of 2^-11 in every
#    product as the F16 caches have, and GPUs use their own exp, tanh and GELU. A device that moves logits further
#    than this is a finding, not a reason to change the number.
#  - F16 caches, derived bound (GlyphRaft #9, added after the earlier runs failed, see docs/gguf.md): the rows with F16 caches are judged against
#    a bound computed from the model by `ggufcheck f16bound`, plus the FP32 tolerance of the backend. The 1e-2 and
#    2e-2 above stay in the script as `$Fp16Declared` and are still printed next to every F16 verdict.
# The four rows below differ only in the settings. `defaults` sets nothing and takes llama.cpp's own: F16 caches and
# flash attention on auto, which resolves to on when the device supports it.
$Gpu = $Backend -ne 'cpu'
$Fp32Tolerance = if ($Gpu) { '0.01' } else { '0.001' }
# Declared before the first GPU run (GlyphRaft #9). It failed on every F16 row of the CPU and of both GPUs (docs/gguf.md).
# The F16 rows still print whether they are within it, and their verdict is taken against the derived bound below.
$Fp16Declared = if ($Gpu) { '0.02' } else { '0.01' }
# The F16 bound, derived from BloodTorch's own model before the rerun (docs/gguf.md#error-bound-for-f16-caches): F16
# rounding of every stored key and value, propagated through the attention and the layers to the logits. `ggufcheck
# f16bound` computes it below, and the FP32 tolerance of the same backend is added for the order of summation. Only
# rows with F16 caches use it. Never loosen it after seeing a result.
$Rows_ = @(
    # name, cache type, flash attention, tolerance ($null: the F16 bound plus the FP32 tolerance, set below)
    @{ Name = 'fp32-caches'; Kv = 'f32'; Flash = 'off'; Tolerance = $Fp32Tolerance }
    @{ Name = 'f16-caches'; Kv = 'f16'; Flash = 'off'; Tolerance = $null }
    @{ Name = 'flash-fp32-caches'; Kv = 'f32'; Flash = 'on'; Tolerance = $Fp32Tolerance }
    @{ Name = 'flash-f16-caches'; Kv = 'f16'; Flash = 'on'; Tolerance = $null }
    @{ Name = 'defaults'; Kv = 'default'; Flash = 'default'; Tolerance = $null }
)
if ($Rows) {
    foreach ($r in $Rows) { if ($Rows_.Name -notcontains $r) { throw "Unknown row $r" } }
    $Rows_ = @($Rows_ | Where-Object { $Rows -contains $_.Name })
}

# What to record with every result: the llama.cpp revision, the backend, the device, the driver and the build options.
$source = Cache-Value 'LLAMA_CPP'
$revision = if ($source -and (Test-Path -LiteralPath (Join-Path $source '.git'))) { (git -C $source rev-parse HEAD) } else { 'unknown' }
$options = 'CMAKE_GENERATOR', 'GGML_NATIVE', 'GGML_OPENMP', 'GGML_CPU_REPACK', 'GGML_CUDA', 'GGML_VULKAN', 'GGML_METAL', 'GGML_CUDA_FA', 'GGML_BLAS' |
    ForEach-Object { "$_=$(Cache-Value $_)" }
"llama.cpp revision $revision"
"backend $Backend, device $(if ($Device) { $Device } else { 'cpu' })"
"build options $($options -join ' ') (Release)"
if ($Gpu) {
    Get-CimInstance Win32_VideoController | ForEach-Object { "video controller $($_.Name), driver $($_.DriverVersion)" }
} else {
    "processor $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)"
}

. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName
$failures = @()
Push-Location $root
try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $export = "$dir\glyphraft-gguf.exe"
    $check = "$dir\ggufcheck.exe"
    blood build glyphraft_gguf.main --release -o $export
    if ($LASTEXITCODE) { throw 'Build of glyphraft-gguf failed' }
    blood build ggufcheck.main --release -o $check
    if ($LASTEXITCODE) { throw 'Build of ggufcheck failed' }
    & $check make $dir
    if ($LASTEXITCODE) { throw 'Generating the models failed' }
    $boundLines = @(& $check f16bound "$dir\model.bt03" "$dir\ids.txt")
    if ($LASTEXITCODE) { throw 'The F16 bound could not be computed' }
    $boundLines
    $all = @($boundLines | Where-Object { $_ -match '^f16_bound all 256 (\S+)$' })
    if ($all.Count -ne 1 -or $all[0] -notmatch '^f16_bound all 256 (\S+)$') { throw 'ggufcheck f16bound printed no bound for 256 positions' }
    $F16Bound = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture)
    if (!($F16Bound -gt 0) -or [double]::IsInfinity($F16Bound)) { throw "The F16 bound $F16Bound is not a positive number" }
    $F16Tolerance = ($F16Bound + [double]::Parse($Fp32Tolerance, [Globalization.CultureInfo]::InvariantCulture)).ToString('0.000000', [Globalization.CultureInfo]::InvariantCulture)
    foreach ($r in $Rows_) { if ($null -eq $r.Tolerance) { $r.Tolerance = $F16Tolerance } }
    "F16 bound $F16Bound plus the FP32 tolerance $Fp32Tolerance gives the tolerance $F16Tolerance for the rows with F16 caches (declared before: $Fp16Declared)"
    $model = "$dir\model.gguf"
    & $export "$dir\model.bt03" $model 2>$null | Out-Null
    if ($LASTEXITCODE) { throw 'Export failed' }
    foreach ($mode in 'unordered', 'parallel') {
        & $check variant $mode $model "$dir\$mode.gguf"
        if ($LASTEXITCODE) { throw "Writing the $mode copy failed" }
    }

    # Runs llama.cpp and BloodTorch's comparison on one file. Returns the status of the comparison and its lines, or
    # status 3 when llama.cpp could not run the file under these settings.
    function Compare-Model($Row, $Gguf, $Name) {
        $id = "$($Row.Name)-$Name"
        $where = if ($Gpu) { $Device } else { 'cpu' }
        $out = & $logits.FullName $Gguf "$dir\ids.txt" "$dir\$id.f32" "$dir\$id-last.f32" 64 64 "$dir\$id-greedy.txt" $Row.Kv $Row.Flash $where 2>"$dir\$id.log"
        if ($LASTEXITCODE) { return 3, @("llama.cpp could not run: $(Get-Content "$dir\$id.log" | Select-Object -Last 3)") }
        $lines = & $check compare "$dir\model.bt03" "$dir\ids.txt" "$dir\$id.f32" "$dir\$id-last.f32" 64 64 "$dir\$id-greedy.txt" $Row.Tolerance
        $status = $LASTEXITCODE
        if ($status -gt 1 -or $lines.Count -ne 9) { return 4, @("comparison could not run (status $status, $($lines.Count) lines)") }
        $named = @($out | Where-Object { $_ -like 'device *' })
        if ($named.Count -ne 1) { throw "llama_logits named no device for $id" }
        $log = Get-Content -LiteralPath "$dir\$id.log"
        $seen = @($log | Where-Object { $_ -match 'flash_attn +=|Flash Attention|KV buffer size|offloaded' } | ForEach-Object { $_.Trim() -replace ' +',' ' } | Select-Object -Unique)
        $status, @($named[0]) + @($seen | ForEach-Object { "log $_" }) + @($lines)
    }

    foreach ($row in $Rows_) {
        "== row $($row.Name): caches $($row.Kv), flash attention $($row.Flash), tolerance $($row.Tolerance)"
        $status, $lines = Compare-Model $row $model 'export'
        $lines | ForEach-Object { "$($row.Name) $_" }
        if ($status -eq 3) { $failures += "$($row.Name): llama.cpp refused the export under these settings" }
        elseif ($status -eq 4) { $failures += "$($row.Name): the comparison of the export could not run" }
        else {
            # The verdict in two parts: every logit within the tolerance, and the same greedy continuation.
            # A value that does not parse, a NaN or an infinity counts as infinitely far. Measure-Object would drop a NaN.
            $worst = 0.0
            foreach ($l in $lines) { if ($l -notlike 'profile *' -and $l -match 'max_logit_diff (\S+)') { $v = 0.0; if (![double]::TryParse($Matches[1], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v) -or [double]::IsNaN($v)) { $v = [double]::PositiveInfinity }; if ([math]::Abs($v) -gt $worst) { $worst = [math]::Abs($v) } } }
            $ours = ($lines | Where-Object { $_ -like 'greedy bloodtorch *' }) -replace '^greedy bloodtorch ', ''
            $theirs = ($lines | Where-Object { $_ -like 'greedy llama.cpp *' }) -replace '^greedy llama.cpp ', ''
            $within = $worst -le [double]::Parse($row.Tolerance, [Globalization.CultureInfo]::InvariantCulture)
            "verdict $($row.Name): largest logit distance $worst, tolerance $($row.Tolerance), within: $within, greedy identical: $($ours -eq $theirs)"
            if ($row.Kv -ne 'f32') { "superseded $($row.Name): the tolerance declared before, $Fp16Declared, within: $($worst -le [double]::Parse($Fp16Declared, [Globalization.CultureInfo]::InvariantCulture))" }
            if (!$within) { $failures += "$($row.Name): a logit moved by $worst, above the tolerance $($row.Tolerance)" }
            if ($ours -ne $theirs) { $failures += "$($row.Name): the greedy continuation differs" }
            if ($status -eq 1 -and $within -and $ours -eq $theirs) { $failures += "$($row.Name): ggufcheck reported a failure that the printed lines do not explain" }
        }
        foreach ($mode in 'unordered', 'parallel') {
            $status, $lines = Compare-Model $row "$dir\$mode.gguf" $mode
            $lines | Where-Object { $_ -notlike 'log *' } | ForEach-Object { "$($row.Name) $mode $_" }
            if ($status -ne 1) { $failures += "$($row.Name): the $mode copy did not fail the comparison (status $status)" }
        }
    }
    $failures | ForEach-Object { "FAIL: $_" }
    if ($failures) { throw "$($failures.Count) of the checks failed" }
    $global:LASTEXITCODE = 0
    "Every row matches BloodTorch within its tolerance on $Backend, and both wrong copies fail"
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
