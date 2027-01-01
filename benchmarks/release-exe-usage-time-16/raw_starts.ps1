# Times 11 starts of an exe with no arguments, as verify/release_exe.ps1 -Time does, and prints each time.
param([Parameter(Mandatory)][string]$Exe)
$ms = 1..11 | ForEach-Object { (Measure-Command { & $Exe 2>$null | Out-Null }).TotalMilliseconds }
$ms | ForEach-Object { '{0:N2}' -f $_ }
'median {0:N2}' -f ($ms | Sort-Object)[5]
$global:LASTEXITCODE = 0
