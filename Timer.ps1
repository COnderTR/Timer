# ============================================================
#  Timer 6.0 by CanOnder - PowerShell version
#  Start it with Timer.bat, or use Timer.exe (EXE VERSION).
#  The whole program is in this one file.
#  Data files next to the program:
#    timer.json       last used settings
#    timer.json.bak   previous settings (Restore in Tools)
#    profiles.json    saved profiles
#    timer.log        detailed log of everything Timer does (Statistics use it too)
#    timer.log.1-3    older parts of the log (a new part starts at 1 MB)
#    timer.history.log  timer results kept from log parts that were removed (for Statistics)
# ============================================================

# How long each part of the start takes (written to the log when the window opens)
$script:BootWatch = [Diagnostics.Stopwatch]::StartNew()
$script:Boot = [ordered]@{}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
# Microsoft.VisualBasic (InputBox) is loaded only when a profile is saved
[System.Windows.Forms.Application]::EnableVisualStyles()

# ---------- Compatibility check (Timer needs PowerShell 3.0 or newer) ----------
if ($PSVersionTable.PSVersion.Major -lt 3) {
    $osName = 'Windows'
    try { $os = Get-WmiObject Win32_OperatingSystem; $osName = "$($os.Caption) $($os.CSDVersion)".Trim() } catch { }
    [void][System.Windows.Forms.MessageBox]::Show(
        "Timer cannot run on this computer.`n`n" +
        "REQUIRED:`n   Windows 7 Service Pack 1 or newer`n   PowerShell 3.0 or newer`n" +
        "   (Windows 8, 8.1, 10 and 11 have everything built in.)`n`n" +
        "THIS COMPUTER:`n   $osName`n   PowerShell $($PSVersionTable.PSVersion)`n`n" +
        "How to fix: install .NET Framework 4.5.2 and`nWindows Management Framework 5.1 (free downloads from Microsoft).",
        'Timer - this Windows version is not supported', 'OK', 'Warning')
    exit
}

# Show startup errors in a message box, since the console window is hidden
trap {
    try {
        if (Get-Command Write-Log -ErrorAction SilentlyContinue) {
            Write-Log 'ERROR' 'APP' 'Could not start' ([ordered]@{
                error = $_.Exception.Message; type = $_.Exception.GetType().FullName
                line = $_.InvocationInfo.ScriptLineNumber; code = $_.InvocationInfo.Line.Trim(); stack = $_.ScriptStackTrace })
        } else {
            $logDir = $(if ($env:TIMER_ROOT) { $env:TIMER_ROOT } else { $PSScriptRoot })
            [IO.File]::AppendAllText((Join-Path $logDir 'timer.log'),
                ('[{0}] ERROR #---- APP      Could not start | error="{1}" line={2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff'),
                ($_.Exception.Message -replace '"', '""' -replace "`r?`n", '\n'), $_.InvocationInfo.ScriptLineNumber) + "`r`n", [Text.Encoding]::UTF8)
        }
    } catch { }
    [void][System.Windows.Forms.MessageBox]::Show("Timer could not start:`n`n$_`n`nLine: $($_.InvocationInfo.ScriptLineNumber)", 'Timer error')
    break
}

# ---------- Windows helpers: taskbar progress and taskbar icon ----------
# Timer.exe already contains these helpers (fast start). Timer.bat compiles them once
# and keeps the DLL in AppData, so later starts only load it.
$script:NativeSource = @'
using System;
using System.Runtime.InteropServices;
namespace TimerApp {
    [ComImport, Guid("ea1afb91-9e28-4b86-90e9-9e9f8a5eefaf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface ITaskbarList3 {
        void HrInit();
        void AddTab(IntPtr hwnd);
        void DeleteTab(IntPtr hwnd);
        void ActivateTab(IntPtr hwnd);
        void SetActiveAlt(IntPtr hwnd);
        void MarkFullscreenWindow(IntPtr hwnd, [MarshalAs(UnmanagedType.Bool)] bool fullscreen);
        void SetProgressValue(IntPtr hwnd, ulong completed, ulong total);
        void SetProgressState(IntPtr hwnd, int state);
    }
    [ComImport, Guid("56fdf344-fd6d-11d0-958a-006097c9a090"), ClassInterface(ClassInterfaceType.None)]
    class TaskbarListClass { }
    public static class Native {
        static ITaskbarList3 bar;
        static ITaskbarList3 Bar() {
            if (bar == null) { bar = (ITaskbarList3)new TaskbarListClass(); bar.HrInit(); }
            return bar;
        }
        // state: 0 none, 1 moving, 2 green, 4 red, 8 yellow (paused)
        public static void Progress(IntPtr hwnd, int state, ulong done, ulong total) {
            try {
                Bar().SetProgressState(hwnd, state);
                if (state == 2 || state == 4 || state == 8) Bar().SetProgressValue(hwnd, done, total);
            } catch { }
        }
        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();
        [DllImport("dwmapi.dll")]
        static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
        // Dark or light title bar. 20 = Windows 10 2004+ and 11, 19 = Windows 10 1809-1909
        public static void DarkTitle(IntPtr hwnd, bool dark) {
            int v = dark ? 1 : 0;
            try { if (DwmSetWindowAttribute(hwnd, 20, ref v, 4) != 0) DwmSetWindowAttribute(hwnd, 19, ref v, 4); } catch { }
        }
        [DllImport("shell32.dll")]
        static extern int SHQueryUserNotificationState(out int state);
        [StructLayout(LayoutKind.Sequential)]
        struct RECT { public int Left, Top, Right, Bottom; }
        [StructLayout(LayoutKind.Sequential)]
        struct MONITORINFO { public int Size; public RECT Monitor; public RECT Work; public int Flags; }
        [DllImport("user32.dll")]
        static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        static extern IntPtr GetShellWindow();
        [DllImport("user32.dll")]
        static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
        [DllImport("user32.dll")]
        static extern bool IsZoomed(IntPtr hwnd);
        [DllImport("user32.dll")]
        static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern int GetClassName(IntPtr hwnd, System.Text.StringBuilder name, int size);
        [DllImport("user32.dll")]
        static extern IntPtr MonitorFromWindow(IntPtr hwnd, int flags);
        [DllImport("user32.dll")]
        static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);
        // True only while a game runs in real (exclusive) full screen and is the window in front.
        // Windowed / borderless full screen does not count (state 3 = Direct3D full screen).
        // State 3 is for the whole PC: it also comes when that game is in the background or on
        // the other screen, so the window in front must be the one covering its screen.
        public static bool IsFullscreen() {
            try {
                int s;
                if (SHQueryUserNotificationState(out s) != 0 || s != 3) return false;
                IntPtr h = GetForegroundWindow();
                if (h == IntPtr.Zero || h == GetShellWindow()) return false;
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                if (pid == (uint)System.Diagnostics.Process.GetCurrentProcess().Id) return false;
                RECT r;
                if (!GetWindowRect(h, out r)) return false;
                MONITORINFO mi = new MONITORINFO();
                mi.Size = Marshal.SizeOf(typeof(MONITORINFO));
                if (!GetMonitorInfo(MonitorFromWindow(h, 2), ref mi)) return false;
                return r.Left <= mi.Monitor.Left && r.Top <= mi.Monitor.Top &&
                       r.Right >= mi.Monitor.Right && r.Bottom >= mi.Monitor.Bottom;
            } catch { }
            return false;
        }
        // For the log: Windows notification state and the window in front.
        // quns: 1 not present, 2 busy, 3 Direct3D full screen, 4 presentation, 5 accepts notifications, 6 quiet time, 7 app
        public static string ScreenInfo() {
            System.Text.StringBuilder sb = new System.Text.StringBuilder();
            try {
                int s = -1;
                SHQueryUserNotificationState(out s);
                sb.Append("quns=").Append(s);
                IntPtr h = GetForegroundWindow();
                uint pid = 0;
                GetWindowThreadProcessId(h, out pid);
                string name = "?";
                try { name = System.Diagnostics.Process.GetProcessById((int)pid).ProcessName; } catch { }
                System.Text.StringBuilder cls = new System.Text.StringBuilder(128);
                GetClassName(h, cls, 128);
                sb.Append(" front=").Append(name).Append(" front_pid=").Append(pid);
                sb.Append(" front_class=").Append(cls.ToString().Replace(" ", "_"));
                RECT r;
                if (GetWindowRect(h, out r)) sb.Append(" front_rect=").Append(r.Left).Append(',').Append(r.Top).Append(',').Append(r.Right).Append(',').Append(r.Bottom);
                MONITORINFO mi = new MONITORINFO();
                mi.Size = Marshal.SizeOf(typeof(MONITORINFO));
                if (GetMonitorInfo(MonitorFromWindow(h, 2), ref mi)) {
                    sb.Append(" monitor=").Append(mi.Monitor.Left).Append(',').Append(mi.Monitor.Top).Append(',').Append(mi.Monitor.Right).Append(',').Append(mi.Monitor.Bottom);
                    bool covers = r.Left <= mi.Monitor.Left && r.Top <= mi.Monitor.Top && r.Right >= mi.Monitor.Right && r.Bottom >= mi.Monitor.Bottom;
                    sb.Append(" covers_monitor=").Append(covers ? "true" : "false");
                }
                sb.Append(" zoomed=").Append(IsZoomed(h) ? "true" : "false");
                sb.Append(" caption=").Append((GetWindowLong(h, -16) & 0x00C00000) == 0x00C00000 ? "true" : "false");
            } catch (Exception e) { sb.Append(" info_error=").Append(e.GetType().Name); }
            return sb.ToString();
        }
        [DllImport("user32.dll")]
        static extern int GetWindowLong(IntPtr hwnd, int index);
        [DllImport("user32.dll")]
        static extern int SetWindowLong(IntPtr hwnd, int index, int value);
        // Mouse clicks go through the window to whatever is behind it
        public static void ClickThrough(IntPtr hwnd, bool on) {
            int ex = GetWindowLong(hwnd, -20);
            if (on) ex |= 0x20; else ex &= ~0x20;
            SetWindowLong(hwnd, -20, ex);
        }
        [DllImport("user32.dll")]
        static extern bool ShowWindow(IntPtr hwnd, int cmd);
        [DllImport("user32.dll")]
        static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
        // Shows a window on top without taking the keyboard focus (a game keeps running)
        public static void ShowNoActivate(IntPtr hwnd) {
            ShowWindow(hwnd, 4);                                        // SW_SHOWNOACTIVATE
            SetWindowPos(hwnd, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010); // topmost, no move/size/activate
        }
        [DllImport("kernel32.dll")]
        static extern uint SetThreadExecutionState(uint flags);
        // Keeps the PC from sleeping while a timer runs (the screen may still turn off).
        // Must be called from the window thread.
        public static bool KeepAwake(bool on) {
            try { return SetThreadExecutionState(on ? 0x80000001u : 0x80000000u) != 0; } catch { return false; }
        }
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr CreateWaitableTimer(IntPtr attributes, bool manualReset, string name);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool SetWaitableTimer(IntPtr timer, ref long due, int period, IntPtr routine, IntPtr arg, bool resume);
        [DllImport("kernel32.dll")]
        static extern bool CancelWaitableTimer(IntPtr timer);
        [DllImport("kernel32.dll")]
        static extern void SetLastError(uint code);
        static IntPtr wakeTimer = IntPtr.Zero;
        // Asks Windows to wake the PC from sleep at this time. Returns 0 when it worked,
        // otherwise the Windows error code (50: this PC cannot wake by timer).
        // Windows wakes only when "Allow wake timers" is on in the power options.
        public static int SetWake(DateTime when) {
            try {
                if (wakeTimer == IntPtr.Zero) wakeTimer = CreateWaitableTimer(IntPtr.Zero, true, null);
                if (wakeTimer == IntPtr.Zero) return Marshal.GetLastWin32Error();
                long due = when.ToUniversalTime().ToFileTimeUtc();
                SetLastError(0);
                if (!SetWaitableTimer(wakeTimer, ref due, 0, IntPtr.Zero, IntPtr.Zero, true)) return Marshal.GetLastWin32Error();
                int e = Marshal.GetLastWin32Error();
                return e == 50 ? 50 : 0;
            } catch { return -1; }
        }
        public static void CancelWake() {
            try { if (wakeTimer != IntPtr.Zero) CancelWaitableTimer(wakeTimer); } catch { }
        }
        // The alarm melody as a WAV file in memory (C6 E6 G6 C7 - pause - G6 C7)
        public static byte[] AlarmWav() {
            int rate = 22050;
            double[,] notes = { { 1047, 0.11 }, { 1319, 0.11 }, { 1568, 0.11 }, { 2093, 0.26 }, { 0, 0.08 }, { 1568, 0.11 }, { 2093, 0.34 } };
            System.Collections.Generic.List<short> samples = new System.Collections.Generic.List<short>();
            for (int k = 0; k < notes.GetLength(0); k++) {
                double f = notes[k, 0];
                int count = (int)(rate * notes[k, 1]);
                for (int i = 0; i < count; i++) {
                    if (f == 0) { samples.Add(0); continue; }
                    double t = (double)i / rate;
                    double fade = Math.Exp(-3.5 * i / count) * Math.Min(1.0, i / 150.0);
                    double v = Math.Sin(2 * Math.PI * f * t) * 0.75 + Math.Sin(4 * Math.PI * f * t) * 0.2;
                    samples.Add((short)(11000 * v * fade));
                }
            }
            System.IO.MemoryStream ms = new System.IO.MemoryStream();
            System.IO.BinaryWriter w = new System.IO.BinaryWriter(ms);
            int dataLen = samples.Count * 2;
            w.Write(System.Text.Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + dataLen); w.Write(System.Text.Encoding.ASCII.GetBytes("WAVE"));
            w.Write(System.Text.Encoding.ASCII.GetBytes("fmt ")); w.Write(16); w.Write((short)1); w.Write((short)1);
            w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
            w.Write(System.Text.Encoding.ASCII.GetBytes("data")); w.Write(dataLen);
            foreach (short x in samples) w.Write(x);
            w.Flush();
            return ms.ToArray();
        }
        [DllImport("psapi.dll")]
        static extern bool EmptyWorkingSet(IntPtr process);
        // Frees memory that is not needed right now (lower number in Task Manager)
        public static void TrimMemory() {
            try {
                GC.Collect(); GC.WaitForPendingFinalizers(); GC.Collect();
                EmptyWorkingSet(System.Diagnostics.Process.GetCurrentProcess().Handle);
            } catch { }
        }
        [DllImport("shell32.dll")]
        public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string appId);
    }
}
'@
$script:HasNative = $false
$script:NativeHow = 'built into Timer.exe'
$script:NativeError = ''
try {
    if (-not ('TimerApp.Native' -as [type])) {
        $script:NativeHow = 'cached dll'
        $sha = [Security.Cryptography.SHA256]::Create()
        $hash = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($script:NativeSource)) | Select-Object -First 6 | ForEach-Object { $_.ToString('x2') }) -join '')
        $sha.Dispose()
        $cacheDir = Join-Path $env:LOCALAPPDATA 'TimerByCanOnder'
        $dll = Join-Path $cacheDir "TimerNative-$hash.dll"
        if (-not (Test-Path $dll)) {
            $script:NativeHow = 'compiled to cache'
            if (-not (Test-Path $cacheDir)) { [void](New-Item -ItemType Directory -Path $cacheDir) }
            Add-Type -TypeDefinition $script:NativeSource -OutputAssembly $dll -OutputType Library
        }
        Add-Type -Path $dll
    }
    $script:HasNative = $true
} catch {
    # Cache not usable: compile in memory like before
    $script:NativeError = $_.Exception.Message
    $script:NativeHow = 'compiled in memory'
    try { Add-Type -TypeDefinition $script:NativeSource; $script:HasNative = $true } catch { $script:HasNative = $false; $script:NativeHow = 'not available'; $script:NativeError += ' / ' + $_.Exception.Message }
}

$script:Boot.native_ms = $script:BootWatch.ElapsedMilliseconds

# Sharp text on high-DPI screens (125%, 150%...): Windows must not stretch the window.
# Sizes are then multiplied by $script:Scale (see S and New-Control).
if ($script:HasNative) { try { [void][TimerApp.Native]::SetProcessDPIAware() } catch { } }
$script:Scale = 1.0
try {
    $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
    $script:Scale = $g.DpiX / 96.0
    $g.Dispose()
} catch { }

# Own taskbar button with the Timer icon instead of the PowerShell icon.
# (Timer.exe does not need this: there the process itself is Timer.)
if ($script:HasNative -and -not $env:TIMER_EXE) {
    try { [void][TimerApp.Native]::SetCurrentProcessExplicitAppUserModelID('CanOnder.Timer') } catch { }
}

$script:Version     = '6.0'
$script:VersionDate = '07/12/2026'
# Timer.exe runs this script and passes its own folder in TIMER_ROOT
$script:Root        = $(if ($env:TIMER_ROOT) { $env:TIMER_ROOT } else { $PSScriptRoot })
$script:LogFile     = Join-Path $script:Root 'timer.log'
$script:Settings    = Join-Path $script:Root 'timer.json'
$script:SettingsBak = Join-Path $script:Root 'timer.json.bak'
$script:ProfileFile = Join-Path $script:Root 'profiles.json'
# Updates come from the GitHub releases of this project
$script:Repo        = 'COnderTR/Timer'
$script:UpdateBusy  = $false
# Old batch files are read in the OEM code page, like cmd does
$script:Oem = [System.Text.Encoding]::GetEncoding(
    [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)

$script:Alarm = $null   # alarm melody, made in New-AlarmSound

# ============================================================
#  Log (timer.log)
# ============================================================
# One line per event. Example:
#   [2026-12-06 23:07:12.345] INFO  #1a2b TIMER    DONE   COUNTDOWN 5 | run=3 planned_s=5 actual_s=5.012 late_ms=12
# - date and time with milliseconds
# - level: DEBUG (details), INFO (normal events), WARN (something odd), ERROR (something failed)
# - #1a2b: id of this Timer window (two open Timer windows write to the same log)
# - area: APP, ENV, SETTINGS, PROFILE, TIMER, CMD, UI, GAME, MINI, STATS, TOOLS, UPDATE, INSTALL, LOG, PS
# - the event, then after " | " details as key=value. Values with spaces are in "quotes"
#   (a quote inside is written twice), line breaks are written as \n. Numbers use a dot.
# Statistics use only TIMER lines that start with DONE, PROC, PSTART, POMO, SWATCH or CANCEL,
# plus the old log lines of version 5.2 and before ([dd.MM.yyyy HH:mm:ss] TEXT).
$script:Inv          = [Globalization.CultureInfo]::InvariantCulture
$script:LogMaxBytes  = 1MB      # then the log moves to timer.log.1 and a new part starts
$script:LogKeep      = 3        # timer.log.1 ... timer.log.3
$script:HistoryFile  = Join-Path $script:Root 'timer.history.log'
$script:SessionId    = '{0:x4}' -f (Get-Random -Maximum 65536)
$script:SessionStart = Get-Date
$script:LogRecent    = New-Object System.Collections.Generic.List[string]   # for the Log tab
$script:LogDirty     = $false
$script:LogWrites    = 0
$script:ErrSeen      = @{}
$script:RunId        = 0
$script:LoopCount    = 0
$script:PhaseStart   = [DateTime]::MinValue
$script:ExitReason   = ''
$script:LastSaved    = $null

function Format-LogValue($v) {
    if ($null -eq $v) { return 'null' }
    if ($v -is [bool]) { return $(if ($v) { 'true' } else { 'false' }) }
    if ($v -is [DateTime]) { return $v.ToString('yyyy-MM-ddTHH:mm:ss.fff', $script:Inv) }
    if ($v -is [TimeSpan]) { return $v.TotalSeconds.ToString('0.###', $script:Inv) }
    if ($v -is [double] -or $v -is [single] -or $v -is [decimal]) { return ([double]$v).ToString('0.###', $script:Inv) }
    if ($v -is [int] -or $v -is [long] -or $v -is [uint32] -or $v -is [uint64]) { return ([string]$v) }
    if ($v -is [System.Collections.IEnumerable] -and $v -isnot [string]) {
        $v = (@($v) | ForEach-Object { [string]$_ }) -join ','
    }
    $t = ([string]$v) -replace "`r?`n", '\n' -replace "`t", ' '
    if ($t -eq '' -or $t -match '[\s"=|]') { return '"' + ($t -replace '"', '""') + '"' }
    return $t
}

function Get-LogFiles {
    # Oldest first: timer.log.3, timer.log.2, timer.log.1, timer.log
    $list = @()
    for ($i = $script:LogKeep; $i -ge 1; $i--) {
        $f = '{0}.{1}' -f $script:LogFile, $i
        if (Test-Path -LiteralPath $f) { $list += $f }
    }
    if (Test-Path -LiteralPath $script:LogFile) { $list += $script:LogFile }
    return $list
}

function Get-StatEntry([string]$Line) {
    # A timer result from one log line, or $null. Reads the new and the old line format.
    if ($Line.Length -lt 25) { return $null }
    if ($Line[0] -ne '[') { return $null }
    $date = $null; $text = $null
    if ($Line[5] -eq '-') {
        if ($Line -notmatch '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\.\d{3}\] INFO\s+#\w+ TIMER\s+(.*)$') { return $null }
        $date = $Matches[1]; $text = $Matches[2]; $fmt = 'yyyy-MM-dd HH:mm:ss'
        $bar = $text.IndexOf(' | ')
        if ($bar -ge 0) { $text = $text.Substring(0, $bar) }
    } else {
        if ($Line -notmatch '^\[(\d\d\.\d\d\.\d{4} \d\d:\d\d:\d\d)\] (.*)$') { return $null }
        $date = $Matches[1]; $text = $Matches[2]; $fmt = 'dd.MM.yyyy HH:mm:ss'
    }
    if ($text -notmatch '^(DONE|PROC|PSTART|POMO|SWATCH|CANCEL)\b') { return $null }
    $kind = $Matches[1]
    $d = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($date, $fmt, $script:Inv, 'None', [ref]$d)) { return $null }
    $sec = 0
    if ($text -match '(\d+)\s*$') { $sec = [int]$Matches[1] }
    if ($kind -eq 'POMO' -and $text -notmatch '^POMO\s+WORK') { return $null }
    return [pscustomobject]@{ Date = $d; Kind = $kind; Seconds = $sec }
}

function Move-LogFiles {
    # The log is too big: timer.log -> timer.log.1 -> ... The oldest part is removed,
    # but its timer results go to timer.history.log first, so Statistics keep them.
    $oldest = '{0}.{1}' -f $script:LogFile, $script:LogKeep
    $kept = 0
    if (Test-Path -LiteralPath $oldest) {
        $keep = New-Object System.Collections.Generic.List[string]
        foreach ($l in [IO.File]::ReadAllLines($oldest, [Text.Encoding]::UTF8)) {
            if (Get-StatEntry $l) { $keep.Add($l) }
        }
        if ($keep.Count -gt 0) { [IO.File]::AppendAllLines($script:HistoryFile, $keep, [Text.Encoding]::UTF8) }
        $kept = $keep.Count
        Remove-Item -LiteralPath $oldest -Force
    }
    for ($i = $script:LogKeep - 1; $i -ge 1; $i--) {
        $f = '{0}.{1}' -f $script:LogFile, $i
        if (Test-Path -LiteralPath $f) { Move-Item -LiteralPath $f -Destination ('{0}.{1}' -f $script:LogFile, ($i + 1)) -Force }
    }
    Move-Item -LiteralPath $script:LogFile -Destination ($script:LogFile + '.1') -Force
    return $kept
}

