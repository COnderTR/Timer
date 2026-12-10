// Windows helpers (taskbar progress, dark title bar, DPI, full-screen check, click-through).
// Built into Timer.exe; Timer.ps1 has the same code for Timer.bat. Keep both the same.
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
        void RegisterTab(IntPtr hwndTab, IntPtr hwndMDI);
        void UnregisterTab(IntPtr hwndTab);
        void SetTabOrder(IntPtr hwndTab, IntPtr hwndInsertBefore);
        void SetTabActive(IntPtr hwndTab, IntPtr hwndMDI, uint reserved);
        void ThumbBarAddButtons(IntPtr hwnd, uint count, [MarshalAs(UnmanagedType.LPArray)] ThumbButton[] buttons);
        void ThumbBarUpdateButtons(IntPtr hwnd, uint count, [MarshalAs(UnmanagedType.LPArray)] ThumbButton[] buttons);
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct ThumbButton {
        public int Mask;        // 2 icon, 4 tooltip, 8 flags
        public uint Id;
        public uint Bitmap;
        public IntPtr Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Tip;
        public int Flags;       // 0 enabled, 1 disabled, 8 hidden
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
        // ---------- The same file or folder under two paths (a junction, a mapped folder) ----------
        [StructLayout(LayoutKind.Sequential)]
        struct FileInfoByHandle { public uint Attr; public long Created, Accessed, Written; public uint Volume, SizeHigh, SizeLow, Links, IndexHigh, IndexLow; }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr CreateFile(string name, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
        [DllImport("kernel32.dll")] static extern bool GetFileInformationByHandle(IntPtr h, out FileInfoByHandle info);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
        static string FileId(string path) {
            // 0x80 read attributes, share read/write/delete, open existing, 0x02000000 backup semantics (folders too)
            IntPtr h = CreateFile(path, 0x80, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero);
            if (h == new IntPtr(-1)) return null;
            try {
                FileInfoByHandle i;
                return GetFileInformationByHandle(h, out i) ? i.Volume + ":" + i.IndexHigh + ":" + i.IndexLow : null;
            } finally { CloseHandle(h); }
        }
        public static bool SamePath(string a, string b) {
            if (string.IsNullOrEmpty(a) || string.IsNullOrEmpty(b)) return false;
            if (string.Equals(a.TrimEnd('\\'), b.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) return true;
            try { string x = FileId(a), y = FileId(b); return x != null && x == y; } catch { return false; }
        }
        // Buttons in the taskbar preview of the window (pause / resume, +1 min, cancel)
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string name);
        public static readonly uint TaskbarButtonCreated = RegisterWindowMessage("TaskbarButtonCreated");
        public static bool ThumbButtons(IntPtr hwnd, bool add, IntPtr[] icons, string[] tips, bool[] enabled, bool[] visible) {
            try {
                var b = new ThumbButton[icons.Length];
                for (int i = 0; i < b.Length; i++)
                    b[i] = new ThumbButton { Mask = 2 | 4 | 8, Id = (uint)(i + 1), Icon = icons[i], Tip = tips[i], Flags = (enabled[i] ? 0 : 1) | (visible[i] ? 0 : 8) };
                if (add) Bar().ThumbBarAddButtons(hwnd, (uint)b.Length, b);
                else Bar().ThumbBarUpdateButtons(hwnd, (uint)b.Length, b);
                return true;
            } catch { return false; }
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
        // Windows 11 (build 22000+): colors of the title bar, its text and the window border
        public static void CaptionColor(IntPtr hwnd, System.Drawing.Color caption, System.Drawing.Color text, System.Drawing.Color border) {
            if (Environment.OSVersion.Version.Build < 22000) return;
            int c = caption.R | (caption.G << 8) | (caption.B << 16);
            int t = text.R | (text.G << 8) | (text.B << 16);
            int b = border.R | (border.G << 8) | (border.B << 16);
            try { DwmSetWindowAttribute(hwnd, 35, ref c, 4); DwmSetWindowAttribute(hwnd, 36, ref t, 4); DwmSetWindowAttribute(hwnd, 34, ref b, 4); } catch { }
        }
        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
        static extern int SetWindowTheme(IntPtr hwnd, string app, string idList);
        [DllImport("user32.dll")]
        static extern IntPtr SendMessage(IntPtr hwnd, int msg, IntPtr w, IntPtr l);
        // Modern scroll bars (thin and round on Windows 11), dark in the dark theme (Windows 10 1809+)
        public static void ModernScroll(IntPtr hwnd, bool dark, bool list) {
            try {
                SetWindowTheme(hwnd, dark ? (list ? "DarkMode_ItemsView" : "DarkMode_Explorer") : (list ? "ItemsView" : "Explorer"), null);
                if (list) {
                    IntPtr header = SendMessage(hwnd, 0x101F, IntPtr.Zero, IntPtr.Zero);   // LVM_GETHEADER
                    if (header != IntPtr.Zero) SetWindowTheme(header, dark ? "DarkMode_ItemsView" : "ItemsView", null);
                }
            } catch { }
        }
        // Drop-down lists of combo boxes: dark list and scroll bar in the dark theme
        public static void ModernCombo(IntPtr hwnd, bool dark) {
            try { SetWindowTheme(hwnd, dark ? "DarkMode_CFD" : "CFD", null); } catch { }
        }
        // Windows 11: round corners also for windows without a frame (the mini timer)
        public static void RoundCorners(IntPtr hwnd) {
            int v = 2;
            try { DwmSetWindowAttribute(hwnd, 33, ref v, 4); } catch { }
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
        // ---------- Laptop lid: "do nothing" while a timer runs ----------
        [DllImport("powrprof.dll")] static extern bool GetPwrCapabilities(byte[] caps);
        [DllImport("powrprof.dll")] static extern uint PowerGetActiveScheme(IntPtr root, out IntPtr scheme);
        [DllImport("powrprof.dll")] static extern uint PowerReadACValueIndex(IntPtr root, ref Guid scheme, ref Guid sub, ref Guid setting, out uint value);
        [DllImport("powrprof.dll")] static extern uint PowerReadDCValueIndex(IntPtr root, ref Guid scheme, ref Guid sub, ref Guid setting, out uint value);
        [DllImport("powrprof.dll")] static extern uint PowerWriteACValueIndex(IntPtr root, ref Guid scheme, ref Guid sub, ref Guid setting, uint value);
        [DllImport("powrprof.dll")] static extern uint PowerWriteDCValueIndex(IntPtr root, ref Guid scheme, ref Guid sub, ref Guid setting, uint value);
        [DllImport("powrprof.dll")] static extern uint PowerSetActiveScheme(IntPtr root, ref Guid scheme);
        [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
        static Guid SubButtons = new Guid("4f971e89-eebd-4455-a8de-9e59040e7347");
        static Guid LidAction = new Guid("5ca83367-6e45-459f-a27b-476b1d01c936");
        // SYSTEM_POWER_CAPABILITIES: PowerButtonPresent, SleepButtonPresent, LidPresent, ...
        public static bool HasLid() {
            try { var b = new byte[256]; return GetPwrCapabilities(b) && b[2] != 0; } catch { return false; }
        }
        // Reads the lid action of the active power plan: "scheme|ac|dc" (0 nothing, 1 sleep, 2 hibernate, 3 shut down)
        public static string ReadLid() {
            IntPtr p;
            if (PowerGetActiveScheme(IntPtr.Zero, out p) != 0) return null;
            try {
                Guid s = (Guid)Marshal.PtrToStructure(p, typeof(Guid));
                uint ac, dc;
                if (PowerReadACValueIndex(IntPtr.Zero, ref s, ref SubButtons, ref LidAction, out ac) != 0) return null;
                if (PowerReadDCValueIndex(IntPtr.Zero, ref s, ref SubButtons, ref LidAction, out dc) != 0) return null;
                return s + "|" + ac + "|" + dc;
            } finally { LocalFree(p); }
        }
        // Writes the lid action ("scheme|ac|dc") and makes Windows use it now. Returns the Windows error (0 = fine).
        public static uint WriteLid(string v) {
            var parts = v.Split('|');
            Guid s = new Guid(parts[0]);
            uint r = PowerWriteACValueIndex(IntPtr.Zero, ref s, ref SubButtons, ref LidAction, uint.Parse(parts[1]));
            if (r == 0) r = PowerWriteDCValueIndex(IntPtr.Zero, ref s, ref SubButtons, ref LidAction, uint.Parse(parts[2]));
            if (r == 0) r = PowerSetActiveScheme(IntPtr.Zero, ref s);
            return r;
        }
        // Keeps the window's aspect ratio while its border is dragged (WM_SIZING)
        public static void KeepAspect(ref System.Windows.Forms.Message m, double ratio, int extraW, int extraH) {
            int[] r = new int[4];   // left, top, right, bottom
            Marshal.Copy(m.LParam, r, 0, 4);
            int edge = m.WParam.ToInt32();   // 1 left, 2 right, 3 top, 6 bottom, 4/5/7/8 corners
            int w = r[2] - r[0] - extraW, h = r[3] - r[1] - extraH;
            if (edge == 3 || edge == 6) w = (int)Math.Round(h / ratio); else h = (int)Math.Round(w * ratio);
            if (edge == 1 || edge == 4 || edge == 7) r[0] = r[2] - w - extraW; else r[2] = r[0] + w + extraW;
            if (edge == 3 || edge == 4 || edge == 5) r[1] = r[3] - h - extraH; else r[3] = r[1] + h + extraH;
            Marshal.Copy(r, 0, m.LParam, 4);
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
