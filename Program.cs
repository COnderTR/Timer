// ============================================================
//  Timer.exe - Timer 8.1 by CanOnder
//  Timer.ps1 is built into this file. The exe checks that the
//  computer can run it, then runs it inside this process, so
//  the taskbar shows Timer and not PowerShell.
//
//  Supported:   Windows 8, 8.1, 10, 11 (PowerShell is built in)
//               Windows 7 SP1 with PowerShell 3.0 or newer
//  Not supported: Windows 7 without SP1, Vista, XP
//  The exe needs .NET Framework 4. If it is missing, Windows
//  shows its own message before this code can run.
// ============================================================
using System;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32;

[assembly: AssemblyTitle("Timer")]
[assembly: AssemblyDescription("Timer 8.1 by CanOnder")]
[assembly: AssemblyProduct("Timer")]
[assembly: AssemblyCompany("Can Onder")]
[assembly: AssemblyCopyright("Can Onder 2021-2026")]
[assembly: AssemblyVersion("8.1.0.0")]
[assembly: AssemblyFileVersion("8.1.0.0")]

static class Program
{
    const string SmaName =
        "System.Management.Automation, Version=3.0.0.0, Culture=neutral, PublicKeyToken=31bf3856ad364e35";

    [DllImport("user32.dll")]
    static extern bool SetProcessDPIAware();

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int MessageBoxW(IntPtr hWnd, string text, string caption, uint type);

    // Finds a non-generic method by name and parameter count.
    // (GetMethod("Invoke") is ambiguous: Invoke() and Invoke<T>() both exist.)
    static MethodInfo FindMethod(Type t, string name, int paramCount, bool isStatic)
    {
        BindingFlags f = BindingFlags.Public | (isStatic ? BindingFlags.Static : BindingFlags.Instance);
        foreach (MethodInfo m in t.GetMethods(f))
        {
            if (m.Name != name || m.IsGenericMethodDefinition) continue;
            ParameterInfo[] ps = m.GetParameters();
            if (ps.Length != paramCount) continue;
            if (paramCount == 1 && name == "AddScript" && ps[0].ParameterType != typeof(string)) continue;
            return m;
        }
        throw new MissingMethodException(t.FullName, name);
    }

    static void Show(string text, string caption, uint icon)
    {
        MessageBoxW(IntPtr.Zero, text, caption, icon);
    }

    // Time from the start of Timer.exe until the script runs (written to the log)
    static readonly System.Diagnostics.Stopwatch Clock = System.Diagnostics.Stopwatch.StartNew();