function Add-LogLine([string]$Line) {
    $script:LogWrites++
    # Check the size now and then (every 50 lines and on the first one)
    if ($script:LogWrites % 50 -eq 1) {
        try {
            $fi = New-Object IO.FileInfo($script:LogFile)
            if ($fi.Exists -and $fi.Length -gt $script:LogMaxBytes) {
                $size = $fi.Length
                $kept = Move-LogFiles
                $note = ('[{0}] INFO  #{1} LOG      New log part started | previous_bytes={2} max_bytes={3} results_kept_in_history={4}' -f `
                    (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff', $script:Inv), $script:SessionId, $size, $script:LogMaxBytes, $kept)
                [IO.File]::AppendAllText($script:LogFile, $note + "`r`n", [Text.Encoding]::UTF8)
            }
        } catch { }
    }
    # Another Timer window may be writing at the same moment: try again a few times
    for ($try = 0; $try -lt 4; $try++) {
        try { [IO.File]::AppendAllText($script:LogFile, $Line + "`r`n", [Text.Encoding]::UTF8); break }
        catch { Start-Sleep -Milliseconds 15 }
    }
    $script:LogRecent.Add($Line)
    if ($script:LogRecent.Count -gt 3000) { $script:LogRecent.RemoveRange(0, 500) }
    $script:LogDirty = $true
}

function Write-Log([string]$Level, [string]$Area, [string]$Text, $Data) {
    # $Data: an [ordered] hashtable (key=value), or a ready string of key=value pairs
    try {
        $line = '[{0}] {1} #{2} {3} {4}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff', $script:Inv),
            $Level.PadRight(5), $script:SessionId, $Area.PadRight(8), ($Text -replace "`r?`n", '\n')
        if ($Data -is [string]) {
            if ($Data) { $line += ' | ' + $Data }
        } elseif ($Data -and $Data.Count -gt 0) {
            $pairs = foreach ($k in $Data.Keys) { '{0}={1}' -f $k, (Format-LogValue $Data[$k]) }
            $line += ' | ' + ($pairs -join ' ')
        }
        Add-LogLine $line
    } catch { }
}

function Write-TimerLog([string]$Message, $Data) {
    # Timer results and steps (Statistics read DONE, PROC, POMO WORK, SWATCH and CANCEL)
    if ($null -eq $Data) { $Data = [ordered]@{} }
    if ($Data -isnot [string] -and -not $Data.Contains('run')) {
        $d2 = [ordered]@{ run = $script:RunId }
        foreach ($k in $Data.Keys) { $d2[$k] = $Data[$k] }
        $Data = $d2
    }
    Write-Log 'INFO' 'TIMER' $Message $Data
}

function Get-ErrorData($Err) {
    # Details of a PowerShell error for the log
    $d = [ordered]@{}
    if ($Err -is [Management.Automation.ErrorRecord]) {
        $d.error = $Err.Exception.Message
        $d.type = $Err.Exception.GetType().FullName
        if ($Err.Exception.InnerException) { $d.inner = $Err.Exception.InnerException.Message }
        $d.category = [string]$Err.CategoryInfo.Category
        if ($Err.InvocationInfo) {
            $d.line = $Err.InvocationInfo.ScriptLineNumber
            $d.command = [string]$Err.InvocationInfo.MyCommand
            $d.code = ([string]$Err.InvocationInfo.Line).Trim()
        }
        if ($Err.ScriptStackTrace) { $d.stack = $Err.ScriptStackTrace }
    } elseif ($Err -is [Exception]) {
        $d.error = $Err.Message; $d.type = $Err.GetType().FullName
        if ($Err.StackTrace) { $d.stack = $Err.StackTrace.Trim() }
    } else { $d.error = [string]$Err }
    return $d
}

function Write-PSErrors {
    # Every PowerShell error that happened since the last check (also the hidden ones).
    # The same error is written 5 times at most, then once every 100 times.
    if ($Error.Count -eq 0) { return }
    $items = @($Error)
    $Error.Clear()
    [array]::Reverse($items)
    foreach ($er in $items) {
        $d = Get-ErrorData $er
        $key = '{0}@{1}' -f $d.error, $d.line
        $n = 1
        if ($script:ErrSeen.ContainsKey($key)) { $n = $script:ErrSeen[$key] + 1 }
        $script:ErrSeen[$key] = $n
        if ($n -gt 5 -and $n % 100 -ne 0) { continue }
        $d2 = [ordered]@{ times = $n }
        foreach ($k in $d.Keys) { $d2[$k] = $d[$k] }
        Write-Log 'WARN' 'PS' 'PowerShell error' $d2
    }
}

function Get-ScreenData {
    $list = @()
    foreach ($sc in [System.Windows.Forms.Screen]::AllScreens) {
        $b = $sc.Bounds; $w = $sc.WorkingArea
        $list += ('{0}{1}x{2}@{3},{4}(work {5}x{6})' -f $(if ($sc.Primary) { '*' } else { '' }), $b.Width, $b.Height, $b.X, $b.Y, $w.Width, $w.Height)
    }
    return ($list -join ';')
}

function Write-SessionInfo {
    # Everything about this computer and this start, to find bugs that happen only on some PCs
    $p = [Diagnostics.Process]::GetCurrentProcess()
    $os = [ordered]@{}
    try {
        $cv = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $os.name = [string]$cv.ProductName
        $os.release = $(if ($cv.DisplayVersion) { [string]$cv.DisplayVersion } else { [string]$cv.ReleaseId })
        $os.build = '{0}.{1}' -f $cv.CurrentBuild, $cv.UBR
        if ($cv.CSDVersion) { $os.sp = [string]$cv.CSDVersion }
    } catch { $os.name = [Environment]::OSVersion.VersionString }
    $os.version = [Environment]::OSVersion.Version.ToString()
    $os.os64 = [Environment]::Is64BitOperatingSystem
    $os.process64 = [Environment]::Is64BitProcess
    $net = ''
    try { $net = [string](Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction Stop).Release } catch { }
    $admin = $false
    try { $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { }

    Write-Log 'INFO' 'APP' "Timer $($script:Version) started" ([ordered]@{
        version = $script:Version; date = $script:VersionDate
        how = $(if ($env:TIMER_EXE) { 'Timer.exe' } else { 'Timer.bat / Timer.ps1' })
        mode = $(if ($env:TIMER_MODE) { $env:TIMER_MODE } else { 'normal' })
        pid = $PID; session = $script:SessionId
        process_started = $p.StartTime
        args = ([Environment]::GetCommandLineArgs() | Select-Object -Skip 1) })
    Write-Log 'INFO' 'ENV' 'Windows' $os
    Write-Log 'INFO' 'ENV' 'PowerShell and .NET' ([ordered]@{
        powershell = $PSVersionTable.PSVersion.ToString(); edition = [string]$PSVersionTable.PSEdition
        clr = [string]$PSVersionTable.CLRVersion; net_release = $net
        host = $Host.Name; apartment = [Threading.Thread]::CurrentThread.GetApartmentState()
        language_mode = [string]$ExecutionContext.SessionState.LanguageMode })
    Write-Log 'INFO' 'ENV' 'User and region' ([ordered]@{
        admin = $admin; culture = [Globalization.CultureInfo]::CurrentCulture.Name
        ui_culture = [Globalization.CultureInfo]::CurrentUICulture.Name
        timezone = [TimeZoneInfo]::Local.Id; utc_offset = [TimeZoneInfo]::Local.GetUtcOffset((Get-Date)).ToString()
        oem_codepage = $script:Oem.CodePage })
    Write-Log 'INFO' 'ENV' 'Screens' ([ordered]@{
        screens = Get-ScreenData; dpi_scale = $script:Scale
        native = $script:HasNative; native_how = $script:NativeHow; native_error = $script:NativeError })
    Write-Log 'INFO' 'ENV' 'Files' ([ordered]@{
        root = $script:Root; exe = $env:TIMER_EXE; script = $PSCommandPath
        log = $script:LogFile; settings_exists = (Test-Path $script:Settings)
        profiles_exists = (Test-Path $script:ProfileFile); backup_exists = (Test-Path $script:SettingsBak)
        log_parts = @(Get-LogFiles).Count })
}

# ============================================================
#  Languages. English is the base: a missing key falls back to it.
# ============================================================
$script:LangNames = [ordered]@{ en = 'English'; tr = 'Türkçe'; de = 'Deutsch (BETA)'; ru = 'Русский (BETA)'; zh = '简体中文 (BETA)' }
$script:LangCulture = @{ en = 'en-US'; tr = 'tr-TR'; de = 'de-DE'; ru = 'ru-RU'; zh = 'zh-CN' }

$script:Lang = @{
en = @{
    tabTimer = 'Timer'; tabStats = 'Statistics'; tabLog = 'Log'; tabAbout = 'About'
    ready = 'Ready.'; mode = 'Mode:'
    mCountdown = 'Countdown'; mClock = 'At a time'; mPomo = 'Pomodoro'; mStopwatch = 'Stopwatch'; mProcess = 'When a program closes'
    hours = 'hours'; minutes = 'minutes'; seconds = 'seconds'
    clockHint = 'Runs at this time (tomorrow if it has passed)'
    pWork = 'Work (min)'; pBreak = 'Break (min)'; pLong = 'Long break'; pRounds = 'Rounds (0 = no end)'
    lapItem = 'Lap {0}    {1}    (+{2})'
    procLabel = 'Program:'; procRefresh = 'Refresh'
    procHint = 'Timer waits until this program closes, then runs the command.'
    mProcStart = 'When a program starts'
    procStartHint = 'Timer waits until this program starts (a new copy of it), then runs the command.'
    procStartWaiting = 'Waiting for {0} to start'
    endPStartCmd = '{0} started. Running the command.'; endPStartNo = '{0} started. Timer stopped.'
    chkAwake = 'Keep the PC awake while a timer runs'
    chkWake = 'Wake the PC from sleep when the time is up'
    wakeTip = 'Works only when Allow wake timers is on in the Windows power options. Not from hibernation or when the PC is off.'
    cmdLabel = 'Command when the time is out (empty = only notify):'; cmdHelper = 'CMD Helper...'
    chkTray = 'Minimize to tray (background)'; chkPopup = 'Message box when time is out'
    grpProfile = 'Profiles'; profChoose = '(choose a profile)'; saveAs = 'Save as...'; delete = 'Delete'
    start = 'Start'; pause = 'Pause'; resume = 'Resume'; lap = 'Lap'; cancel = 'Cancel'; stop = 'Stop'; mini = 'Mini'
    keys = "Keys: P = pause / resume, L = lap, Esc = cancel.`nMini: small window on top. Double-click it to come back."
    logRefresh = 'Refresh'; logClear = 'Clear log'; logOpen = 'Open in Notepad'
    logInfo = 'Newest first. Log size: {0} bytes'; logEmpty = 'The log is empty.'
    lfAll = 'Everything'; lfNoDebug = 'Without details'; lfTimers = 'Timers only'; lfWarn = 'Problems only'
    abort = 'Cancel shutdown'; abortHelp = 'Stops a shutdown or restart that a timer started.'
    restore = 'Restore settings'; restoreHelp = 'Goes back to the settings you used before the last start.'
    folder = 'Open folder'; folderHelp = 'Opens the folder where Timer and its files are.'
    del = 'Delete Timer'; delHelp = 'Deletes Timer, settings, profiles and log. Cannot be undone.'
    language = 'Language:'; dark = 'Dark theme'
    period = 'Period:'; thisWeek = 'This week'; thisMonth = 'This month'; allTime = 'All time'
    sTimers = 'Completed timers'; sTimerTime = 'Timer time'; sPomo = 'Pomodoro rounds'
    sFocus = 'Focus time (Pomodoro)'; sSw = 'Stopwatch time'; sCancel = 'Cancelled timers'
    sLast7 = 'Last 7 days (minutes)'; statsNote = 'Counted from the log. Clearing the log resets the statistics.'
    trayOpen = 'Open Timer'; trayCancel = 'Cancel timer'; trayExit = 'Exit'
    cancelQ = 'Cancel the timer?'; cancelled = 'Cancelled.'
    paused = 'PAUSED'
    countdownLabel = 'Countdown'; untilLabel = 'Until {0}'
    pomoWork = 'WORK'; pomoBreak = 'BREAK'; pomoLong = 'LONG BREAK'
    pomoLabel = 'Pomodoro - {0} {1}   (done: {2})'
    pomoFinished = 'Pomodoro finished. Completed work rounds: {0}'
    pomoShort = 'Work round done. Take a short break.'; pomoLongMsg = 'Great work. Take a long break.'
    breakOver = 'Break is over. Back to work.'; pomoDone = 'Pomodoro finished. Well done.'
    swRunning = 'Stopwatch'; swStopped = 'Stopwatch stopped: {0}'
    procWaiting = 'Waiting for {0} to close'; procNotRunning = '{0} is not running. Start the program first.'
    procEnter = 'Choose or type a program name.'
    needTime = 'Please set a time longer than 0 seconds.'
    runningClose = 'A timer is running. Close anyway?'; stopFirst = 'Stop the timer first.'
    noBackup = 'There is no backup of older settings yet.'; restoreQ = 'Restore the previous settings?'
    restored = 'Previous settings restored.'
    profName = 'Profile name:'; saveProfile = 'Save profile'; overwriteQ = "Overwrite profile '{0}'?"
    deleteProfQ = "Delete profile '{0}'?"; profSaved = 'Saved profile: {0}'; profLoaded = 'Loaded profile: {0}'
    profNo = 'Pomodoro and Stopwatch settings are saved automatically. Profiles are for the other modes.'
    shutCancelled = 'Scheduled shutdown cancelled.'; noShutdown = 'No shutdown was scheduled.'
    clearLogQ = 'Clear the whole log?'
    deleteQ = "This deletes Timer from this folder:`n{0}`n`nThe program, your settings, your profiles and the log will be gone. This action cannot be undone.`n`nAre you sure?"
    deleted = "Okay... Timer is deleted. :'("
    trayBalloon = 'Timer is still running here. Double-click this icon to open it.'
    oldFilesQ = "These files of the old batch version are not used anymore:`n`n{0}`n`nYour settings and profiles are kept.`nDelete these files now?"
    importedOld = 'Imported your old config.'
    helperTitle = 'CMD Helper'; helperQ = 'What should happen when the time is out?'
    hLink = 'Open a link'; hFile = 'Run a file'; hKill = 'Stop a program'; hLoop = 'Restart timer (Loop)'
    hSleep = 'Sleep mode'; hPower = 'Shut down / restart'; hMsg = 'Message box'; hLock = 'Lock the PC'
    browse = 'Browse...'; pShut = 'Shut down'; pRestart = 'Restart'; pLogout = 'Log out'; extraSec = 'extra sec:'
    useCmd = 'Use command'; errLink = 'Enter a link.'; errFile = 'File not found.'; errProc = 'Enter a program name.'
    defMsg = 'Time is out.'; ok = 'OK'
    aInfo = 'TIMER INFORMATION'; aVersion = 'Current Version'; aVDate = 'Version Release Date'
    aPDate = 'Program Release Date'; aUser = 'Current User'; aFolder = 'Timer Folder'
    aProfiles = 'Profiles'; aLog = 'Log size'; bytes = 'bytes'
    tabTools = 'Settings'
    grpSettings = 'General'
    chkSound = 'Alarm melody when time is out'
    lapHint = 'Press Lap (L) to record a lap.'
    endTimeCmd = 'Time is out. Running the command.'
    endTimeNo = 'Time is out. Timer stopped.'
    endClockCmd = 'It is {0}. Running the command.'
    endClockNo = 'It is {0}. Timer stopped.'
    endProcCmd = '{0} closed. Running the command.'
    endProcNo = '{0} closed. Timer stopped.'
    endLoop = 'Time is out. Starting again.'
    chkBeep = 'Red time in last 10 seconds'
    chkUpdates = 'Check for updates at start'
    btnUpdate = 'Check for updates now'
    updAvailable = "Timer {0} is available. You have {1}.`n`n{2}`n`nUpdate now?"
    updLatest = 'You have the latest version ({0}).'
    updFailed = "Could not check for updates.`n`n{0}"
    updDownloading = 'Downloading Timer {0}...'
    updNoFile = 'The update file was not found in the release.'
    updBadHash = 'The downloaded file does not match the release (SHA-256). It was not installed.'
    hAppend = 'Add after the current command (;;)'
    chkGame = 'Game mode: no message boxes in full-screen games'
    gameTip = "Only real (exclusive) full screen counts.`nWindowed or borderless full screen does not."
    accent = 'Accent color:'
    acTeal = 'Teal'
    acBlue = 'Blue'
    acGreen = 'Green'
    acOrange = 'Orange'
    acPink = 'Pink'
    acPurple = 'Purple'
    grpMini = 'Mini mode'
    miniSize = 'Size:'
    sizeS = 'Small'
    sizeM = 'Medium'
    sizeL = 'Large'
    miniOpacity = 'Opacity:'
    miniClick = 'Click-through (open Timer from the tray icon)'
    install = 'Install Timer'
    installHelp = 'Adds Timer to the Start menu and to Windows apps, where it can be uninstalled.'
    installed = 'Installed'
    installedHelp = 'Timer is installed in {0}'
    installExeOnly = 'Only Timer.exe can be installed.'
    setupTitle = 'Timer setup'
    setupText = "Install Timer {0} for this user?`n`nFolder: {1}"
    setupDesktop = 'Create a desktop shortcut'
    setupInstall = 'Install'
    setupDone = 'Timer is installed. You can find it in the Start menu.'
    setupFailed = "Setup failed.`n`n{0}"
    uninstallQ = "Uninstall Timer?`n`nThe program, your settings, your profiles and the log will be deleted."
    uninstalled = 'Timer was uninstalled.'
    closeTimerFirst = 'Timer is open. Close it first, then try again.'
    cmdTip = "Several commands: put ;; between them.`nExample: MSG: Done ;; shutdown /s /t 60`nLOOP starts the timer again."
}
tr = @{
    tabTimer = 'Zamanlayıcı'; tabStats = 'İstatistik'; tabLog = 'Kayıt'; tabAbout = 'Hakkında'
    ready = 'Hazır.'; mode = 'Mod:'
    mCountdown = 'Geri sayım'; mClock = 'Belirli saatte'; mPomo = 'Pomodoro'; mStopwatch = 'Kronometre'; mProcess = 'Program kapanınca'
    hours = 'saat'; minutes = 'dakika'; seconds = 'saniye'
    clockHint = 'Bu saatte çalışır (geçtiyse yarın)'
    pWork = 'Çalışma (dk)'; pBreak = 'Mola (dk)'; pLong = 'Uzun mola'; pRounds = 'Tur (0 = sonsuz)'
    lapItem = 'Tur {0}    {1}    (+{2})'
    procLabel = 'Program:'; procRefresh = 'Yenile'
    procHint = 'Timer bu program kapanana kadar bekler, sonra komutu çalıştırır.'
    mProcStart = 'Bir program açılınca'
    procStartHint = 'Timer bu program açılana kadar (yeni bir kopyası) bekler, sonra komutu çalıştırır.'
    procStartWaiting = '{0} açılması bekleniyor'
    endPStartCmd = '{0} açıldı. Komut çalıştırılıyor.'; endPStartNo = '{0} açıldı. Timer durdu.'
    chkAwake = 'Sayaç çalışırken bilgisayar uyumasın'
    chkWake = 'Süre dolunca bilgisayarı uykudan uyandır'
    wakeTip = 'Sadece Windows güç seçeneklerinde Uyandırma zamanlayıcılarına izin ver açıksa çalışır. Hazırda bekletmede veya bilgisayar kapalıyken çalışmaz.'
    cmdLabel = 'Süre bitince çalışacak komut (boş = sadece bildir):'; cmdHelper = 'CMD Yardımcısı...'
    chkTray = 'Simge durumunda tepsiye git'; chkPopup = 'Süre bitince mesaj kutusu'
    grpProfile = 'Profiller'; profChoose = '(profil seç)'; saveAs = 'Kaydet...'; delete = 'Sil'
    start = 'Başlat'; pause = 'Duraklat'; resume = 'Devam'; lap = 'Tur'; cancel = 'İptal'; stop = 'Durdur'; mini = 'Mini'
    keys = "Tuşlar: P = duraklat / devam, L = tur, Esc = iptal.`nMini: üstte duran küçük pencere. Geri dönmek için çift tıkla."
    logRefresh = 'Yenile'; logClear = 'Kaydı temizle'; logOpen = "Not Defteri'nde aç"
    logInfo = 'En yeni en üstte. Boyut: {0} bayt'; logEmpty = 'Kayıt boş.'
    lfAll = 'Hepsi'; lfNoDebug = 'Ayrıntılar hariç'; lfTimers = 'Sadece sayaçlar'; lfWarn = 'Sadece sorunlar'
    abort = 'Kapanmayı iptal et'; abortHelp = 'Bir zamanlayıcının başlattığı kapatma veya yeniden başlatmayı durdurur.'
    restore = 'Ayarları geri yükle'; restoreHelp = 'Son başlatmadan önceki ayarlara döner.'
    folder = 'Klasörü aç'; folderHelp = "Timer'ın ve dosyalarının bulunduğu klasörü açar."
    del = "Timer'ı sil"; delHelp = 'Timer, ayarlar, profiller ve kayıt silinir. Geri alınamaz.'
    language = 'Dil:'; dark = 'Koyu tema'
    period = 'Dönem:'; thisWeek = 'Bu hafta'; thisMonth = 'Bu ay'; allTime = 'Tüm zamanlar'
    sTimers = 'Tamamlanan zamanlayıcı'; sTimerTime = 'Zamanlayıcı süresi'; sPomo = 'Pomodoro turu'
    sFocus = 'Odak süresi (Pomodoro)'; sSw = 'Kronometre süresi'; sCancel = 'İptal edilen'
    sLast7 = 'Son 7 gün (dakika)'; statsNote = 'Kayıttan hesaplanır. Kaydı temizlemek istatistikleri sıfırlar.'
    trayOpen = "Timer'ı aç"; trayCancel = 'Zamanlayıcıyı iptal et'; trayExit = 'Çıkış'
    cancelQ = 'Zamanlayıcı iptal edilsin mi?'; cancelled = 'İptal edildi.'
    paused = 'DURAKLATILDI'
    countdownLabel = 'Geri sayım'; untilLabel = '{0} saatine kadar'
    pomoWork = 'ÇALIŞMA'; pomoBreak = 'MOLA'; pomoLong = 'UZUN MOLA'
    pomoLabel = 'Pomodoro - {0} {1}   (biten: {2})'
    pomoFinished = 'Pomodoro bitti. Tamamlanan tur: {0}'
    pomoShort = 'Çalışma turu bitti. Kısa bir mola ver.'; pomoLongMsg = 'Harika iş. Uzun bir mola ver.'
    breakOver = 'Mola bitti. İşe dönüş.'; pomoDone = 'Pomodoro bitti. Tebrikler.'
    swRunning = 'Kronometre'; swStopped = 'Kronometre durdu: {0}'
    procWaiting = '{0} kapanması bekleniyor'; procNotRunning = '{0} çalışmıyor. Önce programı aç.'
    procEnter = 'Bir program seç veya adını yaz.'
    needTime = "Lütfen 0 saniyeden uzun bir süre ayarla."
    runningClose = 'Bir zamanlayıcı çalışıyor. Yine de kapatılsın mı?'; stopFirst = 'Önce zamanlayıcıyı durdur.'
    noBackup = 'Henüz eski ayarların yedeği yok.'; restoreQ = 'Önceki ayarlar geri yüklensin mi?'
    restored = 'Önceki ayarlar geri yüklendi.'
    profName = 'Profil adı:'; saveProfile = 'Profili kaydet'; overwriteQ = "'{0}' profilinin üzerine yazılsın mı?"
    deleteProfQ = "'{0}' profili silinsin mi?"; profSaved = 'Profil kaydedildi: {0}'; profLoaded = 'Profil yüklendi: {0}'
    profNo = 'Pomodoro ve Kronometre ayarları kendiliğinden kaydedilir. Profiller diğer modlar içindir.'
    shutCancelled = 'Zamanlanmış kapanma iptal edildi.'; noShutdown = 'Zamanlanmış bir kapanma yoktu.'
    clearLogQ = 'Tüm kayıt temizlensin mi?'
    deleteQ = "Bu işlem Timer'ı bu klasörden siler:`n{0}`n`nProgram, ayarların, profillerin ve kayıt silinecek. Bu işlem geri alınamaz.`n`nEmin misin?"
    deleted = "Tamam... Timer silindi. :'("
    trayBalloon = 'Timer burada çalışmaya devam ediyor. Açmak için bu simgeye çift tıkla.'
    oldFilesQ = "Eski batch sürümünün bu dosyaları artık kullanılmıyor:`n`n{0}`n`nAyarların ve profillerin korunur.`nBu dosyalar şimdi silinsin mi?"
    importedOld = 'Eski ayarların aktarıldı.'
    helperTitle = 'CMD Yardımcısı'; helperQ = 'Süre bitince ne olsun?'
    hLink = 'Link aç'; hFile = 'Dosya çalıştır'; hKill = 'Program kapat'; hLoop = 'Yeniden başlat (Döngü)'
    hSleep = 'Uyku modu'; hPower = 'Kapat / yeniden başlat'; hMsg = 'Mesaj kutusu'; hLock = "PC'yi kilitle"
    browse = 'Gözat...'; pShut = 'Kapat'; pRestart = 'Yeniden başlat'; pLogout = 'Oturumu kapat'; extraSec = 'ek saniye:'
    useCmd = 'Komutu kullan'; errLink = 'Bir link gir.'; errFile = 'Dosya bulunamadı.'; errProc = 'Bir program adı gir.'
    defMsg = 'Süre doldu.'; ok = 'Tamam'
    aInfo = 'TIMER BİLGİLERİ'; aVersion = 'Sürüm'; aVDate = 'Sürüm tarihi'
    aPDate = 'Programın çıkış tarihi'; aUser = 'Kullanıcı'; aFolder = 'Timer klasörü'
    aProfiles = 'Profiller'; aLog = 'Kayıt boyutu'; bytes = 'bayt'
    tabTools = 'Ayarlar'
    grpSettings = 'Genel'
    chkSound = 'Süre bitince alarm melodisi'
    lapHint = 'Tur kaydetmek için Tur (L) tuşuna bas.'
    endTimeCmd = 'Süre doldu. Komut çalıştırılıyor.'
    endTimeNo = 'Süre doldu. Timer durdu.'
    endClockCmd = 'Saat {0}. Komut çalıştırılıyor.'
    endClockNo = 'Saat {0}. Timer durdu.'
    endProcCmd = '{0} kapandı. Komut çalıştırılıyor.'
    endProcNo = '{0} kapandı. Timer durdu.'
    endLoop = 'Süre doldu. Yeniden başlıyor.'
    chkBeep = 'Son 10 saniye kırmızı'
    chkUpdates = 'Açılışta güncellemeleri denetle'
    btnUpdate = 'Güncellemeleri şimdi denetle'
    updAvailable = "Timer {0} çıktı. Sende {1} var.`n`n{2}`n`nŞimdi güncellensin mi?"
    updLatest = 'En son sürümü kullanıyorsun ({0}).'
    updFailed = "Güncellemeler denetlenemedi.`n`n{0}"
    updDownloading = 'Timer {0} indiriliyor...'
    updNoFile = 'Güncelleme dosyası sürümde bulunamadı.'
    updBadHash = 'İndirilen dosya sürümle eşleşmiyor (SHA-256). Kurulmadı.'
    hAppend = 'Mevcut komutun sonuna ekle (;;)'
    chkGame = 'Oyun modu: tam ekran oyunlarda mesaj kutusu gösterme'
    gameTip = "Sadece gerçek (exclusive) tam ekran sayılır.`nPencereli veya kenarlıksız tam ekran sayılmaz."
    accent = 'Vurgu rengi:'
    acTeal = 'Turkuaz'
    acBlue = 'Mavi'
    acGreen = 'Yeşil'
    acOrange = 'Turuncu'
    acPink = 'Pembe'
    acPurple = 'Mor'
    grpMini = 'Mini mod'
    miniSize = 'Boyut:'
    sizeS = 'Küçük'
    sizeM = 'Orta'
    sizeL = 'Büyük'
    miniOpacity = 'Saydamlık:'
    miniClick = 'Tıklamalar arkaya geçsin (Timer''ı tepsi simgesinden aç)'
    install = 'Timer''ı kur'
    installHelp = 'Timer''ı Başlat menüsüne ve Windows uygulamalarına ekler, oradan kaldırılabilir.'
    installed = 'Kurulu'
    installedHelp = 'Timer şuraya kurulu: {0}'
    installExeOnly = 'Sadece Timer.exe kurulabilir.'
    setupTitle = 'Timer kurulumu'
    setupText = "Timer {0} bu kullanıcı için kurulsun mu?`n`nKlasör: {1}"
    setupDesktop = 'Masaüstü kısayolu oluştur'
    setupInstall = 'Kur'
    setupDone = 'Timer kuruldu. Başlat menüsünde bulabilirsin.'
    setupFailed = "Kurulum başarısız oldu.`n`n{0}"
    uninstallQ = "Timer kaldırılsın mı?`n`nProgram, ayarların, profillerin ve kayıt silinecek."
    uninstalled = 'Timer kaldırıldı.'
    closeTimerFirst = 'Timer açık. Önce onu kapat, sonra tekrar dene.'
    cmdTip = "Birden fazla komut: aralarına ;; koy.`nÖrnek: MSG: Bitti ;; shutdown /s /t 60`nLOOP zamanlayıcıyı yeniden başlatır."
}
de = @{
    tabTimer = 'Timer'; tabStats = 'Statistik'; tabLog = 'Protokoll'; tabAbout = 'Info'
    ready = 'Bereit.'; mode = 'Modus:'
    mCountdown = 'Countdown'; mClock = 'Zu einer Uhrzeit'; mPomo = 'Pomodoro'; mStopwatch = 'Stoppuhr'; mProcess = 'Wenn ein Programm endet'
    hours = 'Std.'; minutes = 'Min.'; seconds = 'Sek.'
    clockHint = 'Startet zu dieser Uhrzeit (morgen, falls vorbei)'
    pWork = 'Arbeit (Min.)'; pBreak = 'Pause (Min.)'; pLong = 'Lange Pause'; pRounds = 'Runden (0 = endlos)'
    lapItem = 'Runde {0}    {1}    (+{2})'
    procLabel = 'Programm:'; procRefresh = 'Aktualisieren'
    procHint = 'Timer wartet, bis dieses Programm beendet ist, und führt dann den Befehl aus.'
    mProcStart = 'Wenn ein Programm startet'
    procStartHint = 'Timer wartet, bis dieses Programm startet (eine neue Instanz), und führt dann den Befehl aus.'
    procStartWaiting = 'Warte, bis {0} startet'
    endPStartCmd = '{0} wurde gestartet. Der Befehl wird ausgeführt.'; endPStartNo = '{0} wurde gestartet. Timer angehalten.'
    chkAwake = 'PC wach halten, solange ein Timer läuft'
    chkWake = 'PC aus dem Energiesparmodus wecken, wenn die Zeit um ist'
    wakeTip = 'Funktioniert nur, wenn Zeitgeber zur Aktivierung zulassen in den Energieoptionen an ist. Nicht aus dem Ruhezustand oder wenn der PC aus ist.'
    cmdLabel = 'Befehl bei Ablauf (leer = nur benachrichtigen):'; cmdHelper = 'CMD-Hilfe...'
    chkTray = 'In den Infobereich minimieren'; chkPopup = 'Meldung bei Ablauf'
    grpProfile = 'Profile'; profChoose = '(Profil wählen)'; saveAs = 'Speichern...'; delete = 'Löschen'
    start = 'Start'; pause = 'Pause'; resume = 'Weiter'; lap = 'Runde'; cancel = 'Abbrechen'; stop = 'Stopp'; mini = 'Mini'
    keys = "Tasten: P = Pause / Weiter, L = Runde, Esc = Abbrechen.`nMini: kleines Fenster im Vordergrund. Doppelklick zum Zurückkehren."
    logRefresh = 'Aktualisieren'; logClear = 'Protokoll leeren'; logOpen = 'Im Editor öffnen'
    logInfo = 'Neueste zuerst. Größe: {0} Bytes'; logEmpty = 'Das Protokoll ist leer.'
    lfAll = 'Alles'; lfNoDebug = 'Ohne Details'; lfTimers = 'Nur Timer'; lfWarn = 'Nur Probleme'
    abort = 'Herunterfahren abbrechen'; abortHelp = 'Stoppt ein Herunterfahren oder Neustarten, das ein Timer gestartet hat.'
    restore = 'Einstellungen zurück'; restoreHelp = 'Stellt die Einstellungen vor dem letzten Start wieder her.'
    folder = 'Ordner öffnen'; folderHelp = 'Öffnet den Ordner mit Timer und seinen Dateien.'
    del = 'Timer löschen'; delHelp = 'Löscht Timer, Einstellungen, Profile und Protokoll. Nicht umkehrbar.'
    language = 'Sprache:'; dark = 'Dunkles Design'
    period = 'Zeitraum:'; thisWeek = 'Diese Woche'; thisMonth = 'Dieser Monat'; allTime = 'Gesamt'
    sTimers = 'Abgeschlossene Timer'; sTimerTime = 'Timer-Zeit'; sPomo = 'Pomodoro-Runden'
    sFocus = 'Fokuszeit (Pomodoro)'; sSw = 'Stoppuhr-Zeit'; sCancel = 'Abgebrochen'
    sLast7 = 'Letzte 7 Tage (Minuten)'; statsNote = 'Aus dem Protokoll berechnet. Leeren setzt die Statistik zurück.'
    trayOpen = 'Timer öffnen'; trayCancel = 'Timer abbrechen'; trayExit = 'Beenden'
    cancelQ = 'Timer abbrechen?'; cancelled = 'Abgebrochen.'
    paused = 'PAUSIERT'
    countdownLabel = 'Countdown'; untilLabel = 'Bis {0}'
    pomoWork = 'ARBEIT'; pomoBreak = 'PAUSE'; pomoLong = 'LANGE PAUSE'
    pomoLabel = 'Pomodoro - {0} {1}   (fertig: {2})'
    pomoFinished = 'Pomodoro beendet. Abgeschlossene Runden: {0}'
    pomoShort = 'Arbeitsrunde fertig. Mach eine kurze Pause.'; pomoLongMsg = 'Gute Arbeit. Mach eine lange Pause.'
    breakOver = 'Die Pause ist vorbei. Zurück an die Arbeit.'; pomoDone = 'Pomodoro beendet. Gut gemacht.'
    swRunning = 'Stoppuhr'; swStopped = 'Stoppuhr angehalten: {0}'
    procWaiting = 'Warte, bis {0} beendet ist'; procNotRunning = '{0} läuft nicht. Starte zuerst das Programm.'
    procEnter = 'Wähle ein Programm oder gib den Namen ein.'
    needTime = 'Bitte eine Zeit über 0 Sekunden einstellen.'
    runningClose = 'Ein Timer läuft. Trotzdem schließen?'; stopFirst = 'Stoppe zuerst den Timer.'
    noBackup = 'Es gibt noch keine Sicherung älterer Einstellungen.'; restoreQ = 'Vorherige Einstellungen wiederherstellen?'
    restored = 'Vorherige Einstellungen wiederhergestellt.'
    profName = 'Profilname:'; saveProfile = 'Profil speichern'; overwriteQ = "Profil '{0}' überschreiben?"
    deleteProfQ = "Profil '{0}' löschen?"; profSaved = 'Profil gespeichert: {0}'; profLoaded = 'Profil geladen: {0}'
    profNo = 'Pomodoro- und Stoppuhr-Einstellungen werden automatisch gespeichert. Profile gelten für die anderen Modi.'
    shutCancelled = 'Geplantes Herunterfahren abgebrochen.'; noShutdown = 'Es war kein Herunterfahren geplant.'
    clearLogQ = 'Das ganze Protokoll leeren?'
    deleteQ = "Damit wird Timer aus diesem Ordner gelöscht:`n{0}`n`nProgramm, Einstellungen, Profile und Protokoll werden entfernt. Dies kann nicht rückgängig gemacht werden.`n`nBist du sicher?"
    deleted = "Okay... Timer wurde gelöscht. :'("
    trayBalloon = 'Timer läuft hier weiter. Doppelklicke auf dieses Symbol, um ihn zu öffnen.'
    oldFilesQ = "Diese Dateien der alten Batch-Version werden nicht mehr verwendet:`n`n{0}`n`nEinstellungen und Profile bleiben erhalten.`nDiese Dateien jetzt löschen?"
    importedOld = 'Alte Einstellungen übernommen.'
    helperTitle = 'CMD-Hilfe'; helperQ = 'Was soll bei Ablauf passieren?'
    hLink = 'Link öffnen'; hFile = 'Datei starten'; hKill = 'Programm beenden'; hLoop = 'Timer neu starten (Schleife)'
    hSleep = 'Energiesparmodus'; hPower = 'Herunterfahren / Neustart'; hMsg = 'Meldungsfenster'; hLock = 'PC sperren'
    browse = 'Durchsuchen...'; pShut = 'Herunterfahren'; pRestart = 'Neu starten'; pLogout = 'Abmelden'; extraSec = 'extra Sek.:'
    useCmd = 'Befehl verwenden'; errLink = 'Gib einen Link ein.'; errFile = 'Datei nicht gefunden.'; errProc = 'Gib einen Programmnamen ein.'
    defMsg = 'Die Zeit ist um.'; ok = 'OK'
    aInfo = 'TIMER-INFORMATIONEN'; aVersion = 'Version'; aVDate = 'Versionsdatum'
    aPDate = 'Erstveröffentlichung'; aUser = 'Benutzer'; aFolder = 'Timer-Ordner'
    aProfiles = 'Profile'; aLog = 'Protokollgröße'; bytes = 'Bytes'
    tabTools = 'Einstellungen'
    grpSettings = 'Allgemein'
    chkSound = 'Alarmmelodie bei Ablauf'
    lapHint = 'Drücke Runde (L), um eine Runde zu speichern.'
    endTimeCmd = 'Die Zeit ist um. Der Befehl wird ausgeführt.'
    endTimeNo = 'Die Zeit ist um. Timer angehalten.'
    endClockCmd = 'Es ist {0} Uhr. Der Befehl wird ausgeführt.'
    endClockNo = 'Es ist {0} Uhr. Timer angehalten.'
    endProcCmd = '{0} wurde beendet. Der Befehl wird ausgeführt.'
    endProcNo = '{0} wurde beendet. Timer angehalten.'
    endLoop = 'Die Zeit ist um. Es geht von vorne los.'
    chkBeep = 'Rot in den letzten 10 Sek.'
    chkUpdates = 'Beim Start nach Updates suchen'
    btnUpdate = 'Jetzt nach Updates suchen'
    updAvailable = "Timer {0} ist verfügbar. Du hast {1}.`n`n{2}`n`nJetzt aktualisieren?"
    updLatest = 'Du hast die neueste Version ({0}).'
    updFailed = "Updates konnten nicht geprüft werden.`n`n{0}"
    updDownloading = 'Timer {0} wird heruntergeladen...'
    updNoFile = 'Die Update-Datei wurde im Release nicht gefunden.'
    updBadHash = 'Die heruntergeladene Datei passt nicht zum Release (SHA-256). Sie wurde nicht installiert.'
    hAppend = 'An den aktuellen Befehl anhängen (;;)'
    chkGame = 'Spielmodus: keine Meldungen in Vollbild-Spielen'
    gameTip = "Nur echtes (exklusives) Vollbild zählt.`nFenster- oder randloses Vollbild zählt nicht."
    accent = 'Akzentfarbe:'
    acTeal = 'Petrol'
    acBlue = 'Blau'
    acGreen = 'Grün'
    acOrange = 'Orange'
    acPink = 'Pink'
    acPurple = 'Lila'
    grpMini = 'Mini-Modus'
    miniSize = 'Größe:'
    sizeS = 'Klein'
    sizeM = 'Mittel'
    sizeL = 'Groß'
    miniOpacity = 'Deckkraft:'
    miniClick = 'Klicks gehen durch (Timer über das Infobereich-Symbol öffnen)'
    install = 'Timer installieren'
    installHelp = 'Fügt Timer zum Startmenü und zu den Windows-Apps hinzu, wo er deinstalliert werden kann.'
    installed = 'Installiert'
    installedHelp = 'Timer ist installiert in {0}'
    installExeOnly = 'Nur Timer.exe kann installiert werden.'
    setupTitle = 'Timer-Setup'
    setupText = "Timer {0} für diesen Benutzer installieren?`n`nOrdner: {1}"
    setupDesktop = 'Desktop-Verknüpfung erstellen'
    setupInstall = 'Installieren'
    setupDone = 'Timer ist installiert. Du findest ihn im Startmenü.'
    setupFailed = "Setup fehlgeschlagen.`n`n{0}"
    uninstallQ = "Timer deinstallieren?`n`nProgramm, Einstellungen, Profile und Protokoll werden gelöscht."
    uninstalled = 'Timer wurde deinstalliert.'
    closeTimerFirst = 'Timer ist geöffnet. Schließe ihn zuerst und versuche es erneut.'
    cmdTip = "Mehrere Befehle: ;; dazwischen setzen.`nBeispiel: MSG: Fertig ;; shutdown /s /t 60`nLOOP startet den Timer erneut."
}
ru = @{
    tabTimer = 'Таймер'; tabStats = 'Статистика'; tabLog = 'Журнал'; tabAbout = 'О программе'
    ready = 'Готово.'; mode = 'Режим:'
    mCountdown = 'Обратный отсчёт'; mClock = 'В указанное время'; mPomo = 'Помодоро'; mStopwatch = 'Секундомер'; mProcess = 'Когда программа закроется'
    hours = 'ч'; minutes = 'мин'; seconds = 'сек'
    clockHint = 'Сработает в это время (завтра, если уже прошло)'
    pWork = 'Работа (мин)'; pBreak = 'Перерыв (мин)'; pLong = 'Длинный перерыв'; pRounds = 'Циклы (0 = без конца)'
    lapItem = 'Круг {0}    {1}    (+{2})'
    procLabel = 'Программа:'; procRefresh = 'Обновить'
    procHint = 'Таймер ждёт закрытия этой программы, затем выполняет команду.'
    mProcStart = 'Когда программа запустится'
    procStartHint = 'Таймер ждёт запуска этой программы (новой копии), затем выполняет команду.'
    procStartWaiting = 'Ожидание запуска {0}'
    endPStartCmd = '{0} запущена. Выполняется команда.'; endPStartNo = '{0} запущена. Таймер остановлен.'
    chkAwake = 'Не давать ПК уснуть, пока работает таймер'
    chkWake = 'Будить ПК из сна, когда время вышло'
    wakeTip = 'Работает, только если в электропитании Windows включены таймеры пробуждения. Не работает из гибернации или при выключенном ПК.'
    cmdLabel = 'Команда по окончании (пусто = только уведомить):'; cmdHelper = 'Помощник CMD...'
    chkTray = 'Сворачивать в трей'; chkPopup = 'Окно сообщения по окончании'
    grpProfile = 'Профили'; profChoose = '(выберите профиль)'; saveAs = 'Сохранить...'; delete = 'Удалить'
    start = 'Старт'; pause = 'Пауза'; resume = 'Продолжить'; lap = 'Круг'; cancel = 'Отмена'; stop = 'Стоп'; mini = 'Мини'
    keys = "Клавиши: P = пауза / продолжить, L = круг, Esc = отмена.`nМини: маленькое окно поверх всех. Двойной щелчок — назад."
    logRefresh = 'Обновить'; logClear = 'Очистить журнал'; logOpen = 'Открыть в Блокноте'
    logInfo = 'Новые сверху. Размер: {0} байт'; logEmpty = 'Журнал пуст.'
    lfAll = 'Всё'; lfNoDebug = 'Без подробностей'; lfTimers = 'Только таймеры'; lfWarn = 'Только проблемы'
    abort = 'Отменить выключение'; abortHelp = 'Останавливает выключение или перезагрузку, запущенные таймером.'
    restore = 'Вернуть настройки'; restoreHelp = 'Возвращает настройки, которые были до последнего запуска.'
    folder = 'Открыть папку'; folderHelp = 'Открывает папку с Timer и его файлами.'
    del = 'Удалить Timer'; delHelp = 'Удаляет Timer, настройки, профили и журнал. Отменить нельзя.'
    language = 'Язык:'; dark = 'Тёмная тема'
    period = 'Период:'; thisWeek = 'Эта неделя'; thisMonth = 'Этот месяц'; allTime = 'За всё время'
    sTimers = 'Завершённые таймеры'; sTimerTime = 'Время таймеров'; sPomo = 'Циклы помодоро'
    sFocus = 'Время фокуса (помодоро)'; sSw = 'Время секундомера'; sCancel = 'Отменённые таймеры'
    sLast7 = 'Последние 7 дней (минуты)'; statsNote = 'Считается по журналу. Очистка журнала сбрасывает статистику.'
    trayOpen = 'Открыть Timer'; trayCancel = 'Отменить таймер'; trayExit = 'Выход'
    cancelQ = 'Отменить таймер?'; cancelled = 'Отменено.'
    paused = 'ПАУЗА'
    countdownLabel = 'Обратный отсчёт'; untilLabel = 'До {0}'
    pomoWork = 'РАБОТА'; pomoBreak = 'ПЕРЕРЫВ'; pomoLong = 'ДЛИННЫЙ ПЕРЕРЫВ'
    pomoLabel = 'Помодоро - {0} {1}   (готово: {2})'
    pomoFinished = 'Помодоро завершено. Рабочих циклов: {0}'
    pomoShort = 'Рабочий цикл завершён. Сделайте короткий перерыв.'; pomoLongMsg = 'Отличная работа. Сделайте длинный перерыв.'
    breakOver = 'Перерыв окончен. Пора за работу.'; pomoDone = 'Помодоро завершено. Молодец.'
    swRunning = 'Секундомер'; swStopped = 'Секундомер остановлен: {0}'
    procWaiting = 'Ожидание закрытия {0}'; procNotRunning = '{0} не запущена. Сначала запустите программу.'
    procEnter = 'Выберите или введите имя программы.'
    needTime = 'Укажите время больше 0 секунд.'
    runningClose = 'Таймер работает. Всё равно закрыть?'; stopFirst = 'Сначала остановите таймер.'
    noBackup = 'Резервной копии старых настроек пока нет.'; restoreQ = 'Вернуть предыдущие настройки?'
    restored = 'Предыдущие настройки восстановлены.'
    profName = 'Имя профиля:'; saveProfile = 'Сохранить профиль'; overwriteQ = "Перезаписать профиль '{0}'?"
    deleteProfQ = "Удалить профиль '{0}'?"; profSaved = 'Профиль сохранён: {0}'; profLoaded = 'Профиль загружен: {0}'
    profNo = 'Настройки помодоро и секундомера сохраняются автоматически. Профили — для других режимов.'
    shutCancelled = 'Запланированное выключение отменено.'; noShutdown = 'Выключение не было запланировано.'
    clearLogQ = 'Очистить весь журнал?'
    deleteQ = "Timer будет удалён из этой папки:`n{0}`n`nПрограмма, настройки, профили и журнал будут удалены. Это действие нельзя отменить.`n`nВы уверены?"
    deleted = "Ну вот... Timer удалён. :'("
    trayBalloon = 'Timer продолжает работать здесь. Дважды щёлкните значок, чтобы открыть его.'
    oldFilesQ = "Эти файлы старой batch-версии больше не используются:`n`n{0}`n`nНастройки и профили сохранятся.`nУдалить эти файлы сейчас?"
    importedOld = 'Старые настройки перенесены.'
    helperTitle = 'Помощник CMD'; helperQ = 'Что сделать по окончании времени?'
    hLink = 'Открыть ссылку'; hFile = 'Запустить файл'; hKill = 'Закрыть программу'; hLoop = 'Перезапуск таймера (цикл)'
    hSleep = 'Спящий режим'; hPower = 'Выключение / перезагрузка'; hMsg = 'Окно сообщения'; hLock = 'Заблокировать ПК'
    browse = 'Обзор...'; pShut = 'Выключить'; pRestart = 'Перезагрузить'; pLogout = 'Выйти'; extraSec = 'доп. сек:'
    useCmd = 'Использовать'; errLink = 'Введите ссылку.'; errFile = 'Файл не найден.'; errProc = 'Введите имя программы.'
    defMsg = 'Время вышло.'; ok = 'ОК'
    aInfo = 'ИНФОРМАЦИЯ О TIMER'; aVersion = 'Версия'; aVDate = 'Дата версии'
    aPDate = 'Дата первого выпуска'; aUser = 'Пользователь'; aFolder = 'Папка Timer'
    aProfiles = 'Профили'; aLog = 'Размер журнала'; bytes = 'байт'
    tabTools = 'Настройки'
    grpSettings = 'Общие'
    chkSound = 'Мелодия по окончании'
    lapHint = 'Нажмите «Круг» (L), чтобы записать круг.'
    endTimeCmd = 'Время вышло. Выполняется команда.'
    endTimeNo = 'Время вышло. Таймер остановлен.'
    endClockCmd = 'Сейчас {0}. Выполняется команда.'
    endClockNo = 'Сейчас {0}. Таймер остановлен.'
    endProcCmd = '{0} закрыта. Выполняется команда.'
    endProcNo = '{0} закрыта. Таймер остановлен.'
    endLoop = 'Время вышло. Начинаю заново.'
    chkBeep = 'Красный в последние 10 сек'
    chkUpdates = 'Проверять обновления при запуске'
    btnUpdate = 'Проверить обновления'
    updAvailable = "Доступен Timer {0}. У вас {1}.`n`n{2}`n`nОбновить сейчас?"
    updLatest = 'У вас последняя версия ({0}).'
    updFailed = "Не удалось проверить обновления.`n`n{0}"
    updDownloading = 'Загрузка Timer {0}...'
    updNoFile = 'Файл обновления не найден в релизе.'
    updBadHash = 'Загруженный файл не совпадает с релизом (SHA-256). Он не установлен.'
    hAppend = 'Добавить после текущей команды (;;)'
    chkGame = 'Игровой режим: без окон сообщений в полноэкранных играх'
    gameTip = "Учитывается только настоящий (эксклюзивный) полноэкранный режим.`nОконный или безрамочный полноэкранный режим не учитывается."
    accent = 'Цвет акцента:'
    acTeal = 'Бирюзовый'
    acBlue = 'Синий'
    acGreen = 'Зелёный'
    acOrange = 'Оранжевый'
    acPink = 'Розовый'
    acPurple = 'Фиолетовый'
    grpMini = 'Мини-режим'
    miniSize = 'Размер:'
    sizeS = 'Маленький'
    sizeM = 'Средний'
    sizeL = 'Большой'
    miniOpacity = 'Прозрачность:'
    miniClick = 'Клики проходят насквозь (открывайте Timer через значок в трее)'
    install = 'Установить Timer'
    installHelp = 'Добавляет Timer в меню «Пуск» и в приложения Windows, где его можно удалить.'
    installed = 'Установлен'
    installedHelp = 'Timer установлен в {0}'
    installExeOnly = 'Установить можно только Timer.exe.'
    setupTitle = 'Установка Timer'
    setupText = "Установить Timer {0} для этого пользователя?`n`nПапка: {1}"
    setupDesktop = 'Создать ярлык на рабочем столе'
    setupInstall = 'Установить'
    setupDone = 'Timer установлен. Он есть в меню «Пуск».'
    setupFailed = "Ошибка установки.`n`n{0}"
    uninstallQ = "Удалить Timer?`n`nПрограмма, настройки, профили и журнал будут удалены."
    uninstalled = 'Timer удалён.'
    closeTimerFirst = 'Timer открыт. Сначала закройте его и попробуйте снова.'
    cmdTip = "Несколько команд: ставьте между ними ;;.`nПример: MSG: Готово ;; shutdown /s /t 60`nLOOP запускает таймер заново."
}
zh = @{
    tabTimer = '计时器'; tabStats = '统计'; tabLog = '日志'; tabAbout = '关于'
    ready = '就绪。'; mode = '模式：'
    mCountdown = '倒计时'; mClock = '指定时间'; mPomo = '番茄钟'; mStopwatch = '秒表'; mProcess = '程序关闭时'
    hours = '小时'; minutes = '分钟'; seconds = '秒'
    clockHint = '在此时间运行（如已过则为明天）'
    pWork = '工作（分钟）'; pBreak = '休息（分钟）'; pLong = '长休息'; pRounds = '轮数（0 = 无限）'
    lapItem = '第 {0} 圈    {1}    (+{2})'
    procLabel = '程序：'; procRefresh = '刷新'
    procHint = '计时器会等待该程序关闭，然后运行命令。'
    mProcStart = '程序启动时'
    procStartHint = '计时器会等待该程序启动（新的实例），然后运行命令。'
    procStartWaiting = '等待 {0} 启动'
    endPStartCmd = '{0} 已启动。正在运行命令。'; endPStartNo = '{0} 已启动。计时器已停止。'
    chkAwake = '计时器运行时阻止电脑睡眠'
    chkWake = '时间到时将电脑从睡眠中唤醒'
    wakeTip = '仅在 Windows 电源选项中允许使用唤醒定时器时有效。休眠或关机时无效。'
    cmdLabel = '时间到时运行的命令（留空 = 仅通知）：'; cmdHelper = 'CMD 助手...'
    chkTray = '最小化到托盘（后台）'; chkPopup = '时间到时显示消息框'
    grpProfile = '配置文件'; profChoose = '（选择配置文件）'; saveAs = '另存为...'; delete = '删除'
    start = '开始'; pause = '暂停'; resume = '继续'; lap = '计圈'; cancel = '取消'; stop = '停止'; mini = '迷你'
    keys = "按键：P = 暂停 / 继续，L = 计圈，Esc = 取消。`n迷你：置顶的小窗口。双击返回。"
    logRefresh = '刷新'; logClear = '清除日志'; logOpen = '用记事本打开'
    logInfo = '最新的在上面。大小：{0} 字节'; logEmpty = '日志为空。'
    lfAll = '全部'; lfNoDebug = '不含详细信息'; lfTimers = '仅计时'; lfWarn = '仅问题'
    abort = '取消关机'; abortHelp = '停止计时器启动的关机或重启。'
    restore = '恢复设置'; restoreHelp = '恢复到上次开始之前的设置。'
    folder = '打开文件夹'; folderHelp = '打开 Timer 及其文件所在的文件夹。'
    del = '删除 Timer'; delHelp = '删除 Timer、设置、配置文件和日志。无法撤销。'
    language = '语言：'; dark = '深色主题'
    period = '时间段：'; thisWeek = '本周'; thisMonth = '本月'; allTime = '全部'
    sTimers = '已完成的计时'; sTimerTime = '计时时长'; sPomo = '番茄钟轮数'
    sFocus = '专注时长（番茄钟）'; sSw = '秒表时长'; sCancel = '已取消的计时'
    sLast7 = '最近 7 天（分钟）'; statsNote = '根据日志统计。清除日志会重置统计。'
    trayOpen = '打开 Timer'; trayCancel = '取消计时'; trayExit = '退出'
    cancelQ = '取消计时？'; cancelled = '已取消。'
    paused = '已暂停'
    countdownLabel = '倒计时'; untilLabel = '直到 {0}'
    pomoWork = '工作'; pomoBreak = '休息'; pomoLong = '长休息'
    pomoLabel = '番茄钟 - {0} {1}   （已完成：{2}）'
    pomoFinished = '番茄钟结束。完成的工作轮数：{0}'
    pomoShort = '一轮工作完成。短暂休息一下。'; pomoLongMsg = '干得好。好好休息一下。'
    breakOver = '休息结束。回去工作吧。'; pomoDone = '番茄钟结束。做得好。'
    swRunning = '秒表'; swStopped = '秒表已停止：{0}'
    procWaiting = '等待 {0} 关闭'; procNotRunning = '{0} 未运行。请先启动该程序。'
    procEnter = '请选择或输入程序名称。'
    needTime = '请设置大于 0 秒的时间。'
    runningClose = '计时器正在运行。仍要关闭吗？'; stopFirst = '请先停止计时器。'
    noBackup = '还没有旧设置的备份。'; restoreQ = '恢复之前的设置？'
    restored = '已恢复之前的设置。'
    profName = '配置文件名称：'; saveProfile = '保存配置文件'; overwriteQ = '覆盖配置文件“{0}”？'
    deleteProfQ = '删除配置文件“{0}”？'; profSaved = '已保存配置文件：{0}'; profLoaded = '已加载配置文件：{0}'
    profNo = '番茄钟和秒表的设置会自动保存。配置文件用于其他模式。'
    shutCancelled = '已取消计划的关机。'; noShutdown = '没有计划的关机。'
    clearLogQ = '清除全部日志？'
    deleteQ = "这将从此文件夹中删除 Timer：`n{0}`n`n程序、设置、配置文件和日志都将被删除。此操作无法撤销。`n`n确定吗？"
    deleted = "好吧... Timer 已删除。:'("
    trayBalloon = 'Timer 仍在这里运行。双击此图标打开。'
    oldFilesQ = "旧 batch 版本的这些文件已不再使用：`n`n{0}`n`n你的设置和配置文件会保留。`n现在删除这些文件吗？"
    importedOld = '已导入旧设置。'
    helperTitle = 'CMD 助手'; helperQ = '时间到时要做什么？'
    hLink = '打开链接'; hFile = '运行文件'; hKill = '关闭程序'; hLoop = '重新开始计时（循环）'
    hSleep = '睡眠模式'; hPower = '关机 / 重启'; hMsg = '消息框'; hLock = '锁定电脑'
    browse = '浏览...'; pShut = '关机'; pRestart = '重启'; pLogout = '注销'; extraSec = '额外秒数：'
    useCmd = '使用命令'; errLink = '请输入链接。'; errFile = '找不到文件。'; errProc = '请输入程序名称。'
    defMsg = '时间到。'; ok = '确定'
    aInfo = 'TIMER 信息'; aVersion = '版本'; aVDate = '版本发布日期'
    aPDate = '程序首次发布'; aUser = '当前用户'; aFolder = 'Timer 文件夹'
    aProfiles = '配置文件'; aLog = '日志大小'; bytes = '字节'
    tabTools = '设置'
    grpSettings = '常规'
    chkSound = '时间到时播放提示音'
    lapHint = '按“计圈”（L）记录一圈。'
    endTimeCmd = '时间到。正在运行命令。'
    endTimeNo = '时间到。计时器已停止。'
    endClockCmd = '现在是 {0}。正在运行命令。'
    endClockNo = '现在是 {0}。计时器已停止。'
    endProcCmd = '{0} 已关闭。正在运行命令。'
    endProcNo = '{0} 已关闭。计时器已停止。'
    endLoop = '时间到。重新开始。'
    chkBeep = '最后 10 秒显示红色'
    chkUpdates = '启动时检查更新'
    btnUpdate = '立即检查更新'
    updAvailable = "Timer {0} 已发布。你的版本是 {1}。`n`n{2}`n`n现在更新吗？"
    updLatest = '你使用的是最新版本（{0}）。'
    updFailed = "无法检查更新。`n`n{0}"
    updDownloading = '正在下载 Timer {0}...'
    updNoFile = '在发布中找不到更新文件。'
    updBadHash = '下载的文件与发布版本不符（SHA-256），未安装。'
    hAppend = '添加到当前命令之后（;;）'
    chkGame = '游戏模式：全屏游戏中不显示消息框'
    gameTip = "只计算真正的（独占）全屏。`n窗口化或无边框全屏不算。"
    accent = '强调色：'
    acTeal = '青色'
    acBlue = '蓝色'
    acGreen = '绿色'
    acOrange = '橙色'
    acPink = '粉色'
    acPurple = '紫色'
    grpMini = '迷你模式'
    miniSize = '大小：'
    sizeS = '小'
    sizeM = '中'
    sizeL = '大'
    miniOpacity = '不透明度：'
    miniClick = '点击穿透（通过托盘图标打开 Timer）'
    install = '安装 Timer'
    installHelp = '将 Timer 添加到开始菜单和 Windows 应用中，可在那里卸载。'
    installed = '已安装'
    installedHelp = 'Timer 安装在 {0}'
    installExeOnly = '只有 Timer.exe 可以安装。'
    setupTitle = 'Timer 安装'
    setupText = "为此用户安装 Timer {0}？`n`n文件夹：{1}"
    setupDesktop = '创建桌面快捷方式'
    setupInstall = '安装'
    setupDone = 'Timer 已安装。可在开始菜单中找到它。'
    setupFailed = "安装失败。`n`n{0}"
    uninstallQ = "卸载 Timer？`n`n程序、设置、配置文件和日志都将被删除。"
    uninstalled = 'Timer 已卸载。'
    closeTimerFirst = 'Timer 已打开。请先关闭它，然后重试。'
    cmdTip = "多个命令：在它们之间加 ;;。`n示例：MSG: 完成 ;; shutdown /s /t 60`nLOOP 会重新开始计时。"
}
}

$script:Boot.languages_ms = $script:BootWatch.ElapsedMilliseconds

# ---------------- state ----------------
# PSTART = when a program starts (added in 5.4, so it is last and old settings keep their mode)
$script:ModeKeys = @('COUNTDOWN', 'CLOCK', 'POMODORO', 'STOPWATCH', 'PROCESS', 'PSTART')
$script:LangCode = 'en'
$script:Dark     = $false
$script:State    = 'idle'      # idle, running, paused
$script:RunMode  = 'COUNTDOWN' # mode of the running timer
$script:EndTime  = [DateTime]::MinValue
$script:Left     = [TimeSpan]::Zero
$script:Total    = 0
$script:ClockText = ''
$script:Phase    = 'normal'    # normal, work, break (Pomodoro)
$script:Round    = 0
$script:Done     = 0
$script:SwStart  = [DateTime]::MinValue
$script:SwAccum  = [TimeSpan]::Zero
$script:LapLast  = [TimeSpan]::Zero
$script:LapCount = 0
$script:ProcName = ''
$script:ProcSince = [DateTime]::MinValue
$script:ProcCheck = [DateTime]::MinValue
$script:ProcKnown = @{}        # PSTART: ids of the program that were already running
$script:AwakeOn  = $false
$script:WakeAt   = [DateTime]::MinValue
$script:WakeWarned = $false
$script:EndArmed = $false
$script:Loading  = $false
$script:Deleted  = $false
$script:Profiles = New-Object System.Collections.ArrayList
$script:ChartData = @()
$script:MiniPos  = $null

# ============================================================
#  Text helpers
# ============================================================
function T([string]$Key) {
    $d = $script:Lang[$script:LangCode]
    if ($d -and $d.ContainsKey($Key)) { return $d[$Key] }
    return $script:Lang['en'][$Key]
}

function TF([string]$Key) {
    # T with {0} {1} ... filled in
    return ((T $Key) -f $args)
}

# ---------- alarm melody (made here, no sound file needed) ----------
function New-AlarmSound {
    if ($script:Alarm) { return }
    if ($script:HasNative) {
        try {
            $bytes = [TimerApp.Native]::AlarmWav()
            $script:Alarm = New-Object System.Media.SoundPlayer((New-Object System.IO.MemoryStream(,$bytes)))
            $script:Alarm.Load()
            Write-Log 'DEBUG' 'UI' 'Alarm melody made' ([ordered]@{ bytes = $bytes.Length; by = 'helper' })
            return
        } catch {
            $script:Alarm = $null
            Write-Log 'WARN' 'UI' 'Alarm melody from the helper failed, trying the slow way' (Get-ErrorData $_)
        }
    }
    try {
        $rate = 22050
        # C6 E6 G6 C7 - pause - G6 C7
        $notes = @(@(1047, 0.11), @(1319, 0.11), @(1568, 0.11), @(2093, 0.26), @(0, 0.08), @(1568, 0.11), @(2093, 0.34))
        $samples = New-Object System.Collections.Generic.List[int16]
        foreach ($n in $notes) {
            $count = [int]($rate * $n[1])
            for ($i = 0; $i -lt $count; $i++) {
                if ($n[0] -eq 0) { $samples.Add(0); continue }
                $t = $i / $rate
                $fade = [Math]::Exp(-3.5 * $i / $count) * [Math]::Min(1.0, $i / 150.0)
                $v = [Math]::Sin(2 * [Math]::PI * $n[0] * $t) * 0.75 + [Math]::Sin(4 * [Math]::PI * $n[0] * $t) * 0.2
                $samples.Add([int16](11000 * $v * $fade))
            }
        }
        $ms = New-Object System.IO.MemoryStream
        $bw = New-Object System.IO.BinaryWriter($ms)
        $ascii = [System.Text.Encoding]::ASCII
        $dataLen = $samples.Count * 2
        $bw.Write($ascii.GetBytes('RIFF')); $bw.Write([int](36 + $dataLen)); $bw.Write($ascii.GetBytes('WAVE'))
        $bw.Write($ascii.GetBytes('fmt ')); $bw.Write([int]16); $bw.Write([int16]1); $bw.Write([int16]1)
        $bw.Write([int]$rate); $bw.Write([int]($rate * 2)); $bw.Write([int16]2); $bw.Write([int16]16)
        $bw.Write($ascii.GetBytes('data')); $bw.Write([int]$dataLen)
        foreach ($x in $samples) { $bw.Write([int16]$x) }
        $bw.Flush()
        $ms.Position = 0
        $script:Alarm = New-Object System.Media.SoundPlayer($ms)
        $script:Alarm.Load()
        Write-Log 'DEBUG' 'UI' 'Alarm melody made' ([ordered]@{ samples = $samples.Count; bytes = $ms.Length })
    } catch {
        $script:Alarm = $null
        Write-Log 'WARN' 'UI' 'Alarm melody could not be made, the Windows sound is used' (Get-ErrorData $_)
    }
}

function Play-Alarm {
    if (-not $chkSound.Checked) { Write-Log 'DEBUG' 'UI' 'Alarm off (sound unchecked)'; return }
    New-AlarmSound
    if ($script:Alarm) {
        try { $script:Alarm.Play(); Write-Log 'DEBUG' 'UI' 'Alarm played' }
        catch { Write-Log 'WARN' 'UI' 'Alarm could not play' (Get-ErrorData $_) }
    } else {
        [System.Media.SystemSounds]::Exclamation.Play()
        Write-Log 'DEBUG' 'UI' 'Windows sound played instead of the melody'
    }
}

function Format-Seconds([int]$Seconds) {
    if ($Seconds -lt 0) { $Seconds = 0 }
    $t = [TimeSpan]::FromSeconds($Seconds)
    if ($t.TotalHours -ge 1) {
        return ('{0}:{1:00}:{2:00}' -f [int][Math]::Floor($t.TotalHours), $t.Minutes, $t.Seconds)
    }
    return ('{0:00}:{1:00}' -f $t.Minutes, $t.Seconds)
}

function Format-Span([TimeSpan]$t) {
    # Stopwatch style with tenths: 1:02:03.4 or 02:03.4
    $tenth = [int][Math]::Floor($t.Milliseconds / 100)
    if ($t.TotalHours -ge 1) {
        return ('{0}:{1:00}:{2:00}.{3}' -f [int][Math]::Floor($t.TotalHours), $t.Minutes, $t.Seconds, $tenth)
    }
    return ('{0:00}:{1:00}.{2}' -f $t.Minutes, $t.Seconds, $tenth)
}

function Format-Duration([double]$Seconds) {
    $t = [TimeSpan]::FromSeconds([Math]::Round($Seconds))
    return ('{0}:{1:00}:{2:00}' -f [int][Math]::Floor($t.TotalHours), $t.Minutes, $t.Seconds)
}

function Show-Balloon([string]$Text) {
    Write-Log 'INFO' 'UI' 'Tray notification shown' ([ordered]@{ text = $Text })
    $tray.BalloonTipTitle = 'Timer'
    $tray.BalloonTipText  = $Text
    $tray.ShowBalloonTip(5000)
}

function Ask-YesNo([string]$Text, [string]$Icon = 'Question') {
    $r = [System.Windows.Forms.MessageBox]::Show($Text, 'Timer', 'YesNo', $Icon)
    return ($r -eq 'Yes')
}

function Show-Info([string]$Text) {
    [void][System.Windows.Forms.MessageBox]::Show($Text, 'Timer')
}

function Test-GameMode([string]$Why = '') {
    # Game mode is on and a game runs in real (exclusive) full screen, in front.
    # Windowed / borderless full screen does not count.
    if (-not $chkGame.Checked) { Write-Log 'DEBUG' 'GAME' 'Game mode is off' ([ordered]@{ why = $Why }); return $false }
    if (-not $script:HasNative) { Write-Log 'WARN' 'GAME' 'Game mode needs the Windows helpers, which are not loaded' ([ordered]@{ why = $Why }); return $false }
    $on = $false; $info = ''
    try { $on = [TimerApp.Native]::IsFullscreen() } catch { Write-Log 'WARN' 'GAME' 'Full-screen check failed' (Get-ErrorData $_) }
    try { $info = [TimerApp.Native]::ScreenInfo() } catch { }
    Write-Log 'INFO' 'GAME' $(if ($on) { 'Real full screen found: game mode active' } else { 'No real full screen: normal behaviour' }) `
        ('why={0} active={1} {2}' -f (Format-LogValue $Why), $(if ($on) { 'true' } else { 'false' }), $info)
    return $on
}

function Show-Popup([string]$Text, [string]$Title = 'Timer') {
    # A small window on top of everything. It does not stop the timer.
    # In game mode during a full-screen app: no message box, the mini timer shows instead.
    if (Test-GameMode 'message box') {
        Write-Log 'INFO' 'UI' 'Message box replaced by the mini timer (game mode)' ([ordered]@{ title = $Title; text = $Text })
        $lblStatus.Text = $Text
        if (-not $mini.Visible) { Show-Mini -NoActivate }
        return
    }
    Write-Log 'INFO' 'UI' 'Message box shown' ([ordered]@{ title = $Title; text = $Text })
    $p = New-Object System.Windows.Forms.Form
    $p.Text = $Title
    $p.TopMost = $true
    $p.StartPosition = 'CenterScreen'
    $p.FormBorderStyle = 'FixedDialog'
    $p.MinimizeBox = $false; $p.MaximizeBox = $false
    $p.ClientSize = New-Object System.Drawing.Size((S 380), (S 150))
    $p.Icon = $script:AppIcon
    $p.Font = $form.Font
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.Font = New-Object System.Drawing.Font('Segoe UI', 11)
    $l.TextAlign = 'MiddleCenter'
    $l.SetBounds((S 10), (S 10), (S 360), (S 88))
    $b = New-Object System.Windows.Forms.Button
    $b.Text = (T 'ok')
    $b.SetBounds((S 140), (S 106), (S 100), (S 32))
    $b.Add_Click({ $this.FindForm().Close() })
    $p.Controls.AddRange(@($l, $b))
    $p.AcceptButton = $b
    Set-ControlTheme $p
    $p.Show()
    $p.Activate()
}

function Split-Commands([string]$Command) {
    # Several commands are written one after another with ;; between them
    return @($Command -split ';;' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
}

function Invoke-TimerCommand([string]$Command) {
    if ([string]::IsNullOrWhiteSpace($Command)) { Write-Log 'DEBUG' 'CMD' 'No command to run'; return }
    $external = @()
    $parts = Split-Commands $Command
    $n = 0
    foreach ($part in $parts) {
        $n++
        if ($part -match '^MSG:\s*(.*)$') {
            Write-Log 'INFO' 'CMD' 'Part is a message' ([ordered]@{ part = $n; of = $parts.Count; text = $Matches[1] })
            Show-Popup $Matches[1] 'Timer'
        } elseif ($part -eq 'LOOP') {
            Write-Log 'DEBUG' 'CMD' 'Part is LOOP (the timer starts again)' ([ordered]@{ part = $n; of = $parts.Count })
        } else {
            Write-Log 'INFO' 'CMD' 'Part is a Windows command' ([ordered]@{ part = $n; of = $parts.Count; command = $part })
            $external += $part
        }
    }
    if ($external.Count -eq 0) { return }
    # The other commands run in order, in one hidden window.
    # /s /c "..." keeps the quotes inside the commands as they are
    $joined = $external -join ' & '
    $argLine = "/s /c `"$joined`""
    try {
        $proc = Start-Process cmd.exe -ArgumentList $argLine -WorkingDirectory $script:Root -WindowStyle Minimized -PassThru
        Write-Log 'INFO' 'CMD' 'Commands started' ([ordered]@{ cmd_pid = $proc.Id; count = $external.Count; cmd_args = $argLine; folder = $script:Root })
    } catch {
        $d = Get-ErrorData $_; $d.cmd_args = $argLine
        Write-Log 'ERROR' 'CMD' 'Commands could not start' $d
    }
}

function S([double]$Value) {
    # Pixels at 100% scale -> pixels on this screen
    return [int][Math]::Round($Value * $script:Scale)
}

function New-Control($Type, $X, $Y, $W, $H, $Text) {
    $c = New-Object $Type
    $c.Location = New-Object System.Drawing.Point((S $X), (S $Y))
    $c.Size = New-Object System.Drawing.Size((S $W), (S $H))
    if ($null -ne $Text) { $c.Text = $Text }
    return $c
}

function New-Number($X, $Y, $Min, $Max, $Value) {
    $n = New-Control System.Windows.Forms.NumericUpDown $X $Y 55 24 $null
    $n.Minimum = $Min; $n.Maximum = $Max; $n.Value = $Value
    return $n
}

# ============================================================
#  Theme
# ============================================================
# Accent colors: light theme / dark theme
$script:Accents = @(
    @{ Key = 'acTeal';   L = @(0, 128, 128);  D = @(77, 208, 225) },
    @{ Key = 'acBlue';   L = @(25, 103, 210); D = @(110, 175, 255) },
    @{ Key = 'acGreen';  L = @(34, 139, 34);  D = @(110, 220, 120) },
    @{ Key = 'acOrange'; L = @(215, 100, 0);  D = @(255, 170, 70) },
    @{ Key = 'acPink';   L = @(200, 30, 120); D = @(255, 120, 190) },
    @{ Key = 'acPurple'; L = @(110, 60, 180); D = @(185, 145, 255) })
$script:AccentIndex = 0

function Set-Palette {
    if ($script:Dark) {
        $script:Pal = @{
            Back   = [System.Drawing.Color]::FromArgb(32, 33, 36)
            Fore   = [System.Drawing.Color]::FromArgb(232, 234, 237)
            Field  = [System.Drawing.Color]::FromArgb(48, 49, 52)
            Button = [System.Drawing.Color]::FromArgb(60, 64, 67)
            Accent = [System.Drawing.Color]::FromArgb(79, 195, 247)
            Muted  = [System.Drawing.Color]::FromArgb(154, 160, 166)
            Danger = [System.Drawing.Color]::FromArgb(242, 139, 130)
            Pause  = [System.Drawing.Color]::FromArgb(253, 214, 99)
            Warn   = [System.Drawing.Color]::FromArgb(255, 99, 99)
        }
    } else {
        $script:Pal = @{
            Back   = [System.Drawing.SystemColors]::Control
            Fore   = [System.Drawing.SystemColors]::ControlText
            Field  = [System.Drawing.SystemColors]::Window
            Button = [System.Drawing.SystemColors]::Control
            Accent = [System.Drawing.Color]::DarkCyan
            Muted  = [System.Drawing.Color]::Gray
            Danger = [System.Drawing.Color]::DarkRed
            Pause  = [System.Drawing.Color]::DarkGoldenrod
            Warn   = [System.Drawing.Color]::Red
        }
    }
    $ac = $script:Accents[[Math]::Max(0, [Math]::Min($script:AccentIndex, $script:Accents.Count - 1))]
    $c = $(if ($script:Dark) { $ac.D } else { $ac.L })
    $script:Pal.Accent = [System.Drawing.Color]::FromArgb($c[0], $c[1], $c[2])
    # The mini window is always dark, so it uses the bright version
    $script:AccentMini = [System.Drawing.Color]::FromArgb($ac.D[0], $ac.D[1], $ac.D[2])
}

function Set-TitleTheme($f) {
    if ($script:HasNative) { try { [TimerApp.Native]::DarkTitle($f.Handle, [bool]$script:Dark) } catch { } }
}

function Set-ControlTheme($c) {
    $p = $script:Pal
    $type = $c.GetType().Name
    if ($c -is [System.Windows.Forms.Form]) { Set-TitleTheme $c }
    if ($type -match '^(TextBox|ComboBox|NumericUpDown|ListBox|DateTimePicker)$') {
        $c.BackColor = $p.Field; $c.ForeColor = $p.Fore
    } elseif ($type -eq 'Button') {
        if ($script:Dark) {
            $c.FlatStyle = 'Flat'
            $c.FlatAppearance.BorderColor = $p.Muted
            $c.BackColor = $p.Button
        } else {
            $c.FlatStyle = 'Standard'
            $c.BackColor = [System.Drawing.SystemColors]::Control
            $c.UseVisualStyleBackColor = $true
        }
        $c.ForeColor = $p.Fore
    } else {
        $c.BackColor = $p.Back; $c.ForeColor = $p.Fore
    }
    foreach ($child in $c.Controls) { Set-ControlTheme $child }
}

function Set-Theme {
    Set-Palette
    Set-ControlTheme $form
    # The title bar repaints when the window is redrawn
    if ($form.Visible) { $form.Width += 1; $form.Width -= 1 }
    # Controls with their own colors
    foreach ($l in @($lblKeys, $lblStatsNote, $lblLapHint) + $script:ToolHelp) { $l.ForeColor = $script:Pal.Muted }
    $btnDelete.ForeColor = $script:Pal.Danger
    if ($script:State -eq 'idle') { $lblTime.ForeColor = $script:Pal.Accent }
    $btnStart.ForeColor = $script:Pal.Accent
    $pnlChart.Invalidate()
    if ($mini.Visible) { Set-MiniStyle }
}

# ============================================================
#  Language
# ============================================================
function Set-Language([string]$Code) {
    if (-not $script:Lang.ContainsKey($Code)) { $Code = 'en' }
    $script:LangCode = $Code
    $script:Loading = $true

    $tabTimer.Text = T 'tabTimer'; $tabStats.Text = T 'tabStats'; $tabLog.Text = T 'tabLog'
    $tabTools.Text = T 'tabTools'; $tabAbout.Text = T 'tabAbout'

    $grpMode.Text = ''
    $lblMode.Text = T 'mode'
    $i = $cmbMode.SelectedIndex
    $cmbMode.Items.Clear()
    [void]$cmbMode.Items.AddRange(@((T 'mCountdown'), (T 'mClock'), (T 'mPomo'), (T 'mStopwatch'), (T 'mProcess'), (T 'mProcStart')))
    $cmbMode.SelectedIndex = [Math]::Max(0, $i)

    $lblH.Text = T 'hours'; $lblM.Text = T 'minutes'; $lblS.Text = T 'seconds'
    $lblClockHint.Text = T 'clockHint'
    $lblWork.Text = T 'pWork'; $lblBreak.Text = T 'pBreak'; $lblLong.Text = T 'pLong'; $lblRounds.Text = T 'pRounds'
    $lblLapHint.Text = T 'lapHint'
    $lblProc.Text = T 'procLabel'; $btnProcRefresh.Text = T 'procRefresh'
    $lblProcHint.Text = $(if ((Get-Mode) -eq 'PSTART') { T 'procStartHint' } else { T 'procHint' })
    $lblCommand.Text = T 'cmdLabel'; $btnHelper.Text = T 'cmdHelper'
    $tips.SetToolTip($cmbCommand, (T 'cmdTip')); $tips.SetToolTip($lblCommand, (T 'cmdTip'))
    $chkSound.Text = T 'chkSound'; $chkBeep.Text = T 'chkBeep'; $chkTray.Text = T 'chkTray'; $chkPopup.Text = T 'chkPopup'
    $grpProfile.Text = T 'grpProfile'; $btnSaveProfile.Text = T 'saveAs'; $btnDelProfile.Text = T 'delete'
    $btnStart.Text = T 'start'; $btnLap.Text = T 'lap'; $btnMini.Text = T 'mini'
    $lblKeys.Text = T 'keys'
    Update-Buttons

    $lblPeriod.Text = T 'period'
    $j = $cmbPeriod.SelectedIndex
    $cmbPeriod.Items.Clear()
    [void]$cmbPeriod.Items.AddRange(@((T 'thisWeek'), (T 'thisMonth'), (T 'allTime')))
    $cmbPeriod.SelectedIndex = [Math]::Max(0, $j)
    $lblStatsNote.Text = T 'statsNote'
    $lblLast7.Text = T 'sLast7'

    $btnLogRefresh.Text = T 'logRefresh'; $btnLogClear.Text = T 'logClear'; $btnLogOpen.Text = T 'logOpen'
    $lf = $cmbLogFilter.SelectedIndex
    $cmbLogFilter.Items.Clear()
    [void]$cmbLogFilter.Items.AddRange(@((T 'lfAll'), (T 'lfNoDebug'), (T 'lfTimers'), (T 'lfWarn')))
    $cmbLogFilter.SelectedIndex = $(if ($lf -ge 0) { $lf } else { 1 })

    $btnAbort.Text = T 'abort';     $script:ToolHelp[0].Text = T 'abortHelp'
    $btnRestore.Text = T 'restore'; $script:ToolHelp[1].Text = T 'restoreHelp'
    $btnFolder.Text = T 'folder';   $script:ToolHelp[2].Text = T 'folderHelp'
    $btnDelete.Text = T 'del';      $script:ToolHelp[3].Text = T 'delHelp'
    Update-InstallRow
    $lblAccent.Text = T 'accent'; $chkGame.Text = T 'chkGame'; $tips.SetToolTip($chkGame, (T 'gameTip'))
    $chkAwake.Text = T 'chkAwake'; $chkWake.Text = T 'chkWake'; $tips.SetToolTip($chkWake, (T 'wakeTip'))
    $ai = $cmbAccent.SelectedIndex
    $cmbAccent.Items.Clear()
    foreach ($a in $script:Accents) { [void]$cmbAccent.Items.Add((T $a.Key)) }
    $cmbAccent.SelectedIndex = [Math]::Max(0, $(if ($ai -ge 0) { $ai } else { $script:AccentIndex }))
    $grpMini.Text = T 'grpMini'; $lblMiniSize.Text = T 'miniSize'; $lblOpacity.Text = T 'miniOpacity'; $chkClickThrough.Text = T 'miniClick'
    $si = $cmbMiniSize.SelectedIndex
    $cmbMiniSize.Items.Clear()
    [void]$cmbMiniSize.Items.AddRange(@((T 'sizeS'), (T 'sizeM'), (T 'sizeL')))
    $cmbMiniSize.SelectedIndex = $(if ($si -ge 0) { $si } else { 1 })
    $grpSettings.Text = T 'grpSettings'; $lblLanguage.Text = T 'language'; $chkDark.Text = T 'dark'
    $chkUpdates.Text = T 'chkUpdates'; $btnUpdate.Text = T 'btnUpdate'

    $menuShow.Text = T 'trayOpen'; $menuCancel.Text = T 'trayCancel'; $menuExit.Text = T 'trayExit'
    $menuMini.Text = T 'mini'
    $miniOpen.Text = T 'trayOpen'; $miniCancel.Text = T 'trayCancel'

    $script:Loading = $false
    Update-ProfileList $(if ($cmbProfile.SelectedIndex -gt 0) { [string]$cmbProfile.SelectedItem } else { $null })
    if ($script:State -eq 'idle') { $lblStatus.Text = T 'ready' }
    if ($tabs.SelectedTab -eq $tabStats) { Update-Stats }
    if ($tabs.SelectedTab -eq $tabAbout) { Update-About }
    if ($tabs.SelectedTab -eq $tabLog) { Update-LogView }
}

# ============================================================
#  Old batch files (config.bat, profiles\*.bat) - import only
# ============================================================
function Read-BatchConfig([string]$Path) {
    $p = @{ name = ''; mode = 'COUNTDOWN'; zaman = ''; saat = ''; komut = '';
            tts = 'FALSE'; beep = 'TRUE'; bg = 'FALSE' }
    foreach ($line in [IO.File]::ReadAllLines($Path, $script:Oem)) {
        if ($line -match '^\s*set "?([A-Za-z0-9_]+)=(.*?)"?\s*$') { $p[$Matches[1]] = $Matches[2] }
    }
    $seconds = 0
    [void][int]::TryParse($p.zaman, [ref]$seconds)
    $cmd = $p.komut
    if ($cmd -match 'notify\.vbs "([^"]*)"') { $cmd = 'MSG: ' + $Matches[1] }
    elseif ($cmd -match 'msgbox\.vbs') { $cmd = 'MSG: Time is out.' }
    return [pscustomobject]@{
        name = $p.name; mode = $(if ($p.mode -eq 'CLOCK') { 'CLOCK' } else { 'COUNTDOWN' })
        seconds = $seconds; clock = $p.saat; process = ''; command = $cmd
        tts = ($p.tts -eq 'TRUE'); beep = ($p.beep -eq 'TRUE'); tray = ($p.bg -eq 'TRUE')
    }
}

# ============================================================
#  Profiles (profiles.json)
# ============================================================
function Save-Profiles {
    $arr = @($script:Profiles | Sort-Object name)
    try {
        ConvertTo-Json -InputObject $arr -Depth 3 | Set-Content -Path $script:ProfileFile -Encoding UTF8
        Write-Log 'DEBUG' 'PROFILE' 'Profiles saved' ([ordered]@{ count = $arr.Count; names = ($arr | ForEach-Object { $_.name }) })
    } catch {
        Write-Log 'ERROR' 'PROFILE' 'Profiles could not be saved' (Get-ErrorData $_)
        Show-Info $_.Exception.Message
    }
}

function Import-Profiles {
    $script:Profiles.Clear()
    if (Test-Path $script:ProfileFile) {
        try {
            $data = Get-Content -Path $script:ProfileFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in @($data)) { if ($p.name) { [void]$script:Profiles.Add($p) } }
            Write-Log 'INFO' 'PROFILE' 'Profiles loaded' ([ordered]@{ count = $script:Profiles.Count; names = ($script:Profiles | ForEach-Object { $_.name }) })
        } catch { Write-Log 'ERROR' 'PROFILE' 'profiles.json could not be read' (Get-ErrorData $_) }
        return
    }
    # First start: bring over profiles from the batch version
    $dir = Join-Path $script:Root 'profiles'
    if (Test-Path $dir) {
        foreach ($f in Get-ChildItem -Path $dir -Filter '*.bat') {
            $p = Read-BatchConfig $f.FullName
            if (-not $p.name) { $p.name = $f.BaseName }
            [void]$script:Profiles.Add($p)
        }
    }
    if ($script:Profiles.Count -gt 0) { Write-Log 'INFO' 'PROFILE' 'Profiles imported from the batch version' ([ordered]@{ count = $script:Profiles.Count }) }
    if ($script:Profiles.Count -eq 0) {
        Write-Log 'INFO' 'PROFILE' 'Example profiles created (first start)'
        [void]$script:Profiles.Add([pscustomobject]@{ name = 'Shutdown PC in 1 hour'; mode = 'COUNTDOWN'; seconds = 3600; clock = ''; process = ''; command = 'shutdown /s /t 60'; sound = $true; beep = $true; tray = $true })
        [void]$script:Profiles.Add([pscustomobject]@{ name = 'Bedtime shutdown'; mode = 'CLOCK'; seconds = 0; clock = '01:00'; process = ''; command = 'shutdown /s /t 120'; sound = $true; beep = $true; tray = $true })
        [void]$script:Profiles.Add([pscustomobject]@{ name = 'Study reminder 45m'; mode = 'COUNTDOWN'; seconds = 2700; clock = ''; process = ''; command = 'MSG: Study time is over. Take a break.'; sound = $true; beep = $true; tray = $false })
    }
    Save-Profiles
}

function Find-Profile([string]$Name) {
    foreach ($p in $script:Profiles) { if ($p.name -eq $Name) { return $p } }
    return $null
}

function Update-ProfileList([string]$Select) {
    $script:Loading = $true
    $cmbProfile.Items.Clear()
    [void]$cmbProfile.Items.Add((T 'profChoose'))
    foreach ($p in ($script:Profiles | Sort-Object name)) { [void]$cmbProfile.Items.Add($p.name) }
    $i = 0
    if ($Select) { $i = [Math]::Max(0, $cmbProfile.Items.IndexOf($Select)) }
    $cmbProfile.SelectedIndex = $i
    $script:Loading = $false
}

function Get-Mode { return $script:ModeKeys[[Math]::Max(0, $cmbMode.SelectedIndex)] }

function Set-Mode([string]$Mode) {
    $i = [array]::IndexOf($script:ModeKeys, $Mode)
    if ($i -lt 0) { $i = 0 }
    $cmbMode.SelectedIndex = $i
}

function Set-ClockValue([string]$Text) {
    if ($Text -match '^(\d{1,2}):(\d{2})$' -and [int]$Matches[1] -lt 24 -and [int]$Matches[2] -lt 60) {
        $dtClock.Value = [DateTime]::Today.AddHours([int]$Matches[1]).AddMinutes([int]$Matches[2])
    }
}

function Set-CountdownValue([int]$Seconds) {
    $Seconds = [Math]::Max(0, [Math]::Min($Seconds, 240 * 3600 + 59 * 60 + 59))
    $nudH.Value = [Math]::Floor($Seconds / 3600)
    $nudM.Value = [Math]::Floor(($Seconds % 3600) / 60)
    $nudS.Value = $Seconds % 60
}

function Get-CountdownSeconds {
    return [int]$nudH.Value * 3600 + [int]$nudM.Value * 60 + [int]$nudS.Value
}

function Use-Profile($P) {
    Set-Mode ([string]$P.mode)
    if ($P.mode -eq 'CLOCK') { Set-ClockValue $P.clock }
    elseif ($P.mode -eq 'PROCESS' -or $P.mode -eq 'PSTART') { $cmbProc.Text = [string]$P.process }
    else { Set-CountdownValue ([int]$P.seconds) }
    $cmbCommand.Text = [string]$P.command
    $chkSound.Checked = $(if ($null -ne $P.sound) { [bool]$P.sound } else { [bool]$P.tts })
    $chkBeep.Checked = [bool]$P.beep
    $chkTray.Checked = [bool]$P.tray
    $lblStatus.Text  = TF 'profLoaded' $P.name
    Write-Log 'INFO' 'PROFILE' 'Profile loaded' ([ordered]@{ name = $P.name; mode = $P.mode; seconds = $P.seconds; clock = $P.clock; process = $P.process; command = $P.command })
}

function Save-CurrentAsProfile {
    $mode = Get-Mode
    if ($mode -eq 'POMODORO' -or $mode -eq 'STOPWATCH') { Show-Info (T 'profNo'); return }
    $default = ''
    if ($cmbProfile.SelectedIndex -gt 0) { $default = [string]$cmbProfile.SelectedItem }
    Add-Type -AssemblyName Microsoft.VisualBasic
    $name = [Microsoft.VisualBasic.Interaction]::InputBox((T 'profName'), (T 'saveProfile'), $default)
    if ([string]::IsNullOrWhiteSpace($name)) { return }
    $name = $name.Trim()
    $old = Find-Profile $name
    if ($old) {
        if (-not (Ask-YesNo (TF 'overwriteQ' $name))) { return }
        $script:Profiles.Remove($old)
    }
    [void]$script:Profiles.Add([pscustomobject]@{
        name = $name; mode = $mode
        seconds = Get-CountdownSeconds
        clock = $dtClock.Value.ToString('HH:mm')
        process = $cmbProc.Text.Trim()
        command = $cmbCommand.Text.Trim()
        sound = $chkSound.Checked; beep = $chkBeep.Checked; tray = $chkTray.Checked
    })
    Write-Log 'INFO' 'PROFILE' 'Profile saved' ([ordered]@{ name = $name; replaced = [bool]$old; mode = $mode; command = $cmbCommand.Text.Trim() })
    Save-Profiles
    Update-ProfileList $name
    $lblStatus.Text = TF 'profSaved' $name
}

function Remove-SelectedProfile {
    if ($cmbProfile.SelectedIndex -le 0) { return }
    $name = [string]$cmbProfile.SelectedItem
    if (-not (Ask-YesNo (TF 'deleteProfQ' $name) 'Warning')) { return }
    $p = Find-Profile $name
    if ($p) { $script:Profiles.Remove($p) }
    Write-Log 'INFO' 'PROFILE' 'Profile deleted' ([ordered]@{ name = $name })
    Save-Profiles
    Update-ProfileList
}

# ============================================================
#  Settings (timer.json)
# ============================================================
function Get-SettingsObject {
    $mini = $null
    if ($script:MiniPos) { $mini = @{ x = $script:MiniPos.X; y = $script:MiniPos.Y } }
    $win = $null
    if ($form.WindowState -eq 'Normal') { $win = @{ x = $form.Location.X; y = $form.Location.Y } }
    elseif ($script:WinPos) { $win = @{ x = $script:WinPos.X; y = $script:WinPos.Y } }
    return [ordered]@{
        mode = Get-Mode
        seconds = Get-CountdownSeconds
        clock = $dtClock.Value.ToString('HH:mm')
        work = [int]$nudWork.Value; brk = [int]$nudBreak.Value
        lbrk = [int]$nudLong.Value; rounds = [int]$nudRounds.Value
        process = $cmbProc.Text
        command = $cmbCommand.Text
        sound = $chkSound.Checked; beep = $chkBeep.Checked
        tray = $chkTray.Checked; popup = $chkPopup.Checked
        lang = $script:LangCode; dark = $script:Dark
        mini = $mini
        window = $win
        statsPeriod = [int]$cmbPeriod.SelectedIndex
        updates = $chkUpdates.Checked
        accent = $script:AccentIndex
        game = $chkGame.Checked
        awake = $chkAwake.Checked
        wake = $chkWake.Checked
        miniSize = [int]$cmbMiniSize.SelectedIndex
        miniOpacity = [int]$trkOpacity.Value
        clickThrough = $chkClickThrough.Checked
    }
}

function ConvertTo-FlatSettings($o) {
    # Settings as simple text values, to see what changed
    $flat = [ordered]@{}
    foreach ($k in $o.Keys) {
        $v = $o[$k]
        if ($v -is [System.Collections.IDictionary]) { $flat[$k] = '{0},{1}' -f $v.x, $v.y }
        else { $flat[$k] = Format-LogValue $v }
    }
    return $flat
}

function Write-SettingsChanges($Flat) {
    if ($null -eq $script:LastSaved) { return }
    foreach ($k in $Flat.Keys) {
        $old = $script:LastSaved[$k]
        if ($old -ne $Flat[$k]) {
            # Window and mini positions change often, they are details
            $level = $(if ($k -eq 'window' -or $k -eq 'mini') { 'DEBUG' } else { 'INFO' })
            Write-Log $level 'SETTINGS' "Changed: $k" ('key={0} old={1} new={2}' -f $k, $old, $Flat[$k])
        }
    }
}

function Save-Settings([switch]$Backup) {
    try {
        $obj = Get-SettingsObject
        $flat = ConvertTo-FlatSettings $obj
        Write-SettingsChanges $flat
        $script:LastSaved = $flat
        $json = $obj | ConvertTo-Json
        if ($Backup -and (Test-Path $script:Settings)) {
            $old = Get-Content -Path $script:Settings -Raw -Encoding UTF8
            if ($old.Trim() -ne $json.Trim()) {
                Copy-Item $script:Settings $script:SettingsBak -Force
                Write-Log 'DEBUG' 'SETTINGS' 'Backup made (timer.json.bak)'
            }
        }
        Set-Content -Path $script:Settings -Value $json -Encoding UTF8
    } catch { Write-Log 'ERROR' 'SETTINGS' 'Settings could not be saved' (Get-ErrorData $_) }
}

function Read-SettingsFile([string]$Path) {
    if (-not (Test-Path $Path)) { Write-Log 'INFO' 'SETTINGS' 'No settings file' ([ordered]@{ file = $Path }); return $null }
    try {
        $o = Get-Content -Path $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        Write-Log 'INFO' 'SETTINGS' 'Settings file read' ([ordered]@{ file = $Path; bytes = (Get-Item -LiteralPath $Path).Length })
        Write-Log 'DEBUG' 'SETTINGS' 'Settings file content' ([ordered]@{ json = ($o | ConvertTo-Json -Compress) })
        return $o
    } catch {
        $d = Get-ErrorData $_; $d.file = $Path
        Write-Log 'ERROR' 'SETTINGS' 'Settings file is broken and was not used' $d
        return $null
    }
}

function Use-Settings($o) {
    if (-not $o) { return }
    try {
        Set-Mode ([string]$o.mode)
        if ($null -ne $o.seconds) { Set-CountdownValue ([int]$o.seconds) }
        elseif ($null -ne $o.h) { Set-CountdownValue ([int]$o.h * 3600 + [int]$o.m * 60 + [int]$o.s) }
        Set-ClockValue $o.clock
        if ($o.work) { $nudWork.Value = $o.work }
        if ($o.brk) { $nudBreak.Value = $o.brk }
        if ($o.lbrk) { $nudLong.Value = $o.lbrk }
        if ($null -ne $o.rounds) { $nudRounds.Value = $o.rounds }
        if ($o.process) { $cmbProc.Text = [string]$o.process }
        $cmbCommand.Text = [string]$o.command
        $chkSound.Checked = $(if ($null -ne $o.sound) { [bool]$o.sound } else { $true }); $chkBeep.Checked = [bool]$o.beep
        $chkTray.Checked = [bool]$o.tray; $chkPopup.Checked = [bool]$o.popup
        if ($o.mini) { $script:MiniPos = New-Object System.Drawing.Point([int]$o.mini.x, [int]$o.mini.y) }
        if ($null -ne $o.updates) { $chkUpdates.Checked = [bool]$o.updates }
        $script:Loading = $true
        if ($null -ne $o.game) { $chkGame.Checked = [bool]$o.game }
        if ($null -ne $o.awake) { $chkAwake.Checked = [bool]$o.awake }
        if ($null -ne $o.wake) { $chkWake.Checked = [bool]$o.wake }
        if ($null -ne $o.miniSize -and [int]$o.miniSize -ge 0 -and [int]$o.miniSize -le 2) { $cmbMiniSize.SelectedIndex = [int]$o.miniSize }
        if ($null -ne $o.miniOpacity) { $trkOpacity.Value = [Math]::Max(40, [Math]::Min(100, [int]$o.miniOpacity)) }
        if ($null -ne $o.clickThrough) { $chkClickThrough.Checked = [bool]$o.clickThrough }
        $script:Loading = $false
        $lblOpacityVal.Text = "$($trkOpacity.Value)%"
        if ($null -ne $o.statsPeriod -and [int]$o.statsPeriod -ge 0 -and [int]$o.statsPeriod -le 2) {
            $script:Loading = $true; $cmbPeriod.SelectedIndex = [int]$o.statsPeriod; $script:Loading = $false
        }
    } catch {
        $script:Loading = $false
        Write-Log 'ERROR' 'SETTINGS' 'Some settings could not be used' (Get-ErrorData $_)
    }
}

function Request-Save {
    # Saves half a second after the last change, so typing does not write the file on every key
    if ($script:Loading -or -not $saveTimer) { return }
    $saveTimer.Stop()
    $saveTimer.Start()
}

function Restore-Settings {
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    if (-not (Test-Path $script:SettingsBak)) { Show-Info (T 'noBackup'); return }
    if (-not (Ask-YesNo (T 'restoreQ'))) { return }
    Write-Log 'INFO' 'TOOLS' 'Previous settings restored from timer.json.bak'
    Use-Settings (Read-SettingsFile $script:SettingsBak)
    Save-Settings
    $tabs.SelectedTab = $tabTimer
    $lblStatus.Text = T 'restored'
}

# ============================================================
#  CMD Helper window
# ============================================================
function Show-CmdHelper {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = T 'helperTitle'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MinimizeBox = $false; $f.MaximizeBox = $false
    $f.StartPosition = 'CenterParent'
    $f.ClientSize = New-Object System.Drawing.Size((S 490), (S 380))
    $f.Icon = $script:AppIcon
    $f.Font = $form.Font

    $f.Controls.Add((New-Control System.Windows.Forms.Label 10 10 470 20 (T 'helperQ')))
    $rows = @(@('link', 'hLink'), @('file', 'hFile'), @('kill', 'hKill'), @('loop', 'hLoop'),
              @('sleep', 'hSleep'), @('power', 'hPower'), @('msg', 'hMsg'), @('lock', 'hLock'))
    $radios = @{}
    $y = 38
    foreach ($r in $rows) {
        $rb = New-Control System.Windows.Forms.RadioButton 10 $y 170 24 (T $r[1])
        $rb.Tag = $r[0]
        $rb.AutoEllipsis = $true
        $radios[$r[0]] = $rb
        $f.Controls.Add($rb)
        $y += 36
    }
    $radios['link'].Checked = $true

    $txtLink = New-Control System.Windows.Forms.TextBox 185 38 295 24 'https://'
    $txtFile = New-Control System.Windows.Forms.TextBox 185 74 200 24 ''
    $btnBrowse = New-Control System.Windows.Forms.Button 390 73 90 26 (T 'browse')
    $cmbKill = New-Control System.Windows.Forms.ComboBox 185 110 295 24 $null
    $cmbKill.DropDownStyle = 'DropDown'
    foreach ($n in (Get-Process | Where-Object { $_.MainWindowTitle } | Select-Object -ExpandProperty ProcessName -Unique | Sort-Object)) {
        [void]$cmbKill.Items.Add($n)
    }
    $cmbPower = New-Control System.Windows.Forms.ComboBox 185 218 130 24 $null
    $cmbPower.DropDownStyle = 'DropDownList'
    [void]$cmbPower.Items.AddRange(@((T 'pShut'), (T 'pRestart'), (T 'pLogout')))
    $cmbPower.SelectedIndex = 0
    $lblExtra = New-Control System.Windows.Forms.Label 320 221 80 20 (T 'extraSec')
    $nudExtra = New-Number 400 218 0 3600 60
    $nudExtra.Width = S 80
    $txtMsg = New-Control System.Windows.Forms.TextBox 185 254 295 24 (T 'defMsg')
    $f.Controls.AddRange(@($txtLink, $txtFile, $btnBrowse, $cmbKill, $cmbPower, $lblExtra, $nudExtra, $txtMsg))

    $txtLink.Add_Enter({ $radios['link'].Checked = $true }.GetNewClosure())
    $txtFile.Add_Enter({ $radios['file'].Checked = $true }.GetNewClosure())
    $cmbKill.Add_Enter({ $radios['kill'].Checked = $true }.GetNewClosure())
    $cmbPower.Add_Enter({ $radios['power'].Checked = $true }.GetNewClosure())
    $nudExtra.Add_Enter({ $radios['power'].Checked = $true }.GetNewClosure())
    $txtMsg.Add_Enter({ $radios['msg'].Checked = $true }.GetNewClosure())
    foreach ($tb in $txtLink, $txtFile, $txtMsg) { $tb.Add_MouseUp({ if ($this.SelectionLength -eq 0) { $this.SelectAll() } }) }
    $btnBrowse.Add_Click({
        $radios['file'].Checked = $true
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        if ($dlg.ShowDialog() -eq 'OK') { $txtFile.Text = $dlg.FileName }
    }.GetNewClosure())

    $chkAppend = New-Control System.Windows.Forms.CheckBox 10 300 470 24 (T 'hAppend')
    $chkAppend.Enabled = ($cmbCommand.Text.Trim() -ne '' -and $cmbCommand.Text.Trim() -ne 'LOOP')
    $f.Controls.Add($chkAppend)
    $btnOk = New-Control System.Windows.Forms.Button 260 335 120 32 (T 'useCmd')
    $btnNo = New-Control System.Windows.Forms.Button 385 335 95 32 (T 'cancel')
    $btnOk.DialogResult = 'OK'; $btnNo.DialogResult = 'Cancel'
    $f.Controls.AddRange(@($btnOk, $btnNo))
    $f.AcceptButton = $btnOk; $f.CancelButton = $btnNo
    Set-ControlTheme $f

    while ($true) {
        if ($f.ShowDialog($form) -ne 'OK') { $f.Dispose(); return }
        $key = ($radios.Values | Where-Object { $_.Checked } | Select-Object -First 1).Tag
        $cmd = $null; $err = $null
        switch ($key) {
            'link' {
                $u = $txtLink.Text.Trim().Replace('"', '')
                if ($u -eq '' -or $u -eq 'https://') { $err = T 'errLink' }
                else {
                    if ($u -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*:') { $u = 'https://' + $u }
                    $cmd = "start `"`" `"$u`""
                }
            }
            'file' {
                $p = $txtFile.Text.Trim().Replace('"', '')
                if (-not $p -or -not (Test-Path -LiteralPath $p)) { $err = T 'errFile' }
                else { $cmd = "start `"`" `"$p`"" }
            }
            'kill' {
                $n = $cmbKill.Text.Trim().Replace('"', '')
                if ($n -match '\.exe$') { $n = $n.Substring(0, $n.Length - 4) }
                if (-not $n) { $err = T 'errProc' } else { $cmd = "taskkill /F /IM `"$n.exe`"" }
            }
            'loop'  { $cmd = 'LOOP' }
            'sleep' { $cmd = 'rundll32.exe powrprof.dll,SetSuspendState 0,1,0' }
            'power' {
                $s = [int]$nudExtra.Value
                switch ($cmbPower.SelectedIndex) {
                    0 { $cmd = "shutdown /s /t $s" }
                    1 { $cmd = "shutdown /r /t $s" }
                    # shutdown /l does not accept /t, so wait first
                    2 { $cmd = "timeout /t $s /nobreak & shutdown /l" }
                }
            }
            'msg' {
                $m = $txtMsg.Text.Trim()
                if (-not $m) { $m = T 'defMsg' }
                $cmd = 'MSG: ' + $m
            }
            'lock' { $cmd = 'rundll32.exe user32.dll,LockWorkStation' }
        }
        if ($err) { Show-Info $err; continue }
        if ($chkAppend.Checked -and $chkAppend.Enabled -and $cmd -ne 'LOOP') { $cmd = $cmbCommand.Text.Trim() + ' ;; ' + $cmd }
        Write-Log 'INFO' 'TOOLS' 'Command helper filled in a command' ([ordered]@{ command = $cmd; appended = ($chkAppend.Checked -and $chkAppend.Enabled) })
        $cmbCommand.Text = $cmd
        $f.Dispose()
        return
    }
}

# ============================================================
#  Timer logic
# ============================================================
function Set-TaskbarProgress([int]$State, [double]$Done, [double]$Total) {
    if (-not $script:HasNative) { return }
    try {
        $d = [uint64][Math]::Max(0, [Math]::Round($Done))
        $t = [uint64][Math]::Max(1, [Math]::Round($Total))
        [TimerApp.Native]::Progress($form.Handle, $State, $d, $t)
    } catch { }
}

function Set-TimeText([string]$Text, $Color) {
    $lblTime.Text = $Text
    $lblTime.ForeColor = $Color
    if ($mini -and $mini.Visible) { $miniTime.Text = $Text }
}

function Update-Buttons {
    $running = $script:State -ne 'idle'
    $mode = $(if ($running) { $script:RunMode } else { Get-Mode })
    $canPause = $running -and ($mode -eq 'COUNTDOWN' -or ($mode -eq 'POMODORO') -or $mode -eq 'STOPWATCH')
    $btnPause.Enabled = $canPause
    $menuPause.Enabled = $canPause
    $miniPause.Enabled = $canPause
    $pauseText = $(if ($script:State -eq 'paused') { T 'resume' } else { T 'pause' })
    $btnPause.Text = $pauseText; $menuPause.Text = $pauseText; $miniPause.Text = $pauseText
    $btnLap.Enabled = $running -and $mode -eq 'STOPWATCH'
    $btnLap.Visible = $mode -eq 'STOPWATCH'
    $btnCancel.Enabled = $running
    $btnCancel.Text = $(if ($mode -eq 'STOPWATCH') { T 'stop' } else { T 'cancel' })
    $menuCancel.Enabled = $running
    $miniCancel.Enabled = $running
}

function Set-KeepAwake([bool]$On) {
    # The PC does not go to sleep while a timer runs (Settings > Keep the PC awake)
    if (-not $script:HasNative) { return }
    $want = $On -and $chkAwake.Checked
    if ($want -eq $script:AwakeOn) { return }
    $ok = $false
    try { $ok = [TimerApp.Native]::KeepAwake($want) } catch { }
    $script:AwakeOn = $want
    Write-Log $(if ($ok) { 'INFO' } else { 'WARN' }) 'APP' $(if ($want) { 'PC kept awake while the timer runs' } else { 'PC may sleep again' }) ([ordered]@{ ok = $ok })
}

function Update-WakeTimer {
    # Windows wakes the PC from sleep when the time is up (Settings > Wake the PC)
    if (-not $script:HasNative) { return }
    $timed = $script:State -eq 'running' -and @('COUNTDOWN', 'CLOCK', 'POMODORO') -contains $script:RunMode
    if ($timed -and $chkWake.Checked) {
        if ($script:WakeAt -eq $script:EndTime) { return }
        $code = -1
        try { $code = [TimerApp.Native]::SetWake($script:EndTime) } catch { }
        $script:WakeAt = $script:EndTime
        if ($code -eq 0) { Write-Log 'INFO' 'APP' 'Wake timer set' ([ordered]@{ at = $script:EndTime }) }
        elseif ($code -eq 50) {
            # Said once per start; after that only as a detail
            Write-Log $(if ($script:WakeWarned) { 'DEBUG' } else { 'WARN' }) 'APP' 'This PC cannot wake from sleep by a timer' ([ordered]@{ at = $script:EndTime; code = $code })
            $script:WakeWarned = $true
        }
        else { Write-Log 'WARN' 'APP' 'Wake timer could not be set' ([ordered]@{ at = $script:EndTime; code = $code }) }
    } elseif ($script:WakeAt -ne [DateTime]::MinValue) {
        try { [TimerApp.Native]::CancelWake() } catch { }
        $script:WakeAt = [DateTime]::MinValue
        Write-Log 'DEBUG' 'APP' 'Wake timer removed'
    }
}

function Reset-EndTimer {
    # The exact-end timer (see Update-Display) is not needed any more
    if ($endTimer) { $endTimer.Stop() }
    $script:EndArmed = $false
}

function Set-Running([bool]$Running) {
    foreach ($c in $grpMode, $cmbCommand, $btnHelper, $grpProfile, $chkSound, $chkBeep, $chkTray, $chkPopup) {
        $c.Enabled = -not $Running
    }
    $btnStart.Enabled = -not $Running
    Set-KeepAwake $Running
    if (-not $Running) {
        Reset-EndTimer
        Update-WakeTimer
        Update-ModePanels
        $tray.Text = 'Timer ' + $script:Version
        $form.Text = "Timer $($script:Version) by CanOnder"
        $lblTime.ForeColor = $script:Pal.Accent
        Set-TaskbarProgress 0 0 1
    }
    Update-Buttons
}

function Start-Phase([int]$Seconds, [string]$Label) {
    $script:Total    = $Seconds
    $script:PhaseStart = Get-Date
    $script:EndTime  = $script:PhaseStart.AddSeconds($Seconds)
    Write-Log 'DEBUG' 'TIMER' 'Phase started' ([ordered]@{ run = $script:RunId; mode = $script:RunMode; phase = $script:Phase; seconds = $Seconds; ends = $script:EndTime; label = $Label })
    $script:State    = 'running'
    $lblStatus.Text  = $Label
    Reset-EndTimer
    Set-Running $true
    Update-WakeTimer
    Update-Display
}

function Get-PomodoroLabel([string]$WhatKey) {
    $of = ''
    if ([int]$nudRounds.Value -gt 0) { $of = '/' + [int]$nudRounds.Value }
    return (TF 'pomoLabel' (T $WhatKey) "$($script:Round)$of" $script:Done)
}

function Get-StartSeconds {
    if ((Get-Mode) -eq 'CLOCK') {
        $target = [DateTime]::Today.AddHours($dtClock.Value.Hour).AddMinutes($dtClock.Value.Minute)
        if ($target -le (Get-Date)) { $target = $target.AddDays(1) }
        return [int][Math]::Ceiling(($target - (Get-Date)).TotalSeconds)
    }
    return Get-CountdownSeconds
}

function Get-StartData([string]$Mode) {
    # Everything about a timer that starts, for the log
    $cmd = $cmbCommand.Text.Trim()
    $parts = Split-Commands $cmd
    return [ordered]@{
        run = $script:RunId; mode = $Mode
        profile = $(if ($cmbProfile.SelectedIndex -gt 0) { [string]$cmbProfile.SelectedItem } else { '' })
        command = $cmd; parts = $parts.Count; loop = ($parts -contains 'LOOP')
        sound = $chkSound.Checked; red_last10 = $chkBeep.Checked; tray = $chkTray.Checked; popup = $chkPopup.Checked
        game_mode = $chkGame.Checked }
}

function Start-Timer {
    $mode = Get-Mode
    $script:RunId++
    $script:LoopCount = 0
    Write-Log 'DEBUG' 'TIMER' 'Start pressed' ([ordered]@{ run = $script:RunId; mode = $mode })
    switch ($mode) {
        'POMODORO' {
            Save-Settings -Backup
            $script:RunMode = $mode
            $script:Phase = 'work'; $script:Round = 1; $script:Done = 0
            $d = Get-StartData $mode
            $d.work_min = [int]$nudWork.Value; $d.break_min = [int]$nudBreak.Value; $d.long_min = [int]$nudLong.Value; $d.rounds = [int]$nudRounds.Value
            Write-TimerLog ('POMODORO start: {0}/{1}/{2} min, rounds: {3}' -f `
                $nudWork.Value, $nudBreak.Value, $nudLong.Value, $nudRounds.Value) $d
            Start-Phase ([int]$nudWork.Value * 60) (Get-PomodoroLabel 'pomoWork')
        }
        'STOPWATCH' {
            Save-Settings
            $script:RunMode = $mode
            $script:SwAccum = [TimeSpan]::Zero
            $script:SwStart = Get-Date
            $script:LapLast = [TimeSpan]::Zero
            $script:LapCount = 0
            $lstLaps.Items.Clear()
            $lstLaps.Visible = $false
            $lblLapHint.Visible = $true
            $script:State = 'running'
            $lblStatus.Text = T 'swRunning'
            Write-TimerLog 'STOPWATCH start' ([ordered]@{ started = $script:SwStart })
            Set-Running $true
            Set-TaskbarProgress 0 0 1
        }
        'PROCESS' {
            $name = $cmbProc.Text.Trim()
            if ($name -match '\.exe$') { $name = $name.Substring(0, $name.Length - 4) }
            if (-not $name) { Write-Log 'INFO' 'TIMER' 'Not started: no program name'; Show-Info (T 'procEnter'); return }
            $found = Get-WatchedProcess $name
            if ($found.Count -eq 0) { Write-Log 'INFO' 'TIMER' 'Not started: program is not running' ([ordered]@{ name = $name }); Show-Info (TF 'procNotRunning' $name); return }
            Save-Settings -Backup
            $script:RunMode = $mode
            $script:ProcName = $name
            $script:ProcSince = Get-Date
            $script:ProcCheck = Get-Date
            $script:State = 'running'
            $lblStatus.Text = TF 'procWaiting' $name
            $d = Get-StartData $mode
            $d.process = $name; $d.pids = ($found | ForEach-Object { $_.Id })
            $paths = @(); foreach ($fp in $found) { try { if ($fp.Path) { $paths += $fp.Path } } catch { } }
            $d.paths = ($paths | Select-Object -Unique)
            Write-TimerLog ('START  PROCESS {0}, command: {1}' -f $name, $cmbCommand.Text) $d
            Set-Running $true
            Set-TaskbarProgress 1 0 1
        }
        'PSTART' {
            $name = $cmbProc.Text.Trim()
            if ($name -match '\.exe$') { $name = $name.Substring(0, $name.Length - 4) }
            if (-not $name) { Write-Log 'INFO' 'TIMER' 'Not started: no program name'; Show-Info (T 'procEnter'); return }
            Save-Settings -Backup
            # Copies that already run do not count: Timer waits for a new one
            $script:ProcKnown = @{}
            foreach ($pr in (Get-WatchedProcess $name)) { $script:ProcKnown[$pr.Id] = $true }
            $script:RunMode = $mode
            $script:ProcName = $name
            $script:ProcSince = Get-Date
            $script:ProcCheck = Get-Date
            $script:State = 'running'
            $lblStatus.Text = TF 'procStartWaiting' $name
            $d = Get-StartData $mode
            $d.process = $name; $d.already_running = @($script:ProcKnown.Keys)
            Write-TimerLog ('START  PSTART {0}, command: {1}' -f $name, $cmbCommand.Text) $d
            Set-Running $true
            Set-TaskbarProgress 1 0 1
        }
        default {
            $secs = Get-StartSeconds
            if ($secs -le 0) { Write-Log 'INFO' 'TIMER' 'Not started: no time set' ([ordered]@{ mode = $mode }); Show-Info (T 'needTime'); return }
            Save-Settings -Backup
            $script:RunMode = $mode
            $script:Phase = 'normal'
            $label = T 'countdownLabel'
            $script:ClockText = $dtClock.Value.ToString('HH:mm')
            if ($mode -eq 'CLOCK') { $label = TF 'untilLabel' $script:ClockText }
            if ($cmbProfile.SelectedIndex -gt 0) { $label = [string]$cmbProfile.SelectedItem + ' - ' + $label }
            $d = Get-StartData $mode
            $d.seconds = $secs; $d.ends = (Get-Date).AddSeconds($secs)
            if ($mode -eq 'CLOCK') { $d.clock = $script:ClockText }
            Write-TimerLog ('START  {0} {1} s, command: {2}' -f $mode, $secs, $cmbCommand.Text) $d
            Start-Phase $secs $label
        }
    }
}

function Switch-Pause {
    if (-not $btnPause.Enabled) { return }
    if ($script:RunMode -eq 'STOPWATCH') {
        if ($script:State -eq 'running') {
            $script:SwAccum = $script:SwAccum + ((Get-Date) - $script:SwStart)
            $script:State = 'paused'
            Set-TimeText (Format-Span $script:SwAccum) $script:Pal.Pause
            Write-TimerLog 'PAUSE  STOPWATCH' ([ordered]@{ elapsed_s = $script:SwAccum })
        } else {
            $script:SwStart = Get-Date
            $script:State = 'running'
            Write-TimerLog 'RESUME STOPWATCH' ([ordered]@{ elapsed_s = $script:SwAccum })
        }
        Update-Buttons
        return
    }
    if ($script:State -eq 'running') {
        $script:Left  = $script:EndTime - (Get-Date)
        $script:State = 'paused'
        # Show the exact time left now, not the value of the last tick
        Set-TimeText (Format-Seconds ([int][Math]::Ceiling($script:Left.TotalSeconds))) $script:Pal.Pause
        $lblStatus.Text = (T 'paused') + ' - ' + $lblStatus.Text
        $form.Text = 'Timer (' + (T 'paused') + ')'
        Set-TaskbarProgress 8 ($script:Total - $script:Left.TotalSeconds) $script:Total
        Write-TimerLog ('PAUSE  {0}' -f $script:RunMode) ([ordered]@{ phase = $script:Phase; left_s = $script:Left; total_s = $script:Total })
        Reset-EndTimer
        Update-WakeTimer
    } elseif ($script:State -eq 'paused') {
        $script:EndTime = (Get-Date).Add($script:Left)
        $script:State = 'running'
        Write-TimerLog ('RESUME {0}' -f $script:RunMode) ([ordered]@{ phase = $script:Phase; left_s = $script:Left; ends = $script:EndTime })
        Update-WakeTimer
        $prefix = (T 'paused') + ' - '
        if ($lblStatus.Text.StartsWith($prefix)) { $lblStatus.Text = $lblStatus.Text.Substring($prefix.Length) }
        Update-Display
    }
    Update-Buttons
}

function Get-StopwatchElapsed {
    if ($script:State -eq 'running') { return $script:SwAccum + ((Get-Date) - $script:SwStart) }
    return $script:SwAccum
}

function Add-Lap {
    if ($script:RunMode -ne 'STOPWATCH' -or $script:State -eq 'idle') { return }
    $now = Get-StopwatchElapsed
    $script:LapCount++
    $split = $now - $script:LapLast
    $script:LapLast = $now
    $lstLaps.Items.Insert(0, (TF 'lapItem' $script:LapCount (Format-Span $now) (Format-Span $split)))
    Write-TimerLog ('LAP    {0}' -f $script:LapCount) ([ordered]@{ total_s = $now; lap_s = $split })
    $lblLapHint.Visible = $false
    $lstLaps.Visible = $true
}

function Stop-Timer {
    if ($script:State -eq 'idle') { return }
    if ($script:RunMode -eq 'STOPWATCH') {
        $el = Get-StopwatchElapsed
        $script:State = 'idle'
        Write-TimerLog ('SWATCH {0}' -f [int]$el.TotalSeconds) ([ordered]@{ elapsed_s = $el; laps = $script:LapCount })
        Set-TimeText (Format-Span $el) $script:Pal.Accent
        $lblStatus.Text = TF 'swStopped' (Format-Span $el)
        Set-Running $false
        return
    }
    if (-not (Ask-YesNo (T 'cancelQ'))) { Write-Log 'DEBUG' 'TIMER' 'Cancel asked, user said no' ([ordered]@{ run = $script:RunId }); return }
    $left = $(if ($script:State -eq 'paused') { $script:Left } else { $script:EndTime - (Get-Date) })
    $script:State = 'idle'
    if ($script:RunMode -eq 'POMODORO') { Write-TimerLog "POMODORO cancelled after $($script:Done) work rounds" ([ordered]@{ phase = $script:Phase; round = $script:Round }) }
    $cd = [ordered]@{ mode = $script:RunMode; reason = 'user' }
    if ($script:RunMode -eq 'PROCESS' -or $script:RunMode -eq 'PSTART') { $cd.waited_s = (Get-Date) - $script:ProcSince; $cd.process = $script:ProcName }
    else { $cd.left_s = $left; $cd.total_s = $script:Total; $cd.loops = $script:LoopCount }
    Write-TimerLog 'CANCEL' $cd
    $lblStatus.Text = T 'cancelled'
    Set-TimeText '00:00' $script:Pal.Accent
    Set-Running $false
}

function Complete-Command {
    # Common end for Countdown, At a time and When a program closes.
    # The message says what happened, for example "It is 23:30. Timer stopped."
    $cmd = $cmbCommand.Text.Trim()
    $parts = Split-Commands $cmd
    $isMsg = @($parts | Where-Object { $_ -match '^MSG:' }).Count -gt 0
    $runs = @($parts | Where-Object { $_ -notmatch '^MSG:' -and $_ -ne 'LOOP' }).Count -gt 0
    # LOOP can stand alone or with other commands (they run, then the timer starts again)
    $loop = ($parts -contains 'LOOP') -and $script:RunMode -ne 'PROCESS' -and $script:RunMode -ne 'PSTART'
    switch ($script:RunMode) {
        'PSTART'  { $text = $(if ($runs) { TF 'endPStartCmd' $script:ProcName } else { TF 'endPStartNo' $script:ProcName }) }
        'CLOCK'   { $text = $(if ($runs) { TF 'endClockCmd' $script:ClockText } else { TF 'endClockNo' $script:ClockText }) }
        'PROCESS' { $text = $(if ($runs) { TF 'endProcCmd' $script:ProcName } else { TF 'endProcNo' $script:ProcName }) }
        default   { $text = $(if ($runs) { T 'endTimeCmd' } else { T 'endTimeNo' }) }
    }
    if ($loop) { $text = T 'endLoop' }
    Write-Log 'DEBUG' 'TIMER' 'Timer end' ([ordered]@{ run = $script:RunId; mode = $script:RunMode; parts = $parts.Count; message = $isMsg; windows_commands = $runs; loop = $loop; popup = $chkPopup.Checked; text = $text })
    Play-Alarm
    if ($chkPopup.Checked -and -not $isMsg) { Show-Popup $text 'Timer' }
    elseif (-not $chkPopup.Checked) { Show-Balloon $text }
    if ($cmd) { Write-TimerLog "RUN    $cmd" ([ordered]@{ parts = $parts.Count; loop = $loop }) }
    if ($loop) {
        $label = $lblStatus.Text
        Invoke-TimerCommand $cmd
        $script:LoopCount++
        $next = Get-StartSeconds
        Write-TimerLog ('LOOP   {0} {1}' -f $script:RunMode, $next) ([ordered]@{ loop = $script:LoopCount; next_s = $next })
        Start-Phase $next $label
        return
    }
    Invoke-TimerCommand $cmd
    $lblStatus.Text = $text
    Set-Running $false
    if (-not $form.Visible -and -not ($mini -and $mini.Visible)) {
        # In game mode the mini timer shows instead, without leaving the game
        if (Test-GameMode 'timer finished, window hidden') { Show-Mini -NoActivate } else { Show-MainWindow }
    }
}

function Complete-Phase {
    $script:State = 'idle'
    $now = Get-Date
    $timing = [ordered]@{ planned_s = $script:Total; actual_s = ($now - $script:PhaseStart); late_ms = [int]($now - $script:EndTime).TotalMilliseconds }
    if ($script:RunMode -ne 'POMODORO') {
        $timing.loops = $script:LoopCount
        Write-TimerLog ('DONE   {0} {1}' -f $script:RunMode, $script:Total) $timing
        Set-TimeText '00:00' $script:Pal.Accent
        Complete-Command
        return
    }
    if ($script:Phase -eq 'work') {
        $script:Done++
        $timing.round = $script:Round; $timing.done = $script:Done
        Write-TimerLog ('POMO   WORK {0}' -f $script:Total) $timing
        $rounds = [int]$nudRounds.Value
        if ($rounds -gt 0 -and $script:Done -ge $rounds) {
            Write-TimerLog "POMODORO finished: $($script:Done) work rounds" ([ordered]@{ rounds = $rounds })
            Play-Alarm
            Show-Popup (TF 'pomoFinished' $script:Done) 'Pomodoro'
            $lblStatus.Text = TF 'pomoFinished' $script:Done
            Set-TimeText '00:00' $script:Pal.Accent
            Set-Running $false
            return
        }
        $script:Phase = 'break'
        Write-TimerLog ('PHASE  {0}' -f $(if ($script:Done % 4 -eq 0) { 'LONG BREAK' } else { 'BREAK' })) ([ordered]@{ after_work_rounds = $script:Done })
        if ($script:Done % 4 -eq 0) {
            Play-Alarm; Show-Popup (T 'pomoLongMsg') 'Pomodoro'
            Start-Phase ([int]$nudLong.Value * 60) (Get-PomodoroLabel 'pomoLong')
        } else {
            Play-Alarm; Show-Popup (T 'pomoShort') 'Pomodoro'
            Start-Phase ([int]$nudBreak.Value * 60) (Get-PomodoroLabel 'pomoBreak')
        }
    } else {
        $timing.round = $script:Round
        Write-TimerLog ('PHASE  BREAK END {0}' -f $script:Total) $timing
        $script:Phase = 'work'
        $script:Round++
        Play-Alarm; Show-Popup (T 'breakOver') 'Pomodoro'
        Start-Phase ([int]$nudWork.Value * 60) (Get-PomodoroLabel 'pomoWork')
    }
}

function Update-Display {
    if ($script:State -ne 'running') { return }

    if ($script:RunMode -eq 'STOPWATCH') {
        $text = Format-Span (Get-StopwatchElapsed)
        Set-TimeText $text $script:Pal.Accent
        $form.Text = "Timer ($text)"
        $tray.Text = "Timer $text"
        return
    }

    if ($script:RunMode -eq 'PROCESS' -or $script:RunMode -eq 'PSTART') {
        $el = (Get-Date) - $script:ProcSince
        $text = Format-Seconds ([int]$el.TotalSeconds)
        Set-TimeText $text $script:Pal.Accent
        $form.Text = "Timer ($text)"
        $t = 'Timer - ' + $lblStatus.Text
        if ($t.Length -gt 63) { $t = $t.Substring(0, 63) }
        $tray.Text = $t
        if (((Get-Date) - $script:ProcCheck).TotalSeconds -ge 1) {
            $script:ProcCheck = Get-Date
            $now = @(Get-WatchedProcess $script:ProcName)
            if ($script:RunMode -eq 'PROCESS' -and $now.Count -eq 0) {
                $script:State = 'idle'
                Write-TimerLog ('PROC   {0} {1}' -f $script:ProcName, [int]$el.TotalSeconds) ([ordered]@{ waited_s = $el; process = $script:ProcName })
                Complete-Command
            } elseif ($script:RunMode -eq 'PSTART') {
                $new = @($now | Where-Object { -not $script:ProcKnown.ContainsKey($_.Id) })
                if ($new.Count -gt 0) {
                    $script:State = 'idle'
                    $paths = @(); foreach ($fp in $new) { try { if ($fp.Path) { $paths += $fp.Path } } catch { } }
                    Write-TimerLog ('PSTART {0} {1}' -f $script:ProcName, [int]$el.TotalSeconds) ([ordered]@{ waited_s = $el; process = $script:ProcName; pids = ($new | ForEach-Object { $_.Id }); paths = $paths })
                    Complete-Command
                }
            }
        }
        return
    }

    $msLeft = ($script:EndTime - (Get-Date)).TotalMilliseconds
    $secs = [int][Math]::Ceiling($msLeft / 1000)
    # A few milliseconds early counts as the end (the clock ticks in about 15 ms steps)
    if ($secs -lt 0 -or $msLeft -le 15) { $secs = 0 }
    # The last second: a one-shot timer fires at the exact end, not up to 100 ms later
    if ($secs -gt 0 -and $msLeft -le 1100 -and -not $script:EndArmed) {
        $endTimer.Interval = [Math]::Max(1, [int]$msLeft)
        $endTimer.Start()
        $script:EndArmed = $true
    }
    $text = Format-Seconds $secs
    $color = $script:Pal.Accent
    # Last 10 seconds: red time
    if ($secs -le 10 -and $chkBeep.Checked) { $color = $script:Pal.Warn }
    Set-TimeText $text $color
    $form.Text = "Timer ($text)"
    $t = 'Timer ' + $text + ' - ' + $lblStatus.Text
    if ($t.Length -gt 63) { $t = $t.Substring(0, 63) }
    $tray.Text = $t
    Set-TaskbarProgress 2 ($script:Total - ($script:EndTime - (Get-Date)).TotalSeconds) $script:Total


    if ($secs -le 0) { Complete-Phase }
}

function Show-MainWindow {
    Write-Log 'DEBUG' 'UI' 'Main window shown' ([ordered]@{ was_visible = $form.Visible; mini_visible = ($mini -and $mini.Visible) })
    if ($mini -and $mini.Visible) { $mini.Hide() }
    $form.Show()
    $form.WindowState = 'Normal'
    $form.Activate()
}

# ============================================================
#  Mini mode
# ============================================================
function Set-MiniStyle {
    # Size, opacity, color and click-through from Settings > Mini mode
    $sizes = @(@(130, 44, 16), @(190, 62, 24), @(260, 84, 34))
    $z = $sizes[[Math]::Max(0, [Math]::Min(2, $cmbMiniSize.SelectedIndex))]
    $mini.Size = New-Object System.Drawing.Size((S $z[0]), (S $z[1]))
    $miniTime.Font = New-Object System.Drawing.Font('Consolas', $z[2], [System.Drawing.FontStyle]::Bold)
    $miniTime.ForeColor = $script:AccentMini
    $op = [double]$trkOpacity.Value / 100
    # Click-through needs a see-through (layered) window
    if ($chkClickThrough.Checked -and $op -ge 1) { $op = 0.99 }
    $mini.Opacity = $op
    # A bigger size must not push it off the screen
    if ($mini.Visible) {
        $wa = [System.Windows.Forms.Screen]::FromControl($mini).WorkingArea
        $x = [Math]::Max($wa.Left, [Math]::Min($mini.Left, $wa.Right - $mini.Width))
        $y = [Math]::Max($wa.Top, [Math]::Min($mini.Top, $wa.Bottom - $mini.Height))
        if ($x -ne $mini.Left -or $y -ne $mini.Top) {
            Write-Log 'DEBUG' 'MINI' 'Mini timer moved back onto the screen' ([ordered]@{ from = "$($mini.Left),$($mini.Top)"; to = "$x,$y" })
            $mini.Location = New-Object System.Drawing.Point($x, $y); $script:MiniPos = $mini.Location
        }
    }
    if ($script:HasNative -and $mini.IsHandleCreated) {
        try { [TimerApp.Native]::ClickThrough($mini.Handle, $chkClickThrough.Checked) } catch { }
    }
}

function Show-Mini([switch]$NoActivate) {
    Set-MiniStyle
    $miniTime.Text = $lblTime.Text
    if (-not $script:MiniPos) {
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $script:MiniPos = New-Object System.Drawing.Point(($wa.Right - $mini.Width - 20), ($wa.Bottom - $mini.Height - 20))
    }
    # Keep it on a screen
    $onScreen = $false
    foreach ($s in [System.Windows.Forms.Screen]::AllScreens) {
        if ($s.WorkingArea.Contains($script:MiniPos)) { $onScreen = $true }
    }
    if (-not $onScreen) {
        $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        $script:MiniPos = New-Object System.Drawing.Point(($wa.Right - $mini.Width - 20), ($wa.Bottom - $mini.Height - 20))
    }
    $mini.Location = $script:MiniPos
    $form.Hide()
    if ($NoActivate -and $script:HasNative) {
        # Game mode: show it without switching away from the full-screen game
        try { [TimerApp.Native]::ShowNoActivate($mini.Handle) } catch { $mini.Show() }
    } else {
        $mini.Show()
    }
    $mini.TopMost = $true
    Set-MiniStyle
    Write-Log 'INFO' 'MINI' 'Mini timer shown' ([ordered]@{
        no_activate = [bool]$NoActivate; pos = "$($mini.Left),$($mini.Top)"; size = "$($mini.Width)x$($mini.Height)"
        size_index = $cmbMiniSize.SelectedIndex; opacity = $mini.Opacity; click_through = $chkClickThrough.Checked
        moved_to_primary = (-not $onScreen) })
}

# ============================================================
#  Statistics
# ============================================================
function Get-LogEntries {
    # Timer results from timer.history.log and all log parts (old and new line format)
    $list = New-Object System.Collections.ArrayList
    $files = @()
    if (Test-Path -LiteralPath $script:HistoryFile) { $files += $script:HistoryFile }
    $files += @(Get-LogFiles)
    foreach ($f in $files) {
        try {
            foreach ($line in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) {
                $e = Get-StatEntry $line
                if ($e) { [void]$list.Add($e) }
            }
        } catch { Write-Log 'WARN' 'STATS' 'Could not read a log file' ([ordered]@{ file = $f; error = $_.Exception.Message }) }
    }
    return $list
}

function Update-Stats {
    $now = Get-Date
    switch ($cmbPeriod.SelectedIndex) {
        0 { $from = $now.Date.AddDays(-((([int]$now.DayOfWeek) + 6) % 7)) }   # Monday of this week
        1 { $from = New-Object DateTime($now.Year, $now.Month, 1) }
        default { $from = [DateTime]::MinValue }
    }
    $timers = 0; $timerSec = 0; $pomo = 0; $focus = 0; $sw = 0; $cancel = 0
    $days = @{}
    for ($i = 0; $i -lt 7; $i++) { $days[$now.Date.AddDays(-$i)] = 0 }

    $watch = [Diagnostics.Stopwatch]::StartNew()
    $entries = Get-LogEntries
    foreach ($e in $entries) {
        $sec = $e.Seconds
        $inPeriod = $e.Date -ge $from
        switch ($e.Kind) {
            'DONE'   { if ($inPeriod) { $timers++; $timerSec += $sec } }
            'PROC'   { if ($inPeriod) { $timers++; $timerSec += $sec } }
            'PSTART' { if ($inPeriod) { $timers++; $timerSec += $sec } }
            'POMO'   { if ($inPeriod) { $pomo++; $focus += $sec } }
            'SWATCH' { if ($inPeriod) { $sw += $sec } }
            'CANCEL' { if ($inPeriod) { $cancel++ } }
            default  { $sec = 0 }
        }
        if ($e.Kind -match '^(DONE|PROC|PSTART|POMO|SWATCH)$' -and $days.ContainsKey($e.Date.Date)) {
            $days[$e.Date.Date] += $sec
        }
    }

    Write-Log 'DEBUG' 'STATS' 'Statistics updated' ([ordered]@{
        period = $cmbPeriod.SelectedIndex; from = $from; entries = $entries.Count; timers = $timers; timer_s = $timerSec
        pomodoros = $pomo; focus_s = $focus; stopwatch_s = $sw; cancelled = $cancel; ms = $watch.ElapsedMilliseconds })
    $valTimers.Text = [string]$timers
    $valTimerTime.Text = Format-Duration $timerSec
    $valPomo.Text = [string]$pomo
    $valFocus.Text = Format-Duration $focus
    $valSw.Text = Format-Duration $sw
    $valCancel.Text = [string]$cancel
    $lblSTimers.Text = T 'sTimers'; $lblSTimerTime.Text = T 'sTimerTime'; $lblSPomo.Text = T 'sPomo'
    $lblSFocus.Text = T 'sFocus'; $lblSSw.Text = T 'sSw'; $lblSCancel.Text = T 'sCancel'

    $culture = [System.Globalization.CultureInfo]::GetCultureInfo($script:LangCulture[$script:LangCode])
    $data = @()
    for ($i = 6; $i -ge 0; $i--) {
        $d = $now.Date.AddDays(-$i)
        $data += [pscustomobject]@{
            Label = $culture.DateTimeFormat.GetAbbreviatedDayName($d.DayOfWeek)
            Value = [int][Math]::Round($days[$d] / 60)
        }
    }
    $script:ChartData = $data
    $pnlChart.Invalidate()
}

# ============================================================
#  Tools
# ============================================================
function Stop-ScheduledShutdown {
    $p = Start-Process shutdown.exe -ArgumentList '/a' -WindowStyle Hidden -Wait -PassThru
    Write-Log 'INFO' 'TOOLS' 'shutdown /a run' ([ordered]@{ exit_code = $p.ExitCode; cancelled = ($p.ExitCode -eq 0) })
    if ($p.ExitCode -eq 0) {
        Write-Log 'INFO' 'TOOLS' 'SHUTDOWN cancelled'
        Show-Info (T 'shutCancelled')
    } else {
        Show-Info (T 'noShutdown')
    }
}

function Import-RecentLog {
    # The Log tab shows the last lines of the log file, then every new line
    $script:LogRecent.Clear()
    if (-not (Test-Path -LiteralPath $script:LogFile)) { return }
    try {
        $all = [IO.File]::ReadAllLines($script:LogFile, [Text.Encoding]::UTF8)
        $from = [Math]::Max(0, $all.Count - 2000)
        for ($i = $from; $i -lt $all.Count; $i++) { $script:LogRecent.Add($all[$i]) }
    } catch { }
}

function Test-LogFilter([string]$Line, [int]$Filter) {
    # 0 all, 1 no DEBUG, 2 timers only, 3 warnings and errors
    if ($Filter -le 0) { return $true }
    $new = $Line.Length -gt 40 -and $Line[5] -eq '-'
    if (-not $new) { return ($Filter -ne 3) }          # old lines are timer lines
    $level = $Line.Substring(26, 5).Trim()
    switch ($Filter) {
        1 { return ($level -ne 'DEBUG') }
        2 { return ($Line.Length -gt 44 -and $Line.Substring(38, 8).Trim() -eq 'TIMER') }
        3 { return ($level -eq 'WARN' -or $level -eq 'ERROR') }
    }
    return $true
}

function Update-LogView {
    $script:LogDirty = $false
    $script:LogViewAt = Get-Date
    $filter = [Math]::Max(0, $cmbLogFilter.SelectedIndex)
    $out = New-Object System.Collections.Generic.List[string]
    for ($i = $script:LogRecent.Count - 1; $i -ge 0 -and $out.Count -lt 1500; $i--) {
        $l = $script:LogRecent[$i]
        if (Test-LogFilter $l $filter) { $out.Add($l) }
    }
    $txtLog.Text = ($out -join "`r`n")
    if (Test-Path -LiteralPath $script:LogFile) {
        $lblLogInfo.Text = TF 'logInfo' (Get-Item -LiteralPath $script:LogFile).Length
    } else {
        $lblLogInfo.Text = T 'logEmpty'
    }
}

function Clear-TimerLog {
    $files = @(Get-LogFiles)
    if (Test-Path -LiteralPath $script:HistoryFile) { $files += $script:HistoryFile }
    if ($files.Count -eq 0) { return }
    if (-not (Ask-YesNo (T 'clearLogQ') 'Warning')) { return }
    foreach ($f in $files) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    $script:LogRecent.Clear()
    Write-Log 'INFO' 'LOG' 'Log cleared by the user' ([ordered]@{ files = $files.Count })
    Update-LogView
}

function Remove-Timer {
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    if (-not (Ask-YesNo (TF 'deleteQ' $script:Root) 'Warning')) { return }
    Write-Log 'INFO' 'TOOLS' 'Deleting Timer and its files' ([ordered]@{ folder = $script:Root; installed = (Test-Installed) })
    $files = @(
        'Timer.exe', 'Timer.ps1', 'Timer.bat', 'TimerGUI.ps1', 'TimerGUI.bat',
        'timer.json', 'timer.json.bak', 'profiles.json', 'timer.log',
        'timer.log.1', 'timer.log.2', 'timer.log.3', 'timer.history.log',
        'timermenu.bat', 'configuration.bat', 'cmdhelper.bat', 'engine.bat',
        'profiles.bat', 'pomodoro.bat', 'info.bat', 'credits.bat', 'clear_credits.bat',
        'updateinf.bat', 'deletimer.bat', 'config.bat', 'config.backup', 'cmdhelperconfig.bat',
        'tts.vbs', 'notify.vbs', 'msgbox.vbs', 'rtp', 'timer.ico', 'temizle.bat')
    $tray.Visible = $false
    foreach ($f in $files) {
        Remove-Item -LiteralPath (Join-Path $script:Root $f) -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath (Join-Path $script:Root 'profiles') -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Timer.lnk') -Force -ErrorAction SilentlyContinue
    if (Test-Installed) { Remove-InstallInfo }
    # Timer.exe is in use while it runs, so delete it right after it closes
    if ($env:TIMER_EXE -and (Test-Path -LiteralPath $env:TIMER_EXE)) {
        Start-Process cmd.exe -ArgumentList "/c timeout /t 2 /nobreak >nul & del `"$($env:TIMER_EXE)`"" -WindowStyle Hidden
    }
    [void][System.Windows.Forms.MessageBox]::Show((T 'deleted'), 'Timer')
    $script:Deleted = $true
    $script:ExitReason = 'Timer deleted'
    $form.Close()
}

function Start-Background([scriptblock]$Work, [object[]]$Arguments, [scriptblock]$OnDone) {
    # Runs $Work in a second PowerShell runspace, so the window never freezes.
    # $OnDone runs on the window thread with ($result, $errorText).
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($Work.ToString())
    foreach ($a in $Arguments) { [void]$ps.AddArgument($a) }
    $job = @{ PS = $ps; Handle = $ps.BeginInvoke(); OnDone = $OnDone; Started = Get-Date }
    $t = New-Object System.Windows.Forms.Timer
    $t.Interval = 200
    $t.Tag = $job
    $t.Add_Tick({
        param($sender, $e)
        $j = $sender.Tag
        if (-not $j.Handle.IsCompleted) { return }
        $sender.Stop()
        $sender.Dispose()
        $result = $null; $err = $null
        try {
            $out = $j.PS.EndInvoke($j.Handle)
            if ($j.PS.Streams.Error.Count -gt 0) { $err = [string]$j.PS.Streams.Error[0] }
            elseif ($out.Count -gt 0) { $result = $out[$out.Count - 1] }
        } catch { $err = $_.Exception.Message }
        $j.PS.Dispose()
        $script:BackgroundMs = [int]((Get-Date) - $j.Started).TotalMilliseconds
        & $j.OnDone $result $err
    })
    $t.Start()
}

# Runs in the background runspace: downloads text or a file with a short timeout
$script:WebWork = {
    param([string]$Url, [string]$OutFile, [int]$TimeoutMs)
    $ErrorActionPreference = 'Stop'
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch { }
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.UserAgent = 'Timer-by-CNDER'
    $req.Timeout = $TimeoutMs
    $req.ReadWriteTimeout = $TimeoutMs
    $resp = $req.GetResponse()
    try {
        $stream = $resp.GetResponseStream()
        $ms = New-Object IO.MemoryStream
        $stream.CopyTo($ms)
        $bytes = $ms.ToArray()
    } finally { $resp.Close() }
    if ($OutFile) { [IO.File]::WriteAllBytes($OutFile, $bytes); return $OutFile }
    return [Text.Encoding]::UTF8.GetString($bytes)
}

function Get-FileSha256([string]$Path) {
    # Get-FileHash needs PowerShell 4, this works on 3 too
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($Path)
    try { $hash = $sha.ComputeHash($fs) } finally { $fs.Close(); $sha.Dispose() }
    return (($hash | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Test-Update([switch]$Manual) {
    # Asks GitHub for the newest release in the background and offers to install it
    if ($script:UpdateBusy) { Write-Log 'DEBUG' 'UPDATE' 'Check skipped: one is already running'; return }
    $script:UpdateBusy = $true
    $script:UpdateManual = [bool]$Manual
    if ($Manual) { $btnUpdate.Enabled = $false }
    $url = "https://api.github.com/repos/$($script:Repo)/releases/latest"
    Write-Log 'INFO' 'UPDATE' 'Checking for updates' ([ordered]@{ manual = [bool]$Manual; url = $url; current = $script:Version; timeout_ms = 8000 })
    Start-Background $script:WebWork @($url, $null, 8000) {
        param($json, $err)
        $script:UpdateBusy = $false
        $btnUpdate.Enabled = $true
        $manual = $script:UpdateManual
        if ($err -or -not $json) {
            Write-Log 'WARN' 'UPDATE' 'Update check failed' ([ordered]@{ error = $err; ms = $script:BackgroundMs })
            if ($manual) { Show-Info (TF 'updFailed' $err) }
            return
        }
        try { $rel = $json | ConvertFrom-Json } catch {
            Write-Log 'WARN' 'UPDATE' 'GitHub answer could not be read' ([ordered]@{ error = $_.Exception.Message; bytes = $json.Length })
            if ($manual) { Show-Info (TF 'updFailed' $_.Exception.Message) }; return
        }
        $tag = ([string]$rel.tag_name).TrimStart('v', 'V')
        $newVer = $null
        $assets = @($rel.assets | ForEach-Object { '{0}({1})' -f $_.name, $_.size })
        Write-Log 'INFO' 'UPDATE' 'Newest release found' ([ordered]@{ tag = [string]$rel.tag_name; published = [string]$rel.published_at; assets = $assets; ms = $script:BackgroundMs })
        if (-not [Version]::TryParse($tag, [ref]$newVer)) { Write-Log 'WARN' 'UPDATE' 'Release tag is not a version' ([ordered]@{ tag = $tag }); return }
        $same = $false
        if ($newVer -eq [Version]$script:Version) {
            # Same version number, but the file on GitHub may be newer (a fixed build of this version)
            $same = Test-NewBuild $rel
        }
        if ($newVer -lt [Version]$script:Version -or ($newVer -eq [Version]$script:Version -and -not $same)) {
            Write-Log 'INFO' 'UPDATE' 'Timer is up to date' ([ordered]@{ current = $script:Version; newest = $tag })
            if ($manual) { Show-Info (TF 'updLatest' $script:Version) }
            return
        }
        if ($script:State -ne 'idle') {
            Write-Log 'INFO' 'UPDATE' 'Update found, but a timer is running' ([ordered]@{ newest = $tag; state = $script:State })
            if ($manual) { Show-Info (T 'stopFirst') }
            return
        }
        # Show the "What's new" part of the release notes
        $notes = ([string]$rel.body) -replace "`r", ''
        $i = $notes.IndexOf('## What')
        if ($i -ge 0) { $notes = $notes.Substring($i) }
        $notes = ($notes -replace '(?m)^#+\s*', '') -replace '\*\*', ''
        if ($notes.Length -gt 700) { $notes = $notes.Substring(0, 700) + '...' }
        $yes = Ask-YesNo (TF 'updAvailable' $tag $script:Version $notes.Trim())
        Write-Log 'INFO' 'UPDATE' 'Update offered' ([ordered]@{ newest = $tag; same_version_new_build = $same; accepted = $yes })
        if (-not $yes) { return }
        Install-Update $rel $tag
    }
}

function Test-NewBuild($Rel) {
    # True when the release file for this version is not the same as the file running now
    $isExe = [bool]$env:TIMER_EXE
    $want = $(if ($isExe) { 'Timer.exe' } else { 'Timer.ps1' })
    $mine = $(if ($isExe) { $env:TIMER_EXE } else { $PSCommandPath })
    foreach ($a in @($Rel.assets)) {
        if ($a.name -ne $want -or [string]$a.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { continue }
        $remote = $Matches[1].ToLower()
        try {
            $local = Get-FileSha256 $mine
            Write-Log 'DEBUG' 'UPDATE' 'Same version: comparing files' ([ordered]@{ file = $mine; local_sha256 = $local; release_sha256 = $remote })
            return ($local -ne $remote)
        } catch { Write-Log 'WARN' 'UPDATE' 'Own file could not be read' (Get-ErrorData $_); return $false }
    }
    return $false
}

function Install-Update($Rel, [string]$Tag) {
    $isExe = [bool]$env:TIMER_EXE
    $want = $(if ($isExe) { 'Timer.exe' } else { 'Timer.ps1' })
    $asset = $null
    foreach ($a in @($Rel.assets)) { if ($a.name -eq $want) { $asset = $a } }
    # The file must be on the release, with GitHub's SHA-256 digest to check it
    if (-not $asset -or [string]$asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') {
        Write-Log 'ERROR' 'UPDATE' 'Release has no usable file' ([ordered]@{ wanted = $want; found = [bool]$asset; digest = $(if ($asset) { [string]$asset.digest } else { '' }) })
        Show-Info (T 'updNoFile'); return
    }
    $expected = $Matches[1].ToLower()
    $target = $(if ($isExe) { $env:TIMER_EXE } else { Join-Path $script:Root 'Timer.ps1' })
    $new = $target + '.new'

    $script:UpdateInfo = @{ IsExe = $isExe; Target = $target; New = $new; Expected = $expected; Tag = $Tag }
    Write-Log 'INFO' 'UPDATE' 'Downloading' ([ordered]@{ tag = $Tag; file = $want; bytes = $asset.size; url = [string]$asset.browser_download_url; to = $new; sha256 = $expected; timeout_ms = 30000 })
    $lblStatus.Text = TF 'updDownloading' $Tag
    $form.Cursor = 'WaitCursor'
    $btnUpdate.Enabled = $false
    Start-Background $script:WebWork @([string]$asset.browser_download_url, $new, 30000) {
        param($file, $err)
        $form.Cursor = 'Default'
        $btnUpdate.Enabled = $true
        $u = $script:UpdateInfo
        try {
            if ($err) { throw $err }
            # A broken or half-downloaded file is never used
            $actual = Get-FileSha256 $u.New
            Write-Log 'INFO' 'UPDATE' 'Download finished' ([ordered]@{ bytes = (Get-Item -LiteralPath $u.New).Length; ms = $script:BackgroundMs; sha256 = $actual; matches = ($actual -eq $u.Expected) })
            if ($actual -ne $u.Expected) { throw (T 'updBadHash') }
            if ($u.IsExe) {
                # Timer.exe is in use, so a small script swaps the file after Timer closes, then starts it
                $cmdFile = Join-Path $env:TEMP 'timer_update.cmd'
                $lines = @(
                    '@echo off',
                    'set n=0',
                    ':wait',
                    'timeout /t 1 /nobreak >nul',
                    'set /a n+=1',
                    ('move /y "{0}" "{1}" >nul 2>&1 && goto done' -f $u.New, $u.Target),
                    'if %n% lss 30 goto wait',
                    'exit /b',
                    ':done',
                    ('start "" "{0}"' -f $u.Target),
                    'del "%~f0"')
                [IO.File]::WriteAllLines($cmdFile, [string[]]$lines, $script:Oem)
                Start-Process cmd.exe -ArgumentList "/c `"$cmdFile`"" -WindowStyle Hidden
                Write-Log 'INFO' 'UPDATE' 'Swap script started; Timer.exe is replaced after Timer closes' ([ordered]@{ script = $cmdFile; target = $u.Target })
            } else {
                Move-Item -LiteralPath $u.New -Destination $u.Target -Force
                Write-Log 'INFO' 'UPDATE' 'Timer.ps1 replaced' ([ordered]@{ target = $u.Target })
                $bat = Join-Path $script:Root 'Timer.bat'
                if (Test-Path $bat) { Start-Process -FilePath $bat -WorkingDirectory $script:Root -WindowStyle Hidden }
                else { Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$($u.Target)`"" }
            }
        } catch {
            Write-Log 'ERROR' 'UPDATE' 'Update failed' (Get-ErrorData $_)
            Remove-Item -LiteralPath $u.New -Force -ErrorAction SilentlyContinue
            $lblStatus.Text = T 'ready'
            Show-Info (TF 'updFailed' $_.Exception.Message)
            return
        }
        Write-Log 'INFO' 'UPDATE' "UPDATE to $($u.Tag)" ([ordered]@{ from = $script:Version; to = $u.Tag; exe = $u.IsExe })
        Save-Settings
        $script:ExitReason = "update to $($u.Tag)"
        $script:Deleted = $true   # close without questions
        $form.Close()
    }
}

# ============================================================
#  Setup (TimerSetup.exe), install from Settings, uninstall from Windows apps
# ============================================================
$script:InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\Timer'
$script:UninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\CanOnderTimer'

function Test-Installed {
    if (-not $env:TIMER_EXE) { return $false }
    $here = (Split-Path -Parent $env:TIMER_EXE).TrimEnd('\')
    return ($here -ieq $script:InstallDir.TrimEnd('\'))
}

function New-Shortcut([string]$Path, [string]$Target) {
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut($Path)
    $lnk.TargetPath = $Target
    $lnk.WorkingDirectory = Split-Path -Parent $Target
    $lnk.IconLocation = "$Target,0"
    $lnk.Description = 'Timer by CanOnder'
    $lnk.Save()
}

function Set-UninstallInfo([string]$Exe) {
    # Shows Timer in Windows "Apps", where it can be uninstalled (no admin rights needed)
    if (-not (Test-Path $script:UninstallKey)) { [void](New-Item -Path $script:UninstallKey -Force) }
    $size = 0
    try { $size = [int]((Get-Item -LiteralPath $Exe).Length / 1024) } catch { }
    $values = [ordered]@{
        DisplayName = 'Timer by CanOnder'; DisplayVersion = $script:Version; Publisher = 'Can Onder'
        DisplayIcon = "$Exe,0"; InstallLocation = (Split-Path -Parent $Exe)
        UninstallString = "`"$Exe`" /uninstall"; URLInfoAbout = "https://github.com/$($script:Repo)"
    }
    foreach ($k in $values.Keys) { [void](New-ItemProperty -Path $script:UninstallKey -Name $k -Value $values[$k] -PropertyType String -Force) }
    foreach ($k in 'NoModify', 'NoRepair') { [void](New-ItemProperty -Path $script:UninstallKey -Name $k -Value 1 -PropertyType DWord -Force) }
    [void](New-ItemProperty -Path $script:UninstallKey -Name 'EstimatedSize' -Value $size -PropertyType DWord -Force)
}

function Install-Timer([bool]$Desktop) {
    # Copies Timer.exe to the user's programs folder and adds shortcuts. Returns the new exe path.
    $dir = $script:InstallDir
    if (-not (Test-Path $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
    $dst = Join-Path $dir 'Timer.exe'
    Write-Log 'INFO' 'INSTALL' 'Installing' ([ordered]@{ from = $env:TIMER_EXE; to = $dst; desktop_shortcut = $Desktop })
    if ($env:TIMER_EXE -ine $dst -and (Get-OtherTimers $dst)) {
        Write-Log 'WARN' 'INSTALL' 'Installed Timer is open, install stopped' ([ordered]@{ pids = ((Get-OtherTimers $dst) | ForEach-Object { $_.Id }) })
        throw (T 'closeTimerFirst')
    }
    if ($env:TIMER_EXE -ine $dst) { Copy-Item -LiteralPath $env:TIMER_EXE -Destination $dst -Force; Write-Log 'DEBUG' 'INSTALL' 'Timer.exe copied' }
    # Bring settings, profiles and log along, if the new folder has none yet
    foreach ($f in 'timer.json', 'profiles.json', 'timer.log', 'timer.log.1', 'timer.log.2', 'timer.log.3', 'timer.history.log') {
        $from = Join-Path $script:Root $f
        $to = Join-Path $dir $f
        if ((Test-Path $from) -and -not (Test-Path $to) -and ($from -ine $to)) {
            Copy-Item -LiteralPath $from -Destination $to
            Write-Log 'DEBUG' 'INSTALL' 'Data file copied' ([ordered]@{ file = $f })
        }
    }
    $startLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Timer.lnk'
    New-Shortcut $startLnk $dst
    if ($Desktop) { New-Shortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Timer.lnk') $dst }
    Set-UninstallInfo $dst
    Write-Log 'INFO' 'INSTALL' 'Installed' ([ordered]@{ exe = $dst; start_menu = $startLnk; desktop_shortcut = $Desktop; uninstall_key = $script:UninstallKey })
    return $dst
}

function Get-OtherTimers([string]$Exe) {
    # Other running Timer windows started from this exe (not this one)
    return @(Get-Process -Name 'Timer' -ErrorAction SilentlyContinue |
        Where-Object { $_.Id -ne $PID -and $_.Path -and ($_.Path -ieq $Exe) })
}

function Remove-InstallInfo {
    foreach ($p in @((Join-Path ([Environment]::GetFolderPath('Programs')) 'Timer.lnk'),
                     (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Timer.lnk'))) {
        Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Path $script:UninstallKey -Recurse -Force -ErrorAction SilentlyContinue
}

function Show-Setup {
    # TimerSetup.exe: a small window that installs Timer for this user
    $f = New-Object System.Windows.Forms.Form
    $f.Text = T 'setupTitle'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MinimizeBox = $false; $f.MaximizeBox = $false
    $f.StartPosition = 'CenterScreen'
    $f.ClientSize = New-Object System.Drawing.Size((S 440), (S 190))
    $f.Icon = $script:AppIcon
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $l = New-Control System.Windows.Forms.Label 15 15 410 70 (TF 'setupText' $script:Version $script:InstallDir)
    $c = New-Control System.Windows.Forms.CheckBox 15 95 410 24 (T 'setupDesktop')
    $c.Checked = $true
    $ok = New-Control System.Windows.Forms.Button 215 140 110 34 (T 'setupInstall')
    $no = New-Control System.Windows.Forms.Button 330 140 95 34 (T 'cancel')
    $ok.DialogResult = 'OK'; $no.DialogResult = 'Cancel'
    $f.Controls.AddRange(@($l, $c, $ok, $no))
    $f.AcceptButton = $ok; $f.CancelButton = $no
    Set-ControlTheme $f
    Write-Log 'INFO' 'INSTALL' 'Setup window opened'
    if ($f.ShowDialog() -ne 'OK') { Write-Log 'INFO' 'INSTALL' 'Setup cancelled by the user'; return }
    try {
        $exe = Install-Timer $c.Checked
        Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe)
        [void][System.Windows.Forms.MessageBox]::Show((T 'setupDone'), (T 'setupTitle'))
    } catch {
        Write-Log 'ERROR' 'INSTALL' 'Setup failed' (Get-ErrorData $_)
        [void][System.Windows.Forms.MessageBox]::Show((TF 'setupFailed' $_.Exception.Message), (T 'setupTitle'))
    }
}

function Invoke-Uninstall {
    # Started by Windows "Apps" > Uninstall (Timer.exe /uninstall)
    Write-Log 'INFO' 'INSTALL' 'Uninstall started' ([ordered]@{ exe = $env:TIMER_EXE })
    if (Get-OtherTimers $env:TIMER_EXE) { Write-Log 'WARN' 'INSTALL' 'Uninstall stopped: Timer is open'; Show-Info (T 'closeTimerFirst'); return }
    if (-not (Ask-YesNo (T 'uninstallQ') 'Warning')) { Write-Log 'INFO' 'INSTALL' 'Uninstall cancelled by the user'; return }
    Write-Log 'INFO' 'INSTALL' 'Uninstalled (shortcuts and Windows apps entry removed, folder removed after closing)'
    Remove-InstallInfo
    $dir = Split-Path -Parent $env:TIMER_EXE
    if ($dir.TrimEnd('\') -ieq $script:InstallDir.TrimEnd('\')) {
        # Only our own folder is removed, after this program has closed
        Start-Process cmd.exe -ArgumentList "/c timeout /t 2 /nobreak >nul & rd /s /q `"$dir`"" -WindowStyle Hidden
    }
    [void][System.Windows.Forms.MessageBox]::Show((T 'uninstalled'), 'Timer')
}

function Install-FromSettings {
    if (-not $env:TIMER_EXE -or (Test-Installed)) { return }
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    if (-not (Ask-YesNo (TF 'setupText' $script:Version $script:InstallDir))) { return }
    try {
        Save-Settings
        $exe = Install-Timer $true
        Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe)
        $script:ExitReason = 'installed, continuing in the installed copy'
        $script:Deleted = $true   # close this copy without questions; the installed one is open now
        $form.Close()
    } catch {
        Write-Log 'ERROR' 'INSTALL' 'Install from Settings failed' (Get-ErrorData $_)
        Show-Info (TF 'setupFailed' $_.Exception.Message)
    }
}

function Update-InstallRow {
    if (-not $env:TIMER_EXE) {
        $btnInstall.Enabled = $false
        $btnInstall.Text = T 'install'
        $script:ToolHelp[4].Text = T 'installExeOnly'
    } elseif (Test-Installed) {
        $btnInstall.Enabled = $false
        $btnInstall.Text = T 'installed'
        $script:ToolHelp[4].Text = TF 'installedHelp' $script:InstallDir
    } else {
        $btnInstall.Enabled = $true
        $btnInstall.Text = T 'install'
        $script:ToolHelp[4].Text = T 'installHelp'
    }
}

function Remove-OldFiles {
    # Files of the old batch version. Their data is imported first.
    $old = @('timermenu.bat', 'configuration.bat', 'cmdhelper.bat', 'engine.bat', 'profiles.bat',
        'pomodoro.bat', 'info.bat', 'credits.bat', 'clear_credits.bat', 'updateinf.bat',
        'deletimer.bat', 'config.bat', 'config.backup', 'cmdhelperconfig.bat',
        'tts.vbs', 'notify.vbs', 'msgbox.vbs', 'rtp', 'TimerGUI.bat', 'TimerGUI.ps1')
    $found = @($old | Where-Object { Test-Path -LiteralPath (Join-Path $script:Root $_) })
    $hasDir = Test-Path -LiteralPath (Join-Path $script:Root 'profiles')
    if ($found.Count -eq 0 -and -not $hasDir) { return }
    $list = ($found | ForEach-Object { '  ' + $_ }) -join "`n"
    if ($hasDir) { $list += "`n  profiles\" }
    if (-not (Ask-YesNo (TF 'oldFilesQ' $list))) { Write-Log 'INFO' 'APP' 'Old batch files kept (user said no)' ([ordered]@{ files = $found }); return }
    foreach ($f in $found) {
        Remove-Item -LiteralPath (Join-Path $script:Root $f) -Force -ErrorAction SilentlyContinue
    }
    if ($hasDir -and (Test-Path $script:ProfileFile)) {
        Remove-Item -LiteralPath (Join-Path $script:Root 'profiles') -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Log 'INFO' 'APP' 'Old batch files deleted' ([ordered]@{ files = $found; profiles_folder = $hasDir })
}

# ============================================================
#  Window
# ============================================================
$iconPath = Join-Path $script:Root 'timer.ico'
$script:AppIcon = [System.Drawing.SystemIcons]::Information
if (Test-Path $iconPath) { try { $script:AppIcon = New-Object System.Drawing.Icon($iconPath) } catch { } }
elseif ($env:TIMER_EXE -and (Test-Path $env:TIMER_EXE)) {
    try { $script:AppIcon = [System.Drawing.Icon]::ExtractAssociatedIcon($env:TIMER_EXE) } catch { }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Timer $($script:Version) by CanOnder"
$form.ClientSize = New-Object System.Drawing.Size((S 490), (S 668))
$form.AutoScaleMode = 'None'   # sizes are scaled by S
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.Icon = $script:AppIcon
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock = 'Fill'
$tabTimer = New-Object System.Windows.Forms.TabPage
$tabStats = New-Object System.Windows.Forms.TabPage
$tabLog   = New-Object System.Windows.Forms.TabPage
$tabTools = New-Object System.Windows.Forms.TabPage
$tabAbout = New-Object System.Windows.Forms.TabPage
$tabs.TabPages.AddRange(@($tabTimer, $tabStats, $tabLog, $tabTools, $tabAbout))
$form.Controls.Add($tabs)

# ---------- Timer tab ----------
$lblTime = New-Control System.Windows.Forms.Label 10 4 455 66 '00:00'
$lblTime.Font = New-Object System.Drawing.Font('Consolas', 40, [System.Drawing.FontStyle]::Bold)
$lblTime.TextAlign = 'MiddleCenter'
$btnMini = New-Control System.Windows.Forms.Button 405 6 60 24 'Mini'

$lblStatus = New-Control System.Windows.Forms.Label 10 72 455 20 ''
$lblStatus.TextAlign = 'MiddleCenter'
$lblStatus.AutoEllipsis = $true

$grpMode = New-Control System.Windows.Forms.GroupBox 10 94 455 154 ''
$lblMode = New-Control System.Windows.Forms.Label 12 20 70 22 ''
$lblMode.TextAlign = 'MiddleLeft'
$cmbMode = New-Control System.Windows.Forms.ComboBox 85 19 250 24 $null
$cmbMode.DropDownStyle = 'DropDownList'

$pnlCountdown = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$nudH = New-Number 5 8 0 240 0
$nudM = New-Number 125 8 0 59 5
$nudS = New-Number 245 8 0 59 0
$lblH = New-Control System.Windows.Forms.Label 62 11 60 20 ''
$lblM = New-Control System.Windows.Forms.Label 182 11 60 20 ''
$lblS = New-Control System.Windows.Forms.Label 302 11 70 20 ''
$pnlCountdown.Controls.AddRange(@($nudH, $lblH, $nudM, $lblM, $nudS, $lblS))

$pnlClock = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$dtClock = New-Control System.Windows.Forms.DateTimePicker 5 8 90 24 $null
$dtClock.Format = 'Custom'; $dtClock.CustomFormat = 'HH:mm'; $dtClock.ShowUpDown = $true
$dtClock.Value = (Get-Date).AddHours(1)
$lblClockHint = New-Control System.Windows.Forms.Label 105 11 330 40 ''
$pnlClock.Controls.AddRange(@($dtClock, $lblClockHint))

$pnlPomo = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$nudWork   = New-Number 5 38 1 999 25
$nudBreak  = New-Number 115 38 1 999 5
$nudLong   = New-Number 225 38 1 999 15
$nudRounds = New-Number 335 38 0 999 4
# Two lines high, so long translations wrap instead of being cut
$lblWork   = New-Control System.Windows.Forms.Label 5 2 108 34 ''
$lblBreak  = New-Control System.Windows.Forms.Label 115 2 108 34 ''
$lblLong   = New-Control System.Windows.Forms.Label 225 2 108 34 ''
$lblRounds = New-Control System.Windows.Forms.Label 335 2 105 34 ''
$pnlPomo.Controls.AddRange(@($lblWork, $nudWork, $lblBreak, $nudBreak, $lblLong, $nudLong, $lblRounds, $nudRounds))

$pnlStopwatch = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$lstLaps = New-Control System.Windows.Forms.ListBox 5 2 430 92 $null
$lstLaps.Font = New-Object System.Drawing.Font('Consolas', 9.5)
$lstLaps.IntegralHeight = $false
$lstLaps.Visible = $false
# Shown instead of the empty lap list until the first lap
$lblLapHint = New-Control System.Windows.Forms.Label 5 8 430 40 ''
$pnlStopwatch.Controls.AddRange(@($lstLaps, $lblLapHint))

$pnlProcess = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$lblProc = New-Control System.Windows.Forms.Label 5 11 80 20 ''
$cmbProc = New-Control System.Windows.Forms.ComboBox 88 8 240 24 $null
$cmbProc.DropDownStyle = 'DropDown'
$btnProcRefresh = New-Control System.Windows.Forms.Button 335 7 100 26 ''
$lblProcHint = New-Control System.Windows.Forms.Label 5 42 430 40 ''
$pnlProcess.Controls.AddRange(@($lblProc, $cmbProc, $btnProcRefresh, $lblProcHint))

$grpMode.Controls.AddRange(@($lblMode, $cmbMode, $pnlCountdown, $pnlClock, $pnlPomo, $pnlStopwatch, $pnlProcess))

$lblCommand = New-Control System.Windows.Forms.Label 10 254 455 20 ''
$lblCommand.AutoEllipsis = $true
$cmbCommand = New-Control System.Windows.Forms.ComboBox 10 276 335 24 $null
$cmbCommand.DropDownStyle = 'DropDown'
[void]$cmbCommand.Items.AddRange(@(
    'LOOP',
    'MSG: Time is out.',
    'shutdown /s /t 60',
    'shutdown /r /t 60',
    'rundll32.exe powrprof.dll,SetSuspendState 0,1,0',
    'rundll32.exe user32.dll,LockWorkStation',
    'start "" "https://www.youtube.com"'))
$btnHelper = New-Control System.Windows.Forms.Button 350 275 115 26 ''
$tips = New-Object System.Windows.Forms.ToolTip
$tips.AutoPopDelay = 15000

$chkSound = New-Control System.Windows.Forms.CheckBox 10 310 228 22 ''
$chkBeep  = New-Control System.Windows.Forms.CheckBox 240 310 228 22 ''
$chkTray  = New-Control System.Windows.Forms.CheckBox 10 334 228 22 ''
$chkPopup = New-Control System.Windows.Forms.CheckBox 240 334 228 22 ''
foreach ($c in $chkSound, $chkBeep, $chkTray, $chkPopup) { $c.AutoEllipsis = $true }
$chkSound.Checked = $true; $chkBeep.Checked = $true; $chkPopup.Checked = $true

$grpProfile = New-Control System.Windows.Forms.GroupBox 10 362 455 58 ''
$cmbProfile = New-Control System.Windows.Forms.ComboBox 10 22 235 24 $null
$cmbProfile.DropDownStyle = 'DropDownList'
$btnSaveProfile = New-Control System.Windows.Forms.Button 252 21 100 26 ''
$btnDelProfile  = New-Control System.Windows.Forms.Button 357 21 88 26 ''
$grpProfile.Controls.AddRange(@($cmbProfile, $btnSaveProfile, $btnDelProfile))

$btnStart  = New-Control System.Windows.Forms.Button 10 432 110 44 ''
$btnPause  = New-Control System.Windows.Forms.Button 125 432 110 44 ''
$btnLap    = New-Control System.Windows.Forms.Button 240 432 110 44 ''
$btnCancel = New-Control System.Windows.Forms.Button 355 432 110 44 ''
$btnStart.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
foreach ($b in $btnStart, $btnPause, $btnLap, $btnCancel, $btnHelper, $btnSaveProfile, $btnDelProfile, $btnProcRefresh) { $b.AutoEllipsis = $true }

$lblKeys = New-Control System.Windows.Forms.Label 10 486 455 40 ''

$tabTimer.Controls.AddRange(@($btnMini, $lblTime, $lblStatus, $grpMode, $lblCommand, $cmbCommand, $btnHelper,
    $chkSound, $chkBeep, $chkTray, $chkPopup, $grpProfile, $btnStart, $btnPause, $btnLap, $btnCancel, $lblKeys))

# ---------- Statistics tab ----------
$lblPeriod = New-Control System.Windows.Forms.Label 10 14 80 20 ''
$cmbPeriod = New-Control System.Windows.Forms.ComboBox 95 11 180 24 $null
$cmbPeriod.DropDownStyle = 'DropDownList'
$tabStats.Controls.AddRange(@($lblPeriod, $cmbPeriod))

function New-StatRow($Y) {
    $l = New-Control System.Windows.Forms.Label 20 $Y 260 22 ''
    $v = New-Control System.Windows.Forms.Label 290 $Y 160 22 '0'
    $v.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    $v.TextAlign = 'MiddleRight'
    $l.TextAlign = 'MiddleLeft'
    $tabStats.Controls.AddRange(@($l, $v))
    return @($l, $v)
}
$r = New-StatRow 50;  $lblSTimers = $r[0];    $valTimers = $r[1]
$r = New-StatRow 76;  $lblSTimerTime = $r[0]; $valTimerTime = $r[1]
$r = New-StatRow 102; $lblSPomo = $r[0];      $valPomo = $r[1]
$r = New-StatRow 128; $lblSFocus = $r[0];     $valFocus = $r[1]
$r = New-StatRow 154; $lblSSw = $r[0];        $valSw = $r[1]
$r = New-StatRow 180; $lblSCancel = $r[0];    $valCancel = $r[1]

$lblLast7 = New-Control System.Windows.Forms.Label 10 220 455 20 ''
$lblLast7.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$pnlChart = New-Control System.Windows.Forms.Panel 10 244 455 230 $null
# Double buffering stops flicker while drawing the chart
$pnlChart.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic').SetValue($pnlChart, $true, $null)
$lblStatsNote = New-Control System.Windows.Forms.Label 10 486 455 34 ''
$tabStats.Controls.AddRange(@($lblLast7, $pnlChart, $lblStatsNote))

# ---------- Log tab ----------
$lblLogInfo = New-Control System.Windows.Forms.Label 10 10 265 20 ''
$lblLogInfo.AutoEllipsis = $true
$cmbLogFilter = New-Control System.Windows.Forms.ComboBox 280 6 185 24 $null
$cmbLogFilter.DropDownStyle = 'DropDownList'
$txtLog = New-Control System.Windows.Forms.TextBox 10 34 455 470 ''
$txtLog.Multiline = $true; $txtLog.ReadOnly = $true; $txtLog.ScrollBars = 'Both'; $txtLog.WordWrap = $false
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$btnLogRefresh = New-Control System.Windows.Forms.Button 10 514 110 30 ''
$btnLogClear   = New-Control System.Windows.Forms.Button 130 514 120 30 ''
$btnLogOpen    = New-Control System.Windows.Forms.Button 260 514 160 30 ''
$tabLog.Controls.AddRange(@($lblLogInfo, $cmbLogFilter, $txtLog, $btnLogRefresh, $btnLogClear, $btnLogOpen))

# ---------- Tools tab ----------
$script:ToolHelp = @()
function New-ToolRow($Y) {
    $b = New-Control System.Windows.Forms.Button 10 $Y 175 34 ''
    $b.AutoEllipsis = $true
    $l = New-Control System.Windows.Forms.Label 195 ($Y + 1) 270 36 ''
    $tabTools.Controls.AddRange(@($b, $l))
    $script:ToolHelp += $l
    return $b
}
$btnAbort   = New-ToolRow 8
$btnRestore = New-ToolRow 50
$btnFolder  = New-ToolRow 92
$btnDelete  = New-ToolRow 134
$btnInstall = New-ToolRow 176

$grpSettings = New-Control System.Windows.Forms.GroupBox 10 218 455 258 ''
$lblLanguage = New-Control System.Windows.Forms.Label 12 26 110 20 ''
$cmbLanguage = New-Control System.Windows.Forms.ComboBox 125 23 180 24 $null
$cmbLanguage.DropDownStyle = 'DropDownList'
foreach ($k in $script:LangNames.Keys) { [void]$cmbLanguage.Items.Add($script:LangNames[$k]) }
$lblAccent = New-Control System.Windows.Forms.Label 12 56 110 20 ''
$cmbAccent = New-Control System.Windows.Forms.ComboBox 125 53 180 24 $null
$cmbAccent.DropDownStyle = 'DropDownList'
$chkDark = New-Control System.Windows.Forms.CheckBox 12 84 430 22 ''
$chkGame = New-Control System.Windows.Forms.CheckBox 12 108 430 22 ''
$chkGame.Checked = $true
$chkAwake = New-Control System.Windows.Forms.CheckBox 12 132 430 22 ''
$chkAwake.Checked = $true
$chkWake = New-Control System.Windows.Forms.CheckBox 12 156 430 22 ''
$chkWake.Checked = $true
$chkUpdates = New-Control System.Windows.Forms.CheckBox 12 180 430 22 ''
$chkUpdates.Checked = $true
$btnUpdate = New-Control System.Windows.Forms.Button 12 210 240 30 ''
$btnUpdate.AutoEllipsis = $true
foreach ($c in $chkDark, $chkGame, $chkAwake, $chkWake, $chkUpdates) { $c.AutoEllipsis = $true }
$grpSettings.Controls.AddRange(@($lblLanguage, $cmbLanguage, $lblAccent, $cmbAccent, $chkDark, $chkGame, $chkAwake, $chkWake, $chkUpdates, $btnUpdate))

$grpMini = New-Control System.Windows.Forms.GroupBox 10 482 455 122 ''
$lblMiniSize = New-Control System.Windows.Forms.Label 12 26 110 20 ''
$cmbMiniSize = New-Control System.Windows.Forms.ComboBox 125 23 180 24 $null
$cmbMiniSize.DropDownStyle = 'DropDownList'
$lblOpacity = New-Control System.Windows.Forms.Label 12 58 110 20 ''
# AutoSize off: a TrackBar is 45 px high by itself and covered the checkbox under it
$trkOpacity = New-Control System.Windows.Forms.TrackBar 120 48 230 34 $null
$trkOpacity.AutoSize = $false
$trkOpacity.Size = New-Object System.Drawing.Size((S 230), (S 34))
$trkOpacity.Minimum = 40; $trkOpacity.Maximum = 100; $trkOpacity.TickFrequency = 10; $trkOpacity.SmallChange = 5; $trkOpacity.LargeChange = 10
$trkOpacity.Value = 85
$lblOpacityVal = New-Control System.Windows.Forms.Label 355 58 60 20 '85%'
$chkClickThrough = New-Control System.Windows.Forms.CheckBox 12 88 430 26 ''
$chkClickThrough.AutoEllipsis = $true
$grpMini.Controls.AddRange(@($lblMiniSize, $cmbMiniSize, $lblOpacity, $trkOpacity, $lblOpacityVal, $chkClickThrough))
$chkClickThrough.BringToFront()
$tabTools.Controls.AddRange(@($grpSettings, $grpMini))

# ---------- About tab ----------
$txtAbout = New-Control System.Windows.Forms.TextBox 10 10 455 540 ''
$txtAbout.Multiline = $true; $txtAbout.ReadOnly = $true; $txtAbout.ScrollBars = 'Vertical'
$tabAbout.Controls.Add($txtAbout)

function Update-About {
    $logSize = 0
    if (Test-Path $script:LogFile) { $logSize = (Get-Item $script:LogFile).Length }
    $info = @(
        (T 'aInfo'),
        ('{0}: {1}' -f (T 'aVersion'), $script:Version),
        ('{0}: {1} (DD/MM/YYYY)' -f (T 'aVDate'), $script:VersionDate),
        ('{0}: 09/05/2021 (DD/MM/YYYY)' -f (T 'aPDate')),
        ('{0}: {1}' -f (T 'aUser'), $env:USERNAME),
        ('{0}: {1}' -f (T 'aFolder'), $script:Root),
        ('{0}: {1}' -f (T 'aProfiles'), $script:Profiles.Count),
        ('{0}: {1} {2}' -f (T 'aLog'), $logSize, (T 'bytes'))
    ) -join "`r`n"
    $txtAbout.Text = $info + "`r`n`r`n" + (@"
WHAT'S NEW IN 6.0
- Added keeping the PC awake while a timer runs
- Added waking the PC from sleep when the time is up
- Added the "When a program starts" mode
- Added automatic tests on GitHub
- Added a faster start and lower memory use
- Fixed timers ending up to 0.1 seconds late

WHAT'S NEW IN 5.3
- Added a much more detailed log for finding problems
- Added a filter to the Log tab
- Added updating to a fixed build of the same version
- Removed windowed full screen from game mode
- Fixed game mode turning on when no game is open, which hid the message box and opened the mini timer
- Fixed the click-through option being cut off in Mini mode settings

WHAT'S NEW IN 5.2
- Fixed "When a program closes" waiting for Timer itself
- Fixed empty lines in the log when there is no command

WHAT'S NEW IN 5.1
- Added LOOP together with other commands
- Added a tip for writing several commands
- Fixed game mode switching away from the game
- Fixed the mini timer going off the screen when made bigger
- Fixed installing or uninstalling while Timer is open

WHAT'S NEW IN 5.0
- Added several commands in a row (;;)
- Added game mode
- Added accent colors
- Added Mini mode settings: size, opacity and click-through
- Added a setup program and uninstalling from Windows apps
- Added automatic install when updating from an older version

WHAT'S NEW IN 4.4
- Added optimisations

WHAT'S NEW IN 4.3
- Added sharp text and correct sizes on high-DPI screens
- Added saving of every setting right after it changes
- Added a SHA-256 check for downloaded updates
- Added a dark title bar in dark theme
- Fixed the window freezing while checking for updates
- Fixed cut-off Pomodoro labels in some languages
- Fixed profiles loading while scrolling through the list

WHAT'S NEW IN 4.2
- Added automatic update check from GitHub
- Added a "Check for updates now" button
- Removed the beep in the last 10 seconds

WHAT'S NEW IN 4.1
- Added an alarm melody when time is out
- Added messages that say what happened
- Added a dark theme that follows the Windows theme by default
- Added saving of all settings, the language and the window position
- Added a "Settings" tab in place of "Tools"
- Removed voice warnings
- Removed the empty lap box in Stopwatch mode
- Fixed settings not being saved

WHAT'S NEW IN 4.0
- Added Stopwatch mode with laps
- Added "When a program closes" mode
- Added Mini mode
- Added a dark theme
- Added a progress bar on the taskbar icon
- Added a Statistics tab
- Added Turkish, German (beta), Russian (beta) and Chinese (beta) languages

WHAT'S NEW IN 3.1
- Added an .exe version
- Added an icon
- Added a compatibility warning for incompatible Windows versions
- Added "Minimize to tray"
- Added better message boxes
- Removed pause from "At a time" mode
- Fixed the pause button skipping a second
- Fixed and improved the delete button

WHAT'S NEW IN 3.0
- Added a PowerShell window instead of the batch menus
- Added "At a time" mode
- Added Pomodoro mode
- Added pause and resume
- Added profiles
- Added voice warnings and a beep in the last 10 seconds
- Added a tray icon and background mode
- Added a log
- Added a button to cancel a scheduled shutdown
- Added a separate window for CMD Helper
- Fixed the timer drifting over time

WHAT'S NEW IN 2.3
- Added minutes input and an mm:ss display
- Added Exit and Back buttons
- Removed old personal details from Credits
- Fixed the voice warning never playing
- Fixed crashes on empty input
- Fixed menus stacking up in the background
- Fixed links and paths with spaces or quotes

CREDITS
Nah, actually I coded this myself.
Ahah.

YouTube: Quit
Twitch: Quit

Actual Name: Can

After some bad memories using the internet
I have since preferred not to share too
many details about myself on the internet.

I wrote this code when I was 13, in 2021.
In 2026 I made Claude fix bugs and improve it,
which is the whole 2.3 update.
Other than that, the last improvement I made was
in 2022, when I was 14.

Versions 2.3 to 6.0 were made by Claude
(an AI by Anthropic) in December 2026, at my request.
Claude fixed the bugs in 2.3, added all the new
features in 3.0, moved the whole program to
this PowerShell window, made the exe version in 3.1,
added the new modes, themes and languages in 4.0,
polished everything in 4.1,
added automatic updates in 4.2,
made them safer in 4.3, made Timer start faster in 4.4
and added game mode, colors and a setup program in 5.0.
"@ -replace "`r?`n", "`r`n")
}

# ---------- Mini window ----------
$mini = New-Object System.Windows.Forms.Form
$mini.FormBorderStyle = 'None'
$mini.ShowInTaskbar = $false
$mini.TopMost = $true
$mini.StartPosition = 'Manual'
$mini.Size = New-Object System.Drawing.Size((S 190), (S 62))
$mini.BackColor = [System.Drawing.Color]::FromArgb(20, 20, 20)
$mini.Icon = $script:AppIcon
$miniTime = New-Object System.Windows.Forms.Label
$miniTime.Dock = 'Fill'
$miniTime.TextAlign = 'MiddleCenter'
$miniTime.ForeColor = [System.Drawing.Color]::White
$miniTime.Font = New-Object System.Drawing.Font('Consolas', 24, [System.Drawing.FontStyle]::Bold)
$miniTime.Text = '00:00'
$mini.Controls.Add($miniTime)
$miniMenu   = New-Object System.Windows.Forms.ContextMenuStrip
$miniOpen   = $miniMenu.Items.Add('Open')
$miniPause  = $miniMenu.Items.Add('Pause')
$miniCancel = $miniMenu.Items.Add('Cancel')
$miniTime.ContextMenuStrip = $miniMenu
$script:Drag = $null

# ---------- Tray ----------
$tray = New-Object System.Windows.Forms.NotifyIcon
$tray.Icon = $script:AppIcon
$tray.Text = "Timer $($script:Version)"
$tray.Visible = $true
$trayMenu   = New-Object System.Windows.Forms.ContextMenuStrip
$menuShow   = $trayMenu.Items.Add('Open')
$menuMini   = $trayMenu.Items.Add('Mini')
$menuPause  = $trayMenu.Items.Add('Pause')
$menuCancel = $trayMenu.Items.Add('Cancel')
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$menuExit   = $trayMenu.Items.Add('Exit')
$tray.ContextMenuStrip = $trayMenu

# Tick: 10 times a second (the stopwatch shows tenths); time comes from the real clock
$ticker = New-Object System.Windows.Forms.Timer
$ticker.Interval = 100
# Fires once at the exact end of a countdown (set in Update-Display)
$endTimer = New-Object System.Windows.Forms.Timer
$endTimer.Add_Tick({ $endTimer.Stop(); $script:EndArmed = $false; Update-Display })

$script:Boot.window_ms = $script:BootWatch.ElapsedMilliseconds

# ============================================================
#  Events
# ============================================================
function Update-ModePanels {
    $mode = Get-Mode
    $pnlCountdown.Visible = $mode -eq 'COUNTDOWN'
    $pnlClock.Visible     = $mode -eq 'CLOCK'
    $pnlPomo.Visible      = $mode -eq 'POMODORO'
    $pnlStopwatch.Visible = $mode -eq 'STOPWATCH'
    $pnlProcess.Visible   = $mode -eq 'PROCESS' -or $mode -eq 'PSTART'
    $lblProcHint.Text     = $(if ($mode -eq 'PSTART') { T 'procStartHint' } else { T 'procHint' })
    $usesCommand = $mode -eq 'COUNTDOWN' -or $mode -eq 'CLOCK' -or $mode -eq 'PROCESS' -or $mode -eq 'PSTART'
    if ($script:State -eq 'idle') {
        $cmbCommand.Enabled = $usesCommand
        $btnHelper.Enabled = $usesCommand
    }
    Update-Buttons
}

function Get-WatchedProcess([string]$Name) {
    # Running programs with this name, but never this Timer window itself.
    # (GetProcessesByName gives an empty list instead of an error when none runs.)
    return @([Diagnostics.Process]::GetProcessesByName($Name) | Where-Object { $_.Id -ne $PID })
}

function Update-ProcessList {
    $current = $cmbProc.Text
    $cmbProc.Items.Clear()
    foreach ($n in (Get-Process | Where-Object { $_.MainWindowTitle -and $_.Id -ne $PID } | Select-Object -ExpandProperty ProcessName -Unique | Sort-Object)) {
        [void]$cmbProc.Items.Add($n)
    }
    $cmbProc.Text = $current
}

$cmbMode.Add_SelectedIndexChanged({
    if ($script:Loading) { return }
    Update-ModePanels
    if (((Get-Mode) -eq 'PROCESS' -or (Get-Mode) -eq 'PSTART') -and $cmbProc.Items.Count -eq 0) { Update-ProcessList }
})
$btnProcRefresh.Add_Click({ Update-ProcessList })

$cmbProfile.Add_SelectionChangeCommitted({
    if ($script:Loading -or $cmbProfile.SelectedIndex -le 0) { return }
    $p = Find-Profile ([string]$cmbProfile.SelectedItem)
    if ($p) { Use-Profile $p }
})
$btnSaveProfile.Add_Click({ Save-CurrentAsProfile })
$btnDelProfile.Add_Click({ Remove-SelectedProfile })
$btnHelper.Add_Click({ Show-CmdHelper })

$btnStart.Add_Click({ Start-Timer })
$btnPause.Add_Click({ Switch-Pause })
$btnLap.Add_Click({ Add-Lap })
$btnCancel.Add_Click({ Stop-Timer })
$btnMini.Add_Click({ Show-Mini })

$cmbPeriod.Add_SelectedIndexChanged({ if (-not $script:Loading) { Update-Stats; Request-Save } })

$pnlChart.Add_Paint({
    param($s, $e)
    $data = $script:ChartData
    if (-not $data -or $data.Count -eq 0) { return }
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'ClearTypeGridFit'
    $w = $s.ClientSize.Width; $h = $s.ClientSize.Height
    $max = 1
    foreach ($d in $data) { if ($d.Value -gt $max) { $max = $d.Value } }
    $n = $data.Count
    $slot = ($w - (S 20)) / $n
    $barW = $slot * 0.6
    $base = $h - (S 24)
    $top = S 22
    $bar = New-Object System.Drawing.SolidBrush($script:Pal.Accent)
    $txt = New-Object System.Drawing.SolidBrush($script:Pal.Fore)
    $pen = New-Object System.Drawing.Pen($script:Pal.Muted)
    $g.DrawLine($pen, (S 10), $base, $w - (S 10), $base)
    for ($i = 0; $i -lt $n; $i++) {
        $v = [int]$data[$i].Value
        $bh = ($base - $top) * $v / $max
        $x = (S 10) + $i * $slot + ($slot - $barW) / 2
        if ($bh -gt 0) { $g.FillRectangle($bar, [float]$x, [float]($base - $bh), [float]$barW, [float]$bh) }
        $label = [string]$data[$i].Label
        $sz = $g.MeasureString($label, $s.Font)
        $g.DrawString($label, $s.Font, $txt, [float]($x + $barW / 2 - $sz.Width / 2), [float]($base + 4))
        $vt = [string]$v
        $sz2 = $g.MeasureString($vt, $s.Font)
        $g.DrawString($vt, $s.Font, $txt, [float]($x + $barW / 2 - $sz2.Width / 2), [float]($base - $bh - $sz2.Height - 1))
    }
    $bar.Dispose(); $txt.Dispose(); $pen.Dispose()
})

$btnLogRefresh.Add_Click({ Import-RecentLog; Update-LogView })
$cmbLogFilter.Add_SelectedIndexChanged({ if (-not $script:Loading) { Update-LogView } })
$btnLogClear.Add_Click({ Clear-TimerLog })
$btnLogOpen.Add_Click({
    Write-Log 'DEBUG' 'UI' 'Log opened in Notepad'
    if (Test-Path $script:LogFile) { Start-Process notepad.exe -ArgumentList "`"$($script:LogFile)`"" }
    else { Show-Info (T 'logEmpty') }
})

$btnAbort.Add_Click({ Stop-ScheduledShutdown })
$btnRestore.Add_Click({ Restore-Settings })
$btnFolder.Add_Click({ Write-Log 'DEBUG' 'UI' 'Folder opened' ([ordered]@{ folder = $script:Root }); Start-Process explorer.exe -ArgumentList "`"$($script:Root)`"" })
$btnDelete.Add_Click({ Remove-Timer })
$btnInstall.Add_Click({ Install-FromSettings })
$cmbAccent.Add_SelectedIndexChanged({
    if ($script:Loading -or $cmbAccent.SelectedIndex -lt 0) { return }
    $script:AccentIndex = $cmbAccent.SelectedIndex
    Set-Theme
    Request-Save
})
$cmbMiniSize.Add_SelectedIndexChanged({ if (-not $script:Loading) { if ($mini.Visible) { Set-MiniStyle }; Request-Save } })
$trkOpacity.Add_ValueChanged({
    $lblOpacityVal.Text = "$($trkOpacity.Value)%"
    if (-not $script:Loading) { if ($mini.Visible) { Set-MiniStyle }; Request-Save }
})
$chkClickThrough.Add_CheckedChanged({ if (-not $script:Loading) { if ($mini.Visible) { Set-MiniStyle }; Request-Save } })
$chkGame.Add_CheckedChanged({ Request-Save })
$chkAwake.Add_CheckedChanged({ if (-not $script:Loading) { Set-KeepAwake ($script:State -ne 'idle'); Request-Save } })
$chkWake.Add_CheckedChanged({ if (-not $script:Loading) { Update-WakeTimer; Request-Save } })
$btnUpdate.Add_Click({ Test-Update -Manual })

# Every setting is saved right after it changes
$saveTimer = New-Object System.Windows.Forms.Timer
$saveTimer.Interval = 500
$saveTimer.Add_Tick({ $saveTimer.Stop(); Save-Settings })
foreach ($c in $chkSound, $chkBeep, $chkTray, $chkPopup) { $c.Add_CheckedChanged({ Request-Save }) }
foreach ($n in $nudH, $nudM, $nudS, $nudWork, $nudBreak, $nudLong, $nudRounds) { $n.Add_ValueChanged({ Request-Save }) }
$dtClock.Add_ValueChanged({ Request-Save })
$cmbCommand.Add_TextChanged({ Request-Save })
$cmbProc.Add_TextChanged({ Request-Save })
$cmbMode.Add_SelectedIndexChanged({ Request-Save })
$chkUpdates.Add_CheckedChanged({ Request-Save })

$cmbLanguage.Add_SelectedIndexChanged({
    if ($script:Loading) { return }
    $code = @($script:LangNames.Keys)[$cmbLanguage.SelectedIndex]
    Set-Language $code
    Save-Settings
})
$chkDark.Add_CheckedChanged({
    if ($script:Loading) { return }
    $script:Dark = $chkDark.Checked
    Set-Theme
    Save-Settings
})

$tabs.Add_SelectedIndexChanged({
    Write-Log 'DEBUG' 'UI' 'Tab opened' ([ordered]@{ tab = $tabs.SelectedIndex })
    if ($tabs.SelectedTab -eq $tabLog) { Update-LogView }
    if ($tabs.SelectedTab -eq $tabStats) { Update-Stats }
    if ($tabs.SelectedTab -eq $tabAbout) { Update-About }
})

$form.KeyPreview = $true
$form.Add_KeyDown({
    param($s, $e)
    if ($cmbCommand.Focused -or $cmbProc.Focused -or $tabs.SelectedTab -ne $tabTimer) { return }
    if ($script:State -eq 'idle') { return }
    if ($e.KeyCode -match '^(P|L|Escape)$') { Write-Log 'DEBUG' 'UI' 'Key pressed' ([ordered]@{ key = [string]$e.KeyCode }) }
    if ($e.KeyCode -eq 'P') { Switch-Pause; $e.Handled = $true; $e.SuppressKeyPress = $true }
    elseif ($e.KeyCode -eq 'L') { Add-Lap; $e.Handled = $true; $e.SuppressKeyPress = $true }
    elseif ($e.KeyCode -eq 'Escape') { Stop-Timer; $e.Handled = $true }
})

$script:TickLast = Get-Date
$script:TickWatch = [Diagnostics.Stopwatch]::StartNew()
$script:TickCount = 0
$script:LogViewAt = Get-Date
$ticker.Add_Tick({
    $now = Get-Date
    $wall = ($now - $script:TickLast).TotalMilliseconds
    $mono = $script:TickWatch.Elapsed.TotalMilliseconds
    $script:TickWatch.Restart()
    $script:TickLast = $now
    # A long gap: the PC slept, the window was busy, or the clock was changed
    if ($wall -gt 3000 -or $mono -gt 3000) {
        Write-Log 'WARN' 'APP' 'Long pause between ticks (sleep, freeze or clock change)' ([ordered]@{
            wall_ms = [int]$wall; monotonic_ms = [int]$mono; clock_jump_ms = [int]($wall - $mono); state = $script:State; mode = $script:RunMode })
    }
    Update-Display
    $script:TickCount++
    if ($script:TickCount % 10 -eq 0) { Write-PSErrors }
    if ($script:LogDirty -and $form.Visible -and $tabs.SelectedTab -eq $tabLog -and ($now - $script:LogViewAt).TotalMilliseconds -ge 700) { Update-LogView }
})

# Mini window: drag to move, double-click to go back
$miniTime.Add_MouseDown({
    param($s, $e)
    if ($e.Button -eq 'Left') { $script:Drag = New-Object System.Drawing.Point($e.X, $e.Y) }
})
$miniTime.Add_MouseMove({
    param($s, $e)
    if ($script:Drag -and $e.Button -eq 'Left') {
        $p = [System.Windows.Forms.Control]::MousePosition
        $mini.Location = New-Object System.Drawing.Point(($p.X - $script:Drag.X), ($p.Y - $script:Drag.Y))
    }
})
$miniTime.Add_MouseUp({
    if ($script:Drag) { Write-Log 'DEBUG' 'MINI' 'Mini timer moved' ([ordered]@{ pos = "$($mini.Left),$($mini.Top)" }) }
    $script:Drag = $null
    $script:MiniPos = $mini.Location
    Request-Save
})
$miniTime.Add_DoubleClick({ Show-MainWindow })
$miniOpen.Add_Click({ Show-MainWindow })
$miniPause.Add_Click({ Switch-Pause })
$miniCancel.Add_Click({ Stop-Timer })

$tray.Add_DoubleClick({ Show-MainWindow })
$menuShow.Add_Click({ Show-MainWindow })
$menuMini.Add_Click({ Show-Mini })
$menuPause.Add_Click({ Switch-Pause })
$menuCancel.Add_Click({ Stop-Timer })
$menuExit.Add_Click({ $script:ExitReason = 'tray menu Exit'; $form.Close() })

$form.Add_Move({ if ($form.WindowState -eq 'Normal' -and $form.Visible) { $script:WinPos = $form.Location; Request-Save } })
$form.Add_Resize({
    if ($form.WindowState -eq 'Minimized' -and $chkTray.Checked) {
        Write-Log 'INFO' 'UI' 'Minimized to the tray'
        $form.Hide()
        Invoke-TrimMemory 'minimized to the tray'
        Show-Balloon (T 'trayBalloon')
    }
})

function Write-ExitLog([string]$CloseReason) {
    Write-PSErrors
    Write-Log 'INFO' 'APP' 'Timer closed' ([ordered]@{
        reason = $(if ($script:ExitReason) { $script:ExitReason } else { 'window closed' }); close_reason = $CloseReason
        ran_s = ((Get-Date) - $script:SessionStart); timers_started = $script:RunId; log_lines = $script:LogWrites
        memory_mb = [Math]::Round([Diagnostics.Process]::GetCurrentProcess().WorkingSet64 / 1MB, 1) })
}

$form.Add_FormClosing({
    param($s, $e)
    if ($script:Deleted) { Write-ExitLog ([string]$e.CloseReason); $tray.Visible = $false; $tray.Dispose(); return }
    if ($script:State -ne 'idle' -and $script:RunMode -ne 'STOPWATCH') {
        if (-not (Ask-YesNo (T 'runningClose') 'Warning')) { Write-Log 'DEBUG' 'APP' 'Close asked while a timer runs, user said no'; $e.Cancel = $true; return }
        Write-TimerLog 'CANCEL (window closed)' ([ordered]@{ mode = $script:RunMode; reason = 'window closed'; close_reason = [string]$e.CloseReason })
    } elseif ($script:State -ne 'idle') {
        Write-TimerLog ('SWATCH {0}' -f [int](Get-StopwatchElapsed).TotalSeconds) ([ordered]@{ elapsed_s = (Get-StopwatchElapsed); reason = 'window closed' })
    }
    Write-ExitLog ([string]$e.CloseReason)
    $script:State = 'idle'
    Set-KeepAwake $false
    Update-WakeTimer
    Save-Settings
    $ticker.Stop()
    $tray.Visible = $false
    $tray.Dispose()
    $mini.Close()
})

function Invoke-TrimMemory([string]$Why) {
    # Gives memory that is not needed now back to Windows (lower number in Task Manager)
    if (-not $script:HasNative) { return }
    try {
        $p = [Diagnostics.Process]::GetCurrentProcess()
        $before = $p.WorkingSet64
        [TimerApp.Native]::TrimMemory()
        $p.Refresh()
        Write-Log 'INFO' 'APP' 'Unused memory given back' ([ordered]@{ why = $Why; before_mb = [Math]::Round($before / 1MB, 1); after_mb = [Math]::Round($p.WorkingSet64 / 1MB, 1) })
    } catch { Write-Log 'WARN' 'APP' 'Memory could not be given back' (Get-ErrorData $_) }
}

# ============================================================
#  Self-test: only for the automatic tests on GitHub (TIMER_SELFTEST=1).
#  Goes through the main features by itself, then closes. The result is
#  the last TEST line of timer.log: SELFTEST PASSED or SELFTEST FAILED.
# ============================================================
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

# ============================================================
#  Start
# ============================================================
# Errors in buttons and timers are written to the log instead of a crash window
[System.Windows.Forms.Application]::add_ThreadException({
    param($s, $e)
    Write-Log 'ERROR' 'APP' 'Unexpected error in the window' (Get-ErrorData $e.Exception)
})
Import-RecentLog
try { Write-SessionInfo } catch { Write-Log 'WARN' 'APP' 'Start information is not complete' (Get-ErrorData $_) }
Import-Profiles
# Note: not "$settings" - PowerShell names ignore case, and $script:Settings is the file path
$saved = Read-SettingsFile $script:Settings

# Language: saved one, else the Windows language, else English
$langCode = 'en'
$sys = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
if ($script:Lang.ContainsKey($sys)) { $langCode = $sys }
if ($saved -and $saved.lang -and $script:Lang.ContainsKey([string]$saved.lang)) { $langCode = [string]$saved.lang }

# Theme: saved one, else the Windows app theme
$script:Dark = $false
try {
    # Get-ItemProperty works on PowerShell 3 too (Get-ItemPropertyValue needs 5)
    $light = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme
    if ($null -ne $light) { $script:Dark = ([int]$light -eq 0) }
} catch { }
if ($saved -and $null -ne $saved.dark) { $script:Dark = [bool]$saved.dark }
if ($saved -and $null -ne $saved.accent) { $script:AccentIndex = [Math]::Max(0, [Math]::Min(5, [int]$saved.accent)) }
Write-Log 'INFO' 'SETTINGS' 'Language and theme chosen' ([ordered]@{
    lang = $langCode; windows_lang = $sys; saved_lang = $(if ($saved) { [string]$saved.lang } else { '' })
    dark = $script:Dark; windows_light_theme = $light; accent = $script:AccentIndex })

# TimerSetup.exe and "Uninstall" in Windows apps open only a small window, not the timer
if ($env:TIMER_MODE -eq 'setup' -or $env:TIMER_MODE -eq 'uninstall') {
    $script:LangCode = $langCode
    Set-Palette
    if ($env:TIMER_MODE -eq 'setup') { Show-Setup } else { Invoke-Uninstall }
    Write-PSErrors
    Write-Log 'INFO' 'APP' 'Timer closed' ([ordered]@{ reason = "$($env:TIMER_MODE) window closed"; ran_s = ((Get-Date) - $script:SessionStart) })
    $tray.Visible = $false
    $tray.Dispose()
    exit
}

$script:Loading = $true
$cmbLanguage.SelectedIndex = [array]::IndexOf(@($script:LangNames.Keys), $langCode)
$chkDark.Checked = $script:Dark
$script:Loading = $false

Set-Palette
Set-Language $langCode
$script:Loading = $true
$cmbAccent.SelectedIndex = $script:AccentIndex
$script:Loading = $false
# Keep the version shown in Windows apps up to date after an automatic update
if (Test-Installed) { try { Set-UninstallInfo $env:TIMER_EXE } catch { } }
if ($saved) {
    Use-Settings $saved
    # Window position, if it is still on a screen
    if ($saved.window) {
        $pt = New-Object System.Drawing.Point([int]$saved.window.x, [int]$saved.window.y)
        foreach ($sc in [System.Windows.Forms.Screen]::AllScreens) {
            if ($sc.WorkingArea.Contains($pt)) {
                $form.StartPosition = 'Manual'
                $form.Location = $pt
                $script:WinPos = $pt
            }
        }
    }
} else {
    # First start: take over config.bat from the batch version
    $oldConfig = Join-Path $script:Root 'config.bat'
    if (Test-Path $oldConfig) {
        try { Use-Profile (Read-BatchConfig $oldConfig); $lblStatus.Text = T 'importedOld' } catch { }
    }
}
# Updated from an older version that was not installed (it already has settings):
# install it once, with shortcuts, and continue in the installed copy.
$script:AutoInstall = $env:TIMER_EXE -and $saved -and -not (Test-Installed) -and
    -not (Test-Path (Join-Path $script:InstallDir 'Timer.exe'))
Write-Log 'INFO' 'INSTALL' 'Install state' ([ordered]@{
    installed = (Test-Installed); install_dir = $script:InstallDir; auto_install = [bool]$script:AutoInstall
    installed_exe_exists = (Test-Path (Join-Path $script:InstallDir 'Timer.exe')) })

Update-ModePanels
Set-Theme
$lblTime.ForeColor = $script:Pal.Accent
$script:Boot.settings_ms = $script:BootWatch.ElapsedMilliseconds
$form.Add_Shown({
    $script:Boot.shown_ms = $script:BootWatch.ElapsedMilliseconds
    Write-Log 'INFO' 'UI' 'Window shown' ([ordered]@{
        startup_ms = [int]((Get-Date) - [Diagnostics.Process]::GetCurrentProcess().StartTime).TotalMilliseconds
        script_ms = [int]((Get-Date) - $script:SessionStart).TotalMilliseconds
        pos = "$($form.Left),$($form.Top)"; size = "$($form.Width)x$($form.Height)"; profiles = $script:Profiles.Count })
    # Where the start time goes: exe until the script runs, then each part of the script
    $bd = [ordered]@{ exe_until_script_ms = $env:TIMER_HOST_MS }
    foreach ($k in $script:Boot.Keys) { $bd[$k] = $script:Boot[$k] }
    Write-Log 'INFO' 'APP' 'Start times' $bd
    if ($script:AutoInstall) {
        try {
            Write-Log 'INFO' 'INSTALL' 'Automatic install (updated from a copy that was not installed)'
            Save-Settings
            $exe = Install-Timer $true
            [void][System.Windows.Forms.MessageBox]::Show((T 'setupDone'), (T 'setupTitle'))
            Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe)
            $script:ExitReason = 'automatic install, continuing in the installed copy'
            $script:Deleted = $true   # close this copy; the installed one is open now
            $form.Close()
            return
        } catch {
            Write-Log 'ERROR' 'INSTALL' 'Automatic install failed' (Get-ErrorData $_)
            Show-Info (TF 'setupFailed' $_.Exception.Message)
        }
    }
    Remove-OldFiles; Save-Settings
    $aw = [Diagnostics.Stopwatch]::StartNew()
    New-AlarmSound
    Write-Log 'DEBUG' 'APP' 'Alarm ready' ([ordered]@{ ms = $aw.ElapsedMilliseconds })
    Write-PSErrors
    if ($env:TIMER_SELFTEST -eq '1') { Start-SelfTest }
})
# 10 seconds after the start: give back memory that was only needed while starting
$trimTimer = New-Object System.Windows.Forms.Timer
$trimTimer.Interval = 10000
$trimTimer.Add_Tick({ $trimTimer.Stop(); Invoke-TrimMemory 'after start' })
# Check for updates 2 seconds after the window opens
$updTimer = New-Object System.Windows.Forms.Timer
$updTimer.Interval = 2000
$updTimer.Add_Tick({
    $updTimer.Stop()
    if ($chkUpdates.Checked) { Test-Update }
})
# The self-test checks updates itself, without asking anything
if ($env:TIMER_SELFTEST -ne '1') { $updTimer.Start() }
$trimTimer.Start()
$ticker.Start()
[System.Windows.Forms.Application]::Run($form)
