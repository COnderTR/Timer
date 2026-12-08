# ============================================================
#  Timer 8.1 by CanOnder - PowerShell version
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

# Command line of Timer.ps1 (Timer.exe gives its own, see Get-TimerArgs)
$script:ScriptArgs = @($args)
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
        // The alarm sound as a WAV file in memory.
        // volume: 0.0 silent ... 1.0 loudest (0.35 was the only volume before 6.1)
        // style: 0 melody (C6 E6 G6 C7 - pause - G6 C7), 1 soft, 2 bells
        public static byte[] AlarmWav(double volume, int style) {
            int rate = 22050;
            double level = 31000 * Math.Max(0.0, Math.Min(1.0, volume));
            double[,] notes;
            double decay, overtone;
            if (style == 1) {
                notes = new double[,] { { 523, 0.22 }, { 659, 0.22 }, { 784, 0.40 }, { 0, 0.10 }, { 659, 0.22 }, { 784, 0.55 } };
                decay = 2.0; overtone = 0.0;
            } else if (style == 2) {
                notes = new double[,] { { 1568, 0.45 }, { 1175, 0.45 }, { 1319, 0.45 }, { 784, 0.80 } };
                decay = 4.5; overtone = 0.45;
            } else {
                notes = new double[,] { { 1047, 0.11 }, { 1319, 0.11 }, { 1568, 0.11 }, { 2093, 0.26 }, { 0, 0.08 }, { 1568, 0.11 }, { 2093, 0.34 } };
                decay = 3.5; overtone = 0.2;
            }
            System.Collections.Generic.List<short> samples = new System.Collections.Generic.List<short>();
            for (int k = 0; k < notes.GetLength(0); k++) {
                double f = notes[k, 0];
                int count = (int)(rate * notes[k, 1]);
                for (int i = 0; i < count; i++) {
                    if (f == 0) { samples.Add(0); continue; }
                    double t = (double)i / rate;
                    double fade = Math.Exp(-decay * i / count) * Math.Min(1.0, i / 150.0);
                    // Bells: a slightly out-of-tune second tone, like a real bell
                    double second = style == 2 ? Math.Sin(2 * Math.PI * f * 2.76 * t) : Math.Sin(4 * Math.PI * f * t);
                    double v = Math.Sin(2 * Math.PI * f * t) * 0.75 + second * overtone;
                    samples.Add((short)(level * v * fade));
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
        [StructLayout(LayoutKind.Sequential)]
        struct LASTINPUTINFO { public uint Size; public uint Time; }
        [DllImport("user32.dll")]
        static extern bool GetLastInputInfo(ref LASTINPUTINFO info);
        // Seconds since the mouse or keyboard was last used
        public static double IdleSeconds() {
            LASTINPUTINFO i = new LASTINPUTINFO();
            i.Size = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
            if (!GetLastInputInfo(ref i)) return 0;
            return unchecked((uint)Environment.TickCount - i.Time) / 1000.0;
        }
        [DllImport("user32.dll")]
        static extern short GetAsyncKeyState(int key);
        // Timer's keyboard shortcut that is held now: 0 none, 1 Ctrl+Alt+F9, 2 Ctrl+Alt+F10, 3 Ctrl+Alt+F11
        public static int HotkeyDown() {
            if ((GetAsyncKeyState(0x11) & 0x8000) == 0 || (GetAsyncKeyState(0x12) & 0x8000) == 0) return 0;
            if ((GetAsyncKeyState(0x78) & 0x8000) != 0) return 1;
            if ((GetAsyncKeyState(0x79) & 0x8000) != 0) return 2;
            if ((GetAsyncKeyState(0x7A) & 0x8000) != 0) return 3;
            return 0;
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
        $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($script:NativeSource)), 0, 6).Replace('-', '').ToLowerInvariant()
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

$script:Version     = '8.1'
$script:VersionDate = '08/12/2026'
# Timer.exe runs this script and passes its own folder in TIMER_ROOT
$script:Root        = $(if ($env:TIMER_ROOT) { $env:TIMER_ROOT } else { $PSScriptRoot })
$script:LogFile     = Join-Path $script:Root 'timer.log'
$script:Settings    = Join-Path $script:Root 'timer.json'
$script:SettingsBak = Join-Path $script:Root 'timer.json.bak'
$script:ProfileFile = Join-Path $script:Root 'profiles.json'
# TimerSetup.exe leaves no files next to itself (log starts in the install folder)
$script:NoLog       = ($env:TIMER_MODE -eq 'setup')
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
# Statistics use only TIMER lines that start with DONE, PROC, PSTART, IDLE, NETIDLE, POMO, SWATCH or CANCEL,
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
$script:WarnDone     = $false              # 'Warn before the end' was shown for this phase
$script:EndedAt      = [DateTime]::MinValue  # when the last timer stopped (Start ignores a click right after)
$script:AlarmLooping = $false
$script:Speech       = $null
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
    if ($Line[5] -eq '-') {
        if ($Line -notmatch '^\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)\.\d{3}\] INFO\s+#\w+ TIMER\s+(.*)$') { return $null }
        $date = $Matches[1]; $text = $Matches[2]; $fmt = 'yyyy-MM-dd HH:mm:ss'
        $bar = $text.IndexOf(' | ')
        if ($bar -ge 0) { $text = $text.Substring(0, $bar) }
    } else {
        if ($Line -notmatch '^\[(\d\d\.\d\d\.\d{4} \d\d:\d\d:\d\d)\] (.*)$') { return $null }
        $date = $Matches[1]; $text = $Matches[2]; $fmt = 'dd.MM.yyyy HH:mm:ss'
    }
    if ($text -notmatch '^(DONE|PROC|PSTART|IDLE|NETIDLE|POMO|SWATCH|CANCEL)\b') { return $null }
    $kind = $Matches[1]
    $d = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($date, $fmt, $script:Inv, 'None', [ref]$d)) { return $null }
    $sec = 0
    if ($text -match '(\d+)\s*$') { $sec = [int]$Matches[1] }
    if ($kind -eq 'POMO' -and $text -notmatch '^POMO\s+WORK') { return $null }
    $prof = ''
    if ($Line -match ' profile=("(?:[^"]|"")*"|[^ ]+)') {
        $prof = $Matches[1]
        if ($prof.StartsWith('"')) { $prof = $prof.Substring(1, $prof.Length - 2).Replace('""', '"') }
    }
    return [pscustomobject]@{ Date = $d; Kind = $kind; Seconds = $sec; Profile = $prof }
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
    if ($script:NoLog) { return }   # Timer is being deleted: the log must not come back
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
        if ($script:RunProfile) { $d2.profile = $script:RunProfile }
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

function Get-RegValue([string]$Key, [string]$Name) {
    # One value from the registry, or $null. Much faster than Get-ItemProperty at the start.
    try { return [Microsoft.Win32.Registry]::GetValue($Key, $Name, $null) } catch { return $null }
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
    $cv = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $name = Get-RegValue $cv 'ProductName'
    if ($name) {
        $os.name = [string]$name
        $rel = Get-RegValue $cv 'DisplayVersion'
        $os.release = $(if ($rel) { [string]$rel } else { [string](Get-RegValue $cv 'ReleaseId') })
        $os.build = '{0}.{1}' -f (Get-RegValue $cv 'CurrentBuild'), (Get-RegValue $cv 'UBR')
        $sp = Get-RegValue $cv 'CSDVersion'
        if ($sp) { $os.sp = [string]$sp }
    } else { $os.name = [Environment]::OSVersion.VersionString }
    $os.version = [Environment]::OSVersion.Version.ToString()
    $os.os64 = [Environment]::Is64BitOperatingSystem
    $os.process64 = [Environment]::Is64BitProcess
    $net = [string](Get-RegValue 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' 'Release')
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
$script:LangNames = [ordered]@{ en = 'English'; tr = 'Türkçe'; de = 'Deutsch (BETA)'; ru = 'Русский (BETA)'; zh = '简体中文 (BETA)'; es = 'Español (BETA)'; fr = 'Français (BETA)'; it = 'Italiano (BETA)'; pt = 'Português (BETA)'; ja = '日本語 (BETA)' }
$script:LangCulture = @{ en = 'en-US'; tr = 'tr-TR'; de = 'de-DE'; ru = 'ru-RU'; zh = 'zh-CN'; es = 'es-ES'; fr = 'fr-FR'; it = 'it-IT'; pt = 'pt-BR'; ja = 'ja-JP' }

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
    minShort = '{0} min'
    daysTip = 'Tick days to run only on those days. No day ticked: the next time it comes.'
    mIdle = 'When the PC is not used'
    mNetIdle = 'When downloads finish'
    idleMin = 'Minutes:'
    netKb = 'Below KB/s:'
    idleHint = 'Timer waits until the mouse and keyboard are not used for this many minutes, then runs the command.'
    netHint = 'Start this while a download runs. Timer waits until the network is slower than this for this many minutes, then runs the command.'
    idleWaiting = 'Waiting for {0} min without use'
    netWaiting = 'Waiting for {0} min of a quiet network'
    endIdleCmd = 'The PC was not used for {0} min. Running the command.'
    endIdleNo = 'The PC was not used for {0} min. Timer stopped.'
    endNetCmd = 'The network was quiet for {0} min. Running the command.'
    endNetNo = 'The network was quiet for {0} min. Timer stopped.'
    tabExtra = 'More timers'
    exName = 'Name:'
    exTime = 'Time:'
    exCmd = 'Command:'
    exAdd = 'Add and start'
    exRemove = 'Remove'
    exHint = 'These timers run at the same time as the main timer. When one ends, it shows a message and runs its command. They continue after Timer is opened again.'
    colName = 'Name'
    colLeft = 'Left'
    colEnds = 'Ends'
    colCmd = 'Command'
    exDone = '{0}: time is up.'
    exDefault = 'Timer {0}'
    last30 = 'Last 30 days'
    chart7 = 'Chart: last 7 days'
    chart30 = 'Chart: last 30 days'
    sProfiles = 'By profile'
    colProfile = 'Profile'
    colTimers = 'Timers'
    colTime = 'Time'
    noProfile = '(no profile)'
    exportCsv = 'Export to CSV'
    csvSaved = "Saved:`n{0}"
    report = 'Report a problem'
    reportDone = "A file for the report was saved on your desktop:`n{0}`n`nSend it to whoever helps you with Timer."
    grpMore = 'More'
    chkStartup = 'Start Timer with Windows (in the tray)'
    chkHotkeys = 'Shortcuts everywhere: Ctrl+Alt+F9 open, F10 pause, F11 mini'
    melody = 'Alarm sound:'
    mel1 = 'Melody'
    mel2 = 'Soft'
    mel3 = 'Bells'
    melFile = 'Own sound file'
    soundFile = 'Choose file...'
    export = 'Export settings'
    import = 'Import settings'
    importQ = 'Replace your settings and profiles with the ones in this file?'
    imported = 'Settings and profiles imported.'
    importBad = 'This file is not a Timer settings file.'
    undoUpdate = 'Go back to the previous version'
    undoQ = 'Go back from {0} to the version before it? Timer closes and opens the old version.'
    noOld = 'There is no previous version to go back to. It is kept after each update.'
    versions = 'Install another version...'
    verText = 'Choose the version to install. Timer closes and opens it. (An older version may offer the newest one again: say No or turn off updates.)'
    verInstall = 'Install'
    updWentBack = 'Version {0} did not start, so Timer went back to {1}. It will not be offered again by itself.'
    installedQ = "Timer is also installed on this PC:`n{0}`n`nOpen the installed Timer instead of this copy?"
    volume = 'Alarm volume:'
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
    statsNote = 'Counted from the log. Clearing the log resets the statistics.'
    trayOpen = 'Open Timer'; trayCancel = 'Cancel timer'; trayExit = 'Exit'
    cancelQ = 'Cancel the timer?'; cancelled = 'Cancelled.'
    paused = 'PAUSED'
    countdownLabel = 'Countdown'; untilLabel = 'Until {0}'
    pomoWork = 'WORK'; pomoBreak = 'BREAK'; pomoLong = 'LONG BREAK'
    pomoLabel = 'Pomodoro - {0} {1}   (done: {2})'
    pomoFinished = 'Pomodoro finished. Completed work rounds: {0}'
    pomoShort = 'Work round done. Take a short break.'; pomoLongMsg = 'Great work. Take a long break.'
    breakOver = 'Break is over. Back to work.'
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
    updHead = "Timer {0} is available. You have {1}.`nWhat is new since your version:"
    updNow = 'Update now'; updLater = 'Not now'
    newTitle = "What's new"
    newHead = "Timer was updated from {0} to {1}.`nEverything that is new since {0}:"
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
    addMin = '+1 min'; subMin = '-1 min'
    snooze = 'Snooze {0} min'; snoozeName = 'Snooze'
    warnLeft = '{0} min left - {1}'
    grpAlerts = 'Alerts and window'
    warnBefore = 'Warn before the end (min):'
    warnTip = '0 = off. A notification shows this many minutes before the end.'
    snoozeMin = 'Snooze button (min):'
    snoozeTip = '0 = no snooze button in the message box.'
    chkTop = 'Keep the Timer window on top'
    chkRepeat = 'Repeat the alarm until the message is closed (up to 1 min)'
    todayStreak = 'Today: {0}   Streak: {1} days'
    hSpeak = 'Speak a text'; defSpeak = 'Time is up.'
    speakTip = 'SPEAK: text reads the text aloud.'
    keysTime = '+ / - = one minute more / less (Countdown and Pomodoro).'
    goalMin = 'Daily goal (min):'
    goalTip = "0 = off. Statistics shows today's time against this goal."
    todayGoal = 'Today: {0} / {1}   Streak: {2} days'
    chkAskCancel = 'Ask before cancelling a timer'
    chkCloseTray = 'Close button keeps Timer in the tray'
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
    minShort = '{0} dk'
    daysTip = 'Sadece o günlerde çalışması için günleri işaretle. Hiçbiri işaretli değilse: saat ilk geldiğinde.'
    mIdle = 'Bilgisayar kullanılmayınca'
    mNetIdle = 'İndirmeler bitince'
    idleMin = 'Dakika:'
    netKb = 'KB/sn altı:'
    idleHint = 'Timer fare ve klavye bu kadar dakika kullanılmayana kadar bekler, sonra komutu çalıştırır.'
    netHint = 'Bunu bir indirme sürerken başlat. Timer ağ bu kadar dakika bu hızın altında kalana kadar bekler, sonra komutu çalıştırır.'
    idleWaiting = '{0} dk kullanılmaması bekleniyor'
    netWaiting = 'Ağın {0} dk sakin kalması bekleniyor'
    endIdleCmd = 'Bilgisayar {0} dk kullanılmadı. Komut çalıştırılıyor.'
    endIdleNo = 'Bilgisayar {0} dk kullanılmadı. Timer durdu.'
    endNetCmd = 'Ağ {0} dk sakin kaldı. Komut çalıştırılıyor.'
    endNetNo = 'Ağ {0} dk sakin kaldı. Timer durdu.'
    tabExtra = 'Ek sayaçlar'
    exName = 'Ad:'
    exTime = 'Süre:'
    exCmd = 'Komut:'
    exAdd = 'Ekle ve başlat'
    exRemove = 'Kaldır'
    exHint = 'Bu sayaçlar ana sayaçla aynı anda çalışır. Biri bitince mesaj gösterir ve komutunu çalıştırır. Timer yeniden açılınca kaldıkları yerden devam ederler.'
    colName = 'Ad'
    colLeft = 'Kalan'
    colEnds = 'Bitiş'
    colCmd = 'Komut'
    exDone = '{0}: süre doldu.'
    exDefault = 'Sayaç {0}'
    last30 = 'Son 30 gün'
    chart7 = 'Grafik: son 7 gün'
    chart30 = 'Grafik: son 30 gün'
    sProfiles = 'Profillere göre'
    colProfile = 'Profil'
    colTimers = 'Sayaç'
    colTime = 'Süre'
    noProfile = '(profilsiz)'
    exportCsv = 'CSV olarak kaydet'
    csvSaved = "Kaydedildi:`n{0}"
    report = 'Sorun bildir'
    reportDone = "Bildirim için bir dosya masaüstüne kaydedildi:`n{0}`n`nTimer konusunda sana yardım eden kişiye gönder."
    grpMore = 'Diğer'
    chkStartup = 'Timer Windows ile başlasın (tepside)'
    chkHotkeys = 'Her yerde kısayol: Ctrl+Alt+F9 aç, F10 duraklat, F11 mini'
    melody = 'Uyarı sesi türü:'
    mel1 = 'Melodi'
    mel2 = 'Yumuşak'
    mel3 = 'Çan'
    melFile = 'Kendi ses dosyam'
    soundFile = 'Dosya seç...'
    export = 'Ayarları dışa aktar'
    import = 'Ayarları içe aktar'
    importQ = 'Ayarların ve profillerin bu dosyadakilerle değiştirilsin mi?'
    imported = 'Ayarlar ve profiller içe aktarıldı.'
    importBad = 'Bu dosya bir Timer ayar dosyası değil.'
    undoUpdate = 'Önceki sürüme dön'
    undoQ = '{0} sürümünden bir önceki sürüme dönülsün mü? Timer kapanır ve eski sürüm açılır.'
    noOld = 'Dönülecek önceki sürüm yok. Her güncellemeden sonra saklanır.'
    versions = 'Başka bir sürüm kur...'
    verText = 'Kurulacak sürümü seç. Timer kapanır ve onu açar. (Eski bir sürüm en yenisini yeniden önerebilir: Hayır de ya da güncellemeleri kapat.)'
    verInstall = 'Kur'
    updWentBack = '{0} sürümü açılmadı, Timer {1} sürümüne geri döndü. Bu sürüm bir daha kendiliğinden önerilmeyecek.'
    installedQ = "Timer bu bilgisayarda kurulu olarak da var:`n{0}`n`nBu kopya yerine kurulu Timer açılsın mı?"
    volume = 'Uyarı sesi:'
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
    statsNote = 'Kayıttan hesaplanır. Kaydı temizlemek istatistikleri sıfırlar.'
    trayOpen = "Timer'ı aç"; trayCancel = 'Zamanlayıcıyı iptal et'; trayExit = 'Çıkış'
    cancelQ = 'Zamanlayıcı iptal edilsin mi?'; cancelled = 'İptal edildi.'
    paused = 'DURAKLATILDI'
    countdownLabel = 'Geri sayım'; untilLabel = '{0} saatine kadar'
    pomoWork = 'ÇALIŞMA'; pomoBreak = 'MOLA'; pomoLong = 'UZUN MOLA'
    pomoLabel = 'Pomodoro - {0} {1}   (biten: {2})'
    pomoFinished = 'Pomodoro bitti. Tamamlanan tur: {0}'
    pomoShort = 'Çalışma turu bitti. Kısa bir mola ver.'; pomoLongMsg = 'Harika iş. Uzun bir mola ver.'
    breakOver = 'Mola bitti. İşe dönüş.'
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
    updHead = "Timer {0} çıktı. Sende {1} var.`nSenin sürümünden bu yana gelenler:"
    updNow = 'Şimdi güncelle'; updLater = 'Sonra'
    newTitle = 'Yenilikler'
    newHead = "Timer {0} sürümünden {1} sürümüne güncellendi.`n{0} sürümünden bu yana gelen her şey:"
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
    addMin = '+1 dk'; subMin = '-1 dk'
    snooze = '{0} dk ertele'; snoozeName = 'Ertele'
    warnLeft = '{0} dk kaldı - {1}'
    grpAlerts = 'Uyarılar ve pencere'
    warnBefore = 'Bitmeden önce uyar (dk):'
    warnTip = '0 = kapalı. Bitişten bu kadar dakika önce bildirim çıkar.'
    snoozeMin = 'Erteleme düğmesi (dk):'
    snoozeTip = '0 = mesaj kutusunda erteleme düğmesi olmaz.'
    chkTop = 'Timer penceresi hep üstte kalsın'
    chkRepeat = 'Mesaj kapanana kadar alarmı tekrarla (en fazla 1 dk)'
    todayStreak = 'Bugün: {0}   Seri: {1} gün'
    hSpeak = 'Yazıyı sesli oku'; defSpeak = 'Süre doldu.'
    speakTip = 'SPEAK: yazı, yazıyı sesli okur.'
    keysTime = '+ / - = bir dakika fazla / az (Geri sayım ve Pomodoro).'
    goalMin = 'Günlük hedef (dk):'
    goalTip = '0 = kapalı. İstatistik, bugünkü süreyi bu hedefle gösterir.'
    todayGoal = 'Bugün: {0} / {1}   Seri: {2} gün'
    chkAskCancel = "Timer'ı iptal etmeden önce sor"
    chkCloseTray = "Kapat düğmesi Timer'ı tepside tutsun"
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
    minShort = '{0} Min'
    daysTip = 'Tage ankreuzen, um nur an diesen Tagen zu laufen. Kein Tag: beim nächsten Mal.'
    mIdle = 'Wenn der PC nicht benutzt wird'
    mNetIdle = 'Wenn Downloads fertig sind'
    idleMin = 'Minuten:'
    netKb = 'Unter KB/s:'
    idleHint = 'Timer wartet, bis Maus und Tastatur so viele Minuten nicht benutzt werden, und führt dann den Befehl aus.'
    netHint = 'Während eines Downloads starten. Timer wartet, bis das Netzwerk so viele Minuten langsamer ist, und führt dann den Befehl aus.'
    idleWaiting = 'Warte auf {0} Min ohne Benutzung'
    netWaiting = 'Warte auf {0} Min ruhiges Netzwerk'
    endIdleCmd = 'Der PC wurde {0} Min nicht benutzt. Der Befehl wird ausgeführt.'
    endIdleNo = 'Der PC wurde {0} Min nicht benutzt. Timer angehalten.'
    endNetCmd = 'Das Netzwerk war {0} Min ruhig. Der Befehl wird ausgeführt.'
    endNetNo = 'Das Netzwerk war {0} Min ruhig. Timer angehalten.'
    tabExtra = 'Weitere Timer'
    exName = 'Name:'
    exTime = 'Zeit:'
    exCmd = 'Befehl:'
    exAdd = 'Hinzufügen und starten'
    exRemove = 'Entfernen'
    exHint = 'Diese Timer laufen gleichzeitig mit dem Haupttimer. Wenn einer endet, zeigt er eine Meldung und führt seinen Befehl aus. Sie laufen nach einem Neustart weiter.'
    colName = 'Name'
    colLeft = 'Übrig'
    colEnds = 'Ende'
    colCmd = 'Befehl'
    exDone = '{0}: Die Zeit ist um.'
    exDefault = 'Timer {0}'
    last30 = 'Letzte 30 Tage'
    chart7 = 'Diagramm: letzte 7 Tage'
    chart30 = 'Diagramm: letzte 30 Tage'
    sProfiles = 'Nach Profil'
    colProfile = 'Profil'
    colTimers = 'Timer'
    colTime = 'Zeit'
    noProfile = '(kein Profil)'
    exportCsv = 'Als CSV exportieren'
    csvSaved = "Gespeichert:`n{0}"
    report = 'Problem melden'
    reportDone = "Eine Datei für die Meldung wurde auf dem Desktop gespeichert:`n{0}`n`nSende sie an die Person, die dir hilft."
    grpMore = 'Mehr'
    chkStartup = 'Timer mit Windows starten (im Infobereich)'
    chkHotkeys = 'Tastenkürzel überall: Strg+Alt+F9 öffnen, F10 Pause, F11 Mini'
    melody = 'Alarmton:'
    mel1 = 'Melodie'
    mel2 = 'Sanft'
    mel3 = 'Glocken'
    melFile = 'Eigene Datei'
    soundFile = 'Datei wählen...'
    export = 'Einstellungen exportieren'
    import = 'Einstellungen importieren'
    importQ = 'Einstellungen und Profile durch die aus dieser Datei ersetzen?'
    imported = 'Einstellungen und Profile importiert.'
    importBad = 'Diese Datei ist keine Timer-Einstellungsdatei.'
    undoUpdate = 'Zur vorherigen Version'
    undoQ = 'Von {0} zur vorherigen Version zurück? Timer schließt sich und öffnet die alte Version.'
    noOld = 'Keine vorherige Version vorhanden. Sie wird nach jedem Update aufbewahrt.'
    versions = 'Andere Version installieren...'
    verText = 'Version zum Installieren wählen. Timer schließt sich und öffnet sie. (Eine ältere Version kann die neueste wieder anbieten: Nein wählen oder Updates ausschalten.)'
    verInstall = 'Installieren'
    updWentBack = 'Version {0} startete nicht, Timer ist zu {1} zurückgekehrt. Sie wird nicht mehr von selbst angeboten.'
    installedQ = "Timer ist auch auf diesem PC installiert:`n{0}`n`nDen installierten Timer statt dieser Kopie öffnen?"
    volume = 'Lautstärke:'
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
    statsNote = 'Aus dem Protokoll berechnet. Leeren setzt die Statistik zurück.'
    trayOpen = 'Timer öffnen'; trayCancel = 'Timer abbrechen'; trayExit = 'Beenden'
    cancelQ = 'Timer abbrechen?'; cancelled = 'Abgebrochen.'
    paused = 'PAUSIERT'
    countdownLabel = 'Countdown'; untilLabel = 'Bis {0}'
    pomoWork = 'ARBEIT'; pomoBreak = 'PAUSE'; pomoLong = 'LANGE PAUSE'
    pomoLabel = 'Pomodoro - {0} {1}   (fertig: {2})'
    pomoFinished = 'Pomodoro beendet. Abgeschlossene Runden: {0}'
    pomoShort = 'Arbeitsrunde fertig. Mach eine kurze Pause.'; pomoLongMsg = 'Gute Arbeit. Mach eine lange Pause.'
    breakOver = 'Die Pause ist vorbei. Zurück an die Arbeit.'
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
    updHead = "Timer {0} ist verfügbar. Du hast {1}.`nNeu seit deiner Version:"
    updNow = 'Jetzt aktualisieren'; updLater = 'Später'
    newTitle = 'Neuigkeiten'
    newHead = "Timer wurde von {0} auf {1} aktualisiert.`nAlles Neue seit {0}:"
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
    addMin = '+1 Min'; subMin = '-1 Min'
    snooze = '{0} Min schlummern'; snoozeName = 'Schlummern'
    warnLeft = 'Noch {0} Min - {1}'
    grpAlerts = 'Hinweise und Fenster'
    warnBefore = 'Vor dem Ende warnen (Min):'
    warnTip = '0 = aus. So viele Minuten vor dem Ende erscheint ein Hinweis.'
    snoozeMin = 'Schlummertaste (Min):'
    snoozeTip = '0 = keine Schlummertaste im Meldungsfenster.'
    chkTop = 'Timer-Fenster immer im Vordergrund'
    chkRepeat = 'Alarm wiederholen, bis die Meldung geschlossen wird (max. 1 Min)'
    todayStreak = 'Heute: {0}   Serie: {1} Tage'
    hSpeak = 'Text vorlesen'; defSpeak = 'Die Zeit ist um.'
    speakTip = 'SPEAK: Text liest den Text vor.'
    keysTime = '+ / - = eine Minute mehr / weniger (Countdown und Pomodoro).'
    goalMin = 'Tagesziel (Min):'
    goalTip = '0 = aus. Die Statistik zeigt die heutige Zeit im Vergleich zu diesem Ziel.'
    todayGoal = 'Heute: {0} / {1}   Serie: {2} Tage'
    chkAskCancel = 'Vor dem Abbrechen eines Timers fragen'
    chkCloseTray = 'Schließen-Knopf lässt Timer im Infobereich'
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
    minShort = '{0} мин'
    daysTip = 'Отметьте дни, чтобы срабатывать только в эти дни. Ни одного: в ближайший раз.'
    mIdle = 'Когда ПК не используется'
    mNetIdle = 'Когда загрузки завершатся'
    idleMin = 'Минуты:'
    netKb = 'Ниже КБ/с:'
    idleHint = 'Таймер ждёт, пока мышь и клавиатура не используются столько минут, затем выполняет команду.'
    netHint = 'Запустите во время загрузки. Таймер ждёт, пока сеть столько минут медленнее этого, затем выполняет команду.'
    idleWaiting = 'Ожидание {0} мин без использования'
    netWaiting = 'Ожидание {0} мин тихой сети'
    endIdleCmd = 'ПК не использовался {0} мин. Выполняется команда.'
    endIdleNo = 'ПК не использовался {0} мин. Таймер остановлен.'
    endNetCmd = 'Сеть была тихой {0} мин. Выполняется команда.'
    endNetNo = 'Сеть была тихой {0} мин. Таймер остановлен.'
    tabExtra = 'Доп. таймеры'
    exName = 'Имя:'
    exTime = 'Время:'
    exCmd = 'Команда:'
    exAdd = 'Добавить и запустить'
    exRemove = 'Удалить'
    exHint = 'Эти таймеры работают одновременно с основным. Когда один заканчивается, он показывает сообщение и выполняет свою команду. После перезапуска они продолжаются.'
    colName = 'Имя'
    colLeft = 'Осталось'
    colEnds = 'Конец'
    colCmd = 'Команда'
    exDone = '{0}: время вышло.'
    exDefault = 'Таймер {0}'
    last30 = 'Последние 30 дней'
    chart7 = 'График: 7 дней'
    chart30 = 'График: 30 дней'
    sProfiles = 'По профилям'
    colProfile = 'Профиль'
    colTimers = 'Таймеры'
    colTime = 'Время'
    noProfile = '(без профиля)'
    exportCsv = 'Экспорт в CSV'
    csvSaved = "Сохранено:`n{0}"
    report = 'Сообщить о проблеме'
    reportDone = "Файл для сообщения сохранён на рабочем столе:`n{0}`n`nОтправьте его тому, кто вам помогает."
    grpMore = 'Ещё'
    chkStartup = 'Запускать Timer с Windows (в трее)'
    chkHotkeys = 'Горячие клавиши везде: Ctrl+Alt+F9 открыть, F10 пауза, F11 мини'
    melody = 'Звук сигнала:'
    mel1 = 'Мелодия'
    mel2 = 'Мягкий'
    mel3 = 'Колокола'
    melFile = 'Свой файл'
    soundFile = 'Выбрать файл...'
    export = 'Экспорт настроек'
    import = 'Импорт настроек'
    importQ = 'Заменить настройки и профили данными из этого файла?'
    imported = 'Настройки и профили импортированы.'
    importBad = 'Этот файл не является файлом настроек Timer.'
    undoUpdate = 'Вернуться к прошлой версии'
    undoQ = 'Вернуться с {0} на прошлую версию? Timer закроется и откроет старую.'
    noOld = 'Нет прошлой версии. Она сохраняется после каждого обновления.'
    versions = 'Установить другую версию...'
    verText = 'Выберите версию. Timer закроется и откроет её. (Старая версия может снова предложить новую: ответьте Нет или отключите обновления.)'
    verInstall = 'Установить'
    updWentBack = 'Версия {0} не запустилась, Timer вернулся к {1}. Она больше не будет предлагаться сама.'
    installedQ = "Timer также установлен на этом ПК:`n{0}`n`nОткрыть установленный Timer вместо этой копии?"
    volume = 'Громкость:'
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
    statsNote = 'Считается по журналу. Очистка журнала сбрасывает статистику.'
    trayOpen = 'Открыть Timer'; trayCancel = 'Отменить таймер'; trayExit = 'Выход'
    cancelQ = 'Отменить таймер?'; cancelled = 'Отменено.'
    paused = 'ПАУЗА'
    countdownLabel = 'Обратный отсчёт'; untilLabel = 'До {0}'
    pomoWork = 'РАБОТА'; pomoBreak = 'ПЕРЕРЫВ'; pomoLong = 'ДЛИННЫЙ ПЕРЕРЫВ'
    pomoLabel = 'Помодоро - {0} {1}   (готово: {2})'
    pomoFinished = 'Помодоро завершено. Рабочих циклов: {0}'
    pomoShort = 'Рабочий цикл завершён. Сделайте короткий перерыв.'; pomoLongMsg = 'Отличная работа. Сделайте длинный перерыв.'
    breakOver = 'Перерыв окончен. Пора за работу.'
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
    updHead = "Доступен Timer {0}. У вас {1}.`nНовое с вашей версии:"
    updNow = 'Обновить'; updLater = 'Позже'
    newTitle = 'Что нового'
    newHead = "Timer обновлён с {0} до {1}.`nВсё новое с версии {0}:"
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
    addMin = '+1 мин'; subMin = '-1 мин'
    snooze = 'Отложить на {0} мин'; snoozeName = 'Отложено'
    warnLeft = 'Осталось {0} мин - {1}'
    grpAlerts = 'Уведомления и окно'
    warnBefore = 'Предупредить до конца (мин):'
    warnTip = '0 = выкл. Уведомление появится за столько минут до конца.'
    snoozeMin = 'Кнопка «Отложить» (мин):'
    snoozeTip = '0 = без кнопки «Отложить» в окне сообщения.'
    chkTop = 'Окно Timer поверх всех окон'
    chkRepeat = 'Повторять сигнал, пока сообщение не закрыто (до 1 мин)'
    todayStreak = 'Сегодня: {0}   Серия: {1} дн.'
    hSpeak = 'Прочитать текст вслух'; defSpeak = 'Время вышло.'
    speakTip = 'SPEAK: текст — читает текст вслух.'
    keysTime = '+ / - = на минуту больше / меньше (обратный отсчёт и Pomodoro).'
    goalMin = 'Цель на день (мин):'
    goalTip = '0 = выкл. Статистика показывает время за сегодня рядом с этой целью.'
    todayGoal = 'Сегодня: {0} / {1}   Серия: {2} дн.'
    chkAskCancel = 'Спрашивать перед отменой таймера'
    chkCloseTray = 'Кнопка «Закрыть» оставляет Timer в трее'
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
    minShort = '{0} 分钟'
    daysTip = '勾选星期几，只在这些天运行。都不勾选：下次到点时运行。'
    mIdle = '电脑无人使用时'
    mNetIdle = '下载完成时'
    idleMin = '分钟：'
    netKb = '低于 KB/s：'
    idleHint = '计时器会等待鼠标和键盘这么多分钟没有使用，然后运行命令。'
    netHint = '在下载进行时启动。计时器会等待网络在这么多分钟内低于此速度，然后运行命令。'
    idleWaiting = '等待 {0} 分钟无人使用'
    netWaiting = '等待网络安静 {0} 分钟'
    endIdleCmd = '电脑已 {0} 分钟无人使用。正在运行命令。'
    endIdleNo = '电脑已 {0} 分钟无人使用。计时器已停止。'
    endNetCmd = '网络已安静 {0} 分钟。正在运行命令。'
    endNetNo = '网络已安静 {0} 分钟。计时器已停止。'
    tabExtra = '更多计时'
    exName = '名称：'
    exTime = '时间：'
    exCmd = '命令：'
    exAdd = '添加并开始'
    exRemove = '删除'
    exHint = '这些计时器与主计时器同时运行。结束时会显示消息并运行其命令。重新打开 Timer 后会继续。'
    colName = '名称'
    colLeft = '剩余'
    colEnds = '结束'
    colCmd = '命令'
    exDone = '{0}：时间到。'
    exDefault = '计时 {0}'
    last30 = '最近 30 天'
    chart7 = '图表：最近 7 天'
    chart30 = '图表：最近 30 天'
    sProfiles = '按配置'
    colProfile = '配置'
    colTimers = '次数'
    colTime = '时长'
    noProfile = '（无配置）'
    exportCsv = '导出为 CSV'
    csvSaved = "已保存：`n{0}"
    report = '报告问题'
    reportDone = "报告文件已保存到桌面：`n{0}`n`n请发给帮助你的人。"
    grpMore = '更多'
    chkStartup = '随 Windows 启动 Timer（在托盘中）'
    chkHotkeys = '全局快捷键：Ctrl+Alt+F9 打开，F10 暂停，F11 迷你'
    melody = '提醒声音：'
    mel1 = '旋律'
    mel2 = '柔和'
    mel3 = '钟声'
    melFile = '自己的声音文件'
    soundFile = '选择文件...'
    export = '导出设置'
    import = '导入设置'
    importQ = '用此文件中的设置和配置替换当前的？'
    imported = '设置和配置已导入。'
    importBad = '此文件不是 Timer 设置文件。'
    undoUpdate = '回到上一版本'
    undoQ = '从 {0} 回到上一版本？Timer 会关闭并打开旧版本。'
    noOld = '没有可回退的上一版本。每次更新后会保留。'
    versions = '安装其他版本...'
    verText = '选择要安装的版本。Timer 会关闭并打开它。（旧版本可能再次提示最新版：选否或关闭更新。）'
    verInstall = '安装'
    updWentBack = '版本 {0} 无法启动，Timer 已回到 {1}。之后不会再自动提示该版本。'
    installedQ = "此电脑上也安装了 Timer：`n{0}`n`n打开已安装的 Timer 而不是此副本？"
    volume = '提醒音量：'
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
    statsNote = '根据日志统计。清除日志会重置统计。'
    trayOpen = '打开 Timer'; trayCancel = '取消计时'; trayExit = '退出'
    cancelQ = '取消计时？'; cancelled = '已取消。'
    paused = '已暂停'
    countdownLabel = '倒计时'; untilLabel = '直到 {0}'
    pomoWork = '工作'; pomoBreak = '休息'; pomoLong = '长休息'
    pomoLabel = '番茄钟 - {0} {1}   （已完成：{2}）'
    pomoFinished = '番茄钟结束。完成的工作轮数：{0}'
    pomoShort = '一轮工作完成。短暂休息一下。'; pomoLongMsg = '干得好。好好休息一下。'
    breakOver = '休息结束。回去工作吧。'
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
    updHead = "Timer {0} 已发布。你的版本是 {1}。`n自你的版本以来的新内容："
    updNow = '立即更新'; updLater = '以后'
    newTitle = '新内容'
    newHead = "Timer 已从 {0} 更新到 {1}。`n自 {0} 以来的所有新内容："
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
    addMin = '+1 分钟'; subMin = '-1 分钟'
    snooze = '{0} 分钟后再提醒'; snoozeName = '稍后提醒'
    warnLeft = '还剩 {0} 分钟 - {1}'
    grpAlerts = '提醒和窗口'
    warnBefore = '结束前提醒（分钟）：'
    warnTip = '0 = 关闭。在结束前这么多分钟显示通知。'
    snoozeMin = '稍后提醒按钮（分钟）：'
    snoozeTip = '0 = 消息框中没有稍后提醒按钮。'
    chkTop = 'Timer 窗口始终置顶'
    chkRepeat = '重复闹铃直到关闭消息（最多 1 分钟）'
    todayStreak = '今天：{0}   连续：{1} 天'
    hSpeak = '朗读文字'; defSpeak = '时间到。'
    speakTip = 'SPEAK: 文字 会朗读这段文字。'
    keysTime = '+ / - = 多一分钟 / 少一分钟（倒计时和番茄钟）。'
    goalMin = '每日目标（分钟）：'
    goalTip = '0 = 关闭。统计会显示今天的时间和这个目标。'
    todayGoal = '今天：{0} / {1}   连续：{2} 天'
    chkAskCancel = '取消计时器前询问'
    chkCloseTray = '关闭按钮让 Timer 留在托盘中'
}
es = @{
    tabTimer = 'Temporizador'; tabStats = 'Estadísticas'; tabLog = 'Registro'; tabAbout = 'Acerca de'
    ready = 'Listo.'; mode = 'Modo:'
    mCountdown = 'Cuenta atrás'; mClock = 'A una hora'; mPomo = 'Pomodoro'; mStopwatch = 'Cronómetro'; mProcess = 'Cuando se cierre un programa'
    hours = 'horas'; minutes = 'minutos'; seconds = 'segundos'
    clockHint = 'Se ejecuta a esta hora (mañana si ya ha pasado)'
    pWork = 'Trabajo (min)'; pBreak = 'Pausa (min)'; pLong = 'Pausa larga'; pRounds = 'Rondas (0 = sin fin)'
    lapItem = 'Vuelta {0}    {1}    (+{2})'
    procLabel = 'Programa:'; procRefresh = 'Actualizar'
    procHint = 'Timer espera a que este programa se cierre y luego ejecuta el comando.'
    mProcStart = 'Cuando se inicie un programa'
    procStartHint = 'Timer espera a que este programa se inicie (una copia nueva) y luego ejecuta el comando.'
    procStartWaiting = 'Esperando a que se inicie {0}'
    endPStartCmd = '{0} se ha iniciado. Ejecutando el comando.'; endPStartNo = '{0} se ha iniciado. Timer detenido.'
    chkAwake = 'Mantener el PC despierto mientras funciona un temporizador'
    minShort = '{0} min'
    daysTip = 'Marca días para que solo se ejecute esos días. Sin días marcados: la próxima vez que llegue.'
    mIdle = 'Cuando el PC no se use'
    mNetIdle = 'Cuando terminen las descargas'
    idleMin = 'Minutos:'
    netKb = 'Menos de KB/s:'
    idleHint = 'Timer espera a que el ratón y el teclado no se usen durante estos minutos y luego ejecuta el comando.'
    netHint = 'Inícialo durante una descarga. Timer espera a que la red vaya más lenta que esto durante estos minutos y luego ejecuta el comando.'
    idleWaiting = 'Esperando {0} min sin uso'
    netWaiting = 'Esperando {0} min de red tranquila'
    endIdleCmd = 'El PC no se usó durante {0} min. Ejecutando el comando.'
    endIdleNo = 'El PC no se usó durante {0} min. Timer detenido.'
    endNetCmd = 'La red estuvo tranquila durante {0} min. Ejecutando el comando.'
    endNetNo = 'La red estuvo tranquila durante {0} min. Timer detenido.'
    tabExtra = 'Más temporizadores'
    exName = 'Nombre:'
    exTime = 'Tiempo:'
    exCmd = 'Comando:'
    exAdd = 'Añadir e iniciar'
    exRemove = 'Quitar'
    exHint = 'Estos temporizadores funcionan a la vez que el principal. Cuando uno termina, muestra un mensaje y ejecuta su comando. Siguen después de volver a abrir Timer.'
    colName = 'Nombre'
    colLeft = 'Queda'
    colEnds = 'Termina'
    colCmd = 'Comando'
    exDone = '{0}: se acabó el tiempo.'
    exDefault = 'Temporizador {0}'
    last30 = 'Últimos 30 días'
    chart7 = 'Gráfico: últimos 7 días'
    chart30 = 'Gráfico: últimos 30 días'
    sProfiles = 'Por perfil'
    colProfile = 'Perfil'
    colTimers = 'Temporizadores'
    colTime = 'Tiempo'
    noProfile = '(sin perfil)'
    exportCsv = 'Exportar a CSV'
    csvSaved = "Guardado:`n{0}"
    report = 'Informar de un problema'
    reportDone = "Se guardó un archivo para el informe en tu escritorio:`n{0}`n`nEnvíalo a quien te ayude con Timer."
    grpMore = 'Más'
    chkStartup = 'Iniciar Timer con Windows (en la bandeja)'
    chkHotkeys = 'Atajos en todas partes: Ctrl+Alt+F9 abrir, F10 pausa, F11 mini'
    melody = 'Sonido de alarma:'
    mel1 = 'Melodía'
    mel2 = 'Suave'
    mel3 = 'Campanas'
    melFile = 'Archivo de sonido propio'
    soundFile = 'Elegir archivo...'
    export = 'Exportar ajustes'
    import = 'Importar ajustes'
    importQ = '¿Reemplazar tus ajustes y perfiles por los de este archivo?'
    imported = 'Ajustes y perfiles importados.'
    importBad = 'Este archivo no es un archivo de ajustes de Timer.'
    undoUpdate = 'Volver a la versión anterior'
    undoQ = '¿Volver de {0} a la versión anterior? Timer se cierra y abre la versión antigua.'
    noOld = 'No hay ninguna versión anterior a la que volver. Se guarda después de cada actualización.'
    versions = 'Instalar otra versión...'
    verText = 'Elige la versión que quieres instalar. Timer se cierra y la abre. (Una versión antigua puede ofrecer de nuevo la más reciente: di No o desactiva las actualizaciones.)'
    verInstall = 'Instalar'
    updWentBack = 'La versión {0} no se inició, así que Timer volvió a {1}. No se volverá a ofrecer por sí sola.'
    installedQ = "Timer también está instalado en este PC:`n{0}`n`n¿Abrir el Timer instalado en lugar de esta copia?"
    volume = 'Volumen de alarma:'
    chkWake = 'Despertar el PC cuando se acabe el tiempo'
    wakeTip = 'Solo funciona si los temporizadores de reactivación están permitidos en las opciones de energía de Windows. No desde la hibernación ni con el PC apagado.'
    cmdLabel = 'Comando al acabarse el tiempo (vacío = solo avisar):'; cmdHelper = 'Ayuda CMD...'
    chkTray = 'Minimizar a la bandeja (segundo plano)'; chkPopup = 'Mensaje al acabarse el tiempo'
    grpProfile = 'Perfiles'; profChoose = '(elige un perfil)'; saveAs = 'Guardar como...'; delete = 'Eliminar'
    start = 'Iniciar'; pause = 'Pausa'; resume = 'Seguir'; lap = 'Vuelta'; cancel = 'Cancelar'; stop = 'Parar'; mini = 'Mini'
    keys = "Teclas: P = pausa / seguir, L = vuelta, Esc = cancelar.`nMini: ventana pequeña siempre encima. Doble clic para volver."
    logRefresh = 'Actualizar'; logClear = 'Borrar registro'; logOpen = 'Abrir en el Bloc de notas'
    logInfo = 'Lo más reciente primero. Tamaño: {0} bytes'; logEmpty = 'El registro está vacío.'
    lfAll = 'Todo'; lfNoDebug = 'Sin detalles'; lfTimers = 'Solo temporizadores'; lfWarn = 'Solo problemas'
    abort = 'Cancelar apagado'; abortHelp = 'Detiene un apagado o reinicio que inició un temporizador.'
    restore = 'Restaurar ajustes'; restoreHelp = 'Vuelve a los ajustes que usabas antes del último inicio.'
    folder = 'Abrir carpeta'; folderHelp = 'Abre la carpeta donde están Timer y sus archivos.'
    del = 'Eliminar Timer'; delHelp = 'Elimina Timer, los ajustes, los perfiles y el registro. No se puede deshacer.'
    language = 'Idioma:'; dark = 'Tema oscuro'
    period = 'Periodo:'; thisWeek = 'Esta semana'; thisMonth = 'Este mes'; allTime = 'Siempre'
    sTimers = 'Temporizadores completados'; sTimerTime = 'Tiempo de temporizador'; sPomo = 'Rondas Pomodoro'
    sFocus = 'Concentración (Pomodoro)'; sSw = 'Tiempo de cronómetro'; sCancel = 'Temporizadores cancelados'
    statsNote = 'Se cuenta a partir del registro. Al borrar el registro se reinician las estadísticas.'
    trayOpen = 'Abrir Timer'; trayCancel = 'Cancelar temporizador'; trayExit = 'Salir'
    cancelQ = '¿Cancelar el temporizador?'; cancelled = 'Cancelado.'
    paused = 'EN PAUSA'
    countdownLabel = 'Cuenta atrás'; untilLabel = 'Hasta las {0}'
    pomoWork = 'TRABAJO'; pomoBreak = 'PAUSA'; pomoLong = 'PAUSA LARGA'
    pomoLabel = 'Pomodoro - {0} {1}   (hechas: {2})'
    pomoFinished = 'Pomodoro terminado. Rondas de trabajo completadas: {0}'
    pomoShort = 'Ronda de trabajo hecha. Toma una pausa corta.'; pomoLongMsg = 'Buen trabajo. Toma una pausa larga.'
    breakOver = 'Se acabó la pausa. A trabajar.'
    swRunning = 'Cronómetro'; swStopped = 'Cronómetro parado: {0}'
    procWaiting = 'Esperando a que se cierre {0}'; procNotRunning = '{0} no se está ejecutando. Inicia el programa primero.'
    procEnter = 'Elige o escribe el nombre de un programa.'
    needTime = 'Pon un tiempo mayor que 0 segundos.'
    runningClose = 'Hay un temporizador en marcha. ¿Cerrar de todos modos?'; stopFirst = 'Detén primero el temporizador.'
    noBackup = 'Todavía no hay copia de ajustes anteriores.'; restoreQ = '¿Restaurar los ajustes anteriores?'
    restored = 'Ajustes anteriores restaurados.'
    profName = 'Nombre del perfil:'; saveProfile = 'Guardar perfil'; overwriteQ = "¿Sobrescribir el perfil '{0}'?"
    deleteProfQ = "¿Eliminar el perfil '{0}'?"; profSaved = 'Perfil guardado: {0}'; profLoaded = 'Perfil cargado: {0}'
    profNo = 'Los ajustes de Pomodoro y Cronómetro se guardan solos. Los perfiles son para los otros modos.'
    shutCancelled = 'Apagado programado cancelado.'; noShutdown = 'No había ningún apagado programado.'
    clearLogQ = '¿Borrar todo el registro?'
    deleteQ = "Esto elimina Timer de esta carpeta:`n{0}`n`nEl programa, tus ajustes, tus perfiles y el registro desaparecerán. Esta acción no se puede deshacer.`n`n¿Seguro?"
    deleted = "Vale... Timer se ha eliminado. :'("
    trayBalloon = 'Timer sigue funcionando aquí. Haz doble clic en este icono para abrirlo.'
    helperTitle = 'Ayuda CMD'; helperQ = '¿Qué debe pasar cuando se acabe el tiempo?'
    hLink = 'Abrir un enlace'; hFile = 'Ejecutar un archivo'; hKill = 'Cerrar un programa'; hLoop = 'Reiniciar el temporizador (bucle)'
    hSleep = 'Suspender'; hPower = 'Apagar / reiniciar'; hMsg = 'Mensaje'; hLock = 'Bloquear el PC'
    browse = 'Examinar...'; pShut = 'Apagar'; pRestart = 'Reiniciar'; pLogout = 'Cerrar sesión'; extraSec = 's extra:'
    useCmd = 'Usar comando'; errLink = 'Escribe un enlace.'; errFile = 'Archivo no encontrado.'; errProc = 'Escribe el nombre de un programa.'
    defMsg = 'Se acabó el tiempo.'; ok = 'Aceptar'
    aInfo = 'INFORMACIÓN DE TIMER'; aVersion = 'Versión actual'; aVDate = 'Fecha de la versión'
    aPDate = 'Fecha de publicación del programa'; aUser = 'Usuario actual'; aFolder = 'Carpeta de Timer'
    aProfiles = 'Perfiles'; aLog = 'Tamaño del registro'; bytes = 'bytes'
    tabTools = 'Ajustes'
    grpSettings = 'General'
    chkSound = 'Melodía de alarma al acabarse el tiempo'
    lapHint = 'Pulsa Vuelta (L) para guardar una vuelta.'
    endTimeCmd = 'Se acabó el tiempo. Ejecutando el comando.'
    endTimeNo = 'Se acabó el tiempo. Timer detenido.'
    endClockCmd = 'Son las {0}. Ejecutando el comando.'
    endClockNo = 'Son las {0}. Timer detenido.'
    endProcCmd = '{0} se ha cerrado. Ejecutando el comando.'
    endProcNo = '{0} se ha cerrado. Timer detenido.'
    endLoop = 'Se acabó el tiempo. Empezando de nuevo.'
    chkBeep = 'Tiempo en rojo los últimos 10 segundos'
    chkUpdates = 'Buscar actualizaciones al iniciar'
    btnUpdate = 'Buscar actualizaciones ahora'
    updHead = "Timer {0} está disponible. Tienes la {1}.`nNovedades desde tu versión:"
    updNow = 'Actualizar ahora'; updLater = 'Ahora no'
    newTitle = 'Novedades'
    newHead = "Timer se actualizó de {0} a {1}.`nTodo lo nuevo desde la {0}:"
    updLatest = 'Tienes la última versión ({0}).'
    updFailed = "No se pudo buscar actualizaciones.`n`n{0}"
    updDownloading = 'Descargando Timer {0}...'
    updNoFile = 'No se encontró el archivo de actualización en la versión publicada.'
    updBadHash = 'El archivo descargado no coincide con la versión publicada (SHA-256). No se instaló.'
    hAppend = 'Añadir después del comando actual (;;)'
    chkGame = 'Modo juego: sin mensajes en juegos a pantalla completa'
    gameTip = "Solo cuenta la pantalla completa real (exclusiva).`nLa pantalla completa en ventana o sin bordes no cuenta."
    accent = 'Color de acento:'
    acTeal = 'Verde azulado'
    acBlue = 'Azul'
    acGreen = 'Verde'
    acOrange = 'Naranja'
    acPink = 'Rosa'
    acPurple = 'Morado'
    grpMini = 'Modo mini'
    miniSize = 'Tamaño:'
    sizeS = 'Pequeño'
    sizeM = 'Mediano'
    sizeL = 'Grande'
    miniOpacity = 'Opacidad:'
    miniClick = 'Clic a través (abre Timer desde el icono de la bandeja)'
    install = 'Instalar Timer'
    installHelp = 'Añade Timer al menú Inicio y a las aplicaciones de Windows, donde se puede desinstalar.'
    installed = 'Instalado'
    installedHelp = 'Timer está instalado en {0}'
    installExeOnly = 'Solo se puede instalar Timer.exe.'
    setupTitle = 'Instalación de Timer'
    setupText = "¿Instalar Timer {0} para este usuario?`n`nCarpeta: {1}"
    setupDesktop = 'Crear un acceso directo en el escritorio'
    setupInstall = 'Instalar'
    setupDone = 'Timer está instalado. Lo encontrarás en el menú Inicio.'
    setupFailed = "La instalación falló.`n`n{0}"
    uninstallQ = "¿Desinstalar Timer?`n`nSe eliminarán el programa, tus ajustes, tus perfiles y el registro."
    uninstalled = 'Timer se ha desinstalado.'
    closeTimerFirst = 'Timer está abierto. Ciérralo primero y vuelve a intentarlo.'
    cmdTip = "Varios comandos: pon ;; entre ellos.`nEjemplo: MSG: Hecho ;; shutdown /s /t 60`nLOOP vuelve a iniciar el temporizador."
    addMin = '+1 min'; subMin = '-1 min'
    snooze = 'Posponer {0} min'; snoozeName = 'Pospuesto'
    warnLeft = 'Quedan {0} min - {1}'
    grpAlerts = 'Avisos y ventana'
    warnBefore = 'Avisar antes del final (min):'
    warnTip = '0 = desactivado. Aparece un aviso estos minutos antes del final.'
    snoozeMin = 'Botón posponer (min):'
    snoozeTip = '0 = sin botón posponer en el mensaje.'
    chkTop = 'Ventana de Timer siempre encima'
    chkRepeat = 'Repetir la alarma hasta cerrar el mensaje (máx. 1 min)'
    todayStreak = 'Hoy: {0}   Racha: {1} días'
    hSpeak = 'Leer un texto en voz alta'; defSpeak = 'Se acabó el tiempo.'
    speakTip = 'SPEAK: texto lee el texto en voz alta.'
    keysTime = '+ / - = un minuto más / menos (Cuenta atrás y Pomodoro).'
    goalMin = 'Objetivo diario (min):'
    goalTip = '0 = desactivado. Estadísticas muestra el tiempo de hoy frente a este objetivo.'
    todayGoal = 'Hoy: {0} / {1}   Racha: {2} días'
    chkAskCancel = 'Preguntar antes de cancelar un temporizador'
    chkCloseTray = 'El botón Cerrar deja Timer en la bandeja'
}
fr = @{
    tabTimer = 'Minuteur'; tabStats = 'Statistiques'; tabLog = 'Journal'; tabAbout = 'À propos'
    ready = 'Prêt.'; mode = 'Mode :'
    mCountdown = 'Compte à rebours'; mClock = 'À une heure'; mPomo = 'Pomodoro'; mStopwatch = 'Chronomètre'; mProcess = 'Quand un programme se ferme'
    hours = 'heures'; minutes = 'minutes'; seconds = 'secondes'
    clockHint = "S'exécute à cette heure (demain si elle est passée)"
    pWork = 'Travail (min)'; pBreak = 'Pause (min)'; pLong = 'Longue pause'; pRounds = 'Tours (0 = sans fin)'
    lapItem = 'Tour {0}    {1}    (+{2})'
    procLabel = 'Programme :'; procRefresh = 'Actualiser'
    procHint = 'Timer attend que ce programme se ferme, puis exécute la commande.'
    mProcStart = 'Quand un programme démarre'
    procStartHint = 'Timer attend que ce programme démarre (une nouvelle copie), puis exécute la commande.'
    procStartWaiting = 'En attente du démarrage de {0}'
    endPStartCmd = '{0} a démarré. Exécution de la commande.'; endPStartNo = '{0} a démarré. Timer arrêté.'
    chkAwake = "Garder le PC éveillé pendant qu'un minuteur tourne"
    minShort = '{0} min'
    daysTip = "Coche des jours pour n'exécuter que ces jours-là. Aucun jour coché : la prochaine fois que l'heure arrive."
    mIdle = "Quand le PC n'est pas utilisé"
    mNetIdle = 'Quand les téléchargements sont finis'
    idleMin = 'Minutes :'
    netKb = 'Sous Ko/s :'
    idleHint = 'Timer attend que la souris et le clavier ne soient pas utilisés pendant ces minutes, puis exécute la commande.'
    netHint = 'Lance-le pendant un téléchargement. Timer attend que le réseau soit plus lent que cela pendant ces minutes, puis exécute la commande.'
    idleWaiting = 'En attente de {0} min sans utilisation'
    netWaiting = 'En attente de {0} min de réseau calme'
    endIdleCmd = "Le PC n'a pas été utilisé pendant {0} min. Exécution de la commande."
    endIdleNo = "Le PC n'a pas été utilisé pendant {0} min. Timer arrêté."
    endNetCmd = 'Le réseau est resté calme pendant {0} min. Exécution de la commande.'
    endNetNo = 'Le réseau est resté calme pendant {0} min. Timer arrêté.'
    tabExtra = 'Autres minuteurs'
    exName = 'Nom :'
    exTime = 'Durée :'
    exCmd = 'Commande :'
    exAdd = 'Ajouter et démarrer'
    exRemove = 'Retirer'
    exHint = "Ces minuteurs tournent en même temps que le minuteur principal. Quand l'un se termine, il affiche un message et exécute sa commande. Ils continuent après la réouverture de Timer."
    colName = 'Nom'
    colLeft = 'Reste'
    colEnds = 'Fin'
    colCmd = 'Commande'
    exDone = '{0} : le temps est écoulé.'
    exDefault = 'Minuteur {0}'
    last30 = '30 derniers jours'
    chart7 = 'Graphique : 7 derniers jours'
    chart30 = 'Graphique : 30 derniers jours'
    sProfiles = 'Par profil'
    colProfile = 'Profil'
    colTimers = 'Minuteurs'
    colTime = 'Durée'
    noProfile = '(sans profil)'
    exportCsv = 'Exporter en CSV'
    csvSaved = "Enregistré :`n{0}"
    report = 'Signaler un problème'
    reportDone = "Un fichier pour le rapport a été enregistré sur ton bureau :`n{0}`n`nEnvoie-le à la personne qui t'aide avec Timer."
    grpMore = 'Plus'
    chkStartup = 'Démarrer Timer avec Windows (zone de notification)'
    chkHotkeys = 'Raccourcis partout : Ctrl+Alt+F9 ouvrir, F10 pause, F11 mini'
    melody = "Son d'alarme :"
    mel1 = 'Mélodie'
    mel2 = 'Doux'
    mel3 = 'Cloches'
    melFile = 'Fichier son personnel'
    soundFile = 'Choisir un fichier...'
    export = 'Exporter les réglages'
    import = 'Importer les réglages'
    importQ = 'Remplacer tes réglages et profils par ceux de ce fichier ?'
    imported = 'Réglages et profils importés.'
    importBad = "Ce fichier n'est pas un fichier de réglages de Timer."
    undoUpdate = 'Revenir à la version précédente'
    undoQ = "Revenir de {0} à la version d'avant ? Timer se ferme et ouvre l'ancienne version."
    noOld = "Il n'y a pas de version précédente. Elle est gardée après chaque mise à jour."
    versions = 'Installer une autre version...'
    verText = "Choisis la version à installer. Timer se ferme et l'ouvre. (Une ancienne version peut proposer à nouveau la plus récente : réponds Non ou désactive les mises à jour.)"
    verInstall = 'Installer'
    updWentBack = "La version {0} n'a pas démarré, Timer est donc revenu à la {1}. Elle ne sera plus proposée d'elle-même."
    installedQ = "Timer est aussi installé sur ce PC :`n{0}`n`nOuvrir le Timer installé au lieu de cette copie ?"
    volume = "Volume de l'alarme :"
    chkWake = 'Réveiller le PC quand le temps est écoulé'
    wakeTip = "Ne fonctionne que si les minuteurs de réveil sont autorisés dans les options d'alimentation de Windows. Pas depuis la veille prolongée ni PC éteint."
    cmdLabel = 'Commande à la fin du temps (vide = seulement prévenir) :'; cmdHelper = 'Aide CMD...'
    chkTray = 'Réduire dans la zone de notification'; chkPopup = 'Message à la fin du temps'
    grpProfile = 'Profils'; profChoose = '(choisir un profil)'; saveAs = 'Enregistrer sous...'; delete = 'Supprimer'
    start = 'Démarrer'; pause = 'Pause'; resume = 'Reprendre'; lap = 'Tour'; cancel = 'Annuler'; stop = 'Arrêter'; mini = 'Mini'
    keys = "Touches : P = pause / reprendre, L = tour, Échap = annuler.`nMini : petite fenêtre au premier plan. Double-clic pour revenir."
    logRefresh = 'Actualiser'; logClear = 'Effacer le journal'; logOpen = 'Ouvrir dans le Bloc-notes'
    logInfo = 'Plus récent en premier. Taille : {0} octets'; logEmpty = 'Le journal est vide.'
    lfAll = 'Tout'; lfNoDebug = 'Sans détails'; lfTimers = 'Minuteurs seulement'; lfWarn = 'Problèmes seulement'
    abort = "Annuler l'arrêt"; abortHelp = 'Stoppe un arrêt ou un redémarrage lancé par un minuteur.'
    restore = 'Restaurer les réglages'; restoreHelp = 'Revient aux réglages utilisés avant le dernier démarrage.'
    folder = 'Ouvrir le dossier'; folderHelp = 'Ouvre le dossier où se trouvent Timer et ses fichiers.'
    del = 'Supprimer Timer'; delHelp = 'Supprime Timer, les réglages, les profils et le journal. Irréversible.'
    language = 'Langue :'; dark = 'Thème sombre'
    period = 'Période :'; thisWeek = 'Cette semaine'; thisMonth = 'Ce mois-ci'; allTime = 'Depuis toujours'
    sTimers = 'Minuteurs terminés'; sTimerTime = 'Durée des minuteurs'; sPomo = 'Tours Pomodoro'
    sFocus = 'Concentration (Pomodoro)'; sSw = 'Durée du chronomètre'; sCancel = 'Minuteurs annulés'
    statsNote = 'Compté à partir du journal. Effacer le journal remet les statistiques à zéro.'
    trayOpen = 'Ouvrir Timer'; trayCancel = 'Annuler le minuteur'; trayExit = 'Quitter'
    cancelQ = 'Annuler le minuteur ?'; cancelled = 'Annulé.'
    paused = 'EN PAUSE'
    countdownLabel = 'Compte à rebours'; untilLabel = "Jusqu'à {0}"
    pomoWork = 'TRAVAIL'; pomoBreak = 'PAUSE'; pomoLong = 'LONGUE PAUSE'
    pomoLabel = 'Pomodoro - {0} {1}   (faits : {2})'
    pomoFinished = 'Pomodoro terminé. Tours de travail faits : {0}'
    pomoShort = 'Tour de travail fini. Fais une courte pause.'; pomoLongMsg = 'Beau travail. Fais une longue pause.'
    breakOver = 'La pause est finie. Au travail.'
    swRunning = 'Chronomètre'; swStopped = 'Chronomètre arrêté : {0}'
    procWaiting = 'En attente de la fermeture de {0}'; procNotRunning = "{0} ne tourne pas. Lance d'abord le programme."
    procEnter = "Choisis ou tape le nom d'un programme."
    needTime = 'Indique une durée supérieure à 0 seconde.'
    runningClose = 'Un minuteur tourne. Fermer quand même ?'; stopFirst = "Arrête d'abord le minuteur."
    noBackup = "Il n'y a pas encore de sauvegarde des anciens réglages."; restoreQ = 'Restaurer les réglages précédents ?'
    restored = 'Réglages précédents restaurés.'
    profName = 'Nom du profil :'; saveProfile = 'Enregistrer le profil'; overwriteQ = "Remplacer le profil '{0}' ?"
    deleteProfQ = "Supprimer le profil '{0}' ?"; profSaved = 'Profil enregistré : {0}'; profLoaded = 'Profil chargé : {0}'
    profNo = 'Les réglages Pomodoro et Chronomètre sont enregistrés automatiquement. Les profils servent aux autres modes.'
    shutCancelled = 'Arrêt programmé annulé.'; noShutdown = "Aucun arrêt n'était programmé."
    clearLogQ = 'Effacer tout le journal ?'
    deleteQ = "Ceci supprime Timer de ce dossier :`n{0}`n`nLe programme, tes réglages, tes profils et le journal disparaîtront. Cette action est irréversible.`n`nEn es-tu sûr ?"
    deleted = "Bon... Timer est supprimé. :'("
    trayBalloon = "Timer tourne toujours ici. Double-clique sur cette icône pour l'ouvrir."
    helperTitle = 'Aide CMD'; helperQ = 'Que doit-il se passer à la fin du temps ?'
    hLink = 'Ouvrir un lien'; hFile = 'Lancer un fichier'; hKill = 'Fermer un programme'; hLoop = 'Relancer le minuteur (boucle)'
    hSleep = 'Mise en veille'; hPower = 'Arrêter / redémarrer'; hMsg = 'Message'; hLock = 'Verrouiller le PC'
    browse = 'Parcourir...'; pShut = 'Arrêter'; pRestart = 'Redémarrer'; pLogout = 'Se déconnecter'; extraSec = 's en plus :'
    useCmd = 'Utiliser la commande'; errLink = 'Saisis un lien.'; errFile = 'Fichier introuvable.'; errProc = 'Saisis un nom de programme.'
    defMsg = 'Le temps est écoulé.'; ok = 'OK'
    aInfo = 'INFORMATIONS SUR TIMER'; aVersion = 'Version actuelle'; aVDate = 'Date de la version'
    aPDate = 'Date de sortie du programme'; aUser = 'Utilisateur actuel'; aFolder = 'Dossier de Timer'
    aProfiles = 'Profils'; aLog = 'Taille du journal'; bytes = 'octets'
    tabTools = 'Réglages'
    grpSettings = 'Général'
    chkSound = "Mélodie d'alarme à la fin du temps"
    lapHint = 'Appuie sur Tour (L) pour enregistrer un tour.'
    endTimeCmd = 'Le temps est écoulé. Exécution de la commande.'
    endTimeNo = 'Le temps est écoulé. Timer arrêté.'
    endClockCmd = 'Il est {0}. Exécution de la commande.'
    endClockNo = 'Il est {0}. Timer arrêté.'
    endProcCmd = "{0} s'est fermé. Exécution de la commande."
    endProcNo = "{0} s'est fermé. Timer arrêté."
    endLoop = 'Le temps est écoulé. On recommence.'
    chkBeep = 'Temps en rouge les 10 dernières secondes'
    chkUpdates = 'Chercher les mises à jour au démarrage'
    btnUpdate = 'Chercher les mises à jour maintenant'
    updHead = "Timer {0} est disponible. Tu as la {1}.`nNouveautés depuis ta version :"
    updNow = 'Mettre à jour'; updLater = 'Plus tard'
    newTitle = 'Nouveautés'
    newHead = "Timer est passé de la {0} à la {1}.`nTout ce qui est nouveau depuis la {0} :"
    updLatest = 'Tu as la dernière version ({0}).'
    updFailed = "Impossible de chercher les mises à jour.`n`n{0}"
    updDownloading = 'Téléchargement de Timer {0}...'
    updNoFile = 'Le fichier de mise à jour est introuvable dans la publication.'
    updBadHash = "Le fichier téléchargé ne correspond pas à la publication (SHA-256). Il n'a pas été installé."
    hAppend = 'Ajouter après la commande actuelle (;;)'
    chkGame = 'Mode jeu : pas de messages dans les jeux en plein écran'
    gameTip = "Seul le vrai plein écran (exclusif) compte.`nLe plein écran fenêtré ou sans bordure ne compte pas."
    accent = "Couleur d'accent :"
    acTeal = 'Sarcelle'
    acBlue = 'Bleu'
    acGreen = 'Vert'
    acOrange = 'Orange'
    acPink = 'Rose'
    acPurple = 'Violet'
    grpMini = 'Mode mini'
    miniSize = 'Taille :'
    sizeS = 'Petite'
    sizeM = 'Moyenne'
    sizeL = 'Grande'
    miniOpacity = 'Opacité :'
    miniClick = "Clic au travers (ouvrir Timer depuis l'icône de notification)"
    install = 'Installer Timer'
    installHelp = 'Ajoute Timer au menu Démarrer et aux applications Windows, où il peut être désinstallé.'
    installed = 'Installé'
    installedHelp = 'Timer est installé dans {0}'
    installExeOnly = 'Seul Timer.exe peut être installé.'
    setupTitle = 'Installation de Timer'
    setupText = "Installer Timer {0} pour cet utilisateur ?`n`nDossier : {1}"
    setupDesktop = 'Créer un raccourci sur le bureau'
    setupInstall = 'Installer'
    setupDone = 'Timer est installé. Tu le trouveras dans le menu Démarrer.'
    setupFailed = "L'installation a échoué.`n`n{0}"
    uninstallQ = "Désinstaller Timer ?`n`nLe programme, tes réglages, tes profils et le journal seront supprimés."
    uninstalled = 'Timer a été désinstallé.'
    closeTimerFirst = "Timer est ouvert. Ferme-le d'abord, puis réessaie."
    cmdTip = "Plusieurs commandes : mets ;; entre elles.`nExemple : MSG: Fini ;; shutdown /s /t 60`nLOOP relance le minuteur."
    addMin = '+1 min'; subMin = '-1 min'
    snooze = 'Rappel dans {0} min'; snoozeName = 'Rappel'
    warnLeft = 'Encore {0} min - {1}'
    grpAlerts = 'Alertes et fenêtre'
    warnBefore = 'Prévenir avant la fin (min) :'
    warnTip = "0 = désactivé. Une notification s'affiche ce nombre de minutes avant la fin."
    snoozeMin = 'Bouton de rappel (min) :'
    snoozeTip = '0 = pas de bouton de rappel dans le message.'
    chkTop = 'Garder la fenêtre de Timer au premier plan'
    chkRepeat = "Répéter l'alarme jusqu'à la fermeture du message (1 min max.)"
    todayStreak = "Aujourd'hui : {0}   Série : {1} jours"
    hSpeak = 'Lire un texte à voix haute'; defSpeak = 'Le temps est écoulé.'
    speakTip = 'SPEAK: texte lit le texte à voix haute.'
    keysTime = '+ / - = une minute de plus / de moins (Compte à rebours et Pomodoro).'
    goalMin = 'Objectif du jour (min) :'
    goalTip = '0 = désactivé. Les statistiques montrent le temps du jour face à cet objectif.'
    todayGoal = "Aujourd'hui : {0} / {1}   Série : {2} jours"
    chkAskCancel = "Demander avant d'annuler un minuteur"
    chkCloseTray = 'Le bouton Fermer garde Timer dans la zone de notification'
}
it = @{
    tabTimer = 'Timer'; tabStats = 'Statistiche'; tabLog = 'Registro'; tabAbout = 'Info'
    ready = 'Pronto.'; mode = 'Modalità:'
    mCountdown = 'Conto alla rovescia'; mClock = 'A un orario'; mPomo = 'Pomodoro'; mStopwatch = 'Cronometro'; mProcess = 'Quando un programma si chiude'
    hours = 'ore'; minutes = 'minuti'; seconds = 'secondi'
    clockHint = "Parte a quest'ora (domani se è già passata)"
    pWork = 'Lavoro (min)'; pBreak = 'Pausa (min)'; pLong = 'Pausa lunga'; pRounds = 'Giri (0 = senza fine)'
    lapItem = 'Giro {0}    {1}    (+{2})'
    procLabel = 'Programma:'; procRefresh = 'Aggiorna'
    procHint = 'Timer aspetta che questo programma si chiuda, poi esegue il comando.'
    mProcStart = 'Quando un programma si avvia'
    procStartHint = 'Timer aspetta che questo programma si avvii (una nuova copia), poi esegue il comando.'
    procStartWaiting = "In attesa dell'avvio di {0}"
    endPStartCmd = '{0} si è avviato. Eseguo il comando.'; endPStartNo = '{0} si è avviato. Timer fermato.'
    chkAwake = 'Tieni sveglio il PC mentre un timer è attivo'
    minShort = '{0} min'
    daysTip = "Spunta i giorni per farlo partire solo in quei giorni. Nessun giorno spuntato: la prossima volta che arriva l'ora."
    mIdle = 'Quando il PC non è usato'
    mNetIdle = 'Quando finiscono i download'
    idleMin = 'Minuti:'
    netKb = 'Sotto KB/s:'
    idleHint = 'Timer aspetta che mouse e tastiera non vengano usati per questi minuti, poi esegue il comando.'
    netHint = 'Avvialo durante un download. Timer aspetta che la rete sia più lenta di così per questi minuti, poi esegue il comando.'
    idleWaiting = 'In attesa di {0} min senza uso'
    netWaiting = 'In attesa di {0} min di rete tranquilla'
    endIdleCmd = 'Il PC non è stato usato per {0} min. Eseguo il comando.'
    endIdleNo = 'Il PC non è stato usato per {0} min. Timer fermato.'
    endNetCmd = 'La rete è rimasta tranquilla per {0} min. Eseguo il comando.'
    endNetNo = 'La rete è rimasta tranquilla per {0} min. Timer fermato.'
    tabExtra = 'Altri timer'
    exName = 'Nome:'
    exTime = 'Tempo:'
    exCmd = 'Comando:'
    exAdd = 'Aggiungi e avvia'
    exRemove = 'Rimuovi'
    exHint = 'Questi timer funzionano insieme al timer principale. Quando uno finisce, mostra un messaggio ed esegue il suo comando. Continuano anche dopo aver riaperto Timer.'
    colName = 'Nome'
    colLeft = 'Manca'
    colEnds = 'Fine'
    colCmd = 'Comando'
    exDone = '{0}: tempo scaduto.'
    exDefault = 'Timer {0}'
    last30 = 'Ultimi 30 giorni'
    chart7 = 'Grafico: ultimi 7 giorni'
    chart30 = 'Grafico: ultimi 30 giorni'
    sProfiles = 'Per profilo'
    colProfile = 'Profilo'
    colTimers = 'Timer'
    colTime = 'Tempo'
    noProfile = '(nessun profilo)'
    exportCsv = 'Esporta in CSV'
    csvSaved = "Salvato:`n{0}"
    report = 'Segnala un problema'
    reportDone = "Un file per la segnalazione è stato salvato sul desktop:`n{0}`n`nInvialo a chi ti aiuta con Timer."
    grpMore = 'Altro'
    chkStartup = "Avvia Timer con Windows (nell'area di notifica)"
    chkHotkeys = 'Scorciatoie ovunque: Ctrl+Alt+F9 apri, F10 pausa, F11 mini'
    melody = 'Suono allarme:'
    mel1 = 'Melodia'
    mel2 = 'Dolce'
    mel3 = 'Campane'
    melFile = 'File audio personale'
    soundFile = 'Scegli file...'
    export = 'Esporta impostazioni'
    import = 'Importa impostazioni'
    importQ = 'Sostituire impostazioni e profili con quelli di questo file?'
    imported = 'Impostazioni e profili importati.'
    importBad = 'Questo file non è un file di impostazioni di Timer.'
    undoUpdate = 'Torna alla versione precedente'
    undoQ = 'Tornare da {0} alla versione precedente? Timer si chiude e apre la vecchia versione.'
    noOld = "Non c'è una versione precedente a cui tornare. Viene conservata dopo ogni aggiornamento."
    versions = "Installa un'altra versione..."
    verText = 'Scegli la versione da installare. Timer si chiude e la apre. (Una versione vecchia può proporre di nuovo la più recente: rispondi No o disattiva gli aggiornamenti.)'
    verInstall = 'Installa'
    updWentBack = 'La versione {0} non è partita, quindi Timer è tornato alla {1}. Non verrà più proposta da sola.'
    installedQ = "Timer è installato anche su questo PC:`n{0}`n`nAprire il Timer installato invece di questa copia?"
    volume = 'Volume allarme:'
    chkWake = 'Riattiva il PC quando il tempo è scaduto'
    wakeTip = "Funziona solo se i timer di riattivazione sono consentiti nelle opzioni risparmio energia di Windows. Non dall'ibernazione né a PC spento."
    cmdLabel = 'Comando a tempo scaduto (vuoto = solo avviso):'; cmdHelper = 'Aiuto CMD...'
    chkTray = "Riduci nell'area di notifica"; chkPopup = 'Messaggio a tempo scaduto'
    grpProfile = 'Profili'; profChoose = '(scegli un profilo)'; saveAs = 'Salva come...'; delete = 'Elimina'
    start = 'Avvia'; pause = 'Pausa'; resume = 'Riprendi'; lap = 'Giro'; cancel = 'Annulla'; stop = 'Ferma'; mini = 'Mini'
    keys = "Tasti: P = pausa / riprendi, L = giro, Esc = annulla.`nMini: piccola finestra sempre in primo piano. Doppio clic per tornare."
    logRefresh = 'Aggiorna'; logClear = 'Svuota registro'; logOpen = 'Apri nel Blocco note'
    logInfo = 'Prima i più recenti. Dimensione: {0} byte'; logEmpty = 'Il registro è vuoto.'
    lfAll = 'Tutto'; lfNoDebug = 'Senza dettagli'; lfTimers = 'Solo timer'; lfWarn = 'Solo problemi'
    abort = 'Annulla spegnimento'; abortHelp = 'Ferma uno spegnimento o riavvio avviato da un timer.'
    restore = 'Ripristina impostazioni'; restoreHelp = "Torna alle impostazioni usate prima dell'ultimo avvio."
    folder = 'Apri cartella'; folderHelp = 'Apre la cartella dove si trovano Timer e i suoi file.'
    del = 'Elimina Timer'; delHelp = 'Elimina Timer, impostazioni, profili e registro. Non si può annullare.'
    language = 'Lingua:'; dark = 'Tema scuro'
    period = 'Periodo:'; thisWeek = 'Questa settimana'; thisMonth = 'Questo mese'; allTime = 'Sempre'
    sTimers = 'Timer completati'; sTimerTime = 'Tempo dei timer'; sPomo = 'Giri Pomodoro'
    sFocus = 'Concentrazione (Pomodoro)'; sSw = 'Tempo cronometro'; sCancel = 'Timer annullati'
    statsNote = 'Contato dal registro. Svuotare il registro azzera le statistiche.'
    trayOpen = 'Apri Timer'; trayCancel = 'Annulla timer'; trayExit = 'Esci'
    cancelQ = 'Annullare il timer?'; cancelled = 'Annullato.'
    paused = 'IN PAUSA'
    countdownLabel = 'Conto alla rovescia'; untilLabel = 'Fino alle {0}'
    pomoWork = 'LAVORO'; pomoBreak = 'PAUSA'; pomoLong = 'PAUSA LUNGA'
    pomoLabel = 'Pomodoro - {0} {1}   (fatti: {2})'
    pomoFinished = 'Pomodoro finito. Giri di lavoro completati: {0}'
    pomoShort = 'Giro di lavoro fatto. Fai una pausa breve.'; pomoLongMsg = 'Ottimo lavoro. Fai una pausa lunga.'
    breakOver = 'La pausa è finita. Al lavoro.'
    swRunning = 'Cronometro'; swStopped = 'Cronometro fermato: {0}'
    procWaiting = 'In attesa della chiusura di {0}'; procNotRunning = '{0} non è in esecuzione. Avvia prima il programma.'
    procEnter = 'Scegli o scrivi il nome di un programma.'
    needTime = 'Imposta un tempo maggiore di 0 secondi.'
    runningClose = 'Un timer è attivo. Chiudere comunque?'; stopFirst = 'Ferma prima il timer.'
    noBackup = "Non c'è ancora un backup delle impostazioni precedenti."; restoreQ = 'Ripristinare le impostazioni precedenti?'
    restored = 'Impostazioni precedenti ripristinate.'
    profName = 'Nome del profilo:'; saveProfile = 'Salva profilo'; overwriteQ = "Sovrascrivere il profilo '{0}'?"
    deleteProfQ = "Eliminare il profilo '{0}'?"; profSaved = 'Profilo salvato: {0}'; profLoaded = 'Profilo caricato: {0}'
    profNo = 'Le impostazioni di Pomodoro e Cronometro si salvano da sole. I profili servono per le altre modalità.'
    shutCancelled = 'Spegnimento programmato annullato.'; noShutdown = 'Nessuno spegnimento era programmato.'
    clearLogQ = 'Svuotare tutto il registro?'
    deleteQ = "Questo elimina Timer da questa cartella:`n{0}`n`nIl programma, le impostazioni, i profili e il registro spariranno. Non si può annullare.`n`nSei sicuro?"
    deleted = "Va bene... Timer è stato eliminato. :'("
    trayBalloon = 'Timer è ancora attivo qui. Fai doppio clic su questa icona per aprirlo.'
    helperTitle = 'Aiuto CMD'; helperQ = 'Cosa deve succedere a tempo scaduto?'
    hLink = 'Apri un link'; hFile = 'Esegui un file'; hKill = 'Chiudi un programma'; hLoop = 'Riavvia il timer (ciclo)'
    hSleep = 'Sospensione'; hPower = 'Spegni / riavvia'; hMsg = 'Messaggio'; hLock = 'Blocca il PC'
    browse = 'Sfoglia...'; pShut = 'Spegni'; pRestart = 'Riavvia'; pLogout = 'Esci dalla sessione'; extraSec = 's extra:'
    useCmd = 'Usa comando'; errLink = 'Inserisci un link.'; errFile = 'File non trovato.'; errProc = 'Inserisci il nome di un programma.'
    defMsg = 'Tempo scaduto.'; ok = 'OK'
    aInfo = 'INFORMAZIONI SU TIMER'; aVersion = 'Versione attuale'; aVDate = 'Data della versione'
    aPDate = 'Data di uscita del programma'; aUser = 'Utente attuale'; aFolder = 'Cartella di Timer'
    aProfiles = 'Profili'; aLog = 'Dimensione registro'; bytes = 'byte'
    tabTools = 'Impostazioni'
    grpSettings = 'Generale'
    chkSound = 'Melodia di allarme a tempo scaduto'
    lapHint = 'Premi Giro (L) per salvare un giro.'
    endTimeCmd = 'Tempo scaduto. Eseguo il comando.'
    endTimeNo = 'Tempo scaduto. Timer fermato.'
    endClockCmd = 'Sono le {0}. Eseguo il comando.'
    endClockNo = 'Sono le {0}. Timer fermato.'
    endProcCmd = '{0} si è chiuso. Eseguo il comando.'
    endProcNo = '{0} si è chiuso. Timer fermato.'
    endLoop = 'Tempo scaduto. Ricomincio.'
    chkBeep = 'Tempo in rosso negli ultimi 10 secondi'
    chkUpdates = "Cerca aggiornamenti all'avvio"
    btnUpdate = 'Cerca aggiornamenti ora'
    updHead = "Timer {0} è disponibile. Hai la {1}.`nNovità dalla tua versione:"
    updNow = 'Aggiorna ora'; updLater = 'Non ora'
    newTitle = 'Novità'
    newHead = "Timer è stato aggiornato dalla {0} alla {1}.`nTutte le novità dalla {0}:"
    updLatest = "Hai l'ultima versione ({0})."
    updFailed = "Impossibile cercare aggiornamenti.`n`n{0}"
    updDownloading = 'Download di Timer {0}...'
    updNoFile = "Il file dell'aggiornamento non è stato trovato nella release."
    updBadHash = 'Il file scaricato non corrisponde alla release (SHA-256). Non è stato installato.'
    hAppend = 'Aggiungi dopo il comando attuale (;;)'
    chkGame = 'Modalità gioco: niente messaggi nei giochi a schermo intero'
    gameTip = "Conta solo il vero schermo intero (esclusivo).`nLo schermo intero in finestra o senza bordi non conta."
    accent = 'Colore principale:'
    acTeal = 'Verde acqua'
    acBlue = 'Blu'
    acGreen = 'Verde'
    acOrange = 'Arancione'
    acPink = 'Rosa'
    acPurple = 'Viola'
    grpMini = 'Modalità mini'
    miniSize = 'Dimensione:'
    sizeS = 'Piccola'
    sizeM = 'Media'
    sizeL = 'Grande'
    miniOpacity = 'Opacità:'
    miniClick = "Clic attraverso (apri Timer dall'icona di notifica)"
    install = 'Installa Timer'
    installHelp = 'Aggiunge Timer al menu Start e alle app di Windows, da dove si può disinstallare.'
    installed = 'Installato'
    installedHelp = 'Timer è installato in {0}'
    installExeOnly = 'Si può installare solo Timer.exe.'
    setupTitle = 'Installazione di Timer'
    setupText = "Installare Timer {0} per questo utente?`n`nCartella: {1}"
    setupDesktop = 'Crea un collegamento sul desktop'
    setupInstall = 'Installa'
    setupDone = 'Timer è installato. Lo trovi nel menu Start.'
    setupFailed = "Installazione non riuscita.`n`n{0}"
    uninstallQ = "Disinstallare Timer?`n`nIl programma, le impostazioni, i profili e il registro verranno eliminati."
    uninstalled = 'Timer è stato disinstallato.'
    closeTimerFirst = 'Timer è aperto. Chiudilo prima e riprova.'
    cmdTip = "Più comandi: metti ;; tra uno e l'altro.`nEsempio: MSG: Fatto ;; shutdown /s /t 60`nLOOP riavvia il timer."
    addMin = '+1 min'; subMin = '-1 min'
    snooze = 'Rimanda {0} min'; snoozeName = 'Rimandato'
    warnLeft = 'Mancano {0} min - {1}'
    grpAlerts = 'Avvisi e finestra'
    warnBefore = 'Avvisa prima della fine (min):'
    warnTip = '0 = disattivato. Un avviso appare questi minuti prima della fine.'
    snoozeMin = 'Pulsante rimanda (min):'
    snoozeTip = '0 = nessun pulsante rimanda nel messaggio.'
    chkTop = 'Finestra di Timer sempre in primo piano'
    chkRepeat = "Ripeti l'allarme finché il messaggio non viene chiuso (max 1 min)"
    todayStreak = 'Oggi: {0}   Serie: {1} giorni'
    hSpeak = 'Leggi un testo ad alta voce'; defSpeak = 'Tempo scaduto.'
    speakTip = 'SPEAK: testo legge il testo ad alta voce.'
    keysTime = '+ / - = un minuto in più / in meno (Conto alla rovescia e Pomodoro).'
    goalMin = 'Obiettivo giornaliero (min):'
    goalTip = '0 = disattivato. Le statistiche mostrano il tempo di oggi rispetto a questo obiettivo.'
    todayGoal = 'Oggi: {0} / {1}   Serie: {2} giorni'
    chkAskCancel = 'Chiedi prima di annullare un timer'
    chkCloseTray = "Il pulsante Chiudi lascia Timer nell'area di notifica"
}
pt = @{
    tabTimer = 'Timer'; tabStats = 'Estatísticas'; tabLog = 'Registro'; tabAbout = 'Sobre'
    ready = 'Pronto.'; mode = 'Modo:'
    mCountdown = 'Contagem regressiva'; mClock = 'Em um horário'; mPomo = 'Pomodoro'; mStopwatch = 'Cronômetro'; mProcess = 'Quando um programa fechar'
    hours = 'horas'; minutes = 'minutos'; seconds = 'segundos'
    clockHint = 'Roda neste horário (amanhã se já passou)'
    pWork = 'Trabalho (min)'; pBreak = 'Pausa (min)'; pLong = 'Pausa longa'; pRounds = 'Rodadas (0 = sem fim)'
    lapItem = 'Volta {0}    {1}    (+{2})'
    procLabel = 'Programa:'; procRefresh = 'Atualizar'
    procHint = 'O Timer espera este programa fechar e depois executa o comando.'
    mProcStart = 'Quando um programa abrir'
    procStartHint = 'O Timer espera este programa abrir (uma nova cópia) e depois executa o comando.'
    procStartWaiting = 'Esperando {0} abrir'
    endPStartCmd = '{0} abriu. Executando o comando.'; endPStartNo = '{0} abriu. Timer parado.'
    chkAwake = 'Manter o PC acordado enquanto um timer roda'
    minShort = '{0} min'
    daysTip = 'Marque dias para rodar só nesses dias. Nenhum dia marcado: na próxima vez que chegar.'
    mIdle = 'Quando o PC não estiver em uso'
    mNetIdle = 'Quando os downloads terminarem'
    idleMin = 'Minutos:'
    netKb = 'Abaixo de KB/s:'
    idleHint = 'O Timer espera o mouse e o teclado ficarem sem uso por estes minutos e depois executa o comando.'
    netHint = 'Inicie durante um download. O Timer espera a rede ficar mais lenta que isto por estes minutos e depois executa o comando.'
    idleWaiting = 'Esperando {0} min sem uso'
    netWaiting = 'Esperando {0} min de rede calma'
    endIdleCmd = 'O PC ficou sem uso por {0} min. Executando o comando.'
    endIdleNo = 'O PC ficou sem uso por {0} min. Timer parado.'
    endNetCmd = 'A rede ficou calma por {0} min. Executando o comando.'
    endNetNo = 'A rede ficou calma por {0} min. Timer parado.'
    tabExtra = 'Mais timers'
    exName = 'Nome:'
    exTime = 'Tempo:'
    exCmd = 'Comando:'
    exAdd = 'Adicionar e iniciar'
    exRemove = 'Remover'
    exHint = 'Estes timers rodam junto com o timer principal. Quando um termina, mostra uma mensagem e executa o seu comando. Eles continuam depois de abrir o Timer de novo.'
    colName = 'Nome'
    colLeft = 'Falta'
    colEnds = 'Termina'
    colCmd = 'Comando'
    exDone = '{0}: o tempo acabou.'
    exDefault = 'Timer {0}'
    last30 = 'Últimos 30 dias'
    chart7 = 'Gráfico: últimos 7 dias'
    chart30 = 'Gráfico: últimos 30 dias'
    sProfiles = 'Por perfil'
    colProfile = 'Perfil'
    colTimers = 'Timers'
    colTime = 'Tempo'
    noProfile = '(sem perfil)'
    exportCsv = 'Exportar para CSV'
    csvSaved = "Salvo:`n{0}"
    report = 'Relatar um problema'
    reportDone = "Um arquivo para o relatório foi salvo na sua área de trabalho:`n{0}`n`nEnvie para quem ajuda você com o Timer."
    grpMore = 'Mais'
    chkStartup = 'Iniciar o Timer com o Windows (na bandeja)'
    chkHotkeys = 'Atalhos em todo lugar: Ctrl+Alt+F9 abrir, F10 pausar, F11 mini'
    melody = 'Som do alarme:'
    mel1 = 'Melodia'
    mel2 = 'Suave'
    mel3 = 'Sinos'
    melFile = 'Arquivo de som próprio'
    soundFile = 'Escolher arquivo...'
    export = 'Exportar configurações'
    import = 'Importar configurações'
    importQ = 'Substituir suas configurações e perfis pelos deste arquivo?'
    imported = 'Configurações e perfis importados.'
    importBad = 'Este arquivo não é um arquivo de configurações do Timer.'
    undoUpdate = 'Voltar para a versão anterior'
    undoQ = 'Voltar da {0} para a versão anterior? O Timer fecha e abre a versão antiga.'
    noOld = 'Não há versão anterior para voltar. Ela é guardada depois de cada atualização.'
    versions = 'Instalar outra versão...'
    verText = 'Escolha a versão para instalar. O Timer fecha e a abre. (Uma versão antiga pode oferecer a mais nova de novo: diga Não ou desligue as atualizações.)'
    verInstall = 'Instalar'
    updWentBack = 'A versão {0} não abriu, então o Timer voltou para a {1}. Ela não será oferecida de novo sozinha.'
    installedQ = "O Timer também está instalado neste PC:`n{0}`n`nAbrir o Timer instalado em vez desta cópia?"
    volume = 'Volume do alarme:'
    chkWake = 'Acordar o PC quando o tempo acabar'
    wakeTip = 'Só funciona se os temporizadores de ativação estiverem permitidos nas opções de energia do Windows. Não a partir da hibernação nem com o PC desligado.'
    cmdLabel = 'Comando quando o tempo acabar (vazio = só avisar):'; cmdHelper = 'Ajuda CMD...'
    chkTray = 'Minimizar para a bandeja (segundo plano)'; chkPopup = 'Mensagem quando o tempo acabar'
    grpProfile = 'Perfis'; profChoose = '(escolha um perfil)'; saveAs = 'Salvar como...'; delete = 'Excluir'
    start = 'Iniciar'; pause = 'Pausar'; resume = 'Continuar'; lap = 'Volta'; cancel = 'Cancelar'; stop = 'Parar'; mini = 'Mini'
    keys = "Teclas: P = pausar / continuar, L = volta, Esc = cancelar.`nMini: janela pequena sempre por cima. Clique duplo para voltar."
    logRefresh = 'Atualizar'; logClear = 'Limpar registro'; logOpen = 'Abrir no Bloco de Notas'
    logInfo = 'Mais recentes primeiro. Tamanho: {0} bytes'; logEmpty = 'O registro está vazio.'
    lfAll = 'Tudo'; lfNoDebug = 'Sem detalhes'; lfTimers = 'Só timers'; lfWarn = 'Só problemas'
    abort = 'Cancelar desligamento'; abortHelp = 'Para um desligamento ou reinício que um timer iniciou.'
    restore = 'Restaurar configurações'; restoreHelp = 'Volta para as configurações usadas antes do último início.'
    folder = 'Abrir pasta'; folderHelp = 'Abre a pasta onde estão o Timer e seus arquivos.'
    del = 'Excluir o Timer'; delHelp = 'Exclui o Timer, as configurações, os perfis e o registro. Não pode ser desfeito.'
    language = 'Idioma:'; dark = 'Tema escuro'
    period = 'Período:'; thisWeek = 'Esta semana'; thisMonth = 'Este mês'; allTime = 'Sempre'
    sTimers = 'Timers concluídos'; sTimerTime = 'Tempo de timer'; sPomo = 'Rodadas Pomodoro'
    sFocus = 'Foco (Pomodoro)'; sSw = 'Tempo de cronômetro'; sCancel = 'Timers cancelados'
    statsNote = 'Contado a partir do registro. Limpar o registro zera as estatísticas.'
    trayOpen = 'Abrir o Timer'; trayCancel = 'Cancelar timer'; trayExit = 'Sair'
    cancelQ = 'Cancelar o timer?'; cancelled = 'Cancelado.'
    paused = 'PAUSADO'
    countdownLabel = 'Contagem regressiva'; untilLabel = 'Até {0}'
    pomoWork = 'TRABALHO'; pomoBreak = 'PAUSA'; pomoLong = 'PAUSA LONGA'
    pomoLabel = 'Pomodoro - {0} {1}   (feitas: {2})'
    pomoFinished = 'Pomodoro concluído. Rodadas de trabalho feitas: {0}'
    pomoShort = 'Rodada de trabalho feita. Faça uma pausa curta.'; pomoLongMsg = 'Ótimo trabalho. Faça uma pausa longa.'
    breakOver = 'A pausa acabou. De volta ao trabalho.'
    swRunning = 'Cronômetro'; swStopped = 'Cronômetro parado: {0}'
    procWaiting = 'Esperando {0} fechar'; procNotRunning = '{0} não está em execução. Abra o programa primeiro.'
    procEnter = 'Escolha ou digite o nome de um programa.'
    needTime = 'Defina um tempo maior que 0 segundos.'
    runningClose = 'Um timer está rodando. Fechar mesmo assim?'; stopFirst = 'Pare o timer primeiro.'
    noBackup = 'Ainda não há cópia das configurações anteriores.'; restoreQ = 'Restaurar as configurações anteriores?'
    restored = 'Configurações anteriores restauradas.'
    profName = 'Nome do perfil:'; saveProfile = 'Salvar perfil'; overwriteQ = "Substituir o perfil '{0}'?"
    deleteProfQ = "Excluir o perfil '{0}'?"; profSaved = 'Perfil salvo: {0}'; profLoaded = 'Perfil carregado: {0}'
    profNo = 'As configurações de Pomodoro e Cronômetro são salvas sozinhas. Os perfis são para os outros modos.'
    shutCancelled = 'Desligamento agendado cancelado.'; noShutdown = 'Nenhum desligamento estava agendado.'
    clearLogQ = 'Limpar todo o registro?'
    deleteQ = "Isto exclui o Timer desta pasta:`n{0}`n`nO programa, suas configurações, seus perfis e o registro vão sumir. Isto não pode ser desfeito.`n`nTem certeza?"
    deleted = "Tudo bem... o Timer foi excluído. :'("
    trayBalloon = 'O Timer continua rodando aqui. Clique duas vezes neste ícone para abrir.'
    helperTitle = 'Ajuda CMD'; helperQ = 'O que deve acontecer quando o tempo acabar?'
    hLink = 'Abrir um link'; hFile = 'Executar um arquivo'; hKill = 'Fechar um programa'; hLoop = 'Reiniciar o timer (repetir)'
    hSleep = 'Suspender'; hPower = 'Desligar / reiniciar'; hMsg = 'Mensagem'; hLock = 'Bloquear o PC'
    browse = 'Procurar...'; pShut = 'Desligar'; pRestart = 'Reiniciar'; pLogout = 'Sair da conta'; extraSec = 's extras:'
    useCmd = 'Usar comando'; errLink = 'Digite um link.'; errFile = 'Arquivo não encontrado.'; errProc = 'Digite o nome de um programa.'
    defMsg = 'O tempo acabou.'; ok = 'OK'
    aInfo = 'INFORMAÇÕES DO TIMER'; aVersion = 'Versão atual'; aVDate = 'Data da versão'
    aPDate = 'Data de lançamento do programa'; aUser = 'Usuário atual'; aFolder = 'Pasta do Timer'
    aProfiles = 'Perfis'; aLog = 'Tamanho do registro'; bytes = 'bytes'
    tabTools = 'Configurações'
    grpSettings = 'Geral'
    chkSound = 'Melodia de alarme quando o tempo acabar'
    lapHint = 'Aperte Volta (L) para marcar uma volta.'
    endTimeCmd = 'O tempo acabou. Executando o comando.'
    endTimeNo = 'O tempo acabou. Timer parado.'
    endClockCmd = 'São {0}. Executando o comando.'
    endClockNo = 'São {0}. Timer parado.'
    endProcCmd = '{0} fechou. Executando o comando.'
    endProcNo = '{0} fechou. Timer parado.'
    endLoop = 'O tempo acabou. Começando de novo.'
    chkBeep = 'Tempo em vermelho nos últimos 10 segundos'
    chkUpdates = 'Procurar atualizações ao iniciar'
    btnUpdate = 'Procurar atualizações agora'
    updHead = "O Timer {0} está disponível. Você tem a {1}.`nNovidades desde a sua versão:"
    updNow = 'Atualizar agora'; updLater = 'Agora não'
    newTitle = 'Novidades'
    newHead = "O Timer foi atualizado da {0} para a {1}.`nTudo o que é novo desde a {0}:"
    updLatest = 'Você tem a versão mais recente ({0}).'
    updFailed = "Não foi possível procurar atualizações.`n`n{0}"
    updDownloading = 'Baixando o Timer {0}...'
    updNoFile = 'O arquivo de atualização não foi encontrado na versão publicada.'
    updBadHash = 'O arquivo baixado não confere com a versão publicada (SHA-256). Ele não foi instalado.'
    hAppend = 'Adicionar depois do comando atual (;;)'
    chkGame = 'Modo jogo: sem mensagens em jogos em tela cheia'
    gameTip = "Só conta a tela cheia real (exclusiva).`nTela cheia em janela ou sem bordas não conta."
    accent = 'Cor de destaque:'
    acTeal = 'Azul-petróleo'
    acBlue = 'Azul'
    acGreen = 'Verde'
    acOrange = 'Laranja'
    acPink = 'Rosa'
    acPurple = 'Roxo'
    grpMini = 'Modo mini'
    miniSize = 'Tamanho:'
    sizeS = 'Pequeno'
    sizeM = 'Médio'
    sizeL = 'Grande'
    miniOpacity = 'Opacidade:'
    miniClick = 'Clicar através (abra o Timer pelo ícone da bandeja)'
    install = 'Instalar o Timer'
    installHelp = 'Adiciona o Timer ao menu Iniciar e aos aplicativos do Windows, onde pode ser desinstalado.'
    installed = 'Instalado'
    installedHelp = 'O Timer está instalado em {0}'
    installExeOnly = 'Só o Timer.exe pode ser instalado.'
    setupTitle = 'Instalação do Timer'
    setupText = "Instalar o Timer {0} para este usuário?`n`nPasta: {1}"
    setupDesktop = 'Criar um atalho na área de trabalho'
    setupInstall = 'Instalar'
    setupDone = 'O Timer está instalado. Você o encontra no menu Iniciar.'
    setupFailed = "A instalação falhou.`n`n{0}"
    uninstallQ = "Desinstalar o Timer?`n`nO programa, suas configurações, seus perfis e o registro serão excluídos."
    uninstalled = 'O Timer foi desinstalado.'
    closeTimerFirst = 'O Timer está aberto. Feche-o primeiro e tente de novo.'
    cmdTip = "Vários comandos: coloque ;; entre eles.`nExemplo: MSG: Pronto ;; shutdown /s /t 60`nLOOP reinicia o timer."
    addMin = '+1 min'; subMin = '-1 min'
    snooze = 'Adiar {0} min'; snoozeName = 'Adiado'
    warnLeft = 'Faltam {0} min - {1}'
    grpAlerts = 'Avisos e janela'
    warnBefore = 'Avisar antes do fim (min):'
    warnTip = '0 = desligado. Um aviso aparece estes minutos antes do fim.'
    snoozeMin = 'Botão adiar (min):'
    snoozeTip = '0 = sem botão adiar na mensagem.'
    chkTop = 'Janela do Timer sempre por cima'
    chkRepeat = 'Repetir o alarme até fechar a mensagem (máx. 1 min)'
    todayStreak = 'Hoje: {0}   Sequência: {1} dias'
    hSpeak = 'Ler um texto em voz alta'; defSpeak = 'O tempo acabou.'
    speakTip = 'SPEAK: texto lê o texto em voz alta.'
    keysTime = '+ / - = um minuto a mais / a menos (Contagem regressiva e Pomodoro).'
    goalMin = 'Meta diária (min):'
    goalTip = '0 = desligado. As estatísticas mostram o tempo de hoje perto desta meta.'
    todayGoal = 'Hoje: {0} / {1}   Sequência: {2} dias'
    chkAskCancel = 'Perguntar antes de cancelar um timer'
    chkCloseTray = 'O botão Fechar deixa o Timer na bandeja'
}
ja = @{
    tabTimer = 'タイマー'; tabStats = '統計'; tabLog = 'ログ'; tabAbout = '情報'
    ready = '準備完了。'; mode = 'モード:'
    mCountdown = 'カウントダウン'; mClock = '指定時刻'; mPomo = 'ポモドーロ'; mStopwatch = 'ストップウォッチ'; mProcess = 'プログラムが閉じたとき'
    hours = '時間'; minutes = '分'; seconds = '秒'
    clockHint = 'この時刻に実行します（過ぎていれば明日）'
    pWork = '作業（分）'; pBreak = '休憩（分）'; pLong = '長い休憩'; pRounds = 'ラウンド（0 = 無限）'
    lapItem = 'ラップ {0}    {1}    (+{2})'
    procLabel = 'プログラム:'; procRefresh = '更新'
    procHint = 'このプログラムが閉じるまで待ってから、コマンドを実行します。'
    mProcStart = 'プログラムが起動したとき'
    procStartHint = 'このプログラムが（新しく）起動するまで待ってから、コマンドを実行します。'
    procStartWaiting = '{0} の起動を待っています'
    endPStartCmd = '{0} が起動しました。コマンドを実行します。'; endPStartNo = '{0} が起動しました。タイマーを停止しました。'
    chkAwake = 'タイマー実行中は PC をスリープさせない'
    minShort = '{0} 分'
    daysTip = 'チェックした曜日だけ実行します。チェックなし: 次にその時刻になったとき。'
    mIdle = 'PC が使われていないとき'
    mNetIdle = 'ダウンロードが終わったとき'
    idleMin = '分:'
    netKb = 'KB/s 未満:'
    idleHint = 'マウスとキーボードがこの分数だけ使われなかったら、コマンドを実行します。'
    netHint = 'ダウンロード中に開始してください。ネットワークがこの速度より遅い状態がこの分数続いたら、コマンドを実行します。'
    idleWaiting = '{0} 分間の未使用を待っています'
    netWaiting = '{0} 分間の静かなネットワークを待っています'
    endIdleCmd = 'PC が {0} 分間使われませんでした。コマンドを実行します。'
    endIdleNo = 'PC が {0} 分間使われませんでした。タイマーを停止しました。'
    endNetCmd = 'ネットワークが {0} 分間静かでした。コマンドを実行します。'
    endNetNo = 'ネットワークが {0} 分間静かでした。タイマーを停止しました。'
    tabExtra = 'その他のタイマー'
    exName = '名前:'
    exTime = '時間:'
    exCmd = 'コマンド:'
    exAdd = '追加して開始'
    exRemove = '削除'
    exHint = 'これらのタイマーはメインのタイマーと同時に動きます。終わるとメッセージを表示してコマンドを実行します。Timer を開き直しても続きます。'
    colName = '名前'
    colLeft = '残り'
    colEnds = '終了'
    colCmd = 'コマンド'
    exDone = '{0}: 時間です。'
    exDefault = 'タイマー {0}'
    last30 = '過去 30 日'
    chart7 = 'グラフ: 過去 7 日'
    chart30 = 'グラフ: 過去 30 日'
    sProfiles = 'プロファイル別'
    colProfile = 'プロファイル'
    colTimers = 'タイマー'
    colTime = '時間'
    noProfile = '（プロファイルなし）'
    exportCsv = 'CSV に書き出す'
    csvSaved = "保存しました:`n{0}"
    report = '問題を報告'
    reportDone = "報告用のファイルをデスクトップに保存しました:`n{0}`n`nTimer を手伝ってくれる人に送ってください。"
    grpMore = 'その他'
    chkStartup = 'Windows と一緒に Timer を起動（通知領域）'
    chkHotkeys = 'どこでもショートカット: Ctrl+Alt+F9 開く、F10 一時停止、F11 ミニ'
    melody = 'アラーム音:'
    mel1 = 'メロディー'
    mel2 = 'やさしい音'
    mel3 = 'ベル'
    melFile = '自分の音声ファイル'
    soundFile = 'ファイルを選択...'
    export = '設定を書き出す'
    import = '設定を読み込む'
    importQ = '設定とプロファイルをこのファイルの内容で置き換えますか？'
    imported = '設定とプロファイルを読み込みました。'
    importBad = 'このファイルは Timer の設定ファイルではありません。'
    undoUpdate = '前のバージョンに戻す'
    undoQ = '{0} から前のバージョンに戻しますか？ Timer を閉じて古いバージョンを開きます。'
    noOld = '戻せる前のバージョンがありません。更新のたびに保存されます。'
    versions = '別のバージョンをインストール...'
    verText = 'インストールするバージョンを選んでください。Timer を閉じて開きます。（古いバージョンは最新版をまた勧めることがあります: 「いいえ」を選ぶか更新をオフにしてください。）'
    verInstall = 'インストール'
    updWentBack = 'バージョン {0} が起動しなかったので、{1} に戻しました。自動ではもう勧めません。'
    installedQ = "この PC には Timer もインストールされています:`n{0}`n`nこのコピーの代わりにインストール済みの Timer を開きますか？"
    volume = 'アラーム音量:'
    chkWake = '時間になったら PC をスリープから復帰'
    wakeTip = 'Windows の電源オプションで復帰タイマーが許可されている場合だけ動きます。休止状態や電源オフからは復帰しません。'
    cmdLabel = '時間になったときのコマンド（空 = 通知のみ）:'; cmdHelper = 'CMD ヘルパー...'
    chkTray = '通知領域に最小化（バックグラウンド）'; chkPopup = '時間になったらメッセージ'
    grpProfile = 'プロファイル'; profChoose = '（プロファイルを選択）'; saveAs = '名前を付けて保存...'; delete = '削除'
    start = '開始'; pause = '一時停止'; resume = '再開'; lap = 'ラップ'; cancel = 'キャンセル'; stop = '停止'; mini = 'ミニ'
    keys = "キー: P = 一時停止 / 再開、L = ラップ、Esc = キャンセル。`nミニ: 常に手前の小さなウィンドウ。ダブルクリックで戻ります。"
    logRefresh = '更新'; logClear = 'ログを消去'; logOpen = 'メモ帳で開く'
    logInfo = '新しい順。サイズ: {0} バイト'; logEmpty = 'ログは空です。'
    lfAll = 'すべて'; lfNoDebug = '詳細なし'; lfTimers = 'タイマーのみ'; lfWarn = '問題のみ'
    abort = 'シャットダウンを取り消す'; abortHelp = 'タイマーが始めたシャットダウンや再起動を止めます。'
    restore = '設定を元に戻す'; restoreHelp = '前回の開始前の設定に戻します。'
    folder = 'フォルダーを開く'; folderHelp = 'Timer とそのファイルがあるフォルダーを開きます。'
    del = 'Timer を削除'; delHelp = 'Timer、設定、プロファイル、ログを削除します。元に戻せません。'
    language = '言語:'; dark = 'ダークテーマ'
    period = '期間:'; thisWeek = '今週'; thisMonth = '今月'; allTime = 'すべて'
    sTimers = '完了したタイマー'; sTimerTime = 'タイマー時間'; sPomo = 'ポモドーロのラウンド'
    sFocus = '集中時間（ポモドーロ）'; sSw = 'ストップウォッチ時間'; sCancel = 'キャンセルしたタイマー'
    statsNote = 'ログから数えています。ログを消すと統計もリセットされます。'
    trayOpen = 'Timer を開く'; trayCancel = 'タイマーをキャンセル'; trayExit = '終了'
    cancelQ = 'タイマーをキャンセルしますか？'; cancelled = 'キャンセルしました。'
    paused = '一時停止中'
    countdownLabel = 'カウントダウン'; untilLabel = '{0} まで'
    pomoWork = '作業'; pomoBreak = '休憩'; pomoLong = '長い休憩'
    pomoLabel = 'ポモドーロ - {0} {1}   (完了: {2})'
    pomoFinished = 'ポモドーロ終了。完了した作業ラウンド: {0}'
    pomoShort = '作業ラウンド完了。短い休憩をどうぞ。'; pomoLongMsg = 'よく頑張りました。長い休憩をどうぞ。'
    breakOver = '休憩終わり。作業に戻りましょう。'
    swRunning = 'ストップウォッチ'; swStopped = 'ストップウォッチ停止: {0}'
    procWaiting = '{0} が閉じるのを待っています'; procNotRunning = '{0} は実行されていません。先にプログラムを起動してください。'
    procEnter = 'プログラム名を選ぶか入力してください。'
    needTime = '0 秒より長い時間を設定してください。'
    runningClose = 'タイマーが実行中です。それでも閉じますか？'; stopFirst = '先にタイマーを止めてください。'
    noBackup = '以前の設定のバックアップはまだありません。'; restoreQ = '以前の設定に戻しますか？'
    restored = '以前の設定に戻しました。'
    profName = 'プロファイル名:'; saveProfile = 'プロファイルを保存'; overwriteQ = 'プロファイル「{0}」を上書きしますか？'
    deleteProfQ = 'プロファイル「{0}」を削除しますか？'; profSaved = 'プロファイルを保存しました: {0}'; profLoaded = 'プロファイルを読み込みました: {0}'
    profNo = 'ポモドーロとストップウォッチの設定は自動で保存されます。プロファイルはほかのモード用です。'
    shutCancelled = '予約されたシャットダウンを取り消しました。'; noShutdown = '予約されたシャットダウンはありません。'
    clearLogQ = 'ログをすべて消去しますか？'
    deleteQ = "このフォルダーから Timer を削除します:`n{0}`n`nプログラム、設定、プロファイル、ログがなくなります。元に戻せません。`n`n本当によろしいですか？"
    deleted = "わかりました... Timer を削除しました。:'("
    trayBalloon = 'Timer はここで動き続けています。開くにはこのアイコンをダブルクリックしてください。'
    helperTitle = 'CMD ヘルパー'; helperQ = '時間になったら何をしますか？'
    hLink = 'リンクを開く'; hFile = 'ファイルを実行'; hKill = 'プログラムを閉じる'; hLoop = 'タイマーを再開（ループ）'
    hSleep = 'スリープ'; hPower = 'シャットダウン / 再起動'; hMsg = 'メッセージ'; hLock = 'PC をロック'
    browse = '参照...'; pShut = 'シャットダウン'; pRestart = '再起動'; pLogout = 'サインアウト'; extraSec = '追加秒:'
    useCmd = 'コマンドを使う'; errLink = 'リンクを入力してください。'; errFile = 'ファイルが見つかりません。'; errProc = 'プログラム名を入力してください。'
    defMsg = '時間です。'; ok = 'OK'
    aInfo = 'TIMER の情報'; aVersion = '現在のバージョン'; aVDate = 'バージョンの公開日'
    aPDate = 'プログラムの公開日'; aUser = '現在のユーザー'; aFolder = 'Timer のフォルダー'
    aProfiles = 'プロファイル'; aLog = 'ログのサイズ'; bytes = 'バイト'
    tabTools = '設定'
    grpSettings = '全般'
    chkSound = '時間になったらアラームのメロディー'
    lapHint = 'ラップ (L) を押すとラップを記録します。'
    endTimeCmd = '時間です。コマンドを実行します。'
    endTimeNo = '時間です。タイマーを停止しました。'
    endClockCmd = '{0} になりました。コマンドを実行します。'
    endClockNo = '{0} になりました。タイマーを停止しました。'
    endProcCmd = '{0} が閉じました。コマンドを実行します。'
    endProcNo = '{0} が閉じました。タイマーを停止しました。'
    endLoop = '時間です。もう一度始めます。'
    chkBeep = '最後の 10 秒は赤で表示'
    chkUpdates = '起動時に更新を確認'
    btnUpdate = '今すぐ更新を確認'
    updHead = "Timer {0} が利用できます。現在は {1} です。`nあなたのバージョンからの新機能:"
    updNow = '今すぐ更新'; updLater = '後で'
    newTitle = '新機能'
    newHead = "Timer を {0} から {1} に更新しました。`n{0} からの新機能すべて:"
    updLatest = '最新バージョンです ({0})。'
    updFailed = "更新を確認できませんでした。`n`n{0}"
    updDownloading = 'Timer {0} をダウンロードしています...'
    updNoFile = 'リリースに更新ファイルが見つかりません。'
    updBadHash = 'ダウンロードしたファイルがリリースと一致しません (SHA-256)。インストールしませんでした。'
    hAppend = '今のコマンドの後ろに追加 (;;)'
    chkGame = 'ゲームモード: 全画面ゲーム中はメッセージを出さない'
    gameTip = "本当の（排他的な）全画面だけが対象です。`nウィンドウ全画面やボーダーレスは対象外です。"
    accent = 'アクセントカラー:'
    acTeal = 'ティール'
    acBlue = '青'
    acGreen = '緑'
    acOrange = 'オレンジ'
    acPink = 'ピンク'
    acPurple = '紫'
    grpMini = 'ミニモード'
    miniSize = 'サイズ:'
    sizeS = '小'
    sizeM = '中'
    sizeL = '大'
    miniOpacity = '不透明度:'
    miniClick = 'クリックを透過（通知領域のアイコンから Timer を開く）'
    install = 'Timer をインストール'
    installHelp = 'Timer をスタートメニューと Windows のアプリに追加します。そこからアンインストールできます。'
    installed = 'インストール済み'
    installedHelp = 'Timer は {0} にインストールされています'
    installExeOnly = 'インストールできるのは Timer.exe だけです。'
    setupTitle = 'Timer のセットアップ'
    setupText = "このユーザーに Timer {0} をインストールしますか？`n`nフォルダー: {1}"
    setupDesktop = 'デスクトップにショートカットを作る'
    setupInstall = 'インストール'
    setupDone = 'Timer をインストールしました。スタートメニューにあります。'
    setupFailed = "セットアップに失敗しました。`n`n{0}"
    uninstallQ = "Timer をアンインストールしますか？`n`nプログラム、設定、プロファイル、ログが削除されます。"
    uninstalled = 'Timer をアンインストールしました。'
    closeTimerFirst = 'Timer が開いています。先に閉じてからやり直してください。'
    cmdTip = "複数のコマンド: 間に ;; を入れます。`n例: MSG: 完了 ;; shutdown /s /t 60`nLOOP はタイマーをもう一度始めます。"
    addMin = '+1 分'; subMin = '-1 分'
    snooze = '{0} 分後に再通知'; snoozeName = 'スヌーズ'
    warnLeft = '残り {0} 分 - {1}'
    grpAlerts = '通知とウィンドウ'
    warnBefore = '終了前に通知（分）:'
    warnTip = '0 = オフ。終了のこの分数前に通知します。'
    snoozeMin = 'スヌーズボタン（分）:'
    snoozeTip = '0 = メッセージにスヌーズボタンを出さない。'
    chkTop = 'Timer のウィンドウを常に手前に表示'
    chkRepeat = 'メッセージを閉じるまでアラームを繰り返す（最大 1 分）'
    todayStreak = '今日: {0}   連続: {1} 日'
    hSpeak = 'テキストを読み上げる'; defSpeak = '時間です。'
    speakTip = 'SPEAK: テキスト でテキストを読み上げます。'
    keysTime = '+ / - = 1 分増やす / 減らす（カウントダウンとポモドーロ）。'
    goalMin = '1 日の目標（分）:'
    goalTip = '0 = オフ。統計に今日の時間とこの目標を表示します。'
    todayGoal = '今日: {0} / {1}   連続: {2} 日'
    chkAskCancel = 'タイマーをキャンセルする前に確認'
    chkCloseTray = '閉じるボタンで Timer を通知領域に残す'
}
}

$script:Boot.languages_ms = $script:BootWatch.ElapsedMilliseconds

# ---------------- state ----------------
# New modes go at the end, so old settings keep their mode.
# PSTART = when a program starts (6.0), IDLE = PC not used, NETIDLE = downloads finished (7.0)
$script:ModeKeys = @('COUNTDOWN', 'CLOCK', 'POMODORO', 'STOPWATCH', 'PROCESS', 'PSTART', 'IDLE', 'NETIDLE')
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
$script:IdleNeed = 0           # IDLE / NETIDLE: seconds of no use / quiet network needed
$script:NetQuietSince = [DateTime]::MinValue
$script:NetLastBytes = -1
$script:NetLastTime = [DateTime]::MinValue
$script:NetRate = 0
$script:RunProfile = ''
$script:Extras = New-Object System.Collections.ArrayList   # "More timers"
$script:ExtraCount = 0
$script:HotkeyLast = 0
$script:SkipVersion = ''
$script:AskInstalled = $true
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
    # The melody is made by the Windows helpers, as loud as Settings > Alarm volume
    if ($script:Alarm) { return }
    if ($cmbMelody.SelectedIndex -eq 3 -and $script:SoundFile -and (Test-Path -LiteralPath $script:SoundFile)) {
        try {
            # Own WAV file: played as it is (the volume slider does not change it)
            $script:Alarm = New-Object System.Media.SoundPlayer($script:SoundFile)
            $script:Alarm.Load()
            Write-Log 'DEBUG' 'UI' 'Own alarm sound loaded' ([ordered]@{ file = $script:SoundFile })
            return
        } catch {
            $script:Alarm = $null
            Write-Log 'WARN' 'UI' 'Own alarm sound could not be loaded, the melody is used' (Get-ErrorData $_)
        }
    }
    if (-not $script:HasNative) { return }
    try {
        $bytes = [TimerApp.Native]::AlarmWav($trkVolume.Value / 100.0, [Math]::Max(0, [Math]::Min(2, $cmbMelody.SelectedIndex)))
        $script:Alarm = New-Object System.Media.SoundPlayer((New-Object System.IO.MemoryStream(,$bytes)))
        $script:Alarm.Load()
        Write-Log 'DEBUG' 'UI' 'Alarm melody made' ([ordered]@{ bytes = $bytes.Length; volume = $trkVolume.Value })
    } catch {
        $script:Alarm = $null
        Write-Log 'WARN' 'UI' 'Alarm melody could not be made, the Windows sound is used' (Get-ErrorData $_)
    }
}

