# Build glyphraft-gguf.exe twice from clean exports of one revision in different folders, compare the
# SHA-256 of both, write the hash file, refuse a corrupted copy, run the status-line checks (gguf_cli.ps1)
# against the exe from a clean folder, and compare THIRD-PARTY-NOTICES.md with the build inputs.
# Needs only the pinned tools and git. No llama.cpp and no Python. See docs/release.md.
#   -Ref      revision or tag to build, default HEAD
#   -Out      folder for the exe, its .sha256, the notice and the draft release notes, default runs\release
#   -Release  also fail when a component of the notice has no verified licence
#   -Time     also measure the time to print the usage line (median of 11 starts)
param(
    [string]$Tools = "$PSScriptRoot\..\.tools",
    [string]$Ref = 'HEAD',
    [string]$Out = "$PSScriptRoot\..\runs\release",
    [switch]$Release,
    [switch]$Time
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath "$PSScriptRoot\..").Path
$Tools = (Resolve-Path -LiteralPath $Tools).Path
$Out = [IO.Path]::GetFullPath($Out)
. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$temp = [IO.Path]::GetTempPath()
$dirs = @()

# The DLLs an exe imports, read from its PE import table.
function Get-Imports([string]$Path) {
    $b = [IO.File]::ReadAllBytes($Path)
    if ($b[0] -ne 0x4D -or $b[1] -ne 0x5A) { throw "$Path is not a PE file" }
    $pe = [BitConverter]::ToInt32($b, 0x3C)
    $count = [BitConverter]::ToUInt16($b, $pe + 6); $size = [BitConverter]::ToUInt16($b, $pe + 20); $opt = $pe + 24
    $dir = $opt + $(if ([BitConverter]::ToUInt16($b, $opt) -eq 0x20b) { 112 } else { 96 })
    $sections = foreach ($i in 0..($count - 1)) {
        $o = $opt + $size + 40 * $i
        [pscustomobject]@{ Virtual = [BitConverter]::ToUInt32($b, $o + 12); Size = [BitConverter]::ToUInt32($b, $o + 8); Raw = [BitConverter]::ToUInt32($b, $o + 20) }
    }
    function Get-Offset($rva) {
        $s = $sections | Where-Object { $rva -ge $_.Virtual -and $rva -lt $_.Virtual + [Math]::Max($_.Size, 1) } | Select-Object -First 1
        if (!$s) { throw 'Import table outside the sections' }
        $s.Raw + ($rva - $s.Virtual)
    }
    $p = Get-Offset ([BitConverter]::ToUInt32($b, $dir + 8))
    $names = @()
    while ($true) {
        $name = [BitConverter]::ToUInt32($b, $p + 12)
        if (!$name) { break }
        $o = Get-Offset $name; $e = $o
        while ($b[$e]) { $e++ }
        $names += [Text.Encoding]::ASCII.GetString($b, $o, $e - $o)
        $p += 20
    }
    $names | Sort-Object
}

