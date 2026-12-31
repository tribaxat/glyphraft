# Read a generated GPT-2 XL sized safetensors file (about 6.4 GB) one tensor at a time in new
# processes, record the peak memory and delete the file. Needs 7 GB of free disk and, for the
# default size, 12 GB of RAM to be available. No Python and no downloaded model.
# -Layers 1 runs the same steps on a small file. The small cases of the format run in build.ps1.
param(
    [string]$Tools = "$PSScriptRoot\..\.tools",
    [int]$Layers = 48,
    [switch]$NoConvert
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName

# One entry per tensor: name and F32 shape. Payload byte j of tensor k, counted in data order, is (7k + j) mod 256.
function Get-Specs([int]$layers) {
    $e = 1600
    $s = @(@{ n = 'wte.weight'; s = @(50257, $e) }, @{ n = 'wpe.weight'; s = @(1024, $e) })
    for ($i = 0; $i -lt $layers; $i++) {
        $p = "h.$i"
        $s += @{ n = "$p.ln_1.weight"; s = @($e) }, @{ n = "$p.ln_1.bias"; s = @($e) }
        $s += @{ n = "$p.attn.bias"; s = @(1, 1, 1024, 1024) }
        $s += @{ n = "$p.attn.c_attn.weight"; s = @($e, (3 * $e)) }, @{ n = "$p.attn.c_attn.bias"; s = @(3 * $e) }
        $s += @{ n = "$p.attn.c_proj.weight"; s = @($e, $e) }, @{ n = "$p.attn.c_proj.bias"; s = @($e) }
        $s += @{ n = "$p.ln_2.weight"; s = @($e) }, @{ n = "$p.ln_2.bias"; s = @($e) }
        $s += @{ n = "$p.mlp.c_fc.weight"; s = @($e, (4 * $e)) }, @{ n = "$p.mlp.c_fc.bias"; s = @(4 * $e) }
        $s += @{ n = "$p.mlp.c_proj.weight"; s = @((4 * $e), $e) }, @{ n = "$p.mlp.c_proj.bias"; s = @($e) }
    }
    $s += @{ n = 'ln_f.weight'; s = @($e) }, @{ n = 'ln_f.bias'; s = @($e) }
    $s
}

# The header, padded to a multiple of 8 bytes, and the size of every payload.
function Get-Header($specs) {
    $json = New-Object System.Text.StringBuilder
    [void]$json.Append('{"__metadata__":{"format":"pt"}')
    [uint64]$pos = 0
    $sizes = @()
    foreach ($t in $specs) {
        [uint64]$n = 4
        foreach ($d in $t.s) { $n = $n * [uint64]$d }
        [void]$json.Append(",`"$($t.n)`":{`"dtype`":`"F32`",`"shape`":[$($t.s -join ',')],`"data_offsets`":[$pos,$($pos + $n)]}")
        $pos += $n
        $sizes += $n
    }
    [void]$json.Append('}')
    while ($json.Length % 8) { [void]$json.Append(' ') }
    @{ text = [Text.Encoding]::UTF8.GetBytes($json.ToString()); sizes = $sizes; data = $pos }
}

function New-Fixture([string]$path, $specs, [switch]$HeaderOnly) {
    $h = Get-Header $specs
    $fs = [IO.File]::Create($path)
    try {
        $fs.Write([BitConverter]::GetBytes([uint64]$h.text.Length), 0, 8)
        $fs.Write($h.text, 0, $h.text.Length)
        if (!$HeaderOnly) {
            $block = New-Object byte[] 1048576
            for ($k = 0; $k -lt $h.sizes.Count; $k++) {
                for ($t = 0; $t -lt 256; $t++) { $block[$t] = (7 * $k + $t) % 256 }
                for ($len = 256; $len -lt $block.Length; $len *= 2) { [Buffer]::BlockCopy($block, 0, $block, $len, $len) }
                [uint64]$left = $h.sizes[$k]
                while ($left -gt 0) {
                    $n = [int][Math]::Min([uint64]$block.Length, $left)
                    $fs.Write($block, 0, $n)
                    $left -= $n
                }
            }
        }
    } finally { $fs.Dispose() }
    $h
}

# Runs `stream check` and polls its peak working set and peak commit, in MiB, since the
# counters are gone when the process has exited.
function Invoke-Check([string]$file) {
    $words = @('check', $file)
    if (!$NoConvert) { $words += 'convert' }
    $p = Start-Process -FilePath $exe -ArgumentList $words -PassThru -NoNewWindow -RedirectStandardOutput "$dir\out.txt" -RedirectStandardError "$dir\err.txt"
    $ws = 0.0; $commit = 0.0
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (!$p.WaitForExit(1)) {
        try {
            $p.Refresh()
            $ws = [Math]::Max($ws, $p.PeakWorkingSet64 / 1MB)
            $commit = [Math]::Max($commit, $p.PeakPagedMemorySize64 / 1MB)
        } catch { }
    }
    $p.WaitForExit()
    @{ code = $p.ExitCode; out = (Get-Content -Raw "$dir\out.txt"); err = (Get-Content -Raw "$dir\err.txt"); ws = $ws; commit = $commit; seconds = $clock.Elapsed.TotalSeconds }
}

Push-Location $root
try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $exe = "$dir\stream.exe"
    blood build stream.main --release -o $exe
    if ($LASTEXITCODE) { throw 'Build failed' }

    $specs = Get-Specs $Layers
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dir))
    $plan = Get-Header $specs
    if ($drive.AvailableFreeSpace -lt $plan.data + 1GB) { throw "Not enough free disk space for $($plan.data) bytes" }

    # The smallest valid file.
    New-Fixture "$dir\tiny.safetensors" @(@{ n = 'a'; s = @(2) }) | Out-Null
    $base = Invoke-Check "$dir\tiny.safetensors"
    if ($base.code -or $base.out -notmatch 'tensors 1 bytes 8 ok') { throw "The tiny file failed: $($base.err)" }

    # A header that claims more than the file holds is refused before any payload is read.
    New-Fixture "$dir\claim.safetensors" $specs -HeaderOnly | Out-Null
    $claim = Invoke-Check "$dir\claim.safetensors"
    if (!$claim.code -or $claim.out -notmatch 'refused SafetensorsError.Truncated') { throw "A header that claims $($plan.data) bytes was not refused as Truncated: $($claim.out)" }

    $big = "$dir\xl.safetensors"
    $h = New-Fixture $big $specs
    $length = (Get-Item $big).Length
    $largest = ($h.sizes | Measure-Object -Maximum).Maximum
    $r = Invoke-Check $big
    if ($r.code -or $r.out -notmatch "tensors $($h.sizes.Count) bytes $($h.data) ok") { throw "Streaming read failed: $($r.err) $($r.out)" }

    # A file one byte short and one byte long are refused with the typed error.
    $fs = [IO.File]::OpenWrite($big)
    try { $fs.SetLength($length - 1) } finally { $fs.Dispose() }
    $short = Invoke-Check $big
    if (!$short.code -or $short.out -notmatch 'refused SafetensorsError.Truncated') { throw "A short file was accepted: $($short.out)" }
    $fs = [IO.File]::OpenWrite($big)
    try { $fs.SetLength($length + 1) } finally { $fs.Dispose() }
    $long = Invoke-Check $big
    if (!$long.code -or $long.out -notmatch 'refused SafetensorsError.Trailing') { throw "A long file was accepted: $($long.out)" }

    # One tensor, one conversion buffer, the header and 16 MiB for the program itself.
    $buffers = if ($NoConvert) { 1 } else { 2 }
    $allowed = ($buffers * $largest + $h.text.Length) / 1MB + 16
    '{0:N0} bytes in {1} tensors, largest {2:N0} bytes, header {3:N0} bytes' -f $h.data, $h.sizes.Count, $largest, $h.text.Length
    'read in {0:N1} s: peak working set {1:N0} MiB, peak commit {2:N0} MiB, allowed {3:N0} MiB' -f $r.seconds, $r.ws, $r.commit, $allowed
    if ($r.ws -gt $allowed -or $r.commit -gt $allowed) { throw 'Peak memory is above one tensor, one conversion buffer, the header and the program' }
    'streaming read is bounded and the damaged files are refused'
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
