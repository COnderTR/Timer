# Unit tests for the parts of Timer.ps1 that do not need a window.
# The functions are taken out of Timer.ps1 and tested one by one.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
$ErrorActionPreference = 'Stop'
$path = (Resolve-Path (Join-Path $PSScriptRoot '..\Timer.ps1')).Path
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
if ($errors) { $errors | ForEach-Object { Write-Host "Syntax error, line $($_.Extent.StartLineNumber): $($_.Message)" }; exit 1 }

$want = 'Format-LogValue', 'Get-StatEntry', 'Split-Commands', 'Format-Seconds', 'Format-Span', 'Format-Duration', 'Test-LogFilter',
    'Get-NextClockTime', 'ConvertTo-Seconds', 'ConvertFrom-TimerArgs', 'Get-WhatsNewSince', 'Get-ReleaseNotes', 'Get-PreviousVersion', 'Get-Streak'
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
Test-Equal ((Split-Commands 'SPEAK: hello ;; MSG: a')[0]) 'SPEAK: hello' 'SPEAK command kept as it is'

# ---------- streak of days
$today = New-Object DateTime(2026, 12, 8, 15, 0, 0)
Test-Equal (Get-Streak @() $today) 0 'streak: no results'
Test-Equal (Get-Streak @($today.AddHours(-2)) $today) 1 'streak: only today'
Test-Equal (Get-Streak @($today, $today.AddDays(-1), $today.AddDays(-2), $today.AddDays(-4)) $today) 3 'streak: stops at a missing day'
Test-Equal (Get-Streak @($today.AddDays(-1), $today.AddDays(-2)) $today) 2 'streak: today not done yet still counts until yesterday'
Test-Equal (Get-Streak @($today.AddDays(-2)) $today) 0 'streak: broken yesterday'
Test-Equal (Get-Streak @($today, $today, $today.AddMinutes(-30)) $today) 1 'streak: several results on one day count once'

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

# ---------- statistics: profile from the log line
$e = Get-StatEntry '[2026-12-07 10:00:00.000] INFO  #b08e TIMER    DONE   COUNTDOWN 60 | run=3 profile="Study reminder 45m" planned_s=60'
Test-Equal $e.Profile 'Study reminder 45m' 'profile with spaces'
$e = Get-StatEntry '[2026-12-07 10:00:00.000] INFO  #b08e TIMER    DONE   EXTRA 300 | run=0 profile=Tea late_ms=3'
Test-Equal $e.Profile 'Tea' 'profile without quotes'
$e = Get-StatEntry '[2026-12-07 10:00:00.000] INFO  #b08e TIMER    IDLE    600 | run=4 waited_s=612'
Test-Equal $e.Kind 'IDLE' 'not used line'
$e = Get-StatEntry '[2026-12-07 10:00:00.000] INFO  #b08e TIMER    NETIDLE 300 | run=5 waited_s=301'
Test-Equal $e.Seconds 300 'downloads finished line'

# ---------- "At a time" with days (0 Sunday ... 6 Saturday)
$mon = New-Object DateTime(2026, 12, 7, 10, 0, 0)   # a Monday
Test-Equal (Get-NextClockTime $mon 23 30 @()) (New-Object DateTime(2026, 12, 7, 23, 30, 0)) 'later today'
Test-Equal (Get-NextClockTime $mon 9 0 @()) (New-Object DateTime(2026, 12, 8, 9, 0, 0)) 'passed today: tomorrow'
Test-Equal (Get-NextClockTime $mon 9 0 @(1)) (New-Object DateTime(2026, 12, 14, 9, 0, 0)) 'only Mondays, passed: next Monday'
Test-Equal (Get-NextClockTime $mon 23 0 @(6, 0)) (New-Object DateTime(2026, 12, 12, 23, 0, 0)) 'weekend only: Saturday'
Test-Equal (Get-NextClockTime $mon 23 0 @(1, 2, 3, 4, 5)) (New-Object DateTime(2026, 12, 7, 23, 0, 0)) 'weekdays: today'