# The rows of the first table under a heading of the notice, as arrays of trimmed cells.
function Get-Rows([string]$Text, [string]$Heading) {
    $in = $false; $rows = @()
    foreach ($line in $Text -split "`r?`n") {
        if ($line -match '^## ') { $in = $line.Trim() -eq "## $Heading"; continue }
        if ($in -and $line -match '^\|') {
            $cells = @($line.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
            if ($cells[0] -notmatch '^(-+|Component|Library)$') { $rows += , $cells }
        }
    }
    $rows
}

# Problems found when the notice and the build inputs differ. An empty result means they agree.
function Test-Notice([string]$Text, $In) {
    $problems = @()
    $c = @{}
    foreach ($r in Get-Rows $Text 'Components') { $c[$r[0]] = $r }
    foreach ($want in @(
        @('GlyphRaft', $In.Glyphraft, 'package.blood'),
        @('BloodTorch', $In.BloodTorch, 'package.lock'),
        @('Blood runtime and standard library', $In.Blood, 'bootstrap.ps1'),
        @('LLVM toolchain', $In.Llvm, 'bootstrap.ps1'))) {
        $row = $c[$want[0]]
        if (!$row) { $problems += "no row for $($want[0])" }
        elseif ($row[1] -ne $want[1]) { $problems += "$($want[0]) is $($row[1]) in the notice but $($want[1]) in $($want[2])" }
    }
    if (!$c['Microsoft C runtime start-up objects']) { $problems += 'no row for Microsoft C runtime start-up objects' }
    foreach ($r in $c.Values) { if ($r[3] -notin 'yes', 'no') { $problems += "$($r[0]): Verified is $($r[3]), not yes or no" } }
    $listed = @(Get-Rows $Text 'System libraries' | ForEach-Object { $_[0] } | Sort-Object)
    foreach ($d in $In.Imports) { if ($d -notin $listed) { $problems += "the exe imports $d, which the notice does not list" } }
    foreach ($d in $listed) { if ($d -notin $In.Imports) { $problems += "the notice lists $d, which the exe does not import" } }
    $problems
}

function Test-Sha256File([string]$Exe, [string]$HashFile) {
    $line = (Get-Content -LiteralPath $HashFile -Raw).Trim()
    if ($line -notmatch '^([0-9a-f]{64}) \*(.+)$') { return "unreadable hash file $HashFile" }
    if ($Matches[2] -ne (Split-Path -Leaf $Exe)) { return "the hash file names $($Matches[2])" }
    $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $Exe).Hash.ToLower()
    if ($got -ne $Matches[1]) { return "SHA-256 is $got, the hash file says $($Matches[1])" }
    ''
}

function Assert-True([bool]$Condition, [string]$Message) { if (!$Condition) { throw $Message } }

