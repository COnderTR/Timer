# Checks the script that Timer.exe uses to update itself, without a real update.
# A small .cmd file plays the part of Timer.exe:
#  1. the new version opens  -> it stays, the old one is kept as .old
#  2. the new version does not open -> after a minute the old one comes back
#  3. an older version (before 7.0) -> just swapped, no going back
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-UpdateTest.ps1
$ErrorActionPreference = 'Stop'
$path = (Resolve-Path (Join-Path $PSScriptRoot '..\Timer.ps1')).Path
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$null)
$want = 'Get-UpdateScriptLines', 'Get-WaitLines'
$fn = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $want -contains $n.Name }, $true)
foreach ($f in $fn) { . ([scriptblock]::Create($f.Extent.Text)) }

$script:Fails = 0
function Test-True([bool]$Ok, [string]$Name) {
    if ($Ok) { Write-Host "ok   $Name" } else { $script:Fails++; Write-Host "FAIL $Name" }
}
function Read-Text([string]$File) { if (Test-Path $File) { return ([IO.File]::ReadAllText($File)).Trim() } return '<missing>' }

function Invoke-Case([string]$Name, [string]$Tag, [bool]$NewOpens) {
    $base = $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP })
    $dir = Join-Path $base "timer-update-$Name"
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
    [void](New-Item -ItemType Directory -Path $dir)
    $target = Join-Path $dir 'app.cmd'
    $new = "$target.new"
    $pending = Join-Path $dir 'timer.update-pending'
    $failed = Join-Path $dir 'timer.update-failed'
    [IO.File]::WriteAllText($target, "@rem OLD`r`n@exit`r`n")
    if ($NewOpens) { [IO.File]::WriteAllText($new, "@rem NEW`r`n@del `"$pending`"`r`n@exit`r`n") }
    else { [IO.File]::WriteAllText($new, "@rem NEW`r`n@exit`r`n") }
    $file = Join-Path $dir 'update.cmd'
    [IO.File]::WriteAllLines($file, [string[]](Get-UpdateScriptLines $target $new $Tag 999999), [Text.Encoding]::ASCII)
    Write-Host "---- $Name ($Tag)"
    $p = Start-Process cmd.exe -ArgumentList "/c `"$file`"" -WindowStyle Hidden -PassThru
    if (-not $p.WaitForExit(150000)) { $p.Kill(); Test-True $false "$($Name): script finished" }
    Start-Sleep -Milliseconds 500
    return @{ Target = (Read-Text $target); Old = (Read-Text "$target.old"); Pending = (Test-Path $pending); Failed = (Read-Text $failed); Script = (Test-Path $file) }
}

$r = Invoke-Case 'opens' '7.1' $true
Test-True ($r.Target -like '*NEW*') 'new version opens: it stays'
Test-True ($r.Old -like '*OLD*') 'new version opens: old one kept as .old'
Test-True (-not $r.Pending -and $r.Failed -eq '<missing>') 'new version opens: no going back'
Test-True (-not $r.Script) 'script deletes itself'

$r = Invoke-Case 'fails' '7.1' $false
Test-True ($r.Target -like '*OLD*') 'new version does not open: old one comes back'
Test-True ($r.Failed -eq '7.1') "new version does not open: timer.update-failed says 7.1 (got $($r.Failed))"
Test-True (-not $r.Pending) 'new version does not open: pending file removed'

$r = Invoke-Case 'older' '6.2' $false
Test-True ($r.Target -like '*NEW*') 'older version: swapped'
Test-True (-not $r.Pending -and $r.Failed -eq '<missing>') 'older version: no going back'

if ($script:Fails -gt 0) { exit 1 }
Write-Host 'Update script works'
