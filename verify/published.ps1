# Optional: compare a downloaded GPT-2 small folder with Hugging Face's own programs.
# Needs config.json, vocab.json, merges.txt and model.safetensors in -Model, and a
# Python with transformers and PyTorch. Nothing is downloaded. About two minutes.
param(
    [Parameter(Mandatory)][string]$Model,
    [string]$Python = 'python',
    [string]$Tools = "$PSScriptRoot\..\.tools",
    [int]$Shards = 4
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Tools = (Resolve-Path -LiteralPath $Tools).Path
$Model = (Resolve-Path -LiteralPath $Model).Path
. "$root\scripts\windows.ps1"
$old = $env:Path, $env:BLOOD_CC, $env:LIB
$dir = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid())")).FullName
$script = "$PSScriptRoot\gpt2_huggingface.py"
Push-Location $root
try {
    $env:Path = "$Tools\bin;$Tools\llvm\bin;$env:Path"
    $env:BLOOD_CC = Join-Path $Tools 'llvm\bin\clang-23.exe'
    $env:LIB = "$msvc\lib\x64;$sdk\ucrt\x64;$sdk\um\x64;$env:LIB"
    $exe = "$dir\published.exe"
    blood build published.main --release -o $exe
    if ($LASTEXITCODE) { throw 'Build failed' }
    & $Python -X utf8 -I $script inputs $Model $dir $Shards
    if ($LASTEXITCODE) { throw 'Reference inputs failed' }
    $failed = 0..$Shards | ForEach-Object -ThrottleLimit ($Shards + 1) -Parallel {
        if ($_ -lt $using:Shards) { & $using:exe tokens $using:Model "$using:dir\texts-$_.bin" "$using:dir\tokens-$_.bin" }
        else { & $using:exe logits $using:Model "$using:dir\ids.bin" "$using:dir\logits.bin" }
        if ($LASTEXITCODE) { "part $_" }
    }
    if ($failed) { throw "GlyphRaft failed: $failed" }
    & $Python -X utf8 -I $script tokens $Model $dir $Shards
    if ($LASTEXITCODE) { throw 'Token IDs differ from Hugging Face' }
    & $Python -X utf8 -I $script logits $Model $dir $Shards
    if ($LASTEXITCODE) { throw 'Predictions differ from Hugging Face' }
    'published GPT-2 matches Hugging Face'
} finally {
    Pop-Location
    $env:Path, $env:BLOOD_CC, $env:LIB = $old
    Remove-Item -LiteralPath $dir -Recurse -Force
}