try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $commit = (git -C $root rev-parse "$Ref^{commit}").Trim()
    if ($LASTEXITCODE) { throw "Unknown revision $Ref" }
    $tag = (git -C $root describe --exact-match --tags $commit 2>$null)
    if ($tag) { $tag = $tag.Trim() }

    # One clean export of the revision per build, each in its own folder. The exe has the same name in both,
    # because the name of the output changes the bytes (a build to a.exe and one to b.exe differed in 11 bytes).
    function Build-Exe([string]$Label, [bool]$Ir = $false) {
        $dir = Join-Path $temp "glyphraft-release-$Label-$([guid]::NewGuid())"
        $script:dirs += $dir
        New-Item -ItemType Directory -Path $dir | Out-Null
        git -C $root archive --format=tar -o "$dir.tar" $commit
        if ($LASTEXITCODE) { throw 'git archive failed' }
        & "$env:SystemRoot\System32\tar.exe" -xf "$dir.tar" -C $dir
        if ($LASTEXITCODE) { throw 'Extraction failed' }
        Remove-Item "$dir.tar"
        New-Item -ItemType Junction -Path "$dir\.tools" -Target $Tools | Out-Null
        Push-Location $dir
        try {
            blood build glyphraft_gguf.main --release -o "$dir\out\glyphraft-gguf.exe" | Out-Host
            if ($LASTEXITCODE) { throw "Build $Label failed" }
            if ($Ir) {
                blood build glyphraft_gguf.main --release --emit ir -o "$dir\ir" | Out-Host
                if ($LASTEXITCODE) { throw 'IR emit failed' }
            }
        } finally { Pop-Location }
        $dir
    }
    $a = Build-Exe 'a' $true
    $b = Build-Exe 'b-in-a-longer-folder-name'
    $ha = (Get-FileHash -Algorithm SHA256 "$a\out\glyphraft-gguf.exe").Hash.ToLower()
    $hb = (Get-FileHash -Algorithm SHA256 "$b\out\glyphraft-gguf.exe").Hash.ToLower()
    Assert-True ($ha -eq $hb) "Two builds of $commit differ: $ha and $hb"
    "two clean builds of $commit in different folders give $ha"

    # Output: exe, hash file, notice.
    if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
    New-Item -ItemType Directory -Path $Out | Out-Null
    $exe = "$Out\glyphraft-gguf.exe"
    Copy-Item "$a\out\glyphraft-gguf.exe" $exe
    [IO.File]::WriteAllText("$Out\glyphraft-gguf.exe.sha256", "$ha *glyphraft-gguf.exe`n")
    Copy-Item "$root\THIRD-PARTY-NOTICES.md" "$Out\THIRD-PARTY-NOTICES.md"

    # The hash check accepts the exe and refuses one with a changed byte, in the middle and in the last byte.
    $r = Test-Sha256File $exe "$Out\glyphraft-gguf.exe.sha256"
    Assert-True ($r -eq '') "The hash check refused the good exe: $r"
    foreach ($at in 1000, ((Get-Item $exe).Length - 1)) {
        $bad = New-Item -ItemType Directory -Path (Join-Path $temp "glyphraft-bad-$([guid]::NewGuid())")
        $script:dirs += $bad.FullName
        $bytes = [IO.File]::ReadAllBytes($exe)
        $bytes[$at] = $bytes[$at] -bxor 1
        [IO.File]::WriteAllBytes("$bad\glyphraft-gguf.exe", $bytes)
        $r = Test-Sha256File "$bad\glyphraft-gguf.exe" "$Out\glyphraft-gguf.exe.sha256"
        Assert-True ($r -ne '') "The hash check accepted an exe with byte $at changed"
        "one changed byte ($at) is refused: $r"
    }

    # The #15 checks, run against this exe alone in a clean folder.
    $clean = New-Item -ItemType Directory -Path (Join-Path $temp "glyphraft-clean-$([guid]::NewGuid())")
    $dirs += $clean.FullName
    Copy-Item $exe "$clean\glyphraft-gguf.exe"
    & "$root\verify\gguf_cli.ps1" -Tools $Tools -Program "$clean\glyphraft-gguf.exe"
    if (!$?) { throw 'gguf_cli.ps1 failed against the release exe' }

    # Notice against the build inputs.
    $lock = Get-Content -Raw "$root\package.lock"
    $boot = Get-Content -Raw "$root\bootstrap.ps1"
    $inputs = [pscustomobject]@{
        Glyphraft = [regex]::Match((Get-Content -Raw "$root\package.blood"), '(?m)^\s*version:\s*"([^"]+)"').Groups[1].Value
        BloodTorch = "$([regex]::Match($lock, 'version: "([^"]+)"').Groups[1].Value) ($([regex]::Match($lock, 'commit: "([0-9a-f]{40})"').Groups[1].Value))"
        Blood = [regex]::Match($boot, 'blood-([0-9.]+)-windows').Groups[1].Value
        Llvm = [regex]::Match($boot, 'llvm-mingw-([0-9]+)-ucrt').Groups[1].Value
        Imports = @(Get-Imports $exe)
    }
    foreach ($k in 'Glyphraft', 'BloodTorch', 'Blood', 'Llvm') { Assert-True ([bool]$inputs.$k -and $inputs.$k -ne ' ()') "Could not read the $k version from the build inputs" }
    $notice = Get-Content -Raw "$root\THIRD-PARTY-NOTICES.md"
    $problems = @(Test-Notice $notice $inputs)
    Assert-True ($problems.Count -eq 0) ("The notice differs from the build inputs:`n  " + ($problems -join "`n  "))
    "the notice matches the build inputs: $($inputs.Glyphraft), BloodTorch $($inputs.BloodTorch), Blood $($inputs.Blood), llvm-mingw $($inputs.Llvm), $($inputs.Imports.Count) imported libraries"
    # Counterexamples: each change to the notice or to an input must be found.
    $commit40 = [regex]::Match($inputs.BloodTorch, '[0-9a-f]{40}').Value
    $first = $inputs.Imports[0]
    $other = $inputs.Imports | Where-Object { $_ -ne $first } | Select-Object -First 1
    $extra = $inputs.PSObject.Copy()
    $extra.Imports = @($inputs.Imports) + 'extra.dll'
    $mutants = [ordered]@{
        'another BloodTorch commit' = @(($notice -replace $commit40, ('0' * 40)), $inputs)
        'another GlyphRaft version' = @(($notice -replace '(?m)^(\| GlyphRaft \| )[^|]+', '${1}9.9.9 '), $inputs)
        'a library left out' = @(($notice -replace "(?m)^\| $([regex]::Escape($first)) \|.*\r?\n", ''), $inputs)
        'a library the exe does not import' = @(($notice -replace '(?m)^(## System libraries\r?\n)', "`$1| notadll.dll | Windows | n/a |`n"), $inputs)
        'an import the notice lacks' = @($notice, $extra)
        'a component row removed' = @(($notice -replace '(?m)^\| BloodTorch \|.*\r?\n', ''), $inputs)
    }
    foreach ($name in $mutants.Keys) {
        $m = @(Test-Notice $mutants[$name][0] $mutants[$name][1])
        Assert-True ($m.Count -gt 0) "Test-Notice did not find: $name"
        "  found: $name -> $($m[0])"
    }
    $lic = @(Get-Rows $notice 'Components' | Where-Object { $_[3] -ne 'yes' } | ForEach-Object { $_[0] })
    if ($lic) {
        $msg = "Components without a verified licence: $($lic -join '; ')"
        if ($Release) { throw "$msg. These block a release." }
        "WARNING: $msg (a -Release run fails)"
    }

    # Modules under third-party notices of Blood must not be linked. The IR of build a lists every function.
    $ir = (Get-ChildItem -File "$a\ir" | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
    $defs = [regex]::Matches($ir, '(?m)^define[^\r\n]*@"?blood\$[A-Za-z0-9_.]+')
    Assert-True ($defs.Count -gt 1000) "The IR scan saw only $($defs.Count) functions"
    $forbidden = '(?m)^define[^\r\n]*@"?blood\$std\.(math|unicode|compress|crypto|brotli)\.|^define[^\r\n]*@"?blood\$std\.text\.(f32|f64)\.'
    Assert-True ('define i32 @"blood$std.math.special.erf$x"' -match $forbidden) 'The module scan does not match a module it should'
    Assert-True ([regex]::Matches($ir, $forbidden).Count -eq 0) 'The exe links a Blood module that has a third-party notice (math, unicode, compress, crypto, brotli or float formatting). Add its notice to THIRD-PARTY-NOTICES.md.'
    "no Blood module with a third-party notice is linked ($($defs.Count) functions scanned)"

    # Draft release notes. The usage time is measured only with -Time.
    $usage = 'not measured'
    if ($Time) {
        $ms = 1..11 | ForEach-Object { (Measure-Command { & $exe 2>$null | Out-Null }).TotalMilliseconds } | Sort-Object
        $usage = "{0:N0} ms (median of 11 starts, no arguments, on the machine of the build)" -f $ms[5]
    }
    $size = (Get-Item $exe).Length
    $label = if ($tag) { $tag } else { 'TAG' }
    @"
# glyphraft-gguf $label

Windows x64 converter from a BloodTorch checkpoint to a GGUF file. See [the GGUF guide](https://github.com/tribaxat/glyphraft/blob/$commit/docs/gguf.md#command-line) for the arguments, exit statuses and status line.

- **GlyphRaft revision:** ``$commit``
- **BloodTorch revision:** $($inputs.BloodTorch)
- **Blood toolchain:** $($inputs.Blood), llvm-mingw $($inputs.Llvm)
- **Size:** $size bytes
- **SHA-256:** ``$ha`` (file ``glyphraft-gguf.exe.sha256``)
- **Time to print the usage line:** $usage
- **Reproducible:** two builds of this revision from clean exports in different folders gave the same hash. The output file name is part of the bytes, so build to ``glyphraft-gguf.exe``. The same toolchain and the same Visual C++ libraries and Windows SDK are needed ($([IO.Path]::GetFileName($msvc)) and $($sdk.Name) here).
- **Needs on the machine:** Windows 10 or later and the Microsoft Visual C++ Redistributable 14 for x64 (``VCRUNTIME140.dll``), which is not shipped here. No llama.cpp, Python or BloodTorch install.
- **Ship next to the exe:** ``THIRD-PARTY-NOTICES.md``.
- **Checked:** the exit statuses and status-line cases of ``verify/gguf_cli.ps1`` pass against this exe alone in a clean folder.
- **Not included:** an installer, other platforms, signing.

Check the download: ``(Get-FileHash -Algorithm SHA256 glyphraft-gguf.exe).Hash`` must equal the hash above, ignoring case.
"@ | Set-Content -LiteralPath "$Out\release-notes.md" -Encoding utf8
    "release files in $Out"
    $global:LASTEXITCODE = 0
} finally {
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    foreach ($d in $dirs) {
        if (Test-Path -LiteralPath "$d\.tools") { [IO.Directory]::Delete("$d\.tools") }
        Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
    }
}
