// ============================================================
//  Timer.exe - Timer 9.0 by CanOnder
//  Since 9.0 the whole program is C# (Windows Forms on .NET Framework 4.5),
//  no PowerShell any more. Settings, profiles and the log are the same files
//  as in 8.x and are kept next to Timer.exe.
//
//  Supported: Windows 7 SP1 (with .NET Framework 4.5 or newer), 8, 8.1, 10, 11
// ============================================================
using System;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Timer")]
[assembly: AssemblyDescription("Timer 9.4 by CanOnder")]
[assembly: AssemblyProduct("Timer")]
[assembly: AssemblyCompany("Can Onder")]
[assembly: AssemblyCopyright("Can Onder 2021-2026")]
[assembly: AssemblyVersion("9.4.0.0")]
[assembly: AssemblyFileVersion("9.1.0.0")]

namespace TimerApp
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            // BROKEN TEST BUILD: closes at once so the updater has to put the old version back
            if (args != null) return 1;
            // Sharp text on high-DPI screens: Windows must not stretch the window.
            // Sizes are then multiplied by MainForm.DpiScale (see S and C).
            try { Native.SetProcessDPIAware(); } catch { }
            try { using (var g = Graphics.FromHwnd(IntPtr.Zero)) MainForm.DpiScale = g.DpiX / 96f; } catch { }
            MainForm.BaseDpi = MainForm.DpiScale;
            Application.EnableVisualStyles();
            // (no SetCompatibleTextRenderingDefault(false): the texts are drawn like in 8.x, which were a little narrower)

            MainForm.ExePath = Application.ExecutablePath;
            MainForm.Root = Path.GetDirectoryName(MainForm.ExePath);
            MainForm.SettingsFile = Path.Combine(MainForm.Root, "timer.json");
            MainForm.SettingsBak = Path.Combine(MainForm.Root, "timer.json.bak");
            MainForm.ProfileFile = Path.Combine(MainForm.Root, "profiles.json");
            Log.File = Path.Combine(MainForm.Root, "timer.log");
            Log.HistoryFile = Path.Combine(MainForm.Root, "timer.history.log");
            MainForm.TestMode = Environment.GetEnvironmentVariable("TIMER_SELFTEST") == "1";

            // "Timer.exe /uninstall" comes from Windows apps; TimerSetup.exe installs Timer
            string mode = "";
            foreach (string a in args) if (a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase)) mode = "uninstall";
            if (mode == "" && Path.GetFileName(MainForm.ExePath).StartsWith("TimerSetup", StringComparison.OrdinalIgnoreCase)) mode = "setup";
            // TimerSetup.exe leaves no files next to itself (the log starts in the install folder)
            Log.NoLog = mode == "setup";

            // Errors in buttons and timers are written to the log instead of a crash window
            Application.ThreadException += (s, e) => Log.Write("ERROR", "APP", "Unexpected error in the window", Log.Error(e.Exception));
            AppDomain.CurrentDomain.UnhandledException += (s, e) =>
            {
                var ex = e.ExceptionObject as Exception;
                Log.Write("ERROR", "APP", "Unexpected error", ex != null ? Log.Error(ex) : new LD { { "error", Convert.ToString(e.ExceptionObject) } });
            };

            MainForm.AppIcon = SystemIcons.Information;
            try { MainForm.AppIcon = Icon.ExtractAssociatedIcon(MainForm.ExePath); } catch { }
            MainForm.Boot["host_ms"] = MainForm.BootWatch.ElapsedMilliseconds;

            MainForm form = null;
            try
            {
                MainForm.ImportRecentLog();
                try { MainForm.WriteSessionInfo(mode, args); } catch (Exception e) { Log.Write("WARN", "APP", "Start information is not complete", Log.Error(e)); }
                form = new MainForm();

                // TimerSetup.exe and "Uninstall" in Windows apps open only a small window, not the timer
                if (mode != "")
                {
                    form.tray.Visible = false;
                    form.ChooseLanguage(MainForm.ReadSettingsFile(MainForm.SettingsFile));
                    form.SetPalette();
                    if (mode == "setup") Dialogs.Setup(form); else Dialogs.Uninstall(form);
                    Log.Write("INFO", "APP", "Timer closed", new LD { { "reason", mode + " window closed" }, { "ran_s", MainForm.SessionRan } });
                    form.tray.Dispose();
                    return 0;
                }

                form.RawArgs.AddRange(args);
                form.StartArgs = Core.ParseArgs(args);
                form.Prepare();
                form.ticker.Start();
                Application.Run(form);
                return 0;
            }
            catch (Exception e)
            {
                Log.Write("ERROR", "APP", "Could not start", Log.Error(e));
                MessageBox.Show("Timer could not start:\n\n" + e.Message, "Timer error", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
    }
}
