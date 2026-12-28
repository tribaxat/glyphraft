# Locate the x64 MSVC linker libraries and matching Windows SDK.
$installer = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (!(Test-Path -LiteralPath $installer)) { throw 'Install Visual Studio 2022 with Desktop development with C++.' }
$vs = & $installer -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'Visual Studio 2022 x64 C++ tools missing.' }
$msvc = (Get-ChildItem "$vs\VC\Tools\MSVC" -Directory |
    Where-Object { Test-Path "$_\lib\x64\msvcrt.lib" } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1).FullName
$sdk = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\Lib" -Directory |
    Where-Object { (Test-Path "$_\ucrt\x64\ucrt.lib") -and (Test-Path "$_\um\x64\kernel32.lib") } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (!$msvc -or !$sdk) { throw 'Install MSVC x64 and a Windows 10 or 11 SDK.' }
