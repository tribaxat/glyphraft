# Run the built glyphraft-gguf in new processes and check the one status line it prints on standard
# output, its reason codes, its exit status and that no refusal leaves OUT or a temporary file.
# Needs only the pinned tools: no llama.cpp and no Python. See docs/gguf.md#status-line.
# With -Program it checks that program instead of building one, as verify/release_exe.ps1 does for the release.
param([string]$Tools = "$PSScriptRoot\..\.tools", [string]$Program = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName
Push-Location $root
try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $exe = "$dir\glyphraft-gguf.exe"
    if ($Program) { $exe = (Resolve-Path -LiteralPath $Program).Path } else {
        blood build glyphraft_gguf.main --release -o $exe
        if ($LASTEXITCODE) { throw 'Build of glyphraft-gguf failed' }
    }
    blood build roundtrip.main --release -o "$dir\roundtrip.exe"
    if ($LASTEXITCODE) { throw 'Build of roundtrip failed' }
    $in = New-Item -ItemType Directory -Path "$dir\in"
    $work = New-Item -ItemType Directory -Path "$dir\work"

    # A BT03 file of 2 layers and width 64 with zero weights, which GlyphRaft accepts as a model.
    # $Pairs are the merges as left and right token numbers in rank order, one pair of 32-bit words each.
    function New-Checkpoint([string]$Path, [int[]]$Pairs = @(), [bool]$Memory = $false, [int]$w = 64, [int]$layers = 2) {
        $Merges = $Pairs.Count / 2
        $p = (257 + $Merges) * $w + $layers * (12 * $w * $w + 13 * $w) + 2 * $w + $(if ($Memory) { 17 * $w } else { 0 })
        $stream = [IO.File]::Create($Path)
        $b = New-Object IO.BinaryWriter($stream)
        $b.Write([Text.Encoding]::ASCII.GetBytes('BT03'))
        foreach ($v in $layers, $w, [int]$Memory, $Merges, 1, 32, 1, 128, 8) { $b.Write([uint32]$v) }
        $b.Write([uint64]$p)
        foreach ($v in $Pairs) { $b.Write([uint32]$v) }
        $b.Flush()
        $stream.SetLength(48 + 8 * $Merges + 4 * $p)
        $b.Close()
    }
    # BloodTorch's smallest external index: 8,263 words, vocabulary 257, no rows, CRC-32 in word 5.
    function New-Index([string]$Path) {
        $data = [byte[]]::new(8263 * 4)
        foreach ($pair in @(@(0, 1), @(1, 257), @(3, 1))) { [BitConverter]::GetBytes([uint32]$pair[1]).CopyTo($data, 4 * $pair[0]) }
        $crc = [uint32]::MaxValue
        foreach ($i in (0..19) + (24..($data.Length - 1))) {
            $crc = $crc -bxor $data[$i]
            for ($k = 0; $k -lt 8; $k++) { $crc = if ($crc -band 1) { ($crc -shr 1) -bxor 0xEDB88320 } else { $crc -shr 1 } }
        }
        [BitConverter]::GetBytes([uint32]($crc -bxor [uint32]::MaxValue)).CopyTo($data, 20)
        [IO.File]::WriteAllBytes($Path, $data)
    }
    function New-Tagged([string]$Path, [string]$Tag) {
        [IO.File]::WriteAllBytes($Path, [byte[]]([Text.Encoding]::ASCII.GetBytes($Tag) + [byte[]]::new(64)))
    }
    $good = "$in\model.bt03"
    New-Checkpoint $good
    New-Checkpoint "$in\memory.bt03" -Memory $true
    # Three merges ab, abc and bc with three different texts, and the same with a fourth that spells abc again.
    New-Checkpoint "$in\merges.bt03" -Pairs 97, 98, 257, 99, 98, 99
    New-Checkpoint "$in\duplicate.bt03" -Pairs 97, 98, 257, 99, 98, 99, 97, 259
    $bytes = [IO.File]::ReadAllBytes($good)
    [IO.File]::WriteAllBytes("$in\damaged.bt03", $bytes[0..($bytes.Length - 2)])
    [IO.File]::WriteAllText("$in\notes.txt", 'not a checkpoint')
    New-Tagged "$in\adapter.bta" 'BTA1'
    [IO.File]::WriteAllText("$in\adapter.json", '{"rank":4}')
    New-Tagged "$in\paired.btv" 'BTV1'
    New-Index "$in\index.bin"
    & "$dir\roundtrip.exe" predict "$root\fixtures\gpt2-tiny" "$in\imported.btp" | Out-Null
    if ($LASTEXITCODE) { throw 'Making the imported base failed' }
    $broken = [IO.File]::ReadAllBytes("$in\index.bin")
    $broken[20] = $broken[20] -bxor 1
    [IO.File]::WriteAllBytes("$in\index-damaged.bin", $broken)

    # One new process per call. Standard output must be exactly one JSON line.
    function Invoke-Cli([string[]]$Arguments, [hashtable]$Environment = @{}) {
        $psi = New-Object Diagnostics.ProcessStartInfo $exe
        foreach ($a in $Arguments) { $psi.ArgumentList.Add($a) }
        foreach ($k in $Environment.Keys) { $psi.Environment[$k] = $Environment[$k] }
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
        $psi.UseShellExecute = $false
        $proc = [Diagnostics.Process]::Start($psi)
        $out = $proc.StandardOutput.ReadToEndAsync()
        $err = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        [pscustomobject]@{ Code = $proc.ExitCode; Out = $out.Result; Err = $err.Result }
    }
    function Assert-Folder([string]$Folder, [string[]]$Names, [string]$What) {
        $left = (Get-ChildItem -LiteralPath $Folder -Force | ForEach-Object Name | Sort-Object) -join ','
        if ($left -ne (($Names | Sort-Object) -join ',')) { throw "$What left $left in $Folder" }
    }
    # $Key names the extra keys, comma separated, and a script block checks their values.
    function Assert-Line($r, [string]$What, [int]$Code, [string]$Status, [string]$Reason, [string]$Key = '', [scriptblock]$Check = $null) {
        if ($r.Code -ne $Code) { throw "${What}: exit $($r.Code), expected $Code. stderr: $($r.Err)" }
        if ($r.Out -notmatch '^\{[^\r\n]*\}\n$') { throw "${What}: standard output is not exactly one line: [$($r.Out)]" }
        $line = $r.Out | ConvertFrom-Json
        $keys = ($line.PSObject.Properties.Name) -join ','
        $want = (@('status', 'exit', 'reason') + $(if ($Key) { $Key -split ',' })) -join ','
        if ($keys -ne $want) { throw "${What}: keys $keys, expected $want" }
        if ($line.status -ne $Status -or $line.exit -ne $Code -or $line.reason -ne $Reason) { throw "${What}: line $($r.Out.Trim()), expected $Status $Code $Reason" }
        # One key passes its value to the check, several keys pass the whole line.
        if ($Key -and !(& $Check $(if ($Key.Contains(',')) { $line } else { $line.$Key }))) { throw "${What}: $Key is $($r.Out.Trim())" }
        "$What -> $($r.Out.Trim())"
    }
    function Expect-Refusal([string]$What, [string]$From, [int]$Code, [string]$Reason, [string]$Key = '', [scriptblock]$Check = $null) {
        $out = "$work\$What.gguf"
        $r = Invoke-Cli @($From, $out)
        Assert-Line $r $What $Code $(if ($Code -eq 1) { 'refused' } else { 'error' }) $Reason $Key $Check
        Assert-Folder $work @() "A refusal ($What)"
        if ($r.Err.Trim() -eq '') { throw "${What}: standard error is empty" }
    }

    # The valid control writes the file, and the line holds its byte count.
    $r = Invoke-Cli @($good, "$work\control.gguf")
    $size = (Get-Item "$work\control.gguf").Length
    Assert-Line $r 'valid control' 0 'ok' 'written' 'bytes' { param($v) $v -eq $size -and $v -gt 0 }
    if ($r.Err -ne '') { throw 'The valid control wrote to standard error' }
    Assert-Folder $work @('control.gguf') 'The valid control'
    $hash = (Get-FileHash "$work\control.gguf").Hash
    Remove-Item "$work\control.gguf"

    # Usage, an existing output and a missing input.
    Assert-Line (Invoke-Cli @()) 'no arguments' 2 'error' 'usage'
    Assert-Line (Invoke-Cli @('a', 'b', 'c')) 'three arguments' 2 'error' 'usage'
    Assert-Folder $work @() 'The usage errors'
    Invoke-Cli @($good, "$work\exists.gguf") | Out-Null
    Assert-Line (Invoke-Cli @($good, "$work\exists.gguf")) 'existing output' 2 'error' 'exists'
    $kept = (Get-FileHash "$work\exists.gguf").Hash
    if ($kept -ne $hash) { throw 'The existing output changed' }
    Assert-Folder $work @('exists.gguf') 'An existing output'
    Remove-Item "$work\exists.gguf"
    Expect-Refusal 'missing-input' "$in\none.bt03" 2 'missing_input'
    Expect-Refusal 'input-is-a-folder' "$in" 2 'file_error'
    $r = Invoke-Cli @($good, "$work\no-such-folder\out.gguf")
    Assert-Line $r 'missing output folder' 2 'error' 'file_error'
    Assert-Folder $work @() 'A missing output folder'

    # Each refusal with its own reason. The valid control above is the same model without the fault.
    Expect-Refusal 'damaged' "$in\damaged.bt03" 1 'damaged' 'at' { param($v) $v -ge 0 }
    Expect-Refusal 'not-a-checkpoint' "$in\notes.txt" 1 'damaged' 'at' { param($v) $v -eq 0 }
    Expect-Refusal 'aux-memory' "$in\memory.bt03" 1 'aux_memory'
    Expect-Refusal 'duplicate-token' "$in\duplicate.bt03" 1 'duplicate_token' 'first,second' { param($v) $v.first -eq 258 -and $v.second -eq 260 }
    # The valid control for it: three tokens with different texts are written, with the number of merges and the warning.
    $r = Invoke-Cli @("$in\merges.bt03", "$work\merges.gguf")
    $size3 = (Get-Item "$work\merges.gguf").Length
    Assert-Line $r 'merges' 0 'ok' 'written' 'bytes,merges' { param($v) $v.bytes -eq $size3 -and $v.merges -eq 3 }
    if ($r.Err -notmatch '^warning: 3 BPE merges') { throw "merges: no warning on standard error: $($r.Err)" }
    Assert-Folder $work @('merges.gguf') 'The export with merges'
    Remove-Item "$work\merges.gguf"
    Expect-Refusal 'adapter-readout' "$in\adapter.bta" 1 'adapter'
    Expect-Refusal 'adapter-json' "$in\adapter.json" 1 'adapter'
    Expect-Refusal 'document-index' "$in\index.bin" 1 'document_index'
    Expect-Refusal 'damaged-index' "$in\index-damaged.bin" 1 'damaged' 'at' { param($v) $v -ge 0 }
    Expect-Refusal 'imported-base' "$in\imported.btp" 1 'imported_base'
    Expect-Refusal 'paired-stub' "$in\paired.btv" 1 'visual_parts_missing'
    # The text core next to the paired stub still converts.
    $r = Invoke-Cli @($good, "$work\core.gguf")
    Assert-Line $r 'text core beside the paired stub' 0 'ok' 'written' 'bytes' { param($v) $v -gt 0 }
    if ((Get-FileHash "$work\core.gguf").Hash -ne $hash) { throw 'The text core changed' }
    Remove-Item "$work\core.gguf"

    # Memory: with a budget below the estimate the export is refused before anything is read.
    $env6 = 6 * (Get-Item $good).Length
    $r = Invoke-Cli @($good, "$work\small.gguf") @{ GLYPHRAFT_GGUF_MEMORY_BYTES = '1000' }
    Assert-Line $r 'memory budget too small' 1 'refused' 'not_enough_memory' 'bytes' { param($v) $v -eq $env6 }
    Assert-Folder $work @() 'A memory refusal'
    $r = Invoke-Cli @($good, "$work\enough.gguf") @{ GLYPHRAFT_GGUF_MEMORY_BYTES = "$env6" }
    Assert-Line $r 'memory budget large enough' 0 'ok' 'written' 'bytes' { param($v) $v -gt 0 }
    Remove-Item "$work\enough.gguf"
    Assert-Line (Invoke-Cli @($good, "$work\bad.gguf") @{ GLYPHRAFT_GGUF_MEMORY_BYTES = 'many' }) 'memory budget not a number' 2 'error' 'usage'
    Assert-Folder $work @() 'A bad memory budget'

    # Memory without the variable: the system's own figure, the larger of the available physical memory
    # and the commit limit that is left (CIM: FreePhysicalMemory and FreeVirtualMemory, in KB). A file
    # whose estimate (6 times its size) is twice that figure is refused before it is read, and the valid
    # control above (the good model without the variable) is written. The file only has a length and
    # holds no data. It is sparse, so it needs no disk space. Without sparse files on this volume the
    # case runs only when the disk has room for it, and says so when it does not.
    $os = Get-CimInstance Win32_OperatingSystem
    $free = [uint64][Math]::Max([uint64]$os.FreePhysicalMemory, [uint64]$os.FreeVirtualMemory) * 1024
    $huge = "$in\huge.bt03"
    [IO.File]::WriteAllBytes($huge, [Text.Encoding]::ASCII.GetBytes('BT03'))
    fsutil sparse setflag $huge | Out-Null
    $length = [long]($free / 3)
    $sparse = ((Get-Item $huge).Attributes -band [IO.FileAttributes]::SparseFile) -ne 0
    if ($sparse -or (Get-PSDrive -Name ([IO.Path]::GetPathRoot($huge).Substring(0, 1))).Free -gt $length + 1GB) {
        $stream = [IO.File]::OpenWrite($huge)
        $stream.SetLength($length)
        $stream.Close()
        $r = Invoke-Cli @($huge, "$work\huge.gguf")
        Assert-Line $r 'declared size above available memory' 1 'refused' 'not_enough_memory' 'bytes' { param($v) $v -eq 6 * (Get-Item $huge).Length }
        Assert-Folder $work @() 'The refusal for the size of the file'
    } else {
        "declared size above available memory -> skipped: no sparse files on this volume and not enough free disk space"
    }
    Remove-Item $huge

    # A process stopped while its temporary file is open leaves neither OUT nor a temporary file. The
    # model is large so the process runs for seconds, and it is stopped as soon as the temporary file
    # shows in the folder. Windows lists an open file with length 0 until it is closed, so the length
    # cannot tell the write from the flush, and the window is a few milliseconds. A run that ends
    # before the stop has written OUT, which is not a stop, so it is removed and the run is repeated,
    # up to 20 times. The file is then checked for good: without delete-on-close it stays.
    New-Checkpoint "$in\large.bt03" -w 1024 -layers 8
    $large = Invoke-Cli @("$in\large.bt03", "$work\large-control.gguf")
    Assert-Line $large 'large control' 0 'ok' 'written' 'bytes' { param($v) $v -gt 100000000 }
    Assert-Folder $work @('large-control.gguf') 'The large control'
    Remove-Item "$work\large-control.gguf"
    $stopped = $false
    for ($try = 1; $try -le 20 -and !$stopped; $try++) {
        $psi = New-Object Diagnostics.ProcessStartInfo $exe
        $psi.ArgumentList.Add("$in\large.bt03"); $psi.ArgumentList.Add("$work\killed.gguf")
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.UseShellExecute = $false
        $proc = [Diagnostics.Process]::Start($psi)
        while (!$proc.HasExited) {
            if (Get-ChildItem -LiteralPath $work -Filter 'killed.gguf.*.tmp' -Force -ErrorAction SilentlyContinue) {
                try { $proc.Kill() } catch { }
                break
            }
        }
        $proc.WaitForExit()
        if (Test-Path -LiteralPath "$work\killed.gguf") { Remove-Item -LiteralPath "$work\killed.gguf" -Force } else { $stopped = $true }
    }
    if (!$stopped) { throw 'No run was stopped before it wrote OUT in 20 runs, so the stop was not tested' }
    for ($i = 0; $i -lt 50 -and (Get-ChildItem -LiteralPath $work -Force); $i++) { Start-Sleep -Milliseconds 100 }
    Assert-Folder $work @() 'A process stopped with its temporary file open'
    "stopped with the temporary file open on try $try -> nothing left"
    Remove-Item "$in\large.bt03"
    # Paths with characters outside ASCII work for the input and the output.
    $name = "m$([char]0xFC)$([char]0x6F22)$([char]0x5B57)"
    Copy-Item $good "$in\$name.bt03"
    New-Item -ItemType Directory "$work\$name" | Out-Null
    $r = Invoke-Cli @("$in\$name.bt03", "$work\$name\$name.gguf")
    Assert-Line $r 'non-ASCII paths' 0 'ok' 'written' 'bytes' { param($v) $v -eq $size }
    if ((Get-FileHash -LiteralPath "$work\$name\$name.gguf").Hash -ne $hash) { throw 'The export under a non-ASCII path differs' }
    Assert-Line (Invoke-Cli @("$in\$name.bt03", "$work\$name\$name.gguf")) 'non-ASCII existing output' 2 'error' 'exists'
    Assert-Line (Invoke-Cli @("$in\$name-none.bt03", "$work\$name\none.gguf")) 'non-ASCII missing input' 2 'error' 'missing_input'
    Assert-Folder "$work\$name" @("$name.gguf") 'A non-ASCII folder'

    $global:LASTEXITCODE = 0
    'glyphraft-gguf prints one status line for every case, and no refusal leaves a file'
    exit 0
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
