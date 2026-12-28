# Optional: confirm the fixture embedded in safetensors_tests.blood is what the
# independent Python reference produces. Standard library only. Not part of build.ps1.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$want = (python -I "$PSScriptRoot/reference.py" hex).Trim()
if ($LASTEXITCODE) { throw 'reference.py failed' }
$have = (Select-String -Path "$root/safetensors_tests.blood" -Pattern '^const REFERENCE: str = "([0-9a-f]+)"').Matches[0].Groups[1].Value
if ($have -ne $want) { throw 'REFERENCE in safetensors_tests.blood differs from verify/reference.py' }
$file = Join-Path ([IO.Path]::GetTempPath()) "glyphraft-$([guid]::NewGuid()).safetensors"
try {
    python -I "$PSScriptRoot/reference.py" write $file
    python -I "$PSScriptRoot/reference.py" check $file
} finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
'reference matches'
