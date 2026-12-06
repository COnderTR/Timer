# Self-test for the automatic tests on GitHub (see Run-SelfTest.ps1).
# Run-SelfTest.ps1 copies this file next to Timer and sets TIMER_SELFTEST=1;
# Timer then loads it and calls Start-SelfTest when its window is open.
# Timer goes through its main features by itself and closes. The result is
# the last TEST line of timer.log: SELFTEST PASSED or SELFTEST FAILED.

function Assert-Test([bool]$Ok, [string]$What, $Data) {
    if ($Ok) { Write-Log 'INFO' 'TEST' "OK: $What" $Data }
    else { $script:TestFails++; Write-Log 'ERROR' 'TEST' "FAILED: $What" $Data }
}

function Get-LastLogLine([string]$Pattern) {
    for ($i = $script:LogRecent.Count - 1; $i -ge 0; $i--) {
        if ($script:LogRecent[$i] -match $Pattern) { return $script:LogRecent[$i] }
    }
    return ''
}

function Start-SelfTest {
    Write-Log 'INFO' 'TEST' 'Self-test started'
    # No message boxes that wait for a click
    function script:Ask-YesNo([string]$Text, [string]$Icon = 'Question') { Write-Log 'INFO' 'TEST' 'Question answered yes' ([ordered]@{ text = $Text }); return $true }
    function script:Show-Info([string]$Text) { Write-Log 'INFO' 'TEST' 'Info box skipped' ([ordered]@{ text = $Text }) }
    $script:TestFails = 0
    $script:TestWeb = $null
    $script:TestSteps = @(
        @{ Name = 'countdown with a message'; Timeout = 6
           Do = { Set-Mode 'COUNTDOWN'; Set-CountdownValue 1; $cmbCommand.Text = 'MSG: self test'; Start-Timer }
           Until = { $script:State -eq 'idle' }
           Check = {
               $l = Get-LastLogLine 'DONE   COUNTDOWN 1 '
               $late = 9999; if ($l -match 'late_ms=(-?\d+)') { $late = [int]$Matches[1] }
               Assert-Test ($late -lt 60) 'countdown ends on time' ([ordered]@{ late_ms = $late }) } },
        @{ Name = 'LOOP'; Timeout = 8
           Do = { Set-CountdownValue 1; $cmbCommand.Text = 'LOOP'; Start-Timer }
           Until = { $script:LoopCount -ge 2 }
           Check = { Stop-Timer; Assert-Test ($script:State -eq 'idle') 'LOOP repeats and stops' ([ordered]@{ loops = $script:LoopCount }) } },
        @{ Name = 'pause and resume'; Timeout = 3
           Do = {
               Set-CountdownValue 5; $cmbCommand.Text = ''; Start-Timer
               Switch-Pause; Assert-Test ($script:State -eq 'paused') 'pause' $null
               Switch-Pause; Assert-Test ($script:State -eq 'running') 'resume' $null
               Stop-Timer; Assert-Test ($script:State -eq 'idle') 'cancel' $null } },
        @{ Name = 'stopwatch'; Timeout = 3
           Do = { Set-Mode 'STOPWATCH'; Start-Timer; Add-Lap }
           Until = { ((Get-Date) - $script:TestStepStart).TotalSeconds -gt 0.6 }
           Check = { $el = Get-StopwatchElapsed; Stop-Timer; Assert-Test ($el.TotalSeconds -gt 0.5 -and $script:LapCount -eq 1) 'stopwatch counts' ([ordered]@{ elapsed_s = $el }) } },
        @{ Name = 'pomodoro'; Timeout = 5
           Do = { Set-Mode 'POMODORO'; Start-Timer; $script:EndTime = Get-Date }
           Until = { $script:Phase -eq 'break' }
           Check = { Assert-Test ($script:Done -eq 1) 'pomodoro goes to the break' $null; Stop-Timer } },
        @{ Name = 'at a time'; Timeout = 5
           Do = { Set-Mode 'CLOCK'; $dtClock.Value = (Get-Date).AddMinutes(5); $cmbCommand.Text = ''; Start-Timer
                  Assert-Test ($script:RunMode -eq 'CLOCK' -and $script:Total -gt 200) 'at a time starts' ([ordered]@{ total = $script:Total })
                  $script:EndTime = (Get-Date).AddMilliseconds(300) }
           Until = { $script:State -eq 'idle' } },
        @{ Name = 'when a program starts'; Timeout = 10
           Do = { Set-Mode 'PSTART'; $cmbProc.Text = 'PING'; $cmbCommand.Text = ''; Start-Timer
                  Start-Process ping.exe -ArgumentList '-n 4 127.0.0.1' -WindowStyle Hidden }
           Until = { $script:State -eq 'idle' }
           Check = { Assert-Test ((Get-LastLogLine 'PSTART PING ') -ne '') 'program start found' $null } },
        @{ Name = 'when a program closes'; Timeout = 12
           Do = { Start-Process ping.exe -ArgumentList '-n 3 127.0.0.1' -WindowStyle Hidden; Start-Sleep -Milliseconds 300
                  Set-Mode 'PROCESS'; $cmbProc.Text = 'PING'; $cmbCommand.Text = ''; Start-Timer }
           Until = { $script:State -eq 'idle' }
           Check = { Assert-Test ((Get-LastLogLine 'PROC   PING ') -ne '') 'program close found' $null } },
        @{ Name = 'languages'
           Do = { foreach ($code in @($script:LangNames.Keys)) {
                      Set-Language $code
                      Assert-Test ([bool](T 'mProcStart') -and $cmbMode.Items.Count -eq 6) "language $code" $null }
                  Set-Language 'en' } },
        @{ Name = 'tabs'
           Do = { foreach ($t in $tabStats, $tabLog, $tabTools, $tabAbout, $tabTimer) { $tabs.SelectedTab = $t }
                  Update-Stats
                  Assert-Test ([int]$valTimers.Text -ge 3) 'statistics count the timers' ([ordered]@{ timers = $valTimers.Text }) } },
        @{ Name = 'theme and colors'
           Do = { $chkDark.Checked = -not $chkDark.Checked; $chkDark.Checked = -not $chkDark.Checked
                  for ($i = 0; $i -lt $script:Accents.Count; $i++) { $cmbAccent.SelectedIndex = $i }
                  $cmbAccent.SelectedIndex = 0 } },
        @{ Name = 'mini timer'
           Do = { Show-Mini; Assert-Test $mini.Visible 'mini timer shows' $null
                  $cmbMiniSize.SelectedIndex = 2; $trkOpacity.Value = 50; $chkClickThrough.Checked = $true; $chkClickThrough.Checked = $false
                  Show-MainWindow; Assert-Test ($form.Visible -and -not $mini.Visible) 'main window comes back' $null } },
        @{ Name = 'game mode'
           Do = { Assert-Test (-not (Test-GameMode 'self-test')) 'no game: game mode stays off' $null } },
        @{ Name = 'settings'
           Do = { Save-Settings; $o = Read-SettingsFile $script:Settings
                  Assert-Test ($null -ne $o -and $null -ne $o.awake -and $null -ne $o.wake -and [string]$o.mode) 'settings saved and read' $null
                  Use-Settings $o } },
        @{ Name = 'profiles'
           Do = { Use-Profile $script:Profiles[0]; Assert-Test ($script:Profiles.Count -ge 1) 'profile loads' $null } },
        @{ Name = 'keep awake and wake timer'
           Do = { Set-Mode 'COUNTDOWN'; Set-CountdownValue 30; $cmbCommand.Text = ''; Start-Timer
                  if ($script:HasNative) {
                      Assert-Test $script:AwakeOn 'PC kept awake' $null
                      Assert-Test ($script:WakeAt -eq $script:EndTime) 'wake timer set' $null
                  }
                  Stop-Timer
                  Assert-Test (-not $script:AwakeOn -and $script:WakeAt -eq [DateTime]::MinValue) 'awake and wake removed after cancel' $null } },
        @{ Name = 'download in the background'; Timeout = 25
           Do = { Start-Background $script:WebWork @("https://api.github.com/repos/$($script:Repo)/releases/latest", $null, 20000) {
                      param($r, $e) $script:TestWeb = @{ R = $r; E = $e } } }
           Until = { $null -ne $script:TestWeb }
           Check = { Assert-Test ((-not $script:TestWeb.E) -and ([string]$script:TestWeb.R -match 'tag_name')) 'GitHub answer read' ([ordered]@{ error = $script:TestWeb.E }) } },
        @{ Name = 'log parts'
           Do = { $old = $script:LogMaxBytes
                  $script:LogMaxBytes = 30KB
                  for ($i = 0; $i -lt 400; $i++) { Write-Log 'DEBUG' 'TEST' 'Filler line' ([ordered]@{ i = $i; pad = ('x' * 60) }) }
                  $script:LogMaxBytes = $old
                  Assert-Test (Test-Path -LiteralPath ($script:LogFile + '.1')) 'log moves to timer.log.1' $null
                  Update-Stats
                  Assert-Test ([int]$valTimers.Text -ge 3) 'statistics read all log parts' ([ordered]@{ timers = $valTimers.Text }) } },
        @{ Name = 'alarm volume'
           Do = { $trkVolume.Value = 80; $script:Alarm = $null; New-AlarmSound
                  Assert-Test ($null -ne $script:Alarm) 'melody at 80 percent' $null
                  $trkVolume.Value = 0; Play-Alarm
                  Assert-Test ((Get-LastLogLine 'Alarm off \(volume 0\)') -ne '') 'volume 0 is silent' $null
                  $trkVolume.Value = 35 } },
        @{ Name = 'clean-up after closing'
           Do = { $d = Join-Path $script:Root 'cleanup-test'
                  [void](New-Item -ItemType Directory -Path $d -Force)
                  Set-Content -Path (Join-Path $d 'a.txt') -Value 'x'
                  # Run-SelfTest.ps1 checks that this folder is gone after Timer has closed
                  Start-CleanupAfterExit @((Join-Path $d 'a.txt')) $d $false
                  Assert-Test (Test-Path (Join-Path $d 'a.txt')) 'nothing deleted while Timer runs' $null } },
        @{ Name = 'memory'
           Do = { Invoke-TrimMemory 'self-test' } }
    )
    $script:TestIndex = -1
    $script:TestWaiting = $false
    $script:TestStepStart = Get-Date
    $script:TestTimer = New-Object System.Windows.Forms.Timer
    $script:TestTimer.Interval = 200
    $script:TestTimer.Add_Tick({ Step-SelfTest })
    $script:TestTimer.Start()
    # Never longer than 3 minutes
    $script:TestDog = New-Object System.Windows.Forms.Timer
    $script:TestDog.Interval = 180000
    $script:TestDog.Add_Tick({ $script:TestDog.Stop(); $script:TestFails++; Write-Log 'ERROR' 'TEST' 'Self-test took too long'; Stop-SelfTest })
    $script:TestDog.Start()
}

