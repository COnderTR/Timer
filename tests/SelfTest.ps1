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
                      Assert-Test ([bool](T 'mProcStart') -and $cmbMode.Items.Count -eq 8) "language $code" $null }
                  Set-Language 'en' } },
        @{ Name = 'tabs'
           Do = { foreach ($t in $tabExtra, $tabStats, $tabLog, $tabTools, $tabAbout, $tabTimer) { $tabs.SelectedTab = $t }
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
        @{ Name = 'quick buttons and days'
           Do = { Set-Mode 'COUNTDOWN'; $script:QuickButtons[2].PerformClick()
                  Assert-Test ((Get-CountdownSeconds) -eq 1500) 'quick button sets 25 minutes' $null
                  Set-ClockDays '1,3'
                  Assert-Test (((Get-ClockDays) -join ',') -eq '1,3') 'days are kept' $null
                  Set-ClockDays '' } },
        @{ Name = 'when the PC is not used'; Timeout = 8
           Do = { Set-Mode 'IDLE'; $cmbCommand.Text = ''; Start-Timer; $script:IdleNeed = 1 }
           Until = { $script:State -eq 'idle' }
           Check = { Assert-Test ((Get-LastLogLine 'TIMER    IDLE ') -ne '') 'not used found' $null } },
        @{ Name = 'when downloads finish'; Timeout = 8
           Do = { Set-Mode 'NETIDLE'; $nudNetKb.Value = 100000; $cmbCommand.Text = ''; Start-Timer; $script:IdleNeed = 1 }
           Until = { $script:State -eq 'idle' }
           Check = { Assert-Test ((Get-LastLogLine 'TIMER    NETIDLE ') -ne '') 'quiet network found' $null; $nudNetKb.Value = 100 } },
        @{ Name = 'more timers'; Timeout = 8
           Do = { $txtExName.Text = 'Tea'; $nudExH.Value = 0; $nudExM.Value = 0; $nudExS.Value = 1; $cmbExCmd.Text = 'MSG: tea'
                  Add-Extra; Assert-Test ($script:Extras.Count -eq 1 -and $script:AwakeOn) 'more timer runs and keeps the PC awake' $null }
           Until = { $script:Extras.Count -eq 0 }
           Check = { Assert-Test ((Get-LastLogLine 'DONE   EXTRA 1 .*profile=Tea') -ne '') 'more timer ends' $null
                     Assert-Test (-not $script:AwakeOn) 'PC may sleep after the more timer' $null } },
        @{ Name = 'mini timer progress'
           Do = { Set-Mode 'COUNTDOWN'; Set-CountdownValue 30; $cmbMiniSize.SelectedIndex = 1; Start-Timer; Show-Mini; Update-MiniInfo
                  Assert-Test ($miniBar.Visible -and $miniInfo.Visible) 'mini shows bar and info' $null
                  Show-MainWindow; Stop-Timer } },
        @{ Name = 'command line'; Timeout = 6
           Do = { Invoke-TimerArgs (ConvertFrom-TimerArgs @('/countdown', '1s', '/cmd', '')) }
           Until = { $script:State -eq 'idle' }
           Check = { Assert-Test ((Get-LastLogLine 'Started from the command line') -ne '') 'command line starts a timer' $null } },
        @{ Name = 'statistics by profile and 30 days'
           Do = { $cmbPeriod.SelectedIndex = 3; $cmbChart.SelectedIndex = 1; Update-Stats
                  Assert-Test ($lvProfiles.Items.Count -ge 1 -and $script:ChartData.Count -eq 30) 'profiles list and 30-day chart' ([ordered]@{ rows = $lvProfiles.Items.Count })
                  $cmbChart.SelectedIndex = 0; $cmbPeriod.SelectedIndex = 0 } },
        @{ Name = 'alarm sounds'
           Do = { for ($i = 0; $i -lt 3; $i++) { $cmbMelody.SelectedIndex = $i; Assert-Test ($null -ne $script:Alarm) "alarm sound $i" $null }
                  $cmbMelody.SelectedIndex = 0 } },
        @{ Name = 'start with Windows and shortcuts'
           Do = { Set-Startup $true; Assert-Test (Test-Startup) 'start with Windows on' $null
                  Set-Startup $false; Assert-Test (-not (Test-Startup)) 'start with Windows off' $null
                  $chkHotkeys.Checked = $true; Test-Hotkeys; $chkHotkeys.Checked = $false } },
        @{ Name = 'export and import'
           Do = { $f = Join-Path $script:Root 'export-test.json'
                  Export-TimerSettings $f
                  Assert-Test (Test-Path $f) 'settings exported' $null
                  $before = $script:Profiles.Count
                  Import-TimerSettings $f
                  Assert-Test ($script:Profiles.Count -eq $before) 'settings imported' $null
                  Remove-Item $f } },
        @{ Name = 'report a problem'
           Do = { $z = New-ProblemReport -Quiet
                  Assert-Test ($z -and (Test-Path -LiteralPath $z)) 'report zip made' ([ordered]@{ file = $z })
                  if ($z) { Remove-Item -LiteralPath $z -ErrorAction Ignore } } },
        @{ Name = 'go back without an old version'
           Do = { Undo-Update; Assert-Test (-not $script:Deleted) 'no old version: Timer stays open' $null } },
        @{ Name = 'list of versions'; Timeout = 25
           Do = { $script:TestWeb = $null
                  Start-Background $script:WebWork @("https://api.github.com/repos/$($script:Repo)/releases?per_page=5", $null, 20000) {
                      param($r, $e) $script:TestWeb = @{ R = $r; E = $e } } }
           Until = { $null -ne $script:TestWeb }
           Check = { $rels = $script:TestWeb.R | ConvertFrom-Json; $rels = @($rels)
                     Assert-Test ($rels.Count -ge 1) 'versions listed' ([ordered]@{ count = $rels.Count; error = $script:TestWeb.E })
                     $n = Get-ReleaseNotes $script:TestWeb.R '6.1' '7.0' ''
                     Assert-Test ($n -match 'Timer 7\.0' -and $n -match 'Timer 6\.2') 'notes of all versions in between' ([ordered]@{ chars = $n.Length })
                     $w = Get-WhatsNewSince $script:WhatsNew '4.2' $script:Version
                     Assert-Test ($w -match "IN 4\.3" -and $w -notmatch "IN 4\.2\s" -and $w -notmatch 'CREDITS') 'what is new since 4.2' ([ordered]@{ chars = $w.Length }) } },
        @{ Name = 'add and remove time'
           Do = { Set-Mode 'COUNTDOWN'; Set-CountdownValue 30; $cmbCommand.Text = ''; Start-Timer
                  $e0 = $script:EndTime; $t0 = $script:Total
                  Add-TimerTime 60
                  Assert-Test ([Math]::Abs(($script:EndTime - $e0).TotalSeconds - 60) -lt 0.01 -and $script:Total -eq $t0 + 60) '+1 minute moves the end' ([ordered]@{ total = $script:Total })
                  Add-TimerTime -60; Add-TimerTime -3600
                  Assert-Test ([Math]::Abs(($script:EndTime - $e0).TotalSeconds) -lt 0.01) '-1 minute, and never below one second' ([ordered]@{ ends = $script:EndTime })
                  Switch-Pause; $l0 = $script:Left.TotalSeconds; Add-TimerTime 60
                  Assert-Test ([Math]::Abs($script:Left.TotalSeconds - $l0 - 60) -lt 0.01) '+1 minute while paused' $null
                  Assert-Test $btnAddMin.Visible '+1 button shows while a countdown runs' $null
                  Stop-Timer
                  Assert-Test (-not $btnAddMin.Visible) '+1 button hides after the timer' $null } },
        @{ Name = 'warning before the end'; Timeout = 6
           Do = { $nudWarn.Value = 1; Set-CountdownValue 61; $cmbCommand.Text = ''; Start-Timer }
           Until = { $script:WarnDone }
           Check = { Stop-Timer; $nudWarn.Value = 0
                     Assert-Test ((Get-LastLogLine 'Warning before the end') -ne '') 'warning shown before the end' $null } },
        @{ Name = 'snooze'
           Do = { $n0 = $script:Extras.Count
                  Add-SnoozeTimer 'self test'
                  $x = $script:Extras[$script:Extras.Count - 1]
                  Assert-Test ($script:Extras.Count -eq $n0 + 1 -and $x.Cmd -eq 'MSG: self test' -and $x.Total -eq [int]$nudSnooze.Value * 60) 'snooze adds a timer' ([ordered]@{ cmd = $x.Cmd; total = $x.Total })
                  $script:Extras.RemoveAt($script:Extras.Count - 1); Update-ExtraList; Set-KeepAwake ($script:State -ne 'idle')
                  $before = @([System.Windows.Forms.Application]::OpenForms).Count
                  Show-Popup 'self test' 'Timer' -Snooze
                  $forms = @([System.Windows.Forms.Application]::OpenForms)
                  $pf = $forms[$forms.Count - 1]
                  Assert-Test ($forms.Count -eq $before + 1 -and $pf.Controls.Count -eq 3) 'message box has a snooze button' ([ordered]@{ controls = $pf.Controls.Count })
                  $pf.Close() } },
        @{ Name = 'repeat alarm and window on top'
           Do = { $chkRepeat.Checked = $true; Play-Alarm -Repeat; Stop-AlarmLoop 'self-test'
                  Assert-Test (-not $script:AlarmLooping) 'repeated alarm stops' $null
                  $chkRepeat.Checked = $false
                  $chkTop.Checked = $true; Assert-Test $form.TopMost 'window on top' $null
                  $chkTop.Checked = $false; Assert-Test (-not $form.TopMost) 'window not on top' $null
                  Update-Stats; Assert-Test ([bool]$lblStreak.Text) 'today and streak shown' ([ordered]@{ text = $lblStreak.Text }) } },
        @{ Name = 'daily goal and close to tray'
           Do = { $nudGoal.Value = 30; Update-Stats
                  Assert-Test ($lblStreak.Text -match '/') 'daily goal shown' ([ordered]@{ text = $lblStreak.Text })
                  $nudGoal.Value = 0
                  $chkCloseTray.Checked = $true; $form.Close()
                  Assert-Test (-not $form.IsDisposed -and -not $form.Visible) 'close button keeps Timer in the tray' $null
                  Show-MainWindow; $chkCloseTray.Checked = $false
                  Assert-Test $form.Visible 'window back from the tray' $null } },
        @{ Name = 'page bar, Start button and screenshots'
           Do = { Assert-Test ($script:NavButtons.Count -eq $tabs.TabPages.Count) 'one page button for each page' ([ordered]@{ buttons = $script:NavButtons.Count })
                  $script:NavButtons[2].PerformClick()
                  Assert-Test ($tabs.SelectedIndex -eq 2 -and $script:NavButtons[2].Checked -and -not $script:NavButtons[0].Checked) 'page button opens its page' ([ordered]@{ tab = $tabs.SelectedIndex })
                  $tabs.SelectedIndex = 0
                  Assert-Test ($script:NavButtons[0].Checked) 'page bar follows the open page' $null
                  Assert-Test ($btnStart.BackColor.ToArgb() -eq $script:Pal.Accent.ToArgb()) 'Start button filled with the accent' $null
                  # Pictures of the window for the CI artifact (to look at the design)
                  $wasDark = $chkDark.Checked
                  foreach ($dark in @($true, $false)) {
                      $chkDark.Checked = $dark
                      foreach ($i in 0, 4, 2) {
                          $tabs.SelectedIndex = $i; $form.Refresh()
                          $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
                          $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
                          $bmp.Save((Join-Path $script:Root ('shot-{0}-{1}.png' -f $(if ($dark) { 'dark' } else { 'light' }), $i)), [System.Drawing.Imaging.ImageFormat]::Png)
                          $bmp.Dispose()
                      }
                  }
                  $chkDark.Checked = $wasDark; $tabs.SelectedIndex = 0 } },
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

