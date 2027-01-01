# Export generated BloodTorch models of other sizes and contexts to GGUF, measure the export, and compare
# llama.cpp's predictions with BloodTorch's. Needs the llama.cpp build of verify/gguf/CMakeLists.txt, see
# docs/gguf-verification.md. No Python. Complements verify/gguf.ps1, which stays the check of the 2x64 model.
#   -ExportOnly  generates, exports and measures without llama.cpp, so -LlamaBuild is not needed.
#   -Rows        names of the rows to run, all by default.
#   -Batch       micro-batch size of llama.cpp for the batch of all positions (default: one micro-batch).
#                Run a row with several values (1, 64, 1024) to see whether the distances depend on it.
param(
    [string]$LlamaBuild,
    [string[]]$Rows,
    [switch]$ExportOnly,
    [int]$Batch = 0,
    [string]$Tools = "$PSScriptRoot\..\.tools"
)
$ErrorActionPreference = 'Stop'
$Rows = @($Rows | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
if (!$ExportOnly) {
    if (!$LlamaBuild) { throw '-LlamaBuild is required without -ExportOnly' }
    $logits = Get-ChildItem -LiteralPath $LlamaBuild -Recurse -Filter llama_logits.exe | Select-Object -First 1
    if (!$logits) { throw "llama_logits.exe missing below $LlamaBuild" }
}

# Tolerances, declared before the first comparison and never loosened afterwards. Both programs compute in FP32
# and sum in different orders, so the distance of a logit grows with the square root of the length of a sum.
# 1e-3 is the tolerance of verify/gguf.ps1, set for width 64, where the longest sum has 256 terms (the MLP).
# Width 2048 has sums of 2048 and 8192 terms, 32 times longer: 1e-3 * sqrt(32) = 5.7e-3, rounded up to 6e-3.
# A NaN or an infinity counts as infinitely far. Both greedy continuations must be identical and
# hold at least VARIED different tokens (2 for random weights, whose continuations repeat), or agreement would be trivial.
#
# Declared on 1 January 2027, before any comparison of the 1.28-billion row (24 layers, width 2048, 64 heads, context
# 4096, random weights; the 2,048-wide row scaled by depth and context): the distance of a residual stream that
# sums 24 layers instead of 2 grows with sqrt(24/2) = 3.5, and attention sums of up to 4096 terms instead of 1024
# with sqrt(4) = 2. 6e-3 * 3.5 * 2 = 4.2e-2, rounded up to 5e-2. The trained 2x2048 row exceeds its own 6e-3,
# see docs/gguf-verification.md, so this bound has no support from trained weights and a pass says little about them.
$Rows_ = @(
    # name, layers, width, stored context, training steps, IDs, tolerance, wrong copies (both or none)
    @{ Name = '4x128'; Layers = 4; Width = 128; Stored = 256; Steps = 300; Length = 256; Tolerance = '0.001'; Wrong = $true }
    @{ Name = '6x192'; Layers = 6; Width = 192; Stored = 256; Steps = 300; Length = 256; Tolerance = '0.001'; Wrong = $true }
    @{ Name = '2x512-16-heads'; Layers = 2; Width = 512; Stored = 256; Steps = 100; Length = 256; Tolerance = '0.001'; Wrong = $true }
    @{ Name = '4x128-context-1024'; Layers = 4; Width = 128; Stored = 1024; Steps = 300; Length = 1024; Tolerance = '0.001'; Wrong = $false }
    @{ Name = '4x128-context-4096'; Layers = 4; Width = 128; Stored = 4096; Steps = 300; Length = 4096; Tolerance = '0.001'; Wrong = $false }
    # 2048 IDs in a file that stores 1024: llama.cpp runs past its trained context.
    @{ Name = '4x128-past-stored-1024'; Layers = 4; Width = 128; Stored = 1024; Steps = 300; Length = 2048; Tolerance = '0.001'; Wrong = $false }
    # The widest and deepest shape BloodTorch v0.6.2 builds is capped at 150,000,000 parameters.
    @{ Name = '2x2048-64-heads'; Layers = 2; Width = 2048; Stored = 1024; Steps = 80; Length = 1024; Tolerance = '0.006'; Wrong = $true }
    # The same shape untrained: random weights, as the 1.28-billion row has, at a scale BloodTorch builds.
    @{ Name = '2x2048-random-weights'; Layers = 2; Width = 2048; Stored = 1024; Steps = 0; Length = 1024; Tolerance = '0.006'; Wrong = $true; Varied = '2' }
    # The 1.28-billion row of GlyphRaft #10, run only when named. BloodTorch v0.6.2 refuses the shape, see docs/gguf.md and docs/gguf-verification.md.
    @{ Name = '24x2048-random-weights'; Layers = 24; Width = 2048; Stored = 4096; Steps = 0; Length = 4096; Tolerance = '0.05'; Wrong = $false; Varied = '2'; Only = $true }
)
$Varied = '8'
if ($Rows) {
    foreach ($r in $Rows) { if ($Rows_.Name -notcontains $r -and $r -ne 'average') { throw "Unknown row $r" } }
    $Rows_ = @($Rows_ | Where-Object { $Rows -contains $_.Name })
} else { $Rows_ = @($Rows_ | Where-Object { !$_.Only }) }

. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-large-$([guid]::NewGuid())")).FullName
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

    # Runs the export and samples its memory. The peaks of a run that ends within a few samples are not exact.
    # The seconds are printed for orientation only: a timing result needs a quiet machine and its own record.
    function Export-Measured($Checkpoint, $Out) {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $p = Start-Process -FilePath $export -ArgumentList "`"$Checkpoint`"", "`"$Out`"" -NoNewWindow -PassThru
        $null = $p.Handle
        [int64]$peak = 0; [int64]$commit = 0
        while (!$p.HasExited) {
            $p.Refresh()
            $peak = [Math]::Max($peak, $p.PeakWorkingSet64)
            $commit = [Math]::Max($commit, $p.PeakPagedMemorySize64)
            Start-Sleep -Milliseconds 20
        }
        $p.WaitForExit()
        if ($p.ExitCode -ne 0) { throw "glyphraft-gguf exited with $($p.ExitCode)" }
        $in = (Get-Item -LiteralPath $Checkpoint).Length
        $outSize = (Get-Item -LiteralPath $Out).Length
        'export checkpoint {0:N0} bytes, GGUF {1:N0} bytes, peak working set {2:N0} MiB ({3:N2} x checkpoint), peak commit {4:N0} MiB, {5:N1} s (not a result)' -f
            $in, $outSize, ($peak/1MB), ($peak/$in), ($commit/1MB), $clock.Elapsed.TotalSeconds
    }

    # llama.cpp's output for one GGUF file, then BloodTorch's on the same IDs. Returns 0 within the tolerance, 1 if not.
    function Compare-Model($Gguf, $Reference, $Ids, $Name, $Tolerance) {
        $n = @(Get-Content -LiteralPath $Ids | Where-Object { $_ }).Count
        $runs = @(@(1, 2, 127, 128, $n) | Where-Object { $_ -le $n } | Sort-Object -Unique).Count
        & $logits.FullName $Gguf $Ids "$dir\$Name.f32" "$dir\$Name-last.f32" 64 64 "$dir\$Name-greedy.txt" @(if ($Batch -gt 0) { 'f32'; 'off'; 'default'; $Batch }) 2>$null
        if ($LASTEXITCODE) { throw "llama.cpp could not run $Name" }
        $lines = & $check compare $Reference $Ids "$dir\$Name.f32" "$dir\$Name-last.f32" 64 64 "$dir\$Name-greedy.txt" $Tolerance $Varied
        $status = $LASTEXITCODE
        Remove-Item -LiteralPath "$dir\$Name.f32", "$dir\$Name-last.f32", "$dir\$Name-greedy.txt"
        if ($status -gt 1 -or @($lines).Count -ne $runs + 4) { throw "Comparison of $Name could not run" }
        $lines | ForEach-Object { "$Name $_" }
        $status
    }

    foreach ($row in $Rows_) {
        $name = $row.Name
        $Varied = if ($row.Varied) { $row.Varied } else { '8' }
        try {
            "== $name"
            & $check shape $dir $name $row.Layers $row.Width $row.Stored $row.Steps $row.Length
            if ($LASTEXITCODE) { throw "Generating $name failed" }
            Export-Measured "$dir\$name.bt03" "$dir\$name.gguf"
            if ($ExportOnly) { continue }
            $got = @(Compare-Model "$dir\$name.gguf" "$dir\$name.bt03" "$dir\$name-ids.txt" $name $row.Tolerance)
            $got[0..($got.Count - 2)]
            if ($got[-1] -ne 0) { throw "$name differs from BloodTorch" }
            if ($row.Wrong) {
                foreach ($mode in 'unordered', 'parallel') {
                    & $check variant $mode "$dir\$name.gguf" "$dir\$name-$mode.gguf"
                    if ($LASTEXITCODE) { throw "Writing the $mode copy of $name failed" }
                    $got = @(Compare-Model "$dir\$name-$mode.gguf" "$dir\$name.bt03" "$dir\$name-ids.txt" "$name-$mode" $row.Tolerance)
                    $got[0..($got.Count - 2)]
                    if ($got[-1] -ne 1) { throw "The $mode copy of $name passed the comparison" }
                    Remove-Item -LiteralPath "$dir\$name-$mode.gguf"
                }
            }
            "$name matches llama.cpp$(if ($row.Wrong) { ', and both wrong copies fail' })"
        } catch {
            "FAILED ${name}: $($_.Exception.Message)"
            $failures += $name
        } finally {
            Get-ChildItem -LiteralPath $dir -Filter "$name*" | Remove-Item -Force
        }
    }

    # An averaged training file (BTR2) must give llama.cpp the average's predictions, not those of its weights.
    if (!$Rows -or $Rows -contains 'average') {
        try {
            '== average'
            & $check average $dir
            if ($LASTEXITCODE) { throw 'Generating the averaged file failed' }
            $head = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes("$dir\average.btr2")[0..3])
            if ($head -ne 'BTR2') { throw "average.btr2 starts with $head" }
            Export-Measured "$dir\average.btr2" "$dir\average.gguf"
            if (!$ExportOnly) {
                $got = @(Compare-Model "$dir\average.gguf" "$dir\average.btr2" "$dir\average-ids.txt" 'average' '0.001')
                $got[0..($got.Count - 2)]
                if ($got[-1] -ne 0) { throw 'The export of the average differs from BloodTorch''s average' }
                $got = @(Compare-Model "$dir\average.gguf" "$dir\final.bt03" "$dir\average-ids.txt" 'average-weights' '0.001')
                $got[0..($got.Count - 2)]
                if ($got[-1] -ne 1) { throw 'The average gave the predictions of the final weights' }
                'average matches llama.cpp, and the final weights do not'
            }
        } catch {
            "FAILED average: $($_.Exception.Message)"
            $failures += 'average'
        }
    }
    if ($failures) { $global:LASTEXITCODE = 1; throw "Failed: $($failures -join ', ')" }
    $global:LASTEXITCODE = 0
    if ($ExportOnly) { 'every row exported' } else { 'larger and longer GGUF exports match llama.cpp' }
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
