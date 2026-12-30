# Export the fixture model, import the export in new processes and compare. No Python.
param([string]$Tools = "$PSScriptRoot\..\.tools")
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
    $exe = "$dir\roundtrip.exe"
    blood build roundtrip.main --release -o $exe
    if ($LASTEXITCODE) { throw 'Build failed' }
    $source = "$root\fixtures\gpt2-tiny"
    & $exe export $source "$dir\copy"
    if ($LASTEXITCODE) { throw 'Export failed' }
    $first = & $exe predict $source "$dir\first.btp"
    if ($LASTEXITCODE) { throw 'Import of the fixture failed' }
    $second = & $exe predict "$dir\copy" "$dir\second.btp"
    if ($LASTEXITCODE) { throw 'Import of the export failed' }
    if ($first.Count -ne 17 -or ($first -join "`n") -cne ($second -join "`n")) { throw 'Predictions changed after the round trip' }
    if ((Get-FileHash "$dir\first.btp").Hash -ne (Get-FileHash "$dir\second.btp").Hash) { throw 'BTP1 bytes changed after the round trip' }
    # A shorter weight file and an unknown setting must stop the program.
    $bytes = [IO.File]::ReadAllBytes("$dir\copy\model.safetensors")
    [IO.File]::WriteAllBytes("$dir\copy\model.safetensors", $bytes[0..($bytes.Length - 5)])
    & $exe predict "$dir\copy" "$dir\third.btp" 2>$null | Out-Null
    if (!$LASTEXITCODE -or (Test-Path "$dir\third.btp")) { throw 'A truncated export was accepted' }
    [IO.File]::WriteAllBytes("$dir\copy\model.safetensors", $bytes)
    $config = [IO.File]::ReadAllText("$dir\copy\config.json")
    [IO.File]::WriteAllText("$dir\copy\config.json", $config.Replace('"n_embd"', '"rope_theta": 1, "n_embd"'))
    & $exe predict "$dir\copy" "$dir\third.btp" 2>$null | Out-Null
    if (!$LASTEXITCODE -or (Test-Path "$dir\third.btp")) { throw 'An unknown setting was accepted' }
    # The last refusal left a failure code, which a calling shell such as CI would return.
    $global:LASTEXITCODE = 0
    'round trip matches in new processes'
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