# ---------- command line
Test-Equal (ConvertTo-Seconds '25') 1500 'plain number is minutes'
Test-Equal (ConvertTo-Seconds '90s') 90 'seconds'
Test-Equal (ConvertTo-Seconds '1h30m') 5400 'hours and minutes'
Test-Equal (ConvertTo-Seconds '10min') 600 'min'
Test-Equal (ConvertTo-Seconds '45:00') 2700 'm:ss'
Test-Equal (ConvertTo-Seconds '1:02:03') 3723 'h:mm:ss'
Test-Equal (ConvertTo-Seconds 'abc') -1 'not a time'
$r = ConvertFrom-TimerArgs @('/countdown', '25m', '/cmd', 'shutdown /s /t 60', '/mini')
Test-Equal $r.Mode 'COUNTDOWN' 'args: mode'
Test-Equal $r.Seconds 1500 'args: seconds'
Test-Equal $r.Command 'shutdown /s /t 60' 'args: command'
Test-Equal $r.Mini $true 'args: mini'
$r = ConvertFrom-TimerArgs @('-at', '23:30', '--tray')
Test-Equal $r.Clock '23:30' 'args: at'
Test-Equal $r.Tray $true 'args: tray'
$r = ConvertFrom-TimerArgs @('/what')
Test-Equal $r.Errors.Count 1 'args: unknown part'

# ---------- what is new since an old version
$wn = "WHAT'S NEW IN 7.0`n- Added A`n`nWHAT'S NEW IN 6.2`n- Fixed B`n`nWHAT'S NEW IN 4.3`n- Added C`n`nWHAT'S NEW IN 4.2`n- Added D`n`nCREDITS`nActual Name: Can"
$t = Get-WhatsNewSince $wn '4.2' '7.0'
Test-Equal ($t -match 'IN 7\.0' -and $t -match 'IN 6\.2' -and $t -match 'IN 4\.3') $true 'what is new: versions after 4.2'
Test-Equal ($t -match 'IN 4\.2' -or $t -match 'Added D' -or $t -match 'CREDITS') $false 'what is new: not 4.2 itself, not the credits'
Test-Equal (Get-WhatsNewSince $wn '7.0' '7.0') '' 'what is new: nothing when up to date'
$json = '[{"tag_name":"v7.0","body":"- Added A","draft":false,"prerelease":false},{"tag_name":"v6.2","body":"- Fixed B","draft":false,"prerelease":false},{"tag_name":"v4.2","body":"- Added D","draft":false,"prerelease":false}]'
$n = Get-ReleaseNotes $json '4.2' '7.0' 'fallback'
Test-Equal ($n -match '^Timer 7\.0' -and $n -match 'Timer 6\.2' -and $n -notmatch 'Added D') $true 'release notes: all versions in between, newest first'
Test-Equal (Get-ReleaseNotes 'not json' '4.2' '7.0' '## What''s new') "What's new" 'release notes: fallback when the list is broken'
Test-Equal (Get-PreviousVersion '7.0' @() $null '7.1') '7.0' 'previous version: from the settings'
Test-Equal (Get-PreviousVersion $null @('[2026-12-07 01:53:01.036] INFO  #8736 UPDATE   UPDATE to 7.1 | from=6.2 to=7.1') $null '7.1') '6.2' 'previous version: from the new log'
Test-Equal (Get-PreviousVersion $null @('[06.12.2026 21:43:08] UPDATE to 4.2', '[06.12.2026 22:27:16] UPDATE to 7.1') $null '7.1') '4.2' 'previous version: from the old log'
Test-Equal (Get-PreviousVersion $null @() ([pscustomobject]@{ mode = 'X'; updates = $true; dark = $false }) '7.1') '4.2' 'previous version: from the settings keys'

Write-Host ''
Write-Host "$($script:Count - $script:Fails) of $($script:Count) tests passed"
if ($script:Fails -gt 0) { exit 1 }
