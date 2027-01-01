# Finds which side of a batch distance between BloodTorch and llama.cpp is off, with a float64 forward pass of the
# same checkpoint (verify/gguf/float64.blood). Protocol: benchmarks/gguf-float64-cause-35/protocol.md, written before
# the first run. Needs the llama.cpp build of verify/gguf/CMakeLists.txt, see docs/gguf-verification.md. No Python.
#   -Rows     names of the rows, all by default. 2x64 and 4x128 calibrate the reference (its checks 1 to 4).
#   -WorkDir  a folder that keeps the checkpoints, GGUF files and llama.cpp's logits, and reuses them on a later run.
#             The default is a new temporary folder that is removed at the end.
# Exit 0 when the calibration rows pass every check of the protocol and the wrong copies of the trained row fail,
# 1 when one does not. The three rows of docs/gguf-verification.md that exceed their tolerance are measured, not judged: their
# outcome is printed by the rule of the protocol and does not change the exit status.
param(
    [Parameter(Mandatory)][string]$LlamaBuild,
    [string[]]$Rows,
    [string]$WorkDir,
    [string]$Tools = "$PSScriptRoot\..\.tools"
)
$ErrorActionPreference = 'Stop'
$Rows = @($Rows | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
$logits = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama_logits.exe | Select-Object -First 1
if (!$logits) { throw "llama_logits.exe missing below $LlamaBuild" }

# The rows of verify/gguf_large.ps1 with the same shapes, steps and lengths, plus the small model of verify/gguf.ps1.
# Named is the position of the largest distance in docs/gguf-verification.md, Was the distance of that run.
$Rows_ = @(
    @{ Name = '2x64'; Layers = 2; Width = 64; Stored = 256; Steps = 300; Length = 256; Calibration = $true; Tolerance = '0.001' }
    @{ Name = '4x128'; Layers = 4; Width = 128; Stored = 256; Steps = 300; Length = 256; Calibration = $true; Tolerance = '0.001' }
    @{ Name = '4x128-context-4096'; Layers = 4; Width = 128; Stored = 4096; Steps = 300; Length = 4096; Tolerance = '0.001'; Named = 3718; Was = 3.94e-3 }
    @{ Name = '4x128-past-stored-1024'; Layers = 4; Width = 128; Stored = 1024; Steps = 300; Length = 2048; Tolerance = '0.001'; Named = 1927; Was = 1.25e-3 }
    @{ Name = '2x2048-64-heads'; Layers = 2; Width = 2048; Stored = 1024; Steps = 80; Length = 1024; Tolerance = '0.006'; Named = 931; Was = 3.29e-2; Wrong = $true }
    @{ Name = '2x2048-random-weights'; Layers = 2; Width = 2048; Stored = 1024; Steps = 0; Length = 1024; Tolerance = '0.006'; Named = 931; Varied = '2' }
)
if ($Rows) {
    foreach ($r in $Rows) { if ($Rows_.Name -notcontains $r) { throw "Unknown row $r" } }
    $Rows_ = @($Rows_ | Where-Object { $Rows -contains $_.Name })
}

. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$keep = [bool]$WorkDir
if ($keep) { $dir = (New-Item -ItemType Directory -Force -Path $WorkDir).FullName }
else { $dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-float64-$([guid]::NewGuid())")).FullName }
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

    function Number($text) { $v = 0.0; if ([double]::TryParse($text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { $v } else { [double]::PositiveInfinity } }
    function Fmt([double]$x) { $x.ToString('0.000e+0', [Globalization.CultureInfo]::InvariantCulture) }
    # "worst NAME D at T" -> D, T
    function Worst($lines, $name) {
        $m = @($lines | ForEach-Object { [regex]::Match($_, "^worst $name (\S+) at (\d+)$") } | Where-Object Success)
        if ($m.Count -ne 1) { throw "no 'worst $name' line" }
        @((Number $m[0].Groups[1].Value), [int]$m[0].Groups[2].Value)
    }

    # llama.cpp's FP32 logits of all positions, kept in $dir. Fresh runs only write what is missing.
    function Run-Llama($Gguf, $Ids, $Name) {
        if (!(Test-Path "$dir\$Name.f32")) {
            & $logits.FullName $Gguf $Ids "$dir\$Name.f32" "$dir\$Name-last.f32" 64 64 "$dir\$Name-greedy.txt" 2>$null
            if ($LASTEXITCODE) { throw "llama.cpp could not run $Name" }
        }
    }
    function Float64($Reference, $Ids, $Name, $Mode, $Positions) {
        $lines = @(& $check float64 $Reference $Ids "$dir\$Name.f32" $Mode @($Positions))
        if ($LASTEXITCODE) { throw "float64 $Mode of $Name failed" }
        ,$lines
    }

    foreach ($row in $Rows_) {
        $name = $row.Name
        $varied = if ($row.Varied) { $row.Varied } else { '8' }
        try {
            "== $name"
            if (!(Test-Path "$dir\$name.bt03")) {
                & $check shape $dir $name $row.Layers $row.Width $row.Stored $row.Steps $row.Length
                if ($LASTEXITCODE) { throw "Generating $name failed" }
            }
            if (!(Test-Path "$dir\$name.gguf")) {
                & $export "$dir\$name.bt03" "$dir\$name.gguf" | Out-Null
                if ($LASTEXITCODE) { throw "glyphraft-gguf exited with $LASTEXITCODE" }
            }
            Run-Llama "$dir\$name.gguf" "$dir\$name-ids.txt" $name
            # BloodTorch against llama.cpp as gguf_large.ps1 compares them: the rows that fail there must fail the same way here.
            $n = $row.Length
            $cmp = @(& $check compare "$dir\$name.bt03" "$dir\$name-ids.txt" "$dir\$name.f32" "$dir\$name-last.f32" 64 64 "$dir\$name-greedy.txt" $row.Tolerance $varied)
            if ($LASTEXITCODE -gt 1) { throw "Comparison of $name could not run" }
            $cmp | Where-Object { $_ -match '^(length|all) ' } | ForEach-Object { "$name $_" }
            "$name compare exit $LASTEXITCODE (tolerance $($row.Tolerance))"

            $positions = [Collections.Generic.SortedSet[int]]::new()
            if ($row.Named) { foreach ($d in -3..3) { $positions.Add($row.Named + $d) | Out-Null } }
            foreach ($k in 0..15) { $positions.Add([int]($k * $n / 16)) | Out-Null }
            $positions.Add($n - 1) | Out-Null
            $pos = @($positions | Where-Object { $_ -lt $n })

            $exact = Float64 "$dir\$name.bt03" "$dir\$name-ids.txt" $name 'exact' $pos
            $exact | ForEach-Object { "$name $_" }
            $a = Worst $exact 'bloodtorch_vs_float64'; $b = Worst $exact 'llama_vs_float64'; $c = Worst $exact 'bloodtorch_vs_llama'
            if (@($exact | Where-Object { $_ -eq 'triangle violations 0' }).Count -ne 1) { throw "$name has positions where the distance exceeds the sum of the other two" }
            $modes = if ($row.Calibration) { 'reverse-order', 'bt-rope', 'ggml-rope', 'wrong-pairs', 'wrong-scale', 'wrong-gelu' } else { 'reverse-order', 'bt-rope', 'ggml-rope' }
            $variant = @{}
            foreach ($mode in $modes) {
                $lines = Float64 "$dir\$name.bt03" "$dir\$name-ids.txt" $name $mode @()
                $lines | Where-Object { $_ -match '^(worst|quantiles|profile) (variant_vs_float64|bloodtorch_vs_variant)|^variant_at_worst' } | ForEach-Object { "$name $mode $_" }
                $variant[$mode] = $lines
            }
            # Own accuracy of the reference (check 2): reverse order moves no logit by more than 1e-9.
            $rev = Worst $variant['reverse-order'] 'variant_vs_float64'
            if ($rev[0] -gt 1e-9) { throw "$name reference reverse-order differs by $(Fmt $rev[0])" }
            "$name reference own accuracy: reverse-order differs by at most $(Fmt $rev[0])"

            if ($row.Calibration) {
                if ($a[0] -gt 1e-4) { throw "$name BloodTorch is $(Fmt $a[0]) from the reference (check 1: at most 1e-4)" }
                foreach ($mode in 'wrong-pairs', 'wrong-scale') {
                    $w = Worst $variant[$mode] 'bloodtorch_vs_variant'
                    if (!($w[0] -gt 1e-3)) { throw "$name $mode is only $(Fmt $w[0]) from BloodTorch (check 3: more than 1e-3)" }
                }
                $w = Worst $variant['wrong-gelu'] 'bloodtorch_vs_variant'
                "$name wrong-gelu is $(Fmt $w[0]) from BloodTorch (reported, not a check)"
                if ($b[0] -gt 1e-3) { throw "$name llama.cpp is $(Fmt $b[0]) from the reference (check 4: at most 1e-3)" }
                "$name calibration: reference within $(Fmt $a[0]) of BloodTorch and $(Fmt $b[0]) of llama.cpp, wrong-pairs and wrong-scale detected"
                continue
            }

            # The rule of the protocol at the position of the largest BloodTorch-llama.cpp distance.
            $t = $c[1]
            $at = @($exact | ForEach-Object { [regex]::Match($_, "^position $t bloodtorch_vs_float64 (\S+) llama_vs_float64 (\S+) bloodtorch_vs_llama (\S+)$") } | Where-Object Success)[0]
            $pa = Number $at.Groups[1].Value; $pb = Number $at.Groups[2].Value; $pc = Number $at.Groups[3].Value
            $top = [double]([regex]::Match($exact[0], 'largest_logit (\S+)').Groups[1].Value)
            $outcome = if ($pa -ge 4 * $pb -and $pa -ge $pc / 2) { "BloodTorch's FP32 forward pass is the larger source" }
                elseif ($pb -ge 4 * $pa -and $pb -ge $pc / 2) { "llama.cpp's FP32 forward pass is the larger source" }
                else { 'two valid FP32 programs that sum differently, neither is off' }
            "$name decision at position ${t}: a(BloodTorch to float64) $(Fmt $pa), b(llama.cpp to float64) $(Fmt $pb), c(BloodTorch to llama.cpp) $(Fmt $pc), largest logit $(Fmt $top), a/L $(Fmt ($pa/$top)), b/L $(Fmt ($pb/$top)) -> $outcome"
            if ($row.Was) { "$name reproduces #10: position $t (was $($row.Named)), distance $(Fmt $pc) (was $(Fmt $row.Was))" }
            foreach ($mode in 'bt-rope', 'ggml-rope') {
                $r = [regex]::Match(($variant[$mode] | Where-Object { $_ -like 'variant_at_worst*' }), '^variant_at_worst (\d+) (\S+)$')
                "$name $mode alone moves float64 by $(Fmt (Number $r.Groups[2].Value)) at position $($r.Groups[1].Value) (to compare with a $(Fmt $pa) and b $(Fmt $pb))"
            }

            if ($row.Wrong) {
                foreach ($mode in 'unordered', 'parallel') {
                    $copy = "$name-$mode"
                    & $check variant $mode "$dir\$name.gguf" "$dir\$copy.gguf"
                    if ($LASTEXITCODE) { throw "Writing the $mode copy of $name failed" }
                    Run-Llama "$dir\$copy.gguf" "$dir\$name-ids.txt" $copy
                    $wc = @(& $check compare "$dir\$name.bt03" "$dir\$name-ids.txt" "$dir\$copy.f32" "$dir\$copy-last.f32" 64 64 "$dir\$copy-greedy.txt" $row.Tolerance $varied)
                    if ($LASTEXITCODE -ne 1) { throw "The $mode copy of $name did not fail the comparison (exit $LASTEXITCODE)" }
                    $wc | Where-Object { $_ -match '^all ' } | ForEach-Object { "$copy $_" }
                    $wl = Float64 "$dir\$name.bt03" "$dir\$name-ids.txt" $copy 'exact' @()
                    $wl | Where-Object { $_ -match '^worst llama_vs_float64' } | ForEach-Object { "$copy $_" }
                    "$copy fails the comparison with the row's tolerance $($row.Tolerance), as it must"
                }
            }
        } catch {
            "FAILED ${name}: $($_.Exception.Message)"
            $failures += $name
        } finally {
            if (!$keep) { Get-ChildItem -LiteralPath $dir -Filter "$name*" | Remove-Item -Force }
        }
    }
    if ($failures) { $global:LASTEXITCODE = 1; throw "Failed: $($failures -join ', ')" }
    $global:LASTEXITCODE = 0
    'float64 reference checks passed'
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    if (!$keep) { Remove-Item -LiteralPath $dir -Recurse -Force }
}
