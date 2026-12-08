# Starts Timer with TIMER_SELFTEST=1 in an empty folder. Timer goes through its
# main features by itself and closes. Then timer.log is checked.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-SelfTest.ps1 -Mode ps1   (or exe)
param([ValidateSet('ps1', 'exe')][string]$Mode = 'ps1')
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$base = $(if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP })
$dir = Join-Path $base "timer-selftest-$Mode"
if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
[void](New-Item -ItemType Directory -Path $dir)
$env:TIMER_SELFTEST = '1'

Copy-Item (Join-Path $PSScriptRoot 'SelfTest.ps1') $dir
if ($Mode -eq 'exe') {
    Copy-Item (Join-Path $repo 'Timer.exe') $dir
    $p = Start-Process (Join-Path $dir 'Timer.exe') -WorkingDirectory $dir -PassThru
} else {
    Copy-Item (Join-Path $repo 'Timer.ps1'), (Join-Path $repo 'timer.ico') $dir
    $env:TIMER_ROOT = $dir
    $p = Start-Process powershell.exe -WorkingDirectory $dir -PassThru `
        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$dir\Timer.ps1`""
}
$finished = $p.WaitForExit(240000)
if (-not $finished) { try { $p.Kill() } catch { } }

$log = Join-Path $dir 'timer.log'
$copy = Join-Path $repo "selftest-$Mode.log"
$lines = @()
foreach ($f in (Get-ChildItem -Path $dir -Filter 'timer.log*' | Sort-Object Name -Descending)) {
    $lines += Get-Content -LiteralPath $f.FullName -Encoding UTF8
}
$lines | Set-Content -Path $copy -Encoding UTF8
Get-ChildItem -Path $dir -Filter 'shot-*.png' | ForEach-Object { Copy-Item $_.FullName (Join-Path $repo ("$Mode-" + $_.Name)) }
Write-Host "---- timer.log ($($lines.Count) lines, filler lines left out) ----"
$lines | Where-Object { $_ -notmatch ' TEST     Filler line ' } | ForEach-Object { Write-Host $_ }
Write-Host '----'

$failed = $false
if (-not $finished) { Write-Host '::error::Timer did not close within 4 minutes'; $failed = $true }
foreach ($l in $lines) {
    if ($l -match '^\[[^\]]+\] ERROR ' -or $l -match '^\[[^\]]+\] WARN  #\w+ PS ') {
        Write-Host "::error::$l"; $failed = $true
    }
}
if (-not ($lines | Where-Object { $_ -match ' TEST     SELFTEST PASSED' })) {
    Write-Host '::error::No "SELFTEST PASSED" line in timer.log'; $failed = $true
}
# The clean-up script must delete its test folder after Timer has closed
$cleanup = Join-Path $dir 'cleanup-test'
for ($i = 0; $i -lt 30 -and (Test-Path $cleanup); $i++) { Start-Sleep -Milliseconds 500 }
if (Test-Path $cleanup) { Write-Host '::error::The clean-up after closing did not delete cleanup-test'; $failed = $true }
else { Write-Host 'Clean-up after closing worked' }
if ($failed) { exit 1 }
Write-Host "Self-test ($Mode) passed"