function Play-Alarm([switch]$Repeat) {
    if (-not $chkSound.Checked) { Write-Log 'DEBUG' 'UI' 'Alarm off (sound unchecked)'; return }
    if ($trkVolume.Value -eq 0) { Write-Log 'DEBUG' 'UI' 'Alarm off (volume 0)'; return }
    New-AlarmSound
    if ($script:Alarm) {
        try {
            # Settings > Repeat the alarm: plays until the message box is closed, at most 1 minute
            if ($Repeat -and $chkRepeat.Checked) {
                $script:Alarm.PlayLooping()
                $script:AlarmLooping = $true
                $alarmStop.Stop(); $alarmStop.Start()
                Write-Log 'DEBUG' 'UI' 'Alarm played again and again until the message is closed'
            } else {
                $script:Alarm.Play(); Write-Log 'DEBUG' 'UI' 'Alarm played'
            }
        }
        catch { Write-Log 'WARN' 'UI' 'Alarm could not play' (Get-ErrorData $_) }
    } else {
        [System.Media.SystemSounds]::Exclamation.Play()
        Write-Log 'DEBUG' 'UI' 'Windows sound played instead of the melody'
    }
}

function Stop-AlarmLoop([string]$Why) {
    if (-not $script:AlarmLooping) { return }
    $script:AlarmLooping = $false
    $alarmStop.Stop()
    try { if ($script:Alarm) { $script:Alarm.Stop() } } catch { }
    Write-Log 'DEBUG' 'UI' 'Repeated alarm stopped' ([ordered]@{ why = $Why })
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

function Show-Popup([string]$Text, [string]$Title = 'Timer', [switch]$Snooze) {
    # A small window on top of everything. It does not stop the timer.
    # In game mode during a full-screen app: no message box, the mini timer shows instead.
    if (Test-GameMode 'message box') {
        # No box to close in the game: the alarm plays only once
        if ($script:AlarmLooping) { Stop-AlarmLoop 'game mode'; try { $script:Alarm.Play() } catch { } }
        Write-Log 'INFO' 'UI' 'Message box replaced by the mini timer (game mode)' ([ordered]@{ title = $Title; text = $Text })
        $lblStatus.Text = $Text
        if (-not $mini.Visible) { Show-Mini -NoActivate }
        return
    }
    Write-Log 'INFO' 'UI' 'Message box shown' ([ordered]@{ title = $Title; text = $Text })
    $p = New-Dialog $Title 380 150 'CenterScreen'
    $p.TopMost = $true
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
    # Snooze: the same message again after a few minutes (as one of More timers)
    $mins = [int]$nudSnooze.Value
    if ($Snooze -and $mins -gt 0) {
        $b.SetBounds((S 60), (S 106), (S 110), (S 32))
        $z = New-Object System.Windows.Forms.Button
        $z.Text = TF 'snooze' $mins
        $z.AutoEllipsis = $true
        $z.Tag = $Text
        $z.SetBounds((S 180), (S 106), (S 140), (S 32))
        $z.Add_Click({ Add-SnoozeTimer ([string]$this.Tag); $this.FindForm().Close() })
        $p.Controls.Add($z)
    }
    $p.AcceptButton = $b
    $p.Add_FormClosed({ Stop-AlarmLoop 'message closed'; $this.Dispose() })
    Set-ControlTheme $p
    $p.Show()
    $p.Activate()
}

function Add-SnoozeTimer([string]$Text) {
    $mins = [Math]::Max(1, [int]$nudSnooze.Value)
    $secs = $mins * 60
    if (-not $Text) { $Text = T 'defMsg' }
    $x = [pscustomobject]@{ Name = (T 'snoozeName'); End = (Get-Date).AddSeconds($secs); Cmd = 'MSG: ' + $Text; Total = $secs }
    [void]$script:Extras.Add($x)
    Write-Log 'INFO' 'TIMER' ('START  EXTRA {0} s' -f $secs) ([ordered]@{ run = 0; profile = $x.Name; command = $x.Cmd; ends = $x.End; snooze = $true })
    Update-ExtraList
    Set-KeepAwake ($script:State -ne 'idle')
    Request-Save
}

function Get-Streak([DateTime[]]$Dates, [DateTime]$Today) {
    # Days in a row with at least one result, ending today (or yesterday when today has none yet)
    $set = @{}
    foreach ($d in $Dates) { $set[$d.Date] = $true }
    $day = $Today.Date
    if (-not $set.ContainsKey($day)) { $day = $day.AddDays(-1) }
    $n = 0
    while ($set.ContainsKey($day)) { $n++; $day = $day.AddDays(-1) }
    return $n
}

function Invoke-Speak([string]$Text) {
    # SPEAK: text - Windows reads the text aloud (does not wait)
    if (-not $Text) { return }
    try {
        if (-not $script:Speech) {
            Add-Type -AssemblyName System.Speech
            $script:Speech = New-Object System.Speech.Synthesis.SpeechSynthesizer
        }
        $script:Speech.Volume = [Math]::Max(10, [int]$trkVolume.Value)
        [void]$script:Speech.SpeakAsync($Text)
    } catch { Write-Log 'WARN' 'CMD' 'The text could not be spoken' (Get-ErrorData $_) }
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
            Show-Popup $Matches[1] 'Timer' -Snooze
        } elseif ($part -match '^SPEAK:\s*(.*)$') {
            Write-Log 'INFO' 'CMD' 'Part is a text to speak' ([ordered]@{ part = $n; of = $parts.Count; text = $Matches[1] })
            Invoke-Speak $Matches[1]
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
    # (faster than New-Object, which is slow when the window has many controls)
    $c = [Activator]::CreateInstance([type]$Type)
    $c.SetBounds((S $X), (S $Y), (S $W), (S $H))
    if ($null -ne $Text) { $c.Text = $Text }
    return $c
}

function New-Dialog([string]$Title, $W, $H, [string]$Start = 'CenterParent') {
    # A small fixed-size window (messages, questions, CMD Helper, setup)
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $Title
    $f.FormBorderStyle = 'FixedDialog'
    $f.MinimizeBox = $false; $f.MaximizeBox = $false
    $f.StartPosition = $Start
    $f.ClientSize = New-Object System.Drawing.Size((S $W), (S $H))
    $f.Icon = $script:AppIcon
    $f.Font = $form.Font
    return $f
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
    # Flat colors in the style of Windows 11 (8.1). Border, Hover and Press are for the flat buttons.
    if ($script:Dark) {
        $script:Pal = @{
            Back   = [System.Drawing.Color]::FromArgb(32, 32, 32)
            Fore   = [System.Drawing.Color]::FromArgb(240, 240, 240)
            Field  = [System.Drawing.Color]::FromArgb(45, 45, 45)
            Button = [System.Drawing.Color]::FromArgb(45, 45, 45)
            Border = [System.Drawing.Color]::FromArgb(68, 68, 68)
            Hover  = [System.Drawing.Color]::FromArgb(58, 58, 58)
            Press  = [System.Drawing.Color]::FromArgb(72, 72, 72)
            Nav    = [System.Drawing.Color]::FromArgb(25, 25, 25)
            Accent = [System.Drawing.Color]::FromArgb(79, 195, 247)
            Muted  = [System.Drawing.Color]::FromArgb(160, 160, 160)
            Danger = [System.Drawing.Color]::FromArgb(255, 153, 164)
            Pause  = [System.Drawing.Color]::FromArgb(253, 214, 99)
            Warn   = [System.Drawing.Color]::FromArgb(255, 99, 99)
        }
    } else {
        $script:Pal = @{
            Back   = [System.Drawing.Color]::FromArgb(243, 243, 243)
            Fore   = [System.Drawing.Color]::FromArgb(27, 27, 27)
            Field  = [System.Drawing.Color]::FromArgb(255, 255, 255)
            Button = [System.Drawing.Color]::FromArgb(251, 251, 251)
            Border = [System.Drawing.Color]::FromArgb(206, 206, 206)
            Hover  = [System.Drawing.Color]::FromArgb(236, 236, 236)
            Press  = [System.Drawing.Color]::FromArgb(222, 222, 222)
            Nav    = [System.Drawing.Color]::FromArgb(232, 232, 232)
            Accent = [System.Drawing.Color]::DarkCyan
            Muted  = [System.Drawing.Color]::FromArgb(105, 105, 105)
            Danger = [System.Drawing.Color]::FromArgb(196, 43, 28)
            Pause  = [System.Drawing.Color]::FromArgb(157, 93, 0)
            Warn   = [System.Drawing.Color]::FromArgb(196, 43, 28)
        }
    }
    $ac = $script:Accents[[Math]::Max(0, [Math]::Min($script:AccentIndex, $script:Accents.Count - 1))]
    $c = $(if ($script:Dark) { $ac.D } else { $ac.L })
    $script:Pal.Accent = [System.Drawing.Color]::FromArgb($c[0], $c[1], $c[2])
    # Text on an accent-colored button: dark on the bright (dark theme) accents, white on the deep ones
    $script:Pal.OnAccent = $(if ($script:Dark) { [System.Drawing.Color]::FromArgb(20, 20, 20) } else { [System.Drawing.Color]::White })
    # The mini window is always dark, so it uses the bright version
    $script:AccentMini = [System.Drawing.Color]::FromArgb($ac.D[0], $ac.D[1], $ac.D[2])
}

function Set-TitleTheme($f) {
    if ($script:HasNative) { try { [TimerApp.Native]::DarkTitle($f.Handle, [bool]$script:Dark) } catch { } }
}

$script:FieldTypes = @{ TextBox = 1; ComboBox = 1; NumericUpDown = 1; ListBox = 1; DateTimePicker = 1 }

function Set-ControlTheme($c) {
    # The control and everything inside it. A list instead of calling itself: much faster
    # in PowerShell (the main window has a few hundred controls).
    $p = $script:Pal
    $todo = New-Object System.Collections.Generic.Stack[object]
    $todo.Push($c)
    while ($todo.Count -gt 0) {
        $x = $todo.Pop()
        $type = $x.GetType().Name
        if ($x -is [System.Windows.Forms.Form]) { Set-TitleTheme $x }
        if ($script:FieldTypes.ContainsKey($type)) {
            $x.BackColor = $p.Field
        } elseif ($type -eq 'Button') {
            $x.FlatStyle = 'Flat'
            $x.UseVisualStyleBackColor = $false
            $x.FlatAppearance.BorderSize = 1
            $x.FlatAppearance.BorderColor = $p.Border
            $x.FlatAppearance.MouseOverBackColor = $p.Hover
            $x.FlatAppearance.MouseDownBackColor = $p.Press
            $x.BackColor = $p.Button
        } else {
            $x.BackColor = $p.Back
        }
        $x.ForeColor = $p.Fore
        foreach ($child in $x.Controls) { $todo.Push($child) }
    }
}

function Set-StartStyle {
    # Start: a filled accent button while it can be pressed
    $p = $script:Pal
    if (-not $p) { return }
    if ($btnStart.Enabled) {
        $btnStart.BackColor = $p.Accent
        $btnStart.ForeColor = $p.OnAccent
        $btnStart.FlatAppearance.BorderColor = $p.Accent
        $btnStart.FlatAppearance.MouseOverBackColor = $(if ($script:Dark) { [System.Windows.Forms.ControlPaint]::Light($p.Accent, 0.3) } else { [System.Windows.Forms.ControlPaint]::Dark($p.Accent, 0.1) })
        $btnStart.FlatAppearance.MouseDownBackColor = $(if ($script:Dark) { [System.Windows.Forms.ControlPaint]::Light($p.Accent, 0.6) } else { [System.Windows.Forms.ControlPaint]::Dark($p.Accent, 0.2) })
    } else {
        $btnStart.BackColor = $p.Button
        $btnStart.ForeColor = $p.Muted
        $btnStart.FlatAppearance.BorderColor = $p.Border
    }
}

function Set-PagesBounds {
    # Pages fill the panel; the tab control's own border and header strip are outside it
    $dr = $tabs.DisplayRectangle
    $tabs.SetBounds(-$dr.X, -$dr.Y, $pnlPages.ClientSize.Width + ($tabs.Width - $dr.Width), $pnlPages.ClientSize.Height + ($tabs.Height - $dr.Height))
}

# Group boxes: a thin rounded border in the theme color (the Windows one is white in the dark theme)
$script:GroupFont = New-Object System.Drawing.Font('Segoe UI Semibold', 9)
$script:GroupPaint = {
    param($s, $e)
    $p = $script:Pal
    if (-not $p) { return }
    $g = $e.Graphics
    $g.Clear($s.BackColor)
    $g.SmoothingMode = 'AntiAlias'
    $h = [System.Windows.Forms.TextRenderer]::MeasureText('Ag', $script:GroupFont).Height
    $top = [int]($h / 2)
    $d = [int](S 12)
    $w = $s.Width - 1
    $bottom = $s.Height - 1
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $path.AddArc(0, $top, $d, $d, 180, 90)
    $path.AddArc($w - $d, $top, $d, $d, 270, 90)
    $path.AddArc($w - $d, $bottom - $d, $d, $d, 0, 90)
    $path.AddArc(0, $bottom - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    $pen = New-Object System.Drawing.Pen($p.Border)
    $g.DrawPath($pen, $path)
    if ($s.Text) {
        $tw = [System.Windows.Forms.TextRenderer]::MeasureText($s.Text, $script:GroupFont).Width
        $bg = New-Object System.Drawing.SolidBrush($s.BackColor)
        $g.FillRectangle($bg, (S 8), 0, $tw, $h)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Text, $script:GroupFont, (New-Object System.Drawing.Point((S 8), 0)), $s.ForeColor)
        $bg.Dispose()
    }
    $pen.Dispose(); $path.Dispose()
}

function Update-Nav {
    # The bar of page buttons above the pages (8.1): texts, the open page in the accent color
    $p = $script:Pal
    if (-not $p) { return }
    $nav.BackColor = $p.Nav
    for ($i = 0; $i -lt $script:NavButtons.Count; $i++) {
        $b = $script:NavButtons[$i]
        $b.Text = $tabs.TabPages[$i].Text
        $tips.SetToolTip($b, $b.Text)
        $on = ($tabs.SelectedIndex -eq $i)
        if ($b.Checked -ne $on) { $b.Checked = $on }
        $b.BackColor = $p.Nav
        $b.FlatAppearance.CheckedBackColor = $p.Back
        $b.FlatAppearance.MouseOverBackColor = $p.Hover
        $b.FlatAppearance.MouseDownBackColor = $p.Press
        $b.ForeColor = $(if ($on) { $p.Accent } else { $p.Fore })
        $b.Font = $(if ($on) { $script:NavFontOn } else { $script:NavFont })
    }
}

function Set-Theme {
    Set-Palette
    Set-ControlTheme $form
    if (-not $script:GroupsPainted) {
        $script:GroupsPainted = $true
        $todo = New-Object System.Collections.Generic.Stack[object]
        $todo.Push($form)
        while ($todo.Count -gt 0) {
            $x = $todo.Pop()
            if ($x -is [System.Windows.Forms.GroupBox]) { $x.Add_Paint($script:GroupPaint) }
            foreach ($c in $x.Controls) { $todo.Push($c) }
        }
        Set-PagesBounds
    }
    # The title bar repaints when the window is redrawn
    if ($form.Visible) { $form.Width += 1; $form.Width -= 1 }
    # Controls with their own colors
    foreach ($l in @($lblKeys, $lblStatsNote, $lblLapHint) + $script:ToolHelp) { $l.ForeColor = $script:Pal.Muted }
    $btnDelete.ForeColor = $script:Pal.Danger
    if ($script:State -eq 'idle') { $lblTime.ForeColor = $script:Pal.Accent }
    Set-StartStyle
    Update-Nav
    $pnlChart.Invalidate()
    if ($mini.Visible) { Set-MiniStyle }
}

# ============================================================
#  Language
# ============================================================
function Set-ComboItems($Combo, [object[]]$Items, [int]$Default = 0) {
    # New texts for a list; the item that was selected stays selected
    $i = $Combo.SelectedIndex
    $Combo.Items.Clear()
    [void]$Combo.Items.AddRange($Items)
    $Combo.SelectedIndex = $(if ($i -ge 0) { $i } else { $Default })
}

function Set-Language([string]$Code) {
    if (-not $script:Lang.ContainsKey($Code)) { $Code = 'en' }
    $script:LangCode = $Code
    $script:Loading = $true

    $tabTimer.Text = T 'tabTimer'; $tabStats.Text = T 'tabStats'; $tabLog.Text = T 'tabLog'
    $tabTools.Text = T 'tabTools'; $tabAbout.Text = T 'tabAbout'

    $lblMode.Text = T 'mode'
    Set-ComboItems $cmbMode @((T 'mCountdown'), (T 'mClock'), (T 'mPomo'), (T 'mStopwatch'), (T 'mProcess'), (T 'mProcStart'), (T 'mIdle'), (T 'mNetIdle'))

    $lblH.Text = T 'hours'; $lblM.Text = T 'minutes'; $lblS.Text = T 'seconds'
    $lblClockHint.Text = T 'clockHint'
    $lblWork.Text = T 'pWork'; $lblBreak.Text = T 'pBreak'; $lblLong.Text = T 'pLong'; $lblRounds.Text = T 'pRounds'
    $lblLapHint.Text = T 'lapHint'
    $lblProc.Text = T 'procLabel'; $btnProcRefresh.Text = T 'procRefresh'
    $lblProcHint.Text = $(if ((Get-Mode) -eq 'PSTART') { T 'procStartHint' } else { T 'procHint' })
    $lblCommand.Text = T 'cmdLabel'; $btnHelper.Text = T 'cmdHelper'
    $cmdTip = (T 'cmdTip') + "`n" + (T 'speakTip')
    $tips.SetToolTip($cmbCommand, $cmdTip); $tips.SetToolTip($lblCommand, $cmdTip)
    $chkSound.Text = T 'chkSound'; $chkBeep.Text = T 'chkBeep'; $chkTray.Text = T 'chkTray'; $chkPopup.Text = T 'chkPopup'
    $grpProfile.Text = T 'grpProfile'; $btnSaveProfile.Text = T 'saveAs'; $btnDelProfile.Text = T 'delete'
    $btnStart.Text = T 'start'; $btnLap.Text = T 'lap'; $btnMini.Text = T 'mini'
    $lblKeys.Text = (T 'keys') + "`n" + (T 'keysTime')
    $btnAddMin.Text = T 'addMin'
    $grpAlerts.Text = T 'grpAlerts'; $chkTop.Text = T 'chkTop'; $chkRepeat.Text = T 'chkRepeat'
    $lblWarn.Text = T 'warnBefore'; $lblSnooze.Text = T 'snoozeMin'; $lblGoal.Text = T 'goalMin'
    $chkAskCancel.Text = T 'chkAskCancel'; $chkCloseTray.Text = T 'chkCloseTray'
    $tips.SetToolTip($nudGoal, (T 'goalTip')); $tips.SetToolTip($lblGoal, (T 'goalTip'))
    $tips.SetToolTip($nudWarn, (T 'warnTip')); $tips.SetToolTip($lblWarn, (T 'warnTip'))
    $tips.SetToolTip($nudSnooze, (T 'snoozeTip')); $tips.SetToolTip($lblSnooze, (T 'snoozeTip'))
    foreach ($qb in $script:QuickButtons) { $qb.Text = TF 'minShort' $qb.Tag }
    $dayNames = [System.Globalization.CultureInfo]::GetCultureInfo($script:LangCulture[$script:LangCode]).DateTimeFormat.AbbreviatedDayNames
    foreach ($db in $script:DayBoxes) { $db.Text = $dayNames[[int]$db.Tag]; $tips.SetToolTip($db, (T 'daysTip')) }
    $lblIdleMin.Text = T 'idleMin'; $lblNetKb.Text = T 'netKb'
    $tabExtra.Text = T 'tabExtra'; $lblExName.Text = T 'exName'; $lblExTime.Text = T 'exTime'; $lblExCmd.Text = T 'exCmd'
    if ($script:Pal) { Update-Nav }
    $btnExAdd.Text = T 'exAdd'; $btnExRemove.Text = T 'exRemove'; $lblExHint.Text = T 'exHint'
    $lvExtra.Columns[0].Text = T 'colName'; $lvExtra.Columns[1].Text = T 'colLeft'; $lvExtra.Columns[2].Text = T 'colEnds'; $lvExtra.Columns[3].Text = T 'colCmd'
    $btnReport.Text = T 'report'
    $grpMore.Text = T 'grpMore'; $chkStartup.Text = T 'chkStartup'; $chkHotkeys.Text = T 'chkHotkeys'
    $lblMelody.Text = T 'melody'; $btnSoundFile.Text = T 'soundFile'
    Set-ComboItems $cmbMelody @((T 'mel1'), (T 'mel2'), (T 'mel3'), (T 'melFile'))
    $btnExport.Text = T 'export'; $btnImport.Text = T 'import'; $btnUndoUpdate.Text = T 'undoUpdate'; $btnVersions.Text = T 'versions'
    Update-Buttons

    $lblPeriod.Text = T 'period'
    Set-ComboItems $cmbPeriod @((T 'thisWeek'), (T 'thisMonth'), (T 'allTime'), (T 'last30'))
    $lblStatsNote.Text = T 'statsNote'
    Set-ComboItems $cmbChart @((T 'chart7'), (T 'chart30'))
    $lblSProfiles.Text = T 'sProfiles'; $btnCsv.Text = T 'exportCsv'
    $lvProfiles.Columns[0].Text = T 'colProfile'; $lvProfiles.Columns[1].Text = T 'colTimers'; $lvProfiles.Columns[2].Text = T 'colTime'

    $btnLogRefresh.Text = T 'logRefresh'; $btnLogClear.Text = T 'logClear'; $btnLogOpen.Text = T 'logOpen'
    Set-ComboItems $cmbLogFilter @((T 'lfAll'), (T 'lfNoDebug'), (T 'lfTimers'), (T 'lfWarn')) 1

    $btnAbort.Text = T 'abort';     $script:ToolHelp[0].Text = T 'abortHelp'
    $btnRestore.Text = T 'restore'; $script:ToolHelp[1].Text = T 'restoreHelp'
    $btnFolder.Text = T 'folder';   $script:ToolHelp[2].Text = T 'folderHelp'
    $btnDelete.Text = T 'del';      $script:ToolHelp[3].Text = T 'delHelp'
    Update-InstallRow
    $lblAccent.Text = T 'accent'; $chkGame.Text = T 'chkGame'; $tips.SetToolTip($chkGame, (T 'gameTip'))
    $chkAwake.Text = T 'chkAwake'; $chkWake.Text = T 'chkWake'; $tips.SetToolTip($chkWake, (T 'wakeTip')); $lblVolume.Text = T 'volume'
    Set-ComboItems $cmbAccent @($script:Accents | ForEach-Object { T $_.Key }) ([Math]::Max(0, $script:AccentIndex))
    $grpMini.Text = T 'grpMini'; $lblMiniSize.Text = T 'miniSize'; $lblOpacity.Text = T 'miniOpacity'; $chkClickThrough.Text = T 'miniClick'
    Set-ComboItems $cmbMiniSize @((T 'sizeS'), (T 'sizeM'), (T 'sizeL')) 1
    $grpSettings.Text = T 'grpSettings'; $lblLanguage.Text = T 'language'; $chkDark.Text = T 'dark'
    $chkUpdates.Text = T 'chkUpdates'; $btnUpdate.Text = T 'btnUpdate'

    $menuShow.Text = T 'trayOpen'; $menuCancel.Text = T 'trayCancel'; $menuExit.Text = T 'trayExit'
    $menuMini.Text = T 'mini'
    $miniOpen.Text = T 'trayOpen'; $miniCancel.Text = T 'trayCancel'
    $menuAdd.Text = T 'addMin'; $menuSub.Text = T 'subMin'; $miniAdd.Text = T 'addMin'

    $script:Loading = $false
    Update-ProfileList $(if ($cmbProfile.SelectedIndex -gt 0) { [string]$cmbProfile.SelectedItem } else { $null })
    if ($script:State -eq 'idle') { $lblStatus.Text = T 'ready' }
    if ($tabs.SelectedTab -eq $tabStats) { Update-Stats }
    if ($tabs.SelectedTab -eq $tabAbout) { Update-About }
    if ($tabs.SelectedTab -eq $tabLog) { Update-LogView }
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
    # First start: example profiles
    Write-Log 'INFO' 'PROFILE' 'Example profiles created (first start)'
    [void]$script:Profiles.Add([pscustomobject]@{ name = 'Shutdown PC in 1 hour'; mode = 'COUNTDOWN'; seconds = 3600; clock = ''; process = ''; command = 'shutdown /s /t 60'; sound = $true; beep = $true; tray = $true })
    [void]$script:Profiles.Add([pscustomobject]@{ name = 'Bedtime shutdown'; mode = 'CLOCK'; seconds = 0; clock = '01:00'; process = ''; command = 'shutdown /s /t 120'; sound = $true; beep = $true; tray = $true })
    [void]$script:Profiles.Add([pscustomobject]@{ name = 'Study reminder 45m'; mode = 'COUNTDOWN'; seconds = 2700; clock = ''; process = ''; command = 'MSG: Study time is over. Take a break.'; sound = $true; beep = $true; tray = $false })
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
    if ($P.mode -eq 'CLOCK') { Set-ClockValue $P.clock; Set-ClockDays ([string]$P.days) }
    elseif ($P.mode -eq 'PROCESS' -or $P.mode -eq 'PSTART') { $cmbProc.Text = [string]$P.process }
    elseif ($P.mode -eq 'IDLE' -or $P.mode -eq 'NETIDLE') {
        if ($P.idleMin) { $nudIdleMin.Value = [Math]::Max(1, [Math]::Min(1440, [int]$P.idleMin)) }
        if ($P.netKb) { $nudNetKb.Value = [Math]::Max(1, [Math]::Min(100000, [int]$P.netKb)) }
    }
    else { Set-CountdownValue ([int]$P.seconds) }
    $cmbCommand.Text = [string]$P.command
    # Profiles of 4.0 and before have "tts" instead of "sound"
    $chkSound.Checked = $(if ($null -ne $P.sound) { [bool]$P.sound } elseif ($null -ne $P.tts) { [bool]$P.tts } else { $true })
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
        days = ((Get-ClockDays) -join ','); idleMin = [int]$nudIdleMin.Value; netKb = [int]$nudNetKb.Value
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
        volume = [int]$trkVolume.Value
        miniSize = [int]$cmbMiniSize.SelectedIndex
        miniOpacity = [int]$trkOpacity.Value
        clickThrough = $chkClickThrough.Checked
        days = ((Get-ClockDays) -join ',')
        idleMin = [int]$nudIdleMin.Value
        netKb = [int]$nudNetKb.Value
        melody = [int]$cmbMelody.SelectedIndex
        soundFile = $script:SoundFile
        hotkeys = $chkHotkeys.Checked
        chartDays = [int]$cmbChart.SelectedIndex
        extras = @($script:Extras | ForEach-Object { @{ name = $_.Name; ends = $_.End.ToString('o'); cmd = $_.Cmd; total = $_.Total } })
        skipVersion = $script:SkipVersion
        lastVersion = $script:Version
        askInstalled = $script:AskInstalled
        top = $chkTop.Checked
        repeatAlarm = $chkRepeat.Checked
        warnMin = [int]$nudWarn.Value
        snoozeMin = [int]$nudSnooze.Value
        askCancel = $chkAskCancel.Checked
        closeToTray = $chkCloseTray.Checked
        goalMin = [int]$nudGoal.Value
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
            $level = $(if (@('window', 'mini', 'statsPeriod', 'chartDays', 'extras') -contains $k) { 'DEBUG' } else { 'INFO' })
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
        $json = $obj | ConvertTo-Json -Depth 4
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
        $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
        $o = $(if ($raw.Trim()) { $raw | ConvertFrom-Json })
        Write-Log 'INFO' 'SETTINGS' 'Settings file read' ([ordered]@{ file = $Path; bytes = (Get-Item -LiteralPath $Path).Length })
        # The text as it is, on one line (making the JSON again only for the log was slow)
        Write-Log 'DEBUG' 'SETTINGS' 'Settings file content' ([ordered]@{ json = ($raw -replace '\s*\r?\n\s*', '').Trim() })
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
        Set-ClockValue $o.clock
        if ($o.work) { $nudWork.Value = $o.work }
        if ($o.brk) { $nudBreak.Value = $o.brk }
        if ($o.lbrk) { $nudLong.Value = $o.lbrk }
        if ($null -ne $o.rounds) { $nudRounds.Value = $o.rounds }
        if ($o.process) { $cmbProc.Text = [string]$o.process }
        $cmbCommand.Text = [string]$o.command
        $chkSound.Checked = $(if ($null -ne $o.sound) { [bool]$o.sound } elseif ($null -ne $o.tts) { [bool]$o.tts } else { $true }); $chkBeep.Checked = [bool]$o.beep
        $chkTray.Checked = [bool]$o.tray; $chkPopup.Checked = [bool]$o.popup
        if ($o.mini) { $script:MiniPos = New-Object System.Drawing.Point([int]$o.mini.x, [int]$o.mini.y) }
        if ($null -ne $o.updates) { $chkUpdates.Checked = [bool]$o.updates }
        $script:Loading = $true
        if ($null -ne $o.game) { $chkGame.Checked = [bool]$o.game }
        if ($null -ne $o.awake) { $chkAwake.Checked = [bool]$o.awake }
        if ($null -ne $o.wake) { $chkWake.Checked = [bool]$o.wake }
        if ($null -ne $o.volume) { $trkVolume.Value = [Math]::Max(0, [Math]::Min(100, [int]$o.volume)) }
        if ($null -ne $o.miniSize -and [int]$o.miniSize -ge 0 -and [int]$o.miniSize -le 2) { $cmbMiniSize.SelectedIndex = [int]$o.miniSize }
        if ($null -ne $o.miniOpacity) { $trkOpacity.Value = [Math]::Max(40, [Math]::Min(100, [int]$o.miniOpacity)) }
        if ($null -ne $o.clickThrough) { $chkClickThrough.Checked = [bool]$o.clickThrough }
        if ($null -ne $o.days) { Set-ClockDays ([string]$o.days) }
        if ($o.idleMin) { $nudIdleMin.Value = [Math]::Max(1, [Math]::Min(1440, [int]$o.idleMin)) }
        if ($o.netKb) { $nudNetKb.Value = [Math]::Max(1, [Math]::Min(100000, [int]$o.netKb)) }
        if ($null -ne $o.soundFile) { $script:SoundFile = [string]$o.soundFile }
        if ($null -ne $o.melody -and [int]$o.melody -ge 0 -and [int]$o.melody -le 3) { $cmbMelody.SelectedIndex = [int]$o.melody }
        if ($null -ne $o.hotkeys) { $chkHotkeys.Checked = [bool]$o.hotkeys }
        if ($null -ne $o.chartDays -and [int]$o.chartDays -ge 0 -and [int]$o.chartDays -le 1) { $cmbChart.SelectedIndex = [int]$o.chartDays }
        if ($o.skipVersion) { $script:SkipVersion = [string]$o.skipVersion }
        if ($null -ne $o.askInstalled) { $script:AskInstalled = [bool]$o.askInstalled }
        if ($o.extras) { Import-Extras $o.extras }
        if ($null -ne $o.top) { $chkTop.Checked = [bool]$o.top; $form.TopMost = $chkTop.Checked }
        if ($null -ne $o.repeatAlarm) { $chkRepeat.Checked = [bool]$o.repeatAlarm }
        if ($null -ne $o.warnMin) { $nudWarn.Value = [Math]::Max(0, [Math]::Min(120, [int]$o.warnMin)) }
        if ($null -ne $o.snoozeMin) { $nudSnooze.Value = [Math]::Max(0, [Math]::Min(120, [int]$o.snoozeMin)) }
        if ($null -ne $o.askCancel) { $chkAskCancel.Checked = [bool]$o.askCancel }
        if ($null -ne $o.closeToTray) { $chkCloseTray.Checked = [bool]$o.closeToTray }
        if ($null -ne $o.goalMin) { $nudGoal.Value = [Math]::Max(0, [Math]::Min(1440, [int]$o.goalMin)) }
        $script:Loading = $false
        if ($null -ne $o.statsPeriod -and [int]$o.statsPeriod -ge 0 -and [int]$o.statsPeriod -le 3) {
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
    $f = New-Dialog (T 'helperTitle') 490 440

    $f.Controls.Add((New-Control System.Windows.Forms.Label 10 10 470 20 (T 'helperQ')))
    $rows = @(@('link', 'hLink'), @('file', 'hFile'), @('kill', 'hKill'), @('loop', 'hLoop'),
              @('sleep', 'hSleep'), @('power', 'hPower'), @('msg', 'hMsg'), @('speak', 'hSpeak'), @('lock', 'hLock'))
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
    $txtSpeak = New-Control System.Windows.Forms.TextBox 185 290 295 24 (T 'defSpeak')
    $f.Controls.AddRange(@($txtLink, $txtFile, $btnBrowse, $cmbKill, $cmbPower, $lblExtra, $nudExtra, $txtMsg, $txtSpeak))

    $txtLink.Add_Enter({ $radios['link'].Checked = $true }.GetNewClosure())
    $txtFile.Add_Enter({ $radios['file'].Checked = $true }.GetNewClosure())
    $cmbKill.Add_Enter({ $radios['kill'].Checked = $true }.GetNewClosure())
    $cmbPower.Add_Enter({ $radios['power'].Checked = $true }.GetNewClosure())
    $nudExtra.Add_Enter({ $radios['power'].Checked = $true }.GetNewClosure())
    $txtMsg.Add_Enter({ $radios['msg'].Checked = $true }.GetNewClosure())
    $txtSpeak.Add_Enter({ $radios['speak'].Checked = $true }.GetNewClosure())
    foreach ($tb in $txtLink, $txtFile, $txtMsg, $txtSpeak) { $tb.Add_MouseUp({ if ($this.SelectionLength -eq 0) { $this.SelectAll() } }) }
    $btnBrowse.Add_Click({
        $radios['file'].Checked = $true
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        if ($dlg.ShowDialog() -eq 'OK') { $txtFile.Text = $dlg.FileName }
    }.GetNewClosure())

    $chkAppend = New-Control System.Windows.Forms.CheckBox 10 362 470 24 (T 'hAppend')
    $chkAppend.Enabled = ($cmbCommand.Text.Trim() -ne '' -and $cmbCommand.Text.Trim() -ne 'LOOP')
    $f.Controls.Add($chkAppend)
    $btnOk = New-Control System.Windows.Forms.Button 260 397 120 32 (T 'useCmd')
    $btnNo = New-Control System.Windows.Forms.Button 385 397 95 32 (T 'cancel')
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
            'speak' {
                $m = $txtSpeak.Text.Trim()
                if (-not $m) { $m = T 'defSpeak' }
                $cmd = 'SPEAK: ' + $m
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
    if ($mini -and $mini.Visible) { $miniTime.Text = $Text; Update-MiniInfo }
}

function Update-MiniInfo {
    # Mini timer: what runs (medium and large size) and a thin bar that fills up
    if (-not ($mini -and $mini.Visible)) { return }
    $showInfo = $cmbMiniSize.SelectedIndex -ge 1 -and $script:State -ne 'idle'
    $miniInfo.Visible = $showInfo
    if ($showInfo -and $miniInfo.Text -ne $lblStatus.Text) { $miniInfo.Text = $lblStatus.Text }
    $frac = -1
    if ($script:State -ne 'idle' -and @('COUNTDOWN', 'CLOCK', 'POMODORO') -contains $script:RunMode -and $script:Total -gt 0) {
        $left = $(if ($script:State -eq 'paused') { $script:Left.TotalSeconds } else { ($script:EndTime - (Get-Date)).TotalSeconds })
        $frac = [Math]::Max(0.0, [Math]::Min(1.0, ($script:Total - $left) / $script:Total))
    }
    $miniBar.Visible = $frac -ge 0
    if ($frac -ge 0) { $miniFill.Width = [int]($miniBar.ClientSize.Width * $frac) }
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
    $canAdd = $running -and ($mode -eq 'COUNTDOWN' -or $mode -eq 'POMODORO')
    $btnAddMin.Visible = $canAdd
    $menuAdd.Enabled = $canAdd; $menuSub.Enabled = $canAdd; $miniAdd.Enabled = $canAdd
    $btnLap.Enabled = $running -and $mode -eq 'STOPWATCH'
    $btnLap.Visible = $mode -eq 'STOPWATCH'
    $btnCancel.Enabled = $running
    $btnCancel.Text = $(if ($mode -eq 'STOPWATCH') { T 'stop' } else { T 'cancel' })
    $menuCancel.Enabled = $running
    $miniCancel.Enabled = $running
    Set-StartStyle
}

function Set-KeepAwake([bool]$On) {
    # The PC does not go to sleep while a timer runs (Settings > Keep the PC awake)
    if (-not $script:HasNative) { return }
    $want = ($On -or $script:Extras.Count -gt 0) -and $chkAwake.Checked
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
        $script:EndedAt = Get-Date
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
    $script:WarnDone = $false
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

function Get-NextClockTime([DateTime]$Now, [int]$Hour, [int]$Minute, [int[]]$Days) {
    # The next time HH:mm comes, on one of the days (0 Sunday ... 6 Saturday); no days = any day
    $t = $Now.Date.AddHours($Hour).AddMinutes($Minute)
    for ($i = 0; $i -lt 8; $i++) {
        $c = $t.AddDays($i)
        if ($c -gt $Now -and (-not $Days -or $Days.Count -eq 0 -or $Days -contains [int]$c.DayOfWeek)) { return $c }
    }
    return $t.AddDays(1)
}

function Set-ClockDays([string]$Text) {
    $want = @($Text -split ',' | Where-Object { $_ -match '^\d$' } | ForEach-Object { [int]$_ })
    foreach ($db in $script:DayBoxes) { $db.Checked = $want -contains [int]$db.Tag }
}

function Get-ClockDays {
    return @($script:DayBoxes | Where-Object { $_.Checked } | ForEach-Object { [int]$_.Tag })
}

function Get-StartSeconds {
    if ((Get-Mode) -eq 'CLOCK') {
        $now = Get-Date
        $target = Get-NextClockTime $now $dtClock.Value.Hour $dtClock.Value.Minute (Get-ClockDays)
        return [int][Math]::Ceiling(($target - $now).TotalSeconds)
    }
    return Get-CountdownSeconds
}

function Get-StartData([string]$Mode) {
    # Everything about a timer that starts, for the log
    $d = [ordered]@{ run = $script:RunId; mode = $Mode; profile = $script:RunProfile }
    if (@('POMODORO', 'STOPWATCH') -notcontains $Mode) {
        $cmd = $cmbCommand.Text.Trim()
        $parts = Split-Commands $cmd
        $d.command = $cmd; $d.parts = $parts.Count; $d.loop = ($parts -contains 'LOOP')
    }
    $d.sound = $chkSound.Checked; $d.red_last10 = $chkBeep.Checked; $d.tray = $chkTray.Checked; $d.popup = $chkPopup.Checked
    $d.game_mode = $chkGame.Checked
    return $d
}

function Start-Timer {
    $mode = Get-Mode
    $script:RunId++
    $script:LoopCount = 0
    $script:RunProfile = $(if ($cmbProfile.SelectedIndex -gt 0) { [string]$cmbProfile.SelectedItem } else { '' })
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
        { $_ -eq 'PROCESS' -or $_ -eq 'PSTART' } {
            $name = $cmbProc.Text.Trim() -replace '\.exe$', ''
            if (-not $name) { Write-Log 'INFO' 'TIMER' 'Not started: no program name'; Show-Info (T 'procEnter'); return }
            $found = Get-WatchedProcess $name
            if ($mode -eq 'PROCESS' -and $found.Count -eq 0) {
                Write-Log 'INFO' 'TIMER' 'Not started: program is not running' ([ordered]@{ name = $name })
                Show-Info (TF 'procNotRunning' $name); return
            }
            Save-Settings -Backup
            # PSTART: copies that already run do not count, Timer waits for a new one
            $script:ProcKnown = @{}
            foreach ($pr in $found) { $script:ProcKnown[$pr.Id] = $true }
            $script:RunMode = $mode
            $script:ProcName = $name
            $script:ProcSince = Get-Date
            $script:ProcCheck = Get-Date
            $script:State = 'running'
            $lblStatus.Text = TF $(if ($mode -eq 'PSTART') { 'procStartWaiting' } else { 'procWaiting' }) $name
            $d = Get-StartData $mode
            $d.process = $name; $d.pids = @($script:ProcKnown.Keys)
            Write-TimerLog ('START  {0} {1}, command: {2}' -f $mode, $name, $cmbCommand.Text) $d
            Set-Running $true
            Set-TaskbarProgress 1 0 1
        }
        { $_ -eq 'IDLE' -or $_ -eq 'NETIDLE' } {
            Save-Settings -Backup
            $script:RunMode = $mode
            $script:IdleNeed = [int]$nudIdleMin.Value * 60
            $script:ProcSince = Get-Date
            $script:ProcCheck = Get-Date
            $script:NetQuietSince = Get-Date
            $script:NetLastBytes = -1
            $script:State = 'running'
            $lblStatus.Text = TF $(if ($mode -eq 'NETIDLE') { 'netWaiting' } else { 'idleWaiting' }) ([int]$nudIdleMin.Value)
            $d = Get-StartData $mode
            $d.minutes = [int]$nudIdleMin.Value
            if ($mode -eq 'NETIDLE') { $d.below_kb_s = [int]$nudNetKb.Value }
            Write-TimerLog ('START  {0} {1} min, command: {2}' -f $mode, $nudIdleMin.Value, $cmbCommand.Text) $d
            Set-Running $true
            Set-TaskbarProgress 2 0 $script:IdleNeed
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

function Add-TimerTime([int]$Seconds) {
    # +1 / -1 minute while a Countdown or Pomodoro runs (keys + and -, tray and mini menus)
    if ($script:State -eq 'idle' -or @('COUNTDOWN', 'POMODORO') -notcontains $script:RunMode) { return }
    if ($script:State -eq 'paused') {
        $new = $script:Left.TotalSeconds + $Seconds
        if ($new -lt 1) { return }
        $script:Left = [TimeSpan]::FromSeconds($new)
        Set-TimeText (Format-Seconds ([int][Math]::Ceiling($new))) $script:Pal.Pause
    } else {
        if (($script:EndTime - (Get-Date)).TotalSeconds + $Seconds -lt 1) { return }
        $script:EndTime = $script:EndTime.AddSeconds($Seconds)
    }
    $script:Total = [Math]::Max(1, $script:Total + $Seconds)
    $script:WarnDone = $false
    Write-TimerLog ('TIME   {0}{1}' -f $(if ($Seconds -ge 0) { '+' } else { '' }), $Seconds) ([ordered]@{ mode = $script:RunMode; phase = $script:Phase; total_s = $script:Total; ends = $script:EndTime })
    if ($script:State -eq 'running') {
        Reset-EndTimer
        Update-WakeTimer
        Update-Display
    }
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
    if ($chkAskCancel.Checked -and -not (Ask-YesNo (T 'cancelQ'))) { Write-Log 'DEBUG' 'TIMER' 'Cancel asked, user said no' ([ordered]@{ run = $script:RunId }); return }
    $left = $(if ($script:State -eq 'paused') { $script:Left } else { $script:EndTime - (Get-Date) })
    $script:State = 'idle'
    if ($script:RunMode -eq 'POMODORO') { Write-TimerLog "POMODORO cancelled after $($script:Done) work rounds" ([ordered]@{ phase = $script:Phase; round = $script:Round }) }
    $cd = [ordered]@{ mode = $script:RunMode; reason = 'user' }
    if (@('PROCESS', 'PSTART', 'IDLE', 'NETIDLE') -contains $script:RunMode) { $cd.waited_s = (Get-Date) - $script:ProcSince; $cd.process = $script:ProcName }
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
    $runs = @($parts | Where-Object { $_ -notmatch '^(MSG|SPEAK):' -and $_ -ne 'LOOP' }).Count -gt 0
    # LOOP can stand alone or with other commands (they run, then the timer starts again)
    $loop = ($parts -contains 'LOOP') -and @('PROCESS', 'PSTART', 'IDLE', 'NETIDLE') -notcontains $script:RunMode
    $mins = [int]($script:IdleNeed / 60)
    switch ($script:RunMode) {
        'IDLE'    { $text = $(if ($runs) { TF 'endIdleCmd' $mins } else { TF 'endIdleNo' $mins }) }
        'NETIDLE' { $text = $(if ($runs) { TF 'endNetCmd' $mins } else { TF 'endNetNo' $mins }) }
        'PSTART'  { $text = $(if ($runs) { TF 'endPStartCmd' $script:ProcName } else { TF 'endPStartNo' $script:ProcName }) }
        'CLOCK'   { $text = $(if ($runs) { TF 'endClockCmd' $script:ClockText } else { TF 'endClockNo' $script:ClockText }) }
        'PROCESS' { $text = $(if ($runs) { TF 'endProcCmd' $script:ProcName } else { TF 'endProcNo' $script:ProcName }) }
        default   { $text = $(if ($runs) { T 'endTimeCmd' } else { T 'endTimeNo' }) }
    }
    if ($loop) { $text = T 'endLoop' }
    Write-Log 'DEBUG' 'TIMER' 'Timer end' ([ordered]@{ run = $script:RunId; mode = $script:RunMode; parts = $parts.Count; message = $isMsg; windows_commands = $runs; loop = $loop; popup = $chkPopup.Checked; text = $text })
    Play-Alarm -Repeat:((-not $loop) -and ($chkPopup.Checked -or $isMsg))
    if ($chkPopup.Checked -and -not $isMsg) { Show-Popup $text 'Timer' -Snooze:(-not $loop) }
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
            Play-Alarm -Repeat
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

    if ($script:RunMode -eq 'IDLE' -or $script:RunMode -eq 'NETIDLE') {
        if (((Get-Date) - $script:ProcCheck).TotalSeconds -ge 1) {
            $script:ProcCheck = Get-Date
            $quiet = Get-QuietSeconds
            Set-TimeText (Format-Seconds ([Math]::Max(0, $script:IdleNeed - [int]$quiet))) $script:Pal.Accent
            Set-TaskbarProgress 2 ([Math]::Min($quiet, $script:IdleNeed)) $script:IdleNeed
            if ($quiet -ge $script:IdleNeed) {
                $script:State = 'idle'
                $el = (Get-Date) - $script:ProcSince
                $kind = $(if ($script:RunMode -eq 'NETIDLE') { 'NETIDLE' } else { 'IDLE   ' })
                $nd = [ordered]@{ waited_s = $el; needed_s = $script:IdleNeed }
                if ($script:RunMode -eq 'NETIDLE') { $nd.kb_s = [Math]::Round($script:NetRate / 1KB, 1) }
                Write-TimerLog ('{0} {1}' -f $kind, [int]$el.TotalSeconds) $nd
                Complete-Command
            }
        }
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
    # Settings > Warn before the end: one notification this many minutes before the end
    $warn = [int]$nudWarn.Value * 60
    if (-not $script:WarnDone -and $warn -gt 0 -and $script:Total -gt $warn -and $msLeft -gt 0 -and $msLeft -le $warn * 1000) {
        $script:WarnDone = $true
        Write-Log 'INFO' 'TIMER' 'Warning before the end' ([ordered]@{ run = $script:RunId; minutes = $nudWarn.Value; left_s = [Math]::Round($msLeft / 1000, 1) })
        Show-Balloon (TF 'warnLeft' ([int]$nudWarn.Value) $lblStatus.Text)
        [System.Media.SystemSounds]::Asterisk.Play()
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
    Set-TaskbarProgress 2 ($script:Total - $msLeft / 1000) $script:Total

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
    $miniFill.BackColor = $script:AccentMini
    $miniBar.BackColor = [System.Drawing.Color]::FromArgb(60, 60, 60)
    $miniInfo.Font = New-Object System.Drawing.Font('Segoe UI', $(if ($cmbMiniSize.SelectedIndex -ge 2) { 9 } else { 7.5 }))
    $miniInfo.Height = (S $(if ($cmbMiniSize.SelectedIndex -ge 2) { 18 } else { 14 }))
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
    # First time, or no longer on a screen: bottom right of the main screen
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $corner = New-Object System.Drawing.Point(($wa.Right - $mini.Width - 20), ($wa.Bottom - $mini.Height - 20))
    if (-not $script:MiniPos) { $script:MiniPos = $corner }
    $onScreen = $false
    foreach ($s in [System.Windows.Forms.Screen]::AllScreens) {
        if ($s.WorkingArea.Contains($script:MiniPos)) { $onScreen = $true }
    }
    if (-not $onScreen) { $script:MiniPos = $corner }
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
    Update-MiniInfo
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
        3 { $from = $now.Date.AddDays(-29) }                                 # last 30 days
        default { $from = [DateTime]::MinValue }
    }
    $chartDays = $(if ($cmbChart.SelectedIndex -eq 1) { 30 } else { 7 })
    $timers = 0; $timerSec = 0; $pomo = 0; $focus = 0; $sw = 0; $cancel = 0
    $days = @{}
    for ($i = 0; $i -lt $chartDays; $i++) { $days[$now.Date.AddDays(-$i)] = 0 }
    $byProfile = @{}
    $doneDays = New-Object System.Collections.Generic.List[DateTime]
    $todaySec = 0

    $watch = [Diagnostics.Stopwatch]::StartNew()
    $entries = @(Get-LogEntries)
    $script:StatEntries = $entries
    foreach ($e in $entries) {
        $sec = $e.Seconds
        $inPeriod = $e.Date -ge $from
        $counted = $true
        switch -regex ($e.Kind) {
            '^(DONE|PROC|PSTART|IDLE|NETIDLE)$' { if ($inPeriod) { $timers++; $timerSec += $sec } }
            '^POMO$'   { if ($inPeriod) { $pomo++; $focus += $sec } }
            '^SWATCH$' { if ($inPeriod) { $sw += $sec } }
            '^CANCEL$' { if ($inPeriod) { $cancel++ }; $counted = $false }
        }
        if ($counted -and $days.ContainsKey($e.Date.Date)) { $days[$e.Date.Date] += $sec }
        if ($counted) { $doneDays.Add($e.Date); if ($e.Date.Date -eq $now.Date) { $todaySec += $sec } }
        if ($counted -and $inPeriod) {
            $key = $(if ($e.Profile) { $e.Profile } else { T 'noProfile' })
            if (-not $byProfile.ContainsKey($key)) { $byProfile[$key] = @(0, 0) }
            $byProfile[$key] = @(($byProfile[$key][0] + 1), ($byProfile[$key][1] + $sec))
        }
    }

    Write-Log 'DEBUG' 'STATS' 'Statistics updated' ([ordered]@{
        period = $cmbPeriod.SelectedIndex; from = $from; entries = $entries.Count; timers = $timers; timer_s = $timerSec
        pomodoros = $pomo; focus_s = $focus; stopwatch_s = $sw; cancelled = $cancel; profiles = $byProfile.Count; ms = $watch.ElapsedMilliseconds })
    $valTimers.Text = [string]$timers
    $valTimerTime.Text = Format-Duration $timerSec
    $valPomo.Text = [string]$pomo
    $valFocus.Text = Format-Duration $focus
    $valSw.Text = Format-Duration $sw
    $valCancel.Text = [string]$cancel
    $streak = Get-Streak $doneDays.ToArray() $now
    if ([int]$nudGoal.Value -gt 0) { $lblStreak.Text = TF 'todayGoal' (Format-Duration $todaySec) (Format-Duration ([int]$nudGoal.Value * 60)) $streak }
    else { $lblStreak.Text = TF 'todayStreak' (Format-Duration $todaySec) $streak }
    if ([int]$nudGoal.Value -gt 0 -and $todaySec -ge [int]$nudGoal.Value * 60) { $lblStreak.ForeColor = $script:Pal.Accent } else { $lblStreak.ForeColor = $script:Pal.Fore }
    $lblSTimers.Text = T 'sTimers'; $lblSTimerTime.Text = T 'sTimerTime'; $lblSPomo.Text = T 'sPomo'
    $lblSFocus.Text = T 'sFocus'; $lblSSw.Text = T 'sSw'; $lblSCancel.Text = T 'sCancel'

    $lvProfiles.BeginUpdate()
    $lvProfiles.Items.Clear()
    foreach ($k in ($byProfile.Keys | Sort-Object { -$byProfile[$_][1] })) {
        $it = New-Object System.Windows.Forms.ListViewItem([string]$k)
        [void]$it.SubItems.Add([string]$byProfile[$k][0])
        [void]$it.SubItems.Add((Format-Duration $byProfile[$k][1]))
        [void]$lvProfiles.Items.Add($it)
    }
    $lvProfiles.EndUpdate()

    $culture = [System.Globalization.CultureInfo]::GetCultureInfo($script:LangCulture[$script:LangCode])
    $data = @()
    for ($i = $chartDays - 1; $i -ge 0; $i--) {
        $d = $now.Date.AddDays(-$i)
        # 30 days: only every 5th day gets a label, so they do not overlap
        $label = $(if ($chartDays -eq 7) { $culture.DateTimeFormat.GetAbbreviatedDayName($d.DayOfWeek) } elseif ($i % 5 -eq 0) { [string]$d.Day } else { '' })
        $data += [pscustomobject]@{ Label = $label; Value = [int][Math]::Round($days[$d] / 60) }
    }
    $script:ChartData = $data
    $pnlChart.Invalidate()
}

function Export-StatsCsv {
    # All timer results (from all log parts) as a table for Excel
    if (-not $script:StatEntries) { Update-Stats }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'CSV (*.csv)|*.csv'
    $dlg.FileName = 'Timer-statistics-{0}.csv' -f (Get-Date -Format 'yyyy-MM-dd')
    if ($dlg.ShowDialog() -ne 'OK') { return }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('date;kind;seconds;profile')
    foreach ($e in $script:StatEntries) {
        $lines.Add(('{0};{1};{2};{3}' -f $e.Date.ToString('yyyy-MM-dd HH:mm:ss'), $e.Kind, $e.Seconds, ($e.Profile -replace ';', ',')))
    }
    try {
        [IO.File]::WriteAllLines($dlg.FileName, $lines, (New-Object System.Text.UTF8Encoding($true)))
        Write-Log 'INFO' 'STATS' 'Statistics exported' ([ordered]@{ file = $dlg.FileName; rows = $lines.Count - 1 })
        Show-Info (TF 'csvSaved' $dlg.FileName)
    } catch { Write-Log 'ERROR' 'STATS' 'CSV could not be saved' (Get-ErrorData $_); Show-Info $_.Exception.Message }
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

function Get-WaitLines([int]$WaitPid, [int]$MaxSeconds) {
    # Start of the small .cmd scripts below: wait until Timer (process $WaitPid) has closed
    return @('@echo off', 'set n=0', ':wait', 'timeout /t 1 /nobreak >nul', 'set /a n+=1',
        ('tasklist /fi "PID eq {0}" 2>nul | find " {0} " >nul && if %n% lss {1} goto wait' -f $WaitPid, $MaxSeconds))
}

function Start-CleanupAfterExit([string[]]$Paths, [string]$Folder, [bool]$WholeFolder) {
    # Timer.exe (and its folder) are in use while Timer runs. A small script waits until
    # this Timer has really closed (also while a message box is still open), then deletes them.
    $cmdFile = Join-Path $env:TEMP ('timer_cleanup_{0}.cmd' -f $PID)
    $lines = Get-WaitLines $PID 900
    foreach ($f in $Paths) { $lines += ('del /f /q "{0}" >nul 2>&1' -f $f) }
    if ($Folder) {
        # Without /s, rd removes the folder only when it is empty (other files stay)
        $lines += $(if ($WholeFolder) { 'rd /s /q "{0}" >nul 2>&1' -f $Folder } else { 'rd "{0}" >nul 2>&1' -f $Folder })
    }
    $lines += 'del "%~f0"'
    [IO.File]::WriteAllLines($cmdFile, [string[]]$lines, $script:Oem)
    Start-Process cmd.exe -ArgumentList "/c `"$cmdFile`"" -WindowStyle Hidden
    Write-Log 'INFO' 'TOOLS' 'Clean-up after closing prepared' ([ordered]@{ script = $cmdFile; files = $Paths.Count; folder = $Folder; whole_folder = $WholeFolder })
}

function Remove-Timer {
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    if (-not (Ask-YesNo (TF 'deleteQ' $script:Root) 'Warning')) { return }
    Write-Log 'INFO' 'TOOLS' 'Deleting Timer and its files' ([ordered]@{ folder = $script:Root; installed = (Test-Installed) })
    $paths = @('Timer.exe', 'Timer.ps1', 'Timer.bat', 'timer.ico', 'timer.json', 'timer.json.bak', 'profiles.json',
        'timer.log', 'timer.log.1', 'timer.log.2', 'timer.log.3', 'timer.history.log') | ForEach-Object { Join-Path $script:Root $_ }
    if ($env:TIMER_EXE) { $paths = @($env:TIMER_EXE) + $paths }
    Start-CleanupAfterExit $paths $script:Root $false
    $script:NoLog = $true
    $tray.Visible = $false
    foreach ($f in $paths) { Remove-Item -LiteralPath $f -Force -ErrorAction Ignore }
    Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Timer.lnk') -Force -ErrorAction Ignore
    if (Test-Installed) { Remove-InstallInfo }
    Set-Startup $false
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
    return [BitConverter]::ToString($hash).Replace('-', '').ToLowerInvariant()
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
        if (-not $manual -and $script:SkipVersion -and $tag -eq $script:SkipVersion) {
            Write-Log 'INFO' 'UPDATE' 'Version skipped (it did not start before, or you went back from it)' ([ordered]@{ tag = $tag }); return
        }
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
        # Everything new since this version: the notes of all releases in between
        $script:UpdateRel = $rel; $script:UpdateTag = $tag; $script:UpdateSame = $same
        Start-Background $script:WebWork @("https://api.github.com/repos/$($script:Repo)/releases?per_page=100", $null, 8000) {
            param($list, $err2)
            $from = $(if ($script:UpdateSame) { '' } else { $script:Version })
            $notes = $(if ($script:UpdateSame) { ((([string]$script:UpdateRel.body) -replace "`r", '').Trim() -replace "`n", "`r`n") }
                       else { Get-ReleaseNotes $list $from $script:UpdateTag ([string]$script:UpdateRel.body) })
            $yes = Show-TextDialog 'Timer' (TF 'updHead' $script:UpdateTag $script:Version) $notes -YesNo
            Write-Log 'INFO' 'UPDATE' 'Update offered' ([ordered]@{ newest = $script:UpdateTag; same_version_new_build = $script:UpdateSame; list_error = $err2; notes_chars = $notes.Length; accepted = $yes })
            if (-not $yes) { return }
            Install-Update $script:UpdateRel $script:UpdateTag
        }
    }
}

function Get-ReleaseNotes([string]$Json, [string]$From, [string]$To, [string]$Fallback) {
    # The notes of every release after $From up to $To, newest first ("Timer 6.2" + its lines).
    # $Fallback (the newest release's notes) is used when the list cannot be read.
    $clean = { param($t) ((([string]$t) -replace "`r", '' -replace '(?m)^#+\s*', '' -replace '\*\*', '').Trim()) }
    $vFrom = $null; $vTo = $null
    [void][Version]::TryParse($From, [ref]$vFrom)
    if (-not $vFrom) { $vFrom = [Version]'0.0' }
    if ($Json -and [Version]::TryParse($To, [ref]$vTo)) {
        try {
            $rels = $Json | ConvertFrom-Json
            $list = @()
            foreach ($r in @($rels)) {
                if (-not $r -or $r.draft -or $r.prerelease) { continue }
                $v = $null
                if (-not [Version]::TryParse(([string]$r.tag_name).TrimStart('v', 'V'), [ref]$v)) { continue }
                if ($v -gt $vFrom -and $v -le $vTo) { $list += [pscustomobject]@{ V = $v; Text = ('Timer {0}' -f $v) + "`n" + (& $clean $r.body) } }
            }
            if ($list.Count -gt 0) { return ((@($list | Sort-Object V -Descending | ForEach-Object { $_.Text }) -join "`n`n") -replace "`n", "`r`n") }
        } catch { }
    }
    return ((& $clean $Fallback) -replace "`n", "`r`n")
}

function Show-TextDialog([string]$Title, [string]$Head, [string]$Body, [switch]$YesNo) {
    # A window with a heading and a long text that can be scrolled. With -YesNo: returns $true for Yes.
    $f = New-Dialog $Title 470 440 'CenterScreen'
    $f.TopMost = $true
    $h = New-Control System.Windows.Forms.Label 12 10 446 50 $Head
    $t = New-Control System.Windows.Forms.TextBox 12 64 446 320 $Body
    $t.Multiline = $true; $t.ReadOnly = $true; $t.ScrollBars = 'Vertical'
    $t.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    if ($YesNo) {
        $ok = New-Control System.Windows.Forms.Button 228 394 120 34 (T 'updNow')
        $no = New-Control System.Windows.Forms.Button 353 394 105 34 (T 'updLater')
        $f.CancelButton = $no
        $no.DialogResult = 'Cancel'
        $f.Controls.Add($no)
    } else {
        $ok = New-Control System.Windows.Forms.Button 353 394 105 34 (T 'ok')
        $f.CancelButton = $ok
    }
    $ok.DialogResult = 'OK'
    $f.AcceptButton = $ok
    $f.Controls.AddRange(@($h, $t, $ok))
    Set-ControlTheme $f
    $f.Add_Shown({ $this.ActiveControl = $this.AcceptButton })
    $r = $f.ShowDialog()
    $f.Dispose()
    return ($r -eq 'OK')
}

function Get-PreviousVersion($LastVersion, [string[]]$Lines, $Saved, [string]$Current) {
    # Which version ran before this one, to show what is new since then:
    # 1. timer.json of 7.1 and later remembers it
    # 2. the log of 5.3 and later: "UPDATE to 7.1 | from=6.2"
    # 3. the old log: the "UPDATE to" line before the last one
    # 4. settings that only some versions have (rough)
    if ($LastVersion) { return [string]$LastVersion }
    $esc = [regex]::Escape($Current)
    for ($i = $Lines.Count - 1; $i -ge 0; $i--) {
        if ($Lines[$i] -match ("UPDATE to {0} \| from=([0-9.]+)" -f $esc)) { return $Matches[1] }
    }
    $old = @($Lines | ForEach-Object { if ($_ -match '^\[\d\d\.\d\d\.\d{4} [\d:]+\] UPDATE to ([0-9.]+)') { $Matches[1] } })
    if ($old.Count -ge 2 -and $old[$old.Count - 1] -eq $Current) { return $old[$old.Count - 2] }
    if ($Saved) {
        $names = @($Saved.PSObject.Properties | ForEach-Object { $_.Name })
        if ($names -contains 'volume') { return '6.1' }
        if ($names -contains 'awake') { return '6.0' }
        if ($names -contains 'game') { return '5.0' }
        if ($names -contains 'updates') { return '4.2' }
        if ($names -contains 'dark') { return '4.0' }
        return '3.1'
    }
    return ''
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

function Get-UpdateScriptLines([string]$Target, [string]$New, [string]$Tag, [int]$WaitPid) {
    # The script that swaps Timer.exe after this Timer has closed.
    # The old Timer.exe stays as Timer.exe.old ("Go back to the previous version").
    # Versions from 7.0 on delete timer.update-pending when their window opens;
    # if that does not happen within a minute, the script puts the old version back.
    $dir = Split-Path -Parent $Target
    $pending = Join-Path $dir 'timer.update-pending'
    $failed = Join-Path $dir 'timer.update-failed'
    $lines = (Get-WaitLines $WaitPid 120) + @(
        ('copy /y "{0}" "{0}.old" >nul 2>&1' -f $Target),
        ('move /y "{0}" "{1}" >nul 2>&1 || (if %n% lss 150 goto wait)' -f $New, $Target))
    $newVer = $null
    if ([Version]::TryParse($Tag, [ref]$newVer) -and $newVer -ge [Version]'7.0') {
        $lines += @(
            # (echo x)> file: without the brackets "7.1>" would be read as "7." plus "1>"
            ('(echo {0})> "{1}"' -f $Tag, $pending),
            ('start "" "{0}"' -f $Target),
            'set w=0',
            ':check',
            'timeout /t 1 /nobreak >nul',
            'set /a w+=1',
            ('if not exist "{0}" goto ok' -f $pending),
            'if %w% lss 60 goto check',
            ('del "{0}" >nul 2>&1' -f $pending),
            ('copy /y "{0}.old" "{0}" >nul 2>&1 && ((echo {1})> "{2}") && start "" "{0}"' -f $Target, $Tag, $failed),
            ':ok')
    } else {
        $lines += ('start "" "{0}"' -f $Target)
    }
    $lines += 'del "%~f0"'
    return $lines
}

function Start-TimerScript([string]$Path) {
    # Opens Timer.ps1 again (after an update or going back), with Timer.bat when it is there
    $bat = Join-Path $script:Root 'Timer.bat'
    if (Test-Path $bat) { Start-Process -FilePath $bat -WorkingDirectory $script:Root -WindowStyle Hidden }
    else { Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$Path`"" }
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
                $lines = Get-UpdateScriptLines $u.Target $u.New $u.Tag $PID
                [IO.File]::WriteAllLines($cmdFile, [string[]]$lines, $script:Oem)
                Start-Process cmd.exe -ArgumentList "/c `"$cmdFile`"" -WindowStyle Hidden
                Write-Log 'INFO' 'UPDATE' 'Swap script started; Timer.exe is replaced after Timer closes' ([ordered]@{ script = $cmdFile; target = $u.Target })
            } else {
                Copy-Item -LiteralPath $u.Target -Destination ($u.Target + '.old') -Force
                Move-Item -LiteralPath $u.New -Destination $u.Target -Force
                Write-Log 'INFO' 'UPDATE' 'Timer.ps1 replaced (old one kept as Timer.ps1.old)' ([ordered]@{ target = $u.Target })
                Start-TimerScript $u.Target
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
    $others = $(if ($env:TIMER_EXE -ine $dst) { Get-OtherTimers $dst })
    if ($others) {
        Write-Log 'WARN' 'INSTALL' 'Installed Timer is open, install stopped' ([ordered]@{ pids = ($others | ForEach-Object { $_.Id }) })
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
    # "Start with Windows" moves to the installed copy
    if (Test-Startup) { try { [void](New-ItemProperty -Path $script:RunKey -Name 'CanOnderTimer' -Value ('"{0}" /tray' -f $dst) -PropertyType String -Force) } catch { } }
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
        Remove-Item -LiteralPath $p -Force -ErrorAction Ignore
    }
    Remove-Item -Path $script:UninstallKey -Recurse -Force -ErrorAction Ignore
}

function Show-Setup {
    # TimerSetup.exe: a small window that installs Timer for this user
    $f = New-Dialog (T 'setupTitle') 440 190 'CenterScreen'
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
        # From here on the log goes to the install folder, not next to TimerSetup.exe
        if (-not (Test-Path $script:InstallDir)) { [void](New-Item -ItemType Directory -Path $script:InstallDir -Force) }
        $script:LogFile = Join-Path $script:InstallDir 'timer.log'
        $script:NoLog = $false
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
    Set-Startup $false
    $dir = Split-Path -Parent $env:TIMER_EXE
    if ($dir.TrimEnd('\') -ieq $script:InstallDir.TrimEnd('\')) {
        # Only our own folder is removed, after this program has closed
        Start-CleanupAfterExit @() $dir $true
        $script:NoLog = $true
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

# ============================================================
#  More timers (run at the same time as the main timer)
# ============================================================
function Import-Extras($List) {
    $script:Extras.Clear()
    $now = Get-Date
    foreach ($x in @($List)) {
        if (-not $x) { continue }
        $end = [DateTime]::MinValue
        if ($x.ends -is [DateTime]) { $end = $x.ends.ToLocalTime() }
        elseif (-not [DateTime]::TryParse([string]$x.ends, $script:Inv, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$end)) { continue }
        else { $end = $end.ToLocalTime() }
        if ($end -le $now) {
            Write-Log 'INFO' 'TIMER' 'A timer of More timers ended while Timer was closed' ([ordered]@{ name = [string]$x.name; ended = $end; command_not_run = [string]$x.cmd })
            continue
        }
        [void]$script:Extras.Add([pscustomobject]@{ Name = [string]$x.name; End = $end; Cmd = [string]$x.cmd; Total = [int]$x.total })
    }
    if ($script:Extras.Count -gt 0) { Write-Log 'INFO' 'TIMER' 'More timers continue' ([ordered]@{ count = $script:Extras.Count }) }
    Update-ExtraList
}

function Add-Extra {
    $secs = [int]$nudExH.Value * 3600 + [int]$nudExM.Value * 60 + [int]$nudExS.Value
    if ($secs -le 0) { Show-Info (T 'needTime'); return }
    $script:ExtraCount++
    $name = $txtExName.Text.Trim()
    if (-not $name) { $name = TF 'exDefault' $script:ExtraCount }
    $x = [pscustomobject]@{ Name = $name; End = (Get-Date).AddSeconds($secs); Cmd = $cmbExCmd.Text.Trim(); Total = $secs }
    [void]$script:Extras.Add($x)
    Write-Log 'INFO' 'TIMER' ('START  EXTRA {0} s' -f $secs) ([ordered]@{ run = 0; profile = $name; command = $x.Cmd; ends = $x.End })
    $txtExName.Text = ''
    Update-ExtraList
    Set-KeepAwake ($script:State -ne 'idle')
    Request-Save
}

function Remove-Extra {
    if ($lvExtra.SelectedIndices.Count -eq 0) { return }
    $i = $lvExtra.SelectedIndices[0]
    if ($i -ge $script:Extras.Count) { return }
    $x = $script:Extras[$i]
    $script:Extras.RemoveAt($i)
    Write-Log 'INFO' 'TIMER' 'CANCEL' ([ordered]@{ run = 0; mode = 'EXTRA'; profile = $x.Name; left_s = ($x.End - (Get-Date)) })
    Update-ExtraList
    Set-KeepAwake ($script:State -ne 'idle')
    Request-Save
}

function Update-ExtraList {
    $lvExtra.BeginUpdate()
    $lvExtra.Items.Clear()
    $now = Get-Date
    foreach ($x in $script:Extras) {
        $it = New-Object System.Windows.Forms.ListViewItem($x.Name)
        [void]$it.SubItems.Add((Format-Seconds ([int][Math]::Ceiling(($x.End - $now).TotalSeconds))))
        [void]$it.SubItems.Add($x.End.ToString('HH:mm'))
        [void]$it.SubItems.Add($x.Cmd)
        [void]$lvExtra.Items.Add($it)
    }
    $lvExtra.EndUpdate()
}

function Update-ExtraTimes {
    # Called by the ticker: ends the timers whose time is up, shows the time left
    if ($script:Extras.Count -eq 0) { return }
    $now = Get-Date
    $done = @($script:Extras | Where-Object { $_.End -le $now })
    foreach ($x in $done) {
        $script:Extras.Remove($x)
        Write-Log 'INFO' 'TIMER' ('DONE   EXTRA {0}' -f $x.Total) ([ordered]@{ run = 0; profile = $x.Name; late_ms = [int]($now - $x.End).TotalMilliseconds; command = $x.Cmd })
        $hasMsg = @(Split-Commands $x.Cmd | Where-Object { $_ -match '^MSG:' }).Count -gt 0
        Play-Alarm -Repeat:($chkPopup.Checked -or $hasMsg)
        $text = TF 'exDone' $x.Name
        if (-not $hasMsg) {
            if ($chkPopup.Checked) { Show-Popup $text 'Timer' -Snooze } else { Show-Balloon $text }
        }
        Invoke-TimerCommand $x.Cmd
    }
    if ($done.Count -gt 0) {
        Update-ExtraList
        Set-KeepAwake ($script:State -ne 'idle')
        Request-Save
    } elseif ($form.Visible -and $tabs.SelectedTab -eq $tabExtra -and $lvExtra.Items.Count -eq $script:Extras.Count) {
        for ($i = 0; $i -lt $script:Extras.Count; $i++) {
            $lvExtra.Items[$i].SubItems[1].Text = Format-Seconds ([int][Math]::Ceiling(($script:Extras[$i].End - $now).TotalSeconds))
        }
    }
}

# ============================================================
#  Start with Windows, keyboard shortcuts, command line
# ============================================================
$script:RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Test-Startup {
    return [bool](Get-RegValue 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run' 'CanOnderTimer')
}

function Set-Startup([bool]$On) {
    try {
        if ($On) {
            $cmd = $(if ($env:TIMER_EXE) { '"{0}" /tray' -f $env:TIMER_EXE }
                     else { 'powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "{0}" /tray' -f (Join-Path $script:Root 'Timer.ps1') })
            if (-not (Test-Path $script:RunKey)) { [void](New-Item -Path $script:RunKey -Force) }
            [void](New-ItemProperty -Path $script:RunKey -Name 'CanOnderTimer' -Value $cmd -PropertyType String -Force)
            Write-Log 'INFO' 'APP' 'Starts with Windows' ([ordered]@{ command = $cmd })
        } elseif (Test-Startup) {
            Remove-ItemProperty -Path $script:RunKey -Name 'CanOnderTimer' -ErrorAction Ignore
            Write-Log 'INFO' 'APP' 'Does not start with Windows any more'
        }
    } catch { Write-Log 'ERROR' 'APP' 'Start with Windows could not be changed' (Get-ErrorData $_) }
}

function Test-Hotkeys {
    # Called by the ticker: Ctrl+Alt+F9 open, Ctrl+Alt+F10 pause, Ctrl+Alt+F11 mini (each press once)
    if (-not $chkHotkeys.Checked -or -not $script:HasNative) { return }
    $k = 0
    try { $k = [TimerApp.Native]::HotkeyDown() } catch { return }
    if ($k -eq $script:HotkeyLast) { return }
    $script:HotkeyLast = $k
    if ($k -eq 0) { return }
    Write-Log 'INFO' 'UI' 'Keyboard shortcut' ([ordered]@{ key = @('', 'Ctrl+Alt+F9', 'Ctrl+Alt+F10', 'Ctrl+Alt+F11')[$k] })
    switch ($k) {
        1 { Show-MainWindow }
        2 { if ($script:State -ne 'idle') { Switch-Pause } }
        3 { if ($mini.Visible) { Show-MainWindow } else { Show-Mini -NoActivate } }
    }
}

function ConvertTo-Seconds([string]$Text) {
    # 25 = 25 minutes, 90s, 10m, 1h30m, 45:00 (m:ss), 1:30:00 (h:mm:ss). -1 when it is not a time.
    $t = ([string]$Text).Trim().ToLower()
    if ($t -match '^\d+$') { return [int]$t * 60 }
    if ($t -match '^(\d+):(\d{1,2}):(\d{1,2})$') { return [int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3] }
    if ($t -match '^(\d+):(\d{1,2})$') { return [int]$Matches[1] * 60 + [int]$Matches[2] }
    if ($t -ne '' -and $t -match '^(?:(\d+)h)?(?:(\d+)m(?:in)?)?(?:(\d+)s)?$') { return [int]$Matches[1] * 3600 + [int]$Matches[2] * 60 + [int]$Matches[3] }
    return -1
}

function ConvertFrom-TimerArgs([string[]]$A) {
    # Timer.exe /countdown 25m /cmd "shutdown /s /t 60"   /at 23:30   /stopwatch   /pomodoro
    #           /profile "Name"   /mini   /tray (start hidden in the tray)
    $r = @{ Mode = ''; Seconds = -1; Clock = ''; Command = $null; Profile = ''; Mini = $false; Tray = $false; Errors = @() }
    if (-not $A) { return $r }
    for ($i = 0; $i -lt $A.Count; $i++) {
        # (not "$a": PowerShell names ignore case, $a would be $A)
        $word = ([string]$A[$i]).ToLower() -replace '^-{1,2}', '/'
        $next = $(if ($i + 1 -lt $A.Count) { [string]$A[$i + 1] } else { '' })
        switch ($word) {
            '/countdown' { $r.Mode = 'COUNTDOWN'; $r.Seconds = ConvertTo-Seconds $next; if ($r.Seconds -le 0) { $r.Errors += "countdown $next" }; $i++ }
            '/at'        { $r.Mode = 'CLOCK'; $r.Clock = $next; if ($next -notmatch '^\d{1,2}:\d{2}$') { $r.Errors += "at $next" }; $i++ }
            '/stopwatch' { $r.Mode = 'STOPWATCH' }
            '/pomodoro'  { $r.Mode = 'POMODORO' }
            '/cmd'       { $r.Command = $next; $i++ }
            '/profile'   { $r.Profile = $next; $i++ }
            '/mini'      { $r.Mini = $true }
            '/tray'      { $r.Tray = $true }
            '/uninstall' { }
            default      { $r.Errors += $A[$i] }
        }
    }
    return $r
}

function Get-TimerArgs {
    if ($env:TIMER_EXE) { return @([Environment]::GetCommandLineArgs() | Select-Object -Skip 1) }
    return $script:ScriptArgs
}

function Invoke-TimerArgs($R) {
    if ($R.Errors.Count -gt 0) { Write-Log 'WARN' 'APP' 'Command line not understood' ([ordered]@{ parts = $R.Errors }) }
    if ($R.Profile) {
        $p = Find-Profile $R.Profile
        if ($p) {
            Update-ProfileList $p.name
            Use-Profile $p
            if (-not $R.Mode) { $R.Mode = [string]$p.mode }
        } else { Write-Log 'WARN' 'APP' 'Profile from the command line not found' ([ordered]@{ name = $R.Profile }) }
    }
    if ($R.Mode -eq 'COUNTDOWN' -and $R.Seconds -gt 0) { Set-CountdownValue $R.Seconds }
    if ($R.Mode -eq 'CLOCK') { Set-ClockValue $R.Clock }
    if ($null -ne $R.Command) { $cmbCommand.Text = $R.Command }
    if ($R.Mode -and ($R.Mode -ne 'COUNTDOWN' -or (Get-CountdownSeconds) -gt 0)) {
        Set-Mode $R.Mode
        Write-Log 'INFO' 'APP' 'Started from the command line' ([ordered]@{ mode = $R.Mode; seconds = $R.Seconds; clock = $R.Clock; profile = $R.Profile })
        Start-Timer
    }
    if ($R.Mini) { Show-Mini }
    elseif ($R.Tray) { $form.Hide(); Write-Log 'INFO' 'UI' 'Started in the tray' }
}

# ============================================================
#  Report a problem, export / import settings
# ============================================================
function New-ProblemReport([switch]$Quiet) {
    # One zip on the desktop: logs, settings, profiles and the computer information of this start
    Write-PSErrors
    $zip = Join-Path ([Environment]::GetFolderPath('Desktop')) ('Timer-report-{0}.zip' -f (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
    $tmp = Join-Path $env:TEMP ('timer-report-{0}' -f $PID)
    try {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
        [void](New-Item -ItemType Directory -Path $tmp)
        $files = @(Get-LogFiles)
        foreach ($f in $script:HistoryFile, $script:Settings, $script:ProfileFile) { if (Test-Path -LiteralPath $f) { $files += $f } }
        foreach ($f in $files) { Copy-Item -LiteralPath $f -Destination $tmp }
        $info = @($script:LogRecent | Where-Object { $_.Contains(" #$($script:SessionId) ") -and ($_ -match ' (APP|ENV) ') } | Select-Object -First 12)
        [IO.File]::WriteAllLines((Join-Path $tmp 'computer.txt'), [string[]]$info, [Text.Encoding]::UTF8)
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($tmp, $zip)
        Remove-Item -LiteralPath $tmp -Recurse -Force
        Write-Log 'INFO' 'TOOLS' 'Problem report made' ([ordered]@{ file = $zip; files = $files.Count })
        if ($Quiet) { return $zip }
        Show-Info (TF 'reportDone' $zip)
        Start-Process explorer.exe -ArgumentList "/select,`"$zip`""
    } catch {
        Write-Log 'ERROR' 'TOOLS' 'Problem report could not be made' (Get-ErrorData $_)
        Show-Info $_.Exception.Message
    }
}

function Export-TimerSettings([string]$Path) {
    if (-not $Path) {
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = 'Timer (*.json)|*.json'
        $dlg.FileName = 'Timer-settings-{0}.json' -f (Get-Date -Format 'yyyy-MM-dd')
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $Path = $dlg.FileName
    }
    try {
        $o = [ordered]@{ app = 'Timer by CanOnder'; version = $script:Version; exported = (Get-Date).ToString('s')
                         settings = (Get-SettingsObject); profiles = @($script:Profiles) }
        ConvertTo-Json -InputObject $o -Depth 5 | Set-Content -Path $Path -Encoding UTF8
        Write-Log 'INFO' 'TOOLS' 'Settings exported' ([ordered]@{ file = $Path; profiles = $script:Profiles.Count })
        Show-Info (TF 'csvSaved' $Path)
    } catch { Write-Log 'ERROR' 'TOOLS' 'Settings could not be exported' (Get-ErrorData $_); Show-Info $_.Exception.Message }
}

function Import-TimerSettings([string]$Path) {
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    if (-not $Path) {
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Filter = 'Timer (*.json)|*.json'
        if ($dlg.ShowDialog() -ne 'OK') { return }
        $Path = $dlg.FileName
    }
    $o = $null
    try { $o = Get-Content -Path $Path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
    if (-not $o -or $o.app -ne 'Timer by CanOnder' -or -not $o.settings) {
        Write-Log 'WARN' 'TOOLS' 'Not a Timer settings file' ([ordered]@{ file = $Path }); Show-Info (T 'importBad'); return
    }
    if (-not (Ask-YesNo (T 'importQ'))) { return }
    if (Test-Path $script:Settings) { Copy-Item $script:Settings $script:SettingsBak -Force }
    $script:Profiles.Clear()
    foreach ($p in @($o.profiles)) { if ($p -and $p.name) { [void]$script:Profiles.Add($p) } }
    Save-Profiles
    Update-ProfileList
    $st = $o.settings
    Use-Settings $st
    $codes = @($script:LangNames.Keys)
    if ($st.lang -and $codes -contains [string]$st.lang) { $cmbLanguage.SelectedIndex = [array]::IndexOf($codes, [string]$st.lang) }
    if ($null -ne $st.dark) { $chkDark.Checked = [bool]$st.dark }
    if ($null -ne $st.accent) { $cmbAccent.SelectedIndex = [Math]::Max(0, [Math]::Min(5, [int]$st.accent)) }
    Save-Settings
    Write-Log 'INFO' 'TOOLS' 'Settings imported' ([ordered]@{ file = $Path; from_version = [string]$o.version; profiles = $script:Profiles.Count })
    Show-Info (T 'imported')
}

# ============================================================
#  Go back to the previous version / install another version
# ============================================================
function Undo-Update {
    $target = $(if ($env:TIMER_EXE) { $env:TIMER_EXE } else { Join-Path $script:Root 'Timer.ps1' })
    $old = $target + '.old'
    if (-not (Test-Path -LiteralPath $old)) { Show-Info (T 'noOld'); return }
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    if (-not (Ask-YesNo (TF 'undoQ' $script:Version))) { return }
    # The version that is left is not offered again by itself
    $script:SkipVersion = $script:Version
    Save-Settings
    Write-Log 'INFO' 'UPDATE' 'Going back to the previous version' ([ordered]@{ from = $script:Version; file = $old })
    if ($env:TIMER_EXE) {
        $cmdFile = Join-Path $env:TEMP ('timer_undo_{0}.cmd' -f $PID)
        $lines = (Get-WaitLines $PID 120) + @(('move /y "{0}" "{1}" >nul 2>&1' -f $old, $target), ('start "" "{0}"' -f $target), 'del "%~f0"')
        [IO.File]::WriteAllLines($cmdFile, [string[]]$lines, $script:Oem)
        Start-Process cmd.exe -ArgumentList "/c `"$cmdFile`"" -WindowStyle Hidden
    } else {
        Move-Item -LiteralPath $old -Destination $target -Force
        Start-TimerScript $target
    }
    $script:ExitReason = 'went back to the previous version'
    $script:Deleted = $true
    $form.Close()
}

function Show-Versions {
    if ($script:State -ne 'idle') { Show-Info (T 'stopFirst'); return }
    $btnVersions.Enabled = $false
    Write-Log 'INFO' 'UPDATE' 'Loading the list of versions'
    Start-Background $script:WebWork @("https://api.github.com/repos/$($script:Repo)/releases?per_page=50", $null, 10000) {
        param($json, $err)
        $btnVersions.Enabled = $true
        if ($err -or -not $json) { Write-Log 'WARN' 'UPDATE' 'List of versions failed' ([ordered]@{ error = $err }); Show-Info (TF 'updFailed' $err); return }
        $rels = $json | ConvertFrom-Json
        $rels = @($rels | Where-Object { $_.tag_name -and -not $_.draft })
        if ($rels.Count -eq 0) { return }
        $f = New-Dialog (T 'versions') 400 170
        $l = New-Control System.Windows.Forms.Label 12 10 376 70 (T 'verText')
        $c = New-Control System.Windows.Forms.ComboBox 12 86 376 24 $null
        $c.DropDownStyle = 'DropDownList'
        foreach ($r in $rels) {
            $mark = $(if (([string]$r.tag_name).TrimStart('v', 'V') -eq $script:Version) { '  <' } else { '' })
            [void]$c.Items.Add(('{0}   ({1}){2}' -f $r.name, ([string]$r.published_at).Substring(0, 10), $mark))
        }
        $c.SelectedIndex = 0
        $ok = New-Control System.Windows.Forms.Button 178 124 110 32 (T 'verInstall')
        $no = New-Control System.Windows.Forms.Button 293 124 95 32 (T 'cancel')
        $ok.DialogResult = 'OK'; $no.DialogResult = 'Cancel'
        $f.Controls.AddRange(@($l, $c, $ok, $no))
        $f.AcceptButton = $ok; $f.CancelButton = $no
        Set-ControlTheme $f
        if ($f.ShowDialog($form) -ne 'OK') { return }
        $rel = $rels[$c.SelectedIndex]
        $tag = ([string]$rel.tag_name).TrimStart('v', 'V')
        Write-Log 'INFO' 'UPDATE' 'Other version chosen' ([ordered]@{ tag = $tag; current = $script:Version })
        Install-Update $rel $tag
    }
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
$form.ClientSize = New-Object System.Drawing.Size((S 490), (S 640))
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
$tabExtra = New-Object System.Windows.Forms.TabPage
$tabs.TabPages.AddRange(@($tabTimer, $tabExtra, $tabStats, $tabLog, $tabTools, $tabAbout))
foreach ($tp in $tabs.TabPages) { $tp.AutoScroll = $true }
# 8.1: the old tab headers are hidden; a flat bar of page buttons is above the pages instead
$tabs.Appearance = 'FlatButtons'
$tabs.ItemSize = New-Object System.Drawing.Size(0, 1)
$tabs.SizeMode = 'Fixed'
$nav = New-Object System.Windows.Forms.TableLayoutPanel
$nav.Dock = 'Top'
$nav.Height = S 38
$nav.Padding = New-Object System.Windows.Forms.Padding((S 4), (S 4), (S 4), (S 2))
$nav.RowCount = 1
$nav.ColumnCount = $tabs.TabPages.Count
$script:NavFont = New-Object System.Drawing.Font('Segoe UI', 8.75)
$script:NavFontOn = New-Object System.Drawing.Font('Segoe UI Semibold', 8.75)
$script:NavButtons = New-Object System.Collections.Generic.List[object]
for ($i = 0; $i -lt $tabs.TabPages.Count; $i++) {
    [void]$nav.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, (100 / $tabs.TabPages.Count))))
    $b = New-Object System.Windows.Forms.RadioButton
    $b.Appearance = 'Button'
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.TextAlign = 'MiddleCenter'
    $b.AutoEllipsis = $true
    $b.Dock = 'Fill'
    $b.Margin = New-Object System.Windows.Forms.Padding((S 1), 0, (S 1), 0)
    $b.TabStop = $false
    $b.Tag = $i
    $b.Font = $script:NavFont
    $b.Add_Click({ $tabs.SelectedIndex = [int]$this.Tag })
    $nav.Controls.Add($b, $i, 0)
    $script:NavButtons.Add($b)
}
$form.ClientSize = New-Object System.Drawing.Size((S 490), (S 654))
# The tab control sits a little outside this panel, so its old borders are not seen
$pnlPages = New-Object System.Windows.Forms.Panel
$pnlPages.Dock = 'Fill'
$tabs.Dock = 'None'
$pnlPages.Controls.Add($tabs)
$pnlPages.Add_Resize({ Set-PagesBounds })
$form.Controls.Add($pnlPages)
$form.Controls.Add($nav)
$pnlPages.BringToFront()   # Fill is laid out after the bar at the top

# ---------- Timer tab ----------
$lblTime = New-Control System.Windows.Forms.Label 10 4 455 66 '00:00'
$lblTime.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 36)
$lblTime.TextAlign = 'MiddleCenter'
$btnMini = New-Control System.Windows.Forms.Button 405 6 60 24 'Mini'
$btnAddMin = New-Control System.Windows.Forms.Button 10 6 60 24 '+1'
$btnAddMin.Visible = $false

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
# Quick buttons: set the time with one click
$script:QuickButtons = @()
$qx = 5
foreach ($qm in 5, 10, 25, 60) {
    $qb = New-Control System.Windows.Forms.Button $qx 44 70 26 ''
    $qb.Tag = $qm
    $qb.Add_Click({ Set-CountdownValue ([int]$this.Tag * 60); Write-Log 'DEBUG' 'UI' 'Quick time' ([ordered]@{ minutes = $this.Tag }) })
    $pnlCountdown.Controls.Add($qb)
    $script:QuickButtons += $qb
    $qx += 76
}

$pnlClock = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$dtClock = New-Control System.Windows.Forms.DateTimePicker 5 8 90 24 $null
$dtClock.Format = 'Custom'; $dtClock.CustomFormat = 'HH:mm'; $dtClock.ShowUpDown = $true
$dtClock.Value = (Get-Date).AddHours(1)
$lblClockHint = New-Control System.Windows.Forms.Label 105 11 330 40 ''
$pnlClock.Controls.AddRange(@($dtClock, $lblClockHint))
# Days for "At a time": Monday ... Sunday (none ticked = the next time it comes)
$script:DayBoxes = @()
$dx = 5
foreach ($dw in 1, 2, 3, 4, 5, 6, 0) {
    $db = New-Control System.Windows.Forms.CheckBox $dx 58 60 22 ''
    $db.Tag = $dw
    $db.Add_CheckedChanged({ Request-Save })
    $pnlClock.Controls.Add($db)
    $script:DayBoxes += $db
    $dx += 61
}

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

# Not used / downloads finish: minutes (and the network speed limit)
$pnlIdle = New-Control System.Windows.Forms.Panel 8 52 440 96 $null
$lblIdleMin = New-Control System.Windows.Forms.Label 5 11 75 20 ''
$nudIdleMin = New-Number 82 8 1 1440 10
$lblNetKb = New-Control System.Windows.Forms.Label 150 11 95 20 ''
$nudNetKb = New-Number 248 8 1 100000 100
$nudNetKb.Width = S 70
$lblIdleHint = New-Control System.Windows.Forms.Label 5 40 430 52 ''
$pnlIdle.Controls.AddRange(@($lblIdleMin, $nudIdleMin, $lblNetKb, $nudNetKb, $lblIdleHint))
$nudIdleMin.Add_ValueChanged({ Request-Save }); $nudNetKb.Add_ValueChanged({ Request-Save })

$grpMode.Controls.AddRange(@($lblMode, $cmbMode, $pnlCountdown, $pnlClock, $pnlPomo, $pnlStopwatch, $pnlProcess, $pnlIdle))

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

$lblKeys = New-Control System.Windows.Forms.Label 10 486 455 60 ''

$tabTimer.Controls.AddRange(@($btnMini, $btnAddMin, $lblTime, $lblStatus, $grpMode, $lblCommand, $cmbCommand, $btnHelper,
    $chkSound, $chkBeep, $chkTray, $chkPopup, $grpProfile, $btnStart, $btnPause, $btnLap, $btnCancel, $lblKeys))

# ---------- More timers tab ----------
$lblExName = New-Control System.Windows.Forms.Label 10 14 90 20 ''
$txtExName = New-Control System.Windows.Forms.TextBox 100 11 180 24 ''
$lblExTime = New-Control System.Windows.Forms.Label 10 46 90 20 ''
$nudExH = New-Number 100 43 0 240 0
$nudExM = New-Number 165 43 0 59 10
$nudExS = New-Number 230 43 0 59 0
$lblExUnits = New-Control System.Windows.Forms.Label 290 46 170 20 'h : m : s'
$lblExCmd = New-Control System.Windows.Forms.Label 10 78 90 20 ''
$cmbExCmd = New-Control System.Windows.Forms.ComboBox 100 75 365 24 $null
$cmbExCmd.DropDownStyle = 'DropDown'
[void]$cmbExCmd.Items.AddRange(@('MSG: Time is out.', 'shutdown /s /t 60', 'rundll32.exe user32.dll,LockWorkStation', 'start "" "https://www.youtube.com"'))
$btnExAdd = New-Control System.Windows.Forms.Button 100 108 170 30 ''
$btnExRemove = New-Control System.Windows.Forms.Button 280 108 120 30 ''
$lvExtra = New-Control System.Windows.Forms.ListView 10 148 455 300 $null
$lvExtra.View = 'Details'; $lvExtra.FullRowSelect = $true; $lvExtra.HideSelection = $false; $lvExtra.HeaderStyle = 'Nonclickable'
[void]$lvExtra.Columns.Add('', (S 150)); [void]$lvExtra.Columns.Add('', (S 80)); [void]$lvExtra.Columns.Add('', (S 60)); [void]$lvExtra.Columns.Add('', (S 140))
$lblExHint = New-Control System.Windows.Forms.Label 10 456 455 60 ''
$tabExtra.Controls.AddRange(@($lblExName, $txtExName, $lblExTime, $nudExH, $nudExM, $nudExS, $lblExUnits, $lblExCmd, $cmbExCmd, $btnExAdd, $btnExRemove, $lvExtra, $lblExHint))

# ---------- Statistics tab ----------
$lblPeriod = New-Control System.Windows.Forms.Label 10 14 80 20 ''
$cmbPeriod = New-Control System.Windows.Forms.ComboBox 95 11 180 24 $null
$cmbPeriod.DropDownStyle = 'DropDownList'
$lblStreak = New-Control System.Windows.Forms.Label 280 14 185 20 ''
$lblStreak.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
$lblStreak.TextAlign = 'MiddleRight'
$lblStreak.AutoEllipsis = $true
$tabStats.Controls.AddRange(@($lblPeriod, $cmbPeriod, $lblStreak))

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

$pnlChart = New-Control System.Windows.Forms.Panel 10 244 455 230 $null
# Double buffering stops flicker while drawing the chart
$pnlChart.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic').SetValue($pnlChart, $true, $null)
$lblStatsNote = New-Control System.Windows.Forms.Label 10 670 455 34 ''
$cmbChart = New-Control System.Windows.Forms.ComboBox 285 216 180 24 $null
$cmbChart.DropDownStyle = 'DropDownList'
$lblSProfiles = New-Control System.Windows.Forms.Label 10 482 300 20 ''
$lblSProfiles.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$lvProfiles = New-Control System.Windows.Forms.ListView 10 504 455 120 $null
$lvProfiles.View = 'Details'; $lvProfiles.FullRowSelect = $true; $lvProfiles.HeaderStyle = 'Nonclickable'
[void]$lvProfiles.Columns.Add('', (S 255)); [void]$lvProfiles.Columns.Add('', (S 80)); [void]$lvProfiles.Columns.Add('', (S 95))
$btnCsv = New-Control System.Windows.Forms.Button 10 632 180 30 ''
$tabStats.Controls.AddRange(@($cmbChart, $pnlChart, $lblSProfiles, $lvProfiles, $btnCsv, $lblStatsNote))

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
$btnReport = New-Control System.Windows.Forms.Button 10 550 200 30 ''
$tabLog.Controls.AddRange(@($lblLogInfo, $cmbLogFilter, $txtLog, $btnLogRefresh, $btnLogClear, $btnLogOpen, $btnReport))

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

$grpSettings = New-Control System.Windows.Forms.GroupBox 10 218 455 292 ''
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
$lblVolume = New-Control System.Windows.Forms.Label 12 188 110 20 ''
$lblVolume.AutoEllipsis = $true
$trkVolume = New-Control System.Windows.Forms.TrackBar 120 178 230 34 $null
$trkVolume.AutoSize = $false
$trkVolume.Size = New-Object System.Drawing.Size((S 230), (S 34))
$trkVolume.Minimum = 0; $trkVolume.Maximum = 100; $trkVolume.TickFrequency = 10; $trkVolume.SmallChange = 5; $trkVolume.LargeChange = 10
$trkVolume.Value = 35
$lblVolumeVal = New-Control System.Windows.Forms.Label 355 188 60 20 '35%'
$chkUpdates = New-Control System.Windows.Forms.CheckBox 12 216 430 22 ''
$chkUpdates.Checked = $true
$btnUpdate = New-Control System.Windows.Forms.Button 12 246 240 30 ''
$btnUpdate.AutoEllipsis = $true
foreach ($c in $chkDark, $chkGame, $chkAwake, $chkWake, $chkUpdates) { $c.AutoEllipsis = $true }
$grpSettings.Controls.AddRange(@($lblLanguage, $cmbLanguage, $lblAccent, $cmbAccent, $chkDark, $chkGame, $chkAwake, $chkWake, $lblVolume, $trkVolume, $lblVolumeVal, $chkUpdates, $btnUpdate))

$grpMini = New-Control System.Windows.Forms.GroupBox 10 516 455 122 ''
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
$grpMore = New-Control System.Windows.Forms.GroupBox 10 644 455 186 ''
$chkStartup = New-Control System.Windows.Forms.CheckBox 12 22 430 22 ''
$chkHotkeys = New-Control System.Windows.Forms.CheckBox 12 46 430 22 ''
$lblMelody = New-Control System.Windows.Forms.Label 12 78 110 20 ''
$cmbMelody = New-Control System.Windows.Forms.ComboBox 125 75 180 24 $null
$cmbMelody.DropDownStyle = 'DropDownList'
$btnSoundFile = New-Control System.Windows.Forms.Button 312 74 130 26 ''
$btnExport = New-Control System.Windows.Forms.Button 12 108 212 30 ''
$btnImport = New-Control System.Windows.Forms.Button 232 108 212 30 ''
$btnUndoUpdate = New-Control System.Windows.Forms.Button 12 144 212 30 ''
$btnVersions = New-Control System.Windows.Forms.Button 232 144 212 30 ''
foreach ($c in $chkStartup, $chkHotkeys, $lblMelody, $btnSoundFile, $btnExport, $btnImport, $btnUndoUpdate, $btnVersions) { $c.AutoEllipsis = $true }
$grpMore.Controls.AddRange(@($chkStartup, $chkHotkeys, $lblMelody, $cmbMelody, $btnSoundFile, $btnExport, $btnImport, $btnUndoUpdate, $btnVersions))
$script:SoundFile = ''
$grpAlerts = New-Control System.Windows.Forms.GroupBox 10 836 455 222 ''
$chkTop = New-Control System.Windows.Forms.CheckBox 12 22 430 22 ''
$chkRepeat = New-Control System.Windows.Forms.CheckBox 12 46 430 22 ''
$chkAskCancel = New-Control System.Windows.Forms.CheckBox 12 70 430 22 ''
$chkAskCancel.Checked = $true
$chkCloseTray = New-Control System.Windows.Forms.CheckBox 12 94 430 22 ''
$lblWarn = New-Control System.Windows.Forms.Label 12 129 280 20 ''
$nudWarn = New-Number 300 126 0 120 0
$lblSnooze = New-Control System.Windows.Forms.Label 12 159 280 20 ''
$nudSnooze = New-Number 300 156 0 120 5
$lblGoal = New-Control System.Windows.Forms.Label 12 189 280 20 ''
$nudGoal = New-Number 300 186 0 1440 0
foreach ($c in $chkTop, $chkRepeat, $chkAskCancel, $chkCloseTray, $lblWarn, $lblSnooze, $lblGoal) { $c.AutoEllipsis = $true }
$grpAlerts.Controls.AddRange(@($chkTop, $chkRepeat, $chkAskCancel, $chkCloseTray, $lblWarn, $nudWarn, $lblSnooze, $nudSnooze, $lblGoal, $nudGoal))
$tabTools.Controls.AddRange(@($grpSettings, $grpMini, $grpMore, $grpAlerts))

# ---------- About tab ----------
$txtAbout = New-Control System.Windows.Forms.TextBox 10 10 455 540 ''
$txtAbout.Multiline = $true; $txtAbout.ReadOnly = $true; $txtAbout.ScrollBars = 'Vertical'
$tabAbout.Controls.Add($txtAbout)

# What's new in each version (shown in About and after an update) and the credits
$script:WhatsNew = @"
WHAT'S NEW IN 8.1
- Added a new look: flat buttons, a page bar at the top and a filled Start button
- Added clearer numbers for the time

WHAT'S NEW IN 8.0
- Added a Snooze button to the message box
- Added +1 / -1 minute while a Countdown or Pomodoro runs (keys + and -, tray and mini menus)
- Added a warning a few minutes before the end
- Added the SPEAK: command that reads a text aloud
- Added repeating the alarm until the message is closed
- Added keeping the Timer window on top
- Added today's time and your streak of days to Statistics
- Added a daily goal to Statistics
- Added cancelling a timer without a question (Settings)
- Added keeping Timer in the tray when the window is closed (Settings)
- Added Spanish, French, Italian, Portuguese and Japanese (all beta)
- Fixed Start running again when Enter or Space was pressed as a timer ended
- Fixed the last option of CMD Helper being covered
- Fixed a warning in the log when the window was busy with no timer running
- Fixed closed message boxes staying in memory

WHAT'S NEW IN 7.1
- Added a list of everything new since your version when updating
- Added a "What's new" window after an update from an older version
- Added optimisations
- Fixed the statistics log line when there is one result
- Fixed TimerSetup.exe making profiles.json and timer.log in its folder

WHAT'S NEW IN 7.0
- Added More timers: several countdowns at the same time
- Added "When the PC is not used" and "When downloads finish" modes
- Added days for "At a time" (for example only on weekdays)
- Added quick buttons: 5, 10, 25 and 60 minutes
- Added a progress bar and the phase to the mini timer
- Added keyboard shortcuts everywhere (Ctrl+Alt+F9, F10, F11)
- Added starting Timer with Windows
- Added the command line: Timer.exe /countdown 25m /cmd "..."
- Added three alarm sounds and your own sound file
- Added statistics by profile, a 30-day chart and CSV export
- Added Report a problem (one zip with the logs)
- Added export and import of settings and profiles
- Added going back to the previous version and installing another version
- Added going back by itself when a new version does not open
- Added asking to open the installed Timer when a copy is started
- Fixed long settings pages not fitting on small screens
- Fixed old profiles losing their sound setting

WHAT'S NEW IN 6.2
- Fixed "Delete Timer" leaving Timer.exe and the log behind
- Fixed uninstalling failing when the message stayed open for a few seconds

WHAT'S NEW IN 6.1
- Added alarm volume in Settings
- Removed importing from the old batch version
- Removed unused code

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
Actual Name: Can

I wrote this code when I was 13, in 2021.
After that I made Claude do lots of imrpovements and made Claude add lots of features to the program.
Other than that, the last improvement I made was
in 2022, when I was 14.
"@

function Get-WhatsNewSince([string]$Text, [string]$From, [string]$To) {
    # The "WHAT'S NEW IN x" parts of the About text for the versions after $From up to $To (newest first)
    $vFrom = $null; $vTo = $null
    if (-not [Version]::TryParse($From, [ref]$vFrom)) { $vFrom = [Version]'0.0' }
    if (-not [Version]::TryParse($To, [ref]$vTo)) { return '' }
    $out = New-Object System.Collections.Generic.List[string]
    $cur = $null; $keep = $false
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line -match "^WHAT'S NEW IN (\S+)\s*$") {
            $v = $null
            $keep = [Version]::TryParse($Matches[1], [ref]$v) -and $v -gt $vFrom -and $v -le $vTo
            if ($keep -and $out.Count -gt 0) { $out.Add('') }
        } elseif ($line -match '^CREDITS\s*$') { break }
        if ($keep -and $line.Trim()) { $out.Add($line) }
    }
    return ($out -join "`r`n")
}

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
    $txtAbout.Text = $info + "`r`n`r`n" + ($script:WhatsNew -replace "`r?`n", "`r`n")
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
$miniInfo = New-Object System.Windows.Forms.Label
$miniInfo.Dock = 'Top'
$miniInfo.TextAlign = 'MiddleCenter'
$miniInfo.ForeColor = [System.Drawing.Color]::Silver
$miniInfo.Font = New-Object System.Drawing.Font('Segoe UI', 7.5)
$miniInfo.AutoEllipsis = $true
$miniBar = New-Object System.Windows.Forms.Panel
$miniBar.Dock = 'Bottom'
$miniBar.Height = [Math]::Max(3, (S 4))
$miniFill = New-Object System.Windows.Forms.Panel
$miniFill.Dock = 'Left'
$miniFill.Width = 0
$miniBar.Controls.Add($miniFill)
$mini.Controls.Add($miniTime)
$mini.Controls.Add($miniInfo)
$mini.Controls.Add($miniBar)
$miniMenu   = New-Object System.Windows.Forms.ContextMenuStrip
$miniOpen   = $miniMenu.Items.Add('Open')
$miniPause  = $miniMenu.Items.Add('Pause')
$miniAdd    = $miniMenu.Items.Add('+1 min')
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
$menuAdd    = $trayMenu.Items.Add('+1 min')
$menuSub    = $trayMenu.Items.Add('-1 min')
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
# A repeated alarm stops by itself after one minute
$alarmStop = New-Object System.Windows.Forms.Timer
$alarmStop.Interval = 60000
$alarmStop.Add_Tick({ Stop-AlarmLoop 'one minute passed' })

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
    $pnlIdle.Visible      = $mode -eq 'IDLE' -or $mode -eq 'NETIDLE'
    $lblNetKb.Visible = $mode -eq 'NETIDLE'; $nudNetKb.Visible = $mode -eq 'NETIDLE'
    $lblIdleHint.Text     = $(if ($mode -eq 'NETIDLE') { T 'netHint' } else { T 'idleHint' })
    $usesCommand = @('COUNTDOWN', 'CLOCK', 'PROCESS', 'PSTART', 'IDLE', 'NETIDLE') -contains $mode
    if ($script:State -eq 'idle') {
        $cmbCommand.Enabled = $usesCommand
        $btnHelper.Enabled = $usesCommand
    }
    Update-Buttons
}

function Get-NetBytes {
    # Bytes received by all network adapters that are up (not the loopback one)
    $sum = [int64]0
    foreach ($n in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($n.OperationalStatus -ne 'Up' -or $n.NetworkInterfaceType -eq 'Loopback') { continue }
        try { $sum += $n.GetIPv4Statistics().BytesReceived } catch { }
    }
    return $sum
}

function Get-QuietSeconds {
    # IDLE: seconds without mouse or keyboard. NETIDLE: seconds the network was below the limit.
    if ($script:RunMode -eq 'IDLE') {
        if ($script:HasNative) { return [TimerApp.Native]::IdleSeconds() }
        return 0
    }
    $now = Get-Date
    $bytes = Get-NetBytes
    if ($script:NetLastBytes -ge 0) {
        $sec = ($now - $script:NetLastTime).TotalSeconds
        if ($sec -gt 0) { $script:NetRate = [Math]::Max(0, ($bytes - $script:NetLastBytes) / $sec) }
        if ($script:NetRate -gt [int]$nudNetKb.Value * 1KB) { $script:NetQuietSince = $now }
    }
    $script:NetLastBytes = $bytes
    $script:NetLastTime = $now
    return ($now - $script:NetQuietSince).TotalSeconds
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

$btnStart.Add_Click({
    # Enter or Space pressed just as a timer ended would start it again at once
    if (((Get-Date) - $script:EndedAt).TotalMilliseconds -lt 1000) { Write-Log 'DEBUG' 'TIMER' 'Start ignored: a timer ended less than a second ago'; return }
    Start-Timer
})
$btnAddMin.Add_Click({ Add-TimerTime 60 })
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
        if ($label) {
            $sz = $g.MeasureString($label, $s.Font)
            $g.DrawString($label, $s.Font, $txt, [float]($x + $barW / 2 - $sz.Width / 2), [float]($base + 4))
        }
        # 30 bars are narrow: minutes only above bars that have some
        if ($n -le 7 -or $v -gt 0) {
            $vt = [string]$v
            $sz2 = $g.MeasureString($vt, $s.Font)
            $g.DrawString($vt, $s.Font, $txt, [float]($x + $barW / 2 - $sz2.Width / 2), [float]($base - $bh - $sz2.Height - 1))
        }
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
# Volume: a new melody at the new volume, played once as a sample when the slider stops
$volTimer = New-Object System.Windows.Forms.Timer
$volTimer.Interval = 400
$volTimer.Add_Tick({ $volTimer.Stop(); $script:Alarm = $null; New-AlarmSound; Play-Alarm })
$trkVolume.Add_ValueChanged({
    $lblVolumeVal.Text = "$($trkVolume.Value)%"
    if ($script:Loading) { return }
    $volTimer.Stop(); $volTimer.Start()
    Request-Save
})
$btnUpdate.Add_Click({ Test-Update -Manual })
$btnExAdd.Add_Click({ Add-Extra })
$btnExRemove.Add_Click({ Remove-Extra })
$btnCsv.Add_Click({ Export-StatsCsv })
$cmbChart.Add_SelectedIndexChanged({ if (-not $script:Loading) { Update-Stats; Request-Save } })
$btnReport.Add_Click({ New-ProblemReport })
$chkStartup.Add_CheckedChanged({ if (-not $script:Loading) { Set-Startup $chkStartup.Checked } })
$chkHotkeys.Add_CheckedChanged({ Request-Save })
$cmbMelody.Add_SelectedIndexChanged({
    if ($script:Loading) { return }
    # Own file chosen but none yet: ask for one
    if ($cmbMelody.SelectedIndex -eq 3 -and -not ($script:SoundFile -and (Test-Path -LiteralPath $script:SoundFile))) { Select-SoundFile; return }
    $script:Alarm = $null; New-AlarmSound; Play-Alarm; Request-Save
})
$btnSoundFile.Add_Click({ Select-SoundFile })
$btnExport.Add_Click({ Export-TimerSettings })
$btnImport.Add_Click({ Import-TimerSettings })
$btnUndoUpdate.Add_Click({ Undo-Update })
$btnVersions.Add_Click({ Show-Versions })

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
$chkTop.Add_CheckedChanged({ if (-not $script:Loading) { $form.TopMost = $chkTop.Checked; Request-Save } })
$chkRepeat.Add_CheckedChanged({ Request-Save })
$nudWarn.Add_ValueChanged({ Request-Save }); $nudSnooze.Add_ValueChanged({ Request-Save })
$chkAskCancel.Add_CheckedChanged({ Request-Save }); $chkCloseTray.Add_CheckedChanged({ Request-Save })
$nudGoal.Add_ValueChanged({ if (-not $script:Loading) { Request-Save; if ($tabs.SelectedTab -eq $tabStats) { Update-Stats } } })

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

$btnStart.Add_EnabledChanged({ Set-StartStyle })
$tabs.Add_SelectedIndexChanged({
    Write-Log 'DEBUG' 'UI' 'Tab opened' ([ordered]@{ tab = $tabs.SelectedIndex })
    Update-Nav
    if ($tabs.SelectedTab -eq $tabLog) { Update-LogView }
    if ($tabs.SelectedTab -eq $tabStats) { Update-Stats }
    if ($tabs.SelectedTab -eq $tabAbout) { Update-About }
    if ($tabs.SelectedTab -eq $tabExtra) { Update-ExtraList }
})

$form.KeyPreview = $true
$form.Add_KeyDown({
    param($s, $e)
    if ($cmbCommand.Focused -or $cmbProc.Focused -or $tabs.SelectedTab -ne $tabTimer) { return }
    if ($script:State -eq 'idle') { return }
    if ($e.KeyCode -match '^(P|L|Escape|Add|Subtract|Oemplus|OemMinus)$') { Write-Log 'DEBUG' 'UI' 'Key pressed' ([ordered]@{ key = [string]$e.KeyCode }) }
    if ($e.KeyCode -eq 'P') { Switch-Pause; $e.Handled = $true; $e.SuppressKeyPress = $true }
    elseif ($e.KeyCode -eq 'Add' -or $e.KeyCode -eq 'Oemplus') { Add-TimerTime 60; $e.Handled = $true; $e.SuppressKeyPress = $true }
    elseif ($e.KeyCode -eq 'Subtract' -or $e.KeyCode -eq 'OemMinus') { Add-TimerTime -60; $e.Handled = $true; $e.SuppressKeyPress = $true }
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
        # Nothing running: only a detail (the window was busy or Windows slowed it down in the background)
        $lvl = $(if ($script:State -eq 'idle' -and $script:Extras.Count -eq 0) { 'DEBUG' } else { 'WARN' })
        Write-Log $lvl 'APP' 'Long pause between ticks (sleep, freeze or clock change)' ([ordered]@{
            wall_ms = [int]$wall; monotonic_ms = [int]$mono; clock_jump_ms = [int]($wall - $mono); state = $script:State; mode = $script:RunMode })
    }
    Update-Display
    $script:TickCount++
    Test-Hotkeys
    if ($script:TickCount % 5 -eq 0) { Update-ExtraTimes }
    if ($script:TickCount % 10 -eq 0) { Write-PSErrors }
    if ($script:LogDirty -and $form.Visible -and $tabs.SelectedTab -eq $tabLog -and ($now - $script:LogViewAt).TotalMilliseconds -ge 700) { Update-LogView }
})

# Mini window: drag to move, double-click to go back.
# The info line of the mini timer works like the time (drag, double-click, menu).
$miniInfo.ContextMenuStrip = $miniMenu
foreach ($mc in $miniTime, $miniInfo) {
    $mc.Add_MouseDown({
        param($s, $e)
        if ($e.Button -eq 'Left') { $script:Drag = New-Object System.Drawing.Point($e.X, $e.Y) }
    })
    $mc.Add_MouseMove({
        param($s, $e)
        if ($script:Drag -and $e.Button -eq 'Left') {
            $p = [System.Windows.Forms.Control]::MousePosition
            $mini.Location = New-Object System.Drawing.Point(($p.X - $script:Drag.X), ($p.Y - $script:Drag.Y))
        }
    })
    $mc.Add_MouseUp({
        if ($script:Drag) { Write-Log 'DEBUG' 'MINI' 'Mini timer moved' ([ordered]@{ pos = "$($mini.Left),$($mini.Top)" }) }
        $script:Drag = $null
        $script:MiniPos = $mini.Location
        Request-Save
    })
    $mc.Add_DoubleClick({ Show-MainWindow })
}
$miniOpen.Add_Click({ Show-MainWindow })
$miniPause.Add_Click({ Switch-Pause })
$miniCancel.Add_Click({ Stop-Timer })
$miniAdd.Add_Click({ Add-TimerTime 60 })

$tray.Add_DoubleClick({ Show-MainWindow })
$menuShow.Add_Click({ Show-MainWindow })
$menuMini.Add_Click({ Show-Mini })
$menuPause.Add_Click({ Switch-Pause })
$menuCancel.Add_Click({ Stop-Timer })
$menuAdd.Add_Click({ Add-TimerTime 60 })
$menuSub.Add_Click({ Add-TimerTime -60 })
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
    # Settings > Close button keeps Timer in the tray (Exit in the tray menu still closes it)
    if ($chkCloseTray.Checked -and -not $script:ExitReason -and [string]$e.CloseReason -eq 'UserClosing') {
        $e.Cancel = $true
        Write-Log 'INFO' 'UI' 'Window closed to the tray'
        $form.Hide()
        Invoke-TrimMemory 'closed to the tray'
        Show-Balloon (T 'trayBalloon')
        return
    }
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

function Select-SoundFile {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Filter = 'WAV (*.wav)|*.wav'
    if ($dlg.ShowDialog() -ne 'OK') {
        if ($cmbMelody.SelectedIndex -eq 3 -and -not $script:SoundFile) { $script:Loading = $true; $cmbMelody.SelectedIndex = 0; $script:Loading = $false }
        return
    }
    $script:SoundFile = $dlg.FileName
    Write-Log 'INFO' 'UI' 'Own alarm sound chosen' ([ordered]@{ file = $script:SoundFile })
    $script:Loading = $true; $cmbMelody.SelectedIndex = 3; $script:Loading = $false
    $script:Alarm = $null; New-AlarmSound; Play-Alarm; Request-Save
}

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
#  Start
# ============================================================
# Automatic tests on GitHub only: tests\SelfTest.ps1 is copied next to Timer and loaded
if ($env:TIMER_SELFTEST -eq '1') { . (Join-Path $script:Root 'SelfTest.ps1') }
# Errors in buttons and timers are written to the log instead of a crash window
[System.Windows.Forms.Application]::add_ThreadException({
    param($s, $e)
    Write-Log 'ERROR' 'APP' 'Unexpected error in the window' (Get-ErrorData $e.Exception)
})
Import-RecentLog
try { Write-SessionInfo } catch { Write-Log 'WARN' 'APP' 'Start information is not complete' (Get-ErrorData $_) }
if (-not $env:TIMER_MODE) { Import-Profiles }   # setup and uninstall windows need no profiles
# Note: not "$settings" - PowerShell names ignore case, and $script:Settings is the file path
$saved = Read-SettingsFile $script:Settings

# Language: saved one, else the Windows language, else English
$langCode = 'en'
$sys = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
if ($script:Lang.ContainsKey($sys)) { $langCode = $sys }
if ($saved -and $saved.lang -and $script:Lang.ContainsKey([string]$saved.lang)) { $langCode = [string]$saved.lang }

# Theme: saved one, else the Windows app theme
$script:Dark = $false
$light = Get-RegValue 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme'
if ($null -ne $light) { $script:Dark = ([int]$light -eq 0) }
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
}
$script:Loading = $true
$chkStartup.Checked = Test-Startup
$script:Loading = $false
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
    # An update to this version: it opened, so the update script does not go back
    $pending = Join-Path $script:Root 'timer.update-pending'
    if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Force -ErrorAction Ignore; Write-Log 'INFO' 'UPDATE' 'New version opened fine' }
    # The update to a newer version did not open, and the update script came back here
    $failed = Join-Path $script:Root 'timer.update-failed'
    if (Test-Path -LiteralPath $failed) {
        $bad = ([string](Get-Content -LiteralPath $failed -Raw)).Trim()
        Remove-Item -LiteralPath $failed -Force -ErrorAction Ignore
        $script:SkipVersion = $bad
        Save-Settings
        Write-Log 'WARN' 'UPDATE' 'The new version did not open, went back' ([ordered]@{ failed = $bad; now = $script:Version })
        Show-Info (TF 'updWentBack' $bad $script:Version)
    }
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
    # Updated from an older version: show everything that is new since then (once)
    if ($saved -and $env:TIMER_SELFTEST -ne '1') {
        $prev = Get-PreviousVersion $saved.lastVersion @($script:LogRecent) $saved $script:Version
        $pv = $null; $cv = [Version]$script:Version
        if ($prev -and [Version]::TryParse($prev, [ref]$pv) -and $pv -lt $cv) {
            $txt = Get-WhatsNewSince $script:WhatsNew $prev $script:Version
            Write-Log 'INFO' 'APP' 'What is new since the old version shown' ([ordered]@{ from = $prev; to = $script:Version; known_from = $(if ($saved.lastVersion) { 'settings' } else { 'log or settings keys' }) })
            if ($txt) { [void](Show-TextDialog (T 'newTitle') (TF 'newHead' $prev $script:Version) $txt) }
        }
    }
    # This copy is not the installed one: offer the installed Timer (asked once)
    $inst = Join-Path $script:InstallDir 'Timer.exe'
    if ($env:TIMER_EXE -and $env:TIMER_SELFTEST -ne '1' -and $script:AskInstalled -and -not (Test-Installed) -and
        (Test-Path -LiteralPath $inst) -and ($inst -ine $env:TIMER_EXE)) {
        $yes = Ask-YesNo (TF 'installedQ' $inst)
        Write-Log 'INFO' 'INSTALL' 'Installed Timer offered' ([ordered]@{ installed = $inst; open_it = $yes })
        if ($yes) {
            Start-Process -FilePath $inst -WorkingDirectory (Split-Path -Parent $inst)
            $script:ExitReason = 'opened the installed Timer instead'
            $script:Deleted = $true
            $form.Close()
            return
        }
        $script:AskInstalled = $false
    }
    Save-Settings
    if ($env:TIMER_SELFTEST -ne '1') {
        $ta = Get-TimerArgs
        if ($ta.Count -gt 0) { Write-Log 'INFO' 'APP' 'Command line' ([ordered]@{ args = $ta }); Invoke-TimerArgs (ConvertFrom-TimerArgs $ta) }
    }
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
