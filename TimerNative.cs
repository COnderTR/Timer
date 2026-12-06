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
        // True while a full-screen game, video or presentation is in front.
        // Only the window in front counts: not Timer itself, not the desktop and not a normal
        // maximized window. (State 2 "busy" alone also came on with no game open.)
        public static bool IsFullscreen() {
            try {
                int s;
                if (SHQueryUserNotificationState(out s) == 0 && (s == 3 || s == 4)) return true;
                IntPtr h = GetForegroundWindow();
                if (h == IntPtr.Zero || h == GetShellWindow()) return false;
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                if (pid == (uint)System.Diagnostics.Process.GetCurrentProcess().Id) return false;
                System.Text.StringBuilder cls = new System.Text.StringBuilder(64);
                GetClassName(h, cls, 64);
                string c = cls.ToString();
                if (c == "Progman" || c == "WorkerW" || c == "Shell_TrayWnd") return false;
                if (IsZoomed(h) && (GetWindowLong(h, -16) & 0x00C00000) == 0x00C00000) return false;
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
        [DllImport("shell32.dll")]
        public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string appId);
    }
}
