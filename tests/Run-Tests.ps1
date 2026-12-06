# Unit tests for the parts of Timer.ps1 that do not need a window.
# The functions are taken out of Timer.ps1 and tested one by one.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
$ErrorActionPreference = 'Stop'
$path = (Resolve-Path (Join-Path $PSScriptRoot '..\Timer.ps1')).Path
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
if ($errors) { $errors | ForEach-Object { Write-Host "Syntax error, line $($_.Extent.StartLineNumber): $($_.Message)" }; exit 1 }

$want = 'Format-LogValue', 'Get-StatEntry', 'Split-Commands', 'Format-Seconds', 'Format-Span', 'Format-Duration', 'Test-LogFilter'
$found = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $want -contains $n.Name }, $true)
foreach ($f in $found) { . ([scriptblock]::Create($f.Extent.Text)) }
$script:Inv = [Globalization.CultureInfo]::InvariantCulture
# Timer runs on Turkish Windows too: numbers must still use a dot
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')

$script:Fails = 0; $script:Count = 0
function Test-Equal($Actual, $Expected, [string]$Name) {
    $script:Count++
    if ($Actual -ceq $Expected) { Write-Host "ok   $Name" }
    else { $script:Fails++; Write-Host "FAIL $Name : got [$Actual], expected [$Expected]" }
}

# ---------- Format-LogValue
Test-Equal (Format-LogValue $null) 'null' 'null value'
Test-Equal (Format-LogValue $true) 'true' 'bool'
Test-Equal (Format-LogValue 'abc') 'abc' 'plain text'
Test-Equal (Format-LogValue 'a b') '"a b"' 'text with a space is quoted'
Test-Equal (Format-LogValue 'x"y') '"x""y"' 'quote inside is doubled'
Test-Equal (Format-LogValue 'k=v') '"k=v"' 'equals sign is quoted'
Test-Equal (Format-LogValue '') '""' 'empty text'
Test-Equal (Format-LogValue 1.5) '1.5' 'decimal uses a dot on Turkish Windows'
Test-Equal (Format-LogValue ([TimeSpan]::FromMilliseconds(2500))) '2.5' 'time span in seconds'
Test-Equal (Format-LogValue @(1, 2, 3)) '1,2,3' 'list'
Test-Equal (Format-LogValue "a`r`nb c") '"a\nb c"' 'line break'
Test-Equal (Format-LogValue (New-Object DateTime(2026, 12, 7, 1, 2, 3, 45))) '2026-12-07T01:02:03.045' 'date'

# ---------- Get-StatEntry (new and old log lines)
$e = Get-StatEntry '[2026-12-06 23:44:27.579] INFO  #945d TIMER    DONE   COUNTDOWN 10 | run=1 planned_s=10 actual_s=10.073'
Test-Equal $e.Kind 'DONE' 'new DONE kind'
Test-Equal $e.Seconds 10 'new DONE seconds (not the run number)'
Test-Equal $e.Date (New-Object DateTime(2026, 12, 6, 23, 44, 27)) 'new DONE date'
$e = Get-StatEntry '[06.12.2026 19:55:54] DONE   COUNTDOWN 5'
Test-Equal $e.Seconds 5 'old DONE line'
$e = Get-StatEntry '[06.12.2026 21:24:12] POMO   WORK 60'
Test-Equal $e.Kind 'POMO' 'old POMO line'
$e = Get-StatEntry '[2026-12-06 23:59:56.202] INFO  #b08e TIMER    POMO   WORK 60 | run=11 round=1 done=1'
Test-Equal $e.Seconds 60 'new POMO line'
$e = Get-StatEntry '[2026-12-07 10:00:00.000] INFO  #b08e TIMER    PSTART notepad 12 | run=2 waited_s=12.3'
Test-Equal $e.Kind 'PSTART' 'program start line'
$e = Get-StatEntry '[06.12.2026 20:25:34] CANCEL (window closed)'
Test-Equal $e.Kind 'CANCEL' 'old cancel line'
Test-Equal (Get-StatEntry '[06.12.2026 18:53:54] POMODORO start: 1/1/1 min, rounds: 4') $null 'pomodoro start is not a result'
Test-Equal (Get-StatEntry '[2026-12-07 00:00:56.358] INFO  #b08e TIMER    PHASE  BREAK END 60 | run=11') $null 'break end is not a result'
Test-Equal (Get-StatEntry '[2026-12-07 00:00:56.358] DEBUG #b08e TIMER    DONE   COUNTDOWN 5') $null 'DEBUG lines are not results'
Test-Equal (Get-StatEntry '[2026-12-07 00:00:56.358] INFO  #b08e CMD      DONE   COUNTDOWN 5') $null 'other areas are not results'
Test-Equal (Get-StatEntry 'garbage') $null 'garbage line'

# ---------- Split-Commands
Test-Equal (@(Split-Commands 'MSG: a ;; LOOP').Count) 2 'two commands'
Test-Equal ((Split-Commands 'MSG: a ;; LOOP')[1]) 'LOOP' 'second command trimmed'
Test-Equal (@(Split-Commands ' ;; ').Count) 0 'empty parts dropped'

# ---------- time formats
Test-Equal (Format-Seconds 65) '01:05' 'minutes and seconds'
Test-Equal (Format-Seconds 3661) '1:01:01' 'hours'
Test-Equal (Format-Seconds -5) '00:00' 'below zero'
Test-Equal (Format-Span ([TimeSpan]::FromMilliseconds(62340))) '01:02.3' 'stopwatch tenths'
Test-Equal (Format-Duration 3725) '1:02:05' 'statistics duration'

# ---------- Log tab filter
$info  = '[2026-12-07 00:01:56.412] INFO  #b08e TIMER    POMO   WORK 60 | run=11'
$debug = '[2026-12-07 00:01:56.412] DEBUG #b08e UI       Tab opened | tab=2'
$warn  = '[2026-12-07 00:01:56.412] WARN  #b08e PS       PowerShell error | times=1'
$old   = '[06.12.2026 19:55:54] DONE   COUNTDOWN 5'
Test-Equal (Test-LogFilter $debug 0) $true 'all: debug shown'
Test-Equal (Test-LogFilter $debug 1) $false 'no details: debug hidden'
Test-Equal (Test-LogFilter $info 2) $true 'timers only: timer line shown'
Test-Equal (Test-LogFilter $debug 2) $false 'timers only: UI line hidden'
Test-Equal (Test-LogFilter $warn 3) $true 'problems: warning shown'
Test-Equal (Test-LogFilter $old 3) $false 'problems: old timer line hidden'
Test-Equal (Test-LogFilter $old 2) $true 'timers only: old line shown'

Write-Host ''
Write-Host "$($script:Count - $script:Fails) of $($script:Count) tests passed"
if ($script:Fails -gt 0) { exit 1 }