function Step-SelfTest {
    $script:TestTimer.Stop()
    try {
        if ($script:TestWaiting) {
            $st = $script:TestSteps[$script:TestIndex]
            $limit = $(if ($st.Timeout) { $st.Timeout } else { 10 })
            if ($st.Until -and -not [bool](& $st.Until)) {
                if (((Get-Date) - $script:TestStepStart).TotalSeconds -le $limit) { $script:TestTimer.Start(); return }
                Assert-Test $false "$($st.Name): did not finish" ([ordered]@{ state = $script:State; mode = $script:RunMode })
                if ($script:State -ne 'idle') { Stop-Timer }
            } elseif ($st.Check) { & $st.Check }
            $script:TestWaiting = $false
        }
        $script:TestIndex++
        if ($script:TestIndex -ge $script:TestSteps.Count) { Stop-SelfTest; return }
        $st = $script:TestSteps[$script:TestIndex]
        Write-Log 'INFO' 'TEST' "Step: $($st.Name)"
        $script:TestStepStart = Get-Date
        & $st.Do
        $script:TestWaiting = $true
    } catch {
        $script:TestFails++
        $d = Get-ErrorData $_
        $d.step = [string]$script:TestSteps[[Math]::Max(0, $script:TestIndex)].Name
        Write-Log 'ERROR' 'TEST' 'Step failed with an error' $d
        $script:TestWaiting = $false
        if ($script:State -ne 'idle') { try { Stop-Timer } catch { } }
    }
    $script:TestTimer.Start()
}

function Stop-SelfTest {
    $script:TestTimer.Stop()
    $script:TestDog.Stop()
    Write-PSErrors
    $mine = @($script:LogRecent | Where-Object { $_.Contains(" #$($script:SessionId) ") })
    $problems = @($mine | Where-Object { $_ -match '^\[[^\]]+\] ERROR ' -or $_ -match '^\[[^\]]+\] WARN  #\w+ PS ' })
    if ($script:TestFails -eq 0 -and $problems.Count -eq 0) {
        Write-Log 'INFO' 'TEST' 'SELFTEST PASSED' ([ordered]@{ steps = $script:TestSteps.Count })
    } else {
        Write-Log 'ERROR' 'TEST' 'SELFTEST FAILED' ([ordered]@{ failed_checks = $script:TestFails; problem_lines = $problems.Count })
    }
    foreach ($f in @([System.Windows.Forms.Application]::OpenForms)) { if ($f -ne $form -and $f -ne $mini) { try { $f.Close() } catch { } } }
    $script:ExitReason = 'self-test finished'
    $script:Deleted = $true
    $form.Close()
}