    [STAThread]
    static int Main(string[] args)
    {
        // Sharp text on high-DPI screens; the script scales its own sizes
        try { SetProcessDPIAware(); } catch { }

        // ---------- 1. Compatibility check ----------
        string problem = CheckCompatibility();
        if (problem != null)
        {
            Show(problem, "Timer - this Windows version is not supported", 0x30);
            return 2;
        }

        // ---------- 2. Run the built-in script ----------
        try
        {
            Assembly me = Assembly.GetExecutingAssembly();
            string exe = me.Location;
            string script;
            using (Stream s = me.GetManifestResourceStream("Timer.ps1"))
            using (StreamReader r = new StreamReader(s, Encoding.UTF8))
            {
                script = r.ReadToEnd();
            }
            // Settings, profiles and log are kept next to Timer.exe
            Environment.SetEnvironmentVariable("TIMER_ROOT", Path.GetDirectoryName(exe));
            Environment.SetEnvironmentVariable("TIMER_EXE", exe);
            // "Timer.exe /uninstall" comes from Windows apps; TimerSetup.exe installs Timer
            string mode = "";
            foreach (string a in args) if (a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase)) mode = "uninstall";
            if (mode == "" && Path.GetFileName(exe).StartsWith("TimerSetup", StringComparison.OrdinalIgnoreCase)) mode = "setup";
            Environment.SetEnvironmentVariable("TIMER_MODE", mode);
            RunPowerShell(script);
            return 0;
        }
        catch (TargetInvocationException ex)
        {
            Exception inner = ex.InnerException ?? ex;
            // Errors inside the script are already shown by the script itself
            if (inner.GetType().FullName.StartsWith("System.Management.Automation")) return 1;
            Show("Timer could not start:\n\n" + inner.Message, "Timer error", 0x10);
            return 1;
        }
        catch (Exception ex)
        {
            Show("Timer could not start:\n\n" + ex.Message, "Timer error", 0x10);
            return 1;
        }
    }

    // Runs the script with the PowerShell engine of Windows (loaded by name,
    // so the exe works with PowerShell 3, 4 and 5.1).
    static void RunPowerShell(string script)
    {
        Assembly sma = Assembly.Load(SmaName);

        // Session with execution policy Bypass, like "-ExecutionPolicy Bypass"
        Type issType = sma.GetType("System.Management.Automation.Runspaces.InitialSessionState");
        object iss = FindMethod(issType, "CreateDefault", 0, true).Invoke(null, null);
        // Timer never prints to a console, so the formatting files are not needed.
        // Leaving them out makes the start faster.
        try
        {
            object formats = issType.GetProperty("Formats").GetValue(iss, null);
            formats.GetType().GetMethod("Clear", Type.EmptyTypes).Invoke(formats, null);
        }
        catch { }
        try
        {
            Type policy = sma.GetType("Microsoft.PowerShell.ExecutionPolicy");
            issType.GetProperty("ExecutionPolicy").SetValue(iss, Enum.Parse(policy, "Bypass"), null);
        }
        catch { }

        Type factory = sma.GetType("System.Management.Automation.Runspaces.RunspaceFactory");
        object rs = factory.GetMethod("CreateRunspace", BindingFlags.Public | BindingFlags.Static, null, new Type[] { issType }, null).Invoke(null, new object[] { iss });
        // Use the public base type: the real object type may hide these members
        Type rsType = sma.GetType("System.Management.Automation.Runspaces.Runspace");
        // Windows Forms needs this thread (STA)
        try
        {
            Type opts = sma.GetType("System.Management.Automation.Runspaces.PSThreadOptions");
            rsType.GetProperty("ThreadOptions").SetValue(rs, Enum.Parse(opts, "UseCurrentThread"), null);
        }
        catch { }
        try { rsType.GetProperty("ApartmentState").SetValue(rs, ApartmentState.STA, null); }
        catch { }
        FindMethod(rsType, "Open", 0, false).Invoke(rs, null);

        Type psType = sma.GetType("System.Management.Automation.PowerShell");
        object ps = FindMethod(psType, "Create", 0, true).Invoke(null, null);
        psType.GetProperty("Runspace", BindingFlags.Public | BindingFlags.Instance, null, null, Type.EmptyTypes, null).SetValue(ps, rs, null);
        FindMethod(psType, "AddScript", 1, false).Invoke(ps, new object[] { script });
        Environment.SetEnvironmentVariable("TIMER_HOST_MS", Clock.ElapsedMilliseconds.ToString());
        FindMethod(psType, "Invoke", 0, false).Invoke(ps, null);
    }

    // Returns null when Timer can run, otherwise the warning text.
    static string CheckCompatibility()
    {
        Version os = Environment.OSVersion.Version;
        string sp = Environment.OSVersion.ServicePack ?? "";
        bool oldWindows = os.Major < 6 || (os.Major == 6 && os.Minor == 0);   // XP, Vista
        bool win7NoSp = os.Major == 6 && os.Minor == 1 && sp.Length == 0;     // Windows 7 RTM

        bool psOk = true;
        try { Assembly.Load(SmaName); }
        catch { psOk = false; }

        if (!oldWindows && !win7NoSp && psOk) return null;

        StringBuilder b = new StringBuilder();
        b.AppendLine("Timer cannot run on this computer.");
        b.AppendLine();
        b.AppendLine("REQUIRED:");
        b.AppendLine("   Windows 7 Service Pack 1 or newer");
        b.AppendLine("   PowerShell 3.0 or newer");
        b.AppendLine("   (Windows 8, 8.1, 10 and 11 have everything built in.)");
        b.AppendLine();
        b.AppendLine("THIS COMPUTER:");
        b.AppendLine("   " + GetWindowsName());
        b.AppendLine("   PowerShell " + GetPowerShellVersion());
        b.AppendLine();
        if (oldWindows)
        {
            b.AppendLine("This Windows version is too old for Timer.");
        }
        else if (win7NoSp)
        {
            b.AppendLine("How to fix: install Windows 7 Service Pack 1, then");
            b.AppendLine(".NET Framework 4.5.2 and Windows Management Framework 5.1");
            b.AppendLine("(free downloads from Microsoft).");
        }
        else
        {
            b.AppendLine("How to fix: install .NET Framework 4.5.2 and");
            b.AppendLine("Windows Management Framework 5.1 (free downloads from Microsoft).");
        }
        return b.ToString();
    }

    static string GetWindowsName()
    {
        string name = null, csd = null, build = null;
        try
        {
            using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
            {
                if (k != null)
                {
                    name = k.GetValue("ProductName") as string;
                    csd = k.GetValue("CSDVersion") as string;
                    build = k.GetValue("CurrentBuildNumber") as string;
                }
            }
        }
        catch { }
        if (string.IsNullOrEmpty(name)) name = "Windows " + Environment.OSVersion.Version;
        int b;
        // Windows 11 still says "Windows 10" in the registry
        if (build != null && int.TryParse(build, out b) && b >= 22000) name = name.Replace("Windows 10", "Windows 11");
        if (!string.IsNullOrEmpty(csd)) name += " " + csd;
        else if (Environment.OSVersion.Version.Major == 6 && Environment.OSVersion.Version.Minor <= 1) name += " (no Service Pack)";
        if (build != null) name += " (build " + build + ")";
        return name;
    }

    static string GetPowerShellVersion()
    {
        string[] keys = {
            @"SOFTWARE\Microsoft\PowerShell\3\PowerShellEngine",
            @"SOFTWARE\Microsoft\PowerShell\1\PowerShellEngine" };
        foreach (string key in keys)
        {
            try
            {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(key))
                {
                    string v = k == null ? null : k.GetValue("PowerShellVersion") as string;
                    if (!string.IsNullOrEmpty(v)) return v;
                }
            }
            catch { }
        }
        return "not installed";
    }
}
