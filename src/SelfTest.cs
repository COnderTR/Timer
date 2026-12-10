// ============================================================
//  Self-test for the automatic tests on GitHub (see tests\Run-SelfTest.ps1).
//  With TIMER_SELFTEST=1 Timer goes through its main features by itself
//  and closes. The result is the last TEST line of timer.log:
//  SELFTEST PASSED or SELFTEST FAILED.
// ============================================================
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace TimerApp
{
    static class SelfTest
    {
        class Step
        {
            public string Name;
            public int Timeout = 10;
            public Action Do;
            public Func<bool> Until;
            public Action Check;
        }

        static MainForm f;
        static List<Step> steps;
        static int index = -1, fails;
        static bool waiting;
        static DateTime stepStart;
        static Timer timer, dog;
        static object[] web;

        static void Assert(bool ok, string what, LD data = null)
        {
            if (ok) Log.Write("INFO", "TEST", "OK: " + what, data);
            else { fails++; Log.Write("ERROR", "TEST", "FAILED: " + what, data); }
        }

        static string LastLine(string pattern)
        {
            for (int i = Log.Recent.Count - 1; i >= 0; i--) if (Regex.IsMatch(Log.Recent[i], pattern)) return Log.Recent[i];
            return "";
        }

        static int Timers() { int n; return int.TryParse(f.StatValues[0].Text, out n) ? n : -1; }

        static void Fetch(string url)
        {
            web = null;
            f.RunBackground(() => MainForm.Web(url, null, 20000), (r, e, ms) => web = new[] { r, e });
        }

        public static void Start(MainForm form)
        {
            f = form;
            Log.Write("INFO", "TEST", "Self-test started");
            steps = new List<Step> {
                new Step { Name = "countdown with a message", Timeout = 6,
                    Do = () => { f.SetMode("COUNTDOWN"); f.SetCountdownValue(1); f.cmbCommand.Text = "MSG: self test"; f.StartTimer(); },
                    Until = () => f.State == "idle",
                    Check = () => {
                        var m = Regex.Match(LastLine("DONE   COUNTDOWN 1 "), "late_ms=(-?\\d+)");
                        int late = m.Success ? int.Parse(m.Groups[1].Value) : 9999;
                        Assert(late < 60, "countdown ends on time", new LD { { "late_ms", late } }); } },
                new Step { Name = "LOOP", Timeout = 8,
                    Do = () => { f.SetCountdownValue(1); f.cmbCommand.Text = "LOOP"; f.StartTimer(); },
                    Until = () => f.LoopCount >= 2,
                    Check = () => { f.StopTimer(); Assert(f.State == "idle", "LOOP repeats and stops", new LD { { "loops", f.LoopCount } }); } },
                new Step { Name = "pause and resume", Timeout = 3,
                    Do = () => {
                        f.SetCountdownValue(5); f.cmbCommand.Text = ""; f.StartTimer();
                        f.SwitchPause(); Assert(f.State == "paused", "pause");
                        f.SwitchPause(); Assert(f.State == "running", "resume");
                        f.StopTimer(); Assert(f.State == "idle", "cancel"); } },
                new Step { Name = "stopwatch", Timeout = 3,
                    Do = () => { f.SetMode("STOPWATCH"); f.StartTimer(); f.AddLap(); },
                    Until = () => (DateTime.Now - stepStart).TotalSeconds > 0.6,
                    Check = () => { var el = f.StopwatchElapsed(); f.StopTimer(); Assert(el.TotalSeconds > 0.5 && f.LapCount == 1, "stopwatch counts", new LD { { "elapsed_s", el } }); } },
                new Step { Name = "pomodoro", Timeout = 5,
                    Do = () => { f.SetMode("POMODORO"); f.StartTimer(); f.EndTime = DateTime.Now; },
                    Until = () => f.Phase == "break",
                    Check = () => { Assert(f.Done == 1, "pomodoro goes to the break"); f.StopTimer(); } },
                new Step { Name = "at a time", Timeout = 5,
                    Do = () => {
                        f.SetMode("CLOCK"); f.dtClock.Value = DateTime.Now.AddMinutes(5); f.cmbCommand.Text = ""; f.StartTimer();
                        Assert(f.RunMode == "CLOCK" && f.Total > 200, "at a time starts", new LD { { "total", f.Total } });
                        f.EndTime = DateTime.Now.AddMilliseconds(300); },
                    Until = () => f.State == "idle" },
                new Step { Name = "when a program starts", Timeout = 10,
                    Do = () => { f.SetMode("PSTART"); f.cmbProc.Text = "PING"; f.cmbCommand.Text = ""; f.StartTimer(); Ping(4); },
                    Until = () => f.State == "idle",
                    Check = () => Assert(LastLine("PSTART PING ") != "", "program start found") },
                new Step { Name = "when a program closes", Timeout = 12,
                    Do = () => { Ping(3); System.Threading.Thread.Sleep(300); f.SetMode("PROCESS"); f.cmbProc.Text = "PING"; f.cmbCommand.Text = ""; f.StartTimer(); },
                    Until = () => f.State == "idle",
                    Check = () => Assert(LastLine("PROC   PING ") != "", "program close found") },
                new Step { Name = "languages",
                    Do = () => {
                        foreach (string code in Lang.Codes)
                        {
                            f.SetLanguage(code);
                            Assert(f.T("mProcStart") != "" && f.cmbMode.Items.Count == 8, "language " + code);
                        }
                        f.SetLanguage("en"); } },
                new Step { Name = "tabs",
                    Do = () => {
                        foreach (var t in new[] { f.tabExtra, f.tabStats, f.tabLog, f.tabTools, f.tabAbout, f.tabTimer }) f.tabs.SelectedTab = t;
                        f.UpdateStats();
                        Assert(Timers() >= 3, "statistics count the timers", new LD { { "timers", f.StatValues[0].Text } }); } },
                new Step { Name = "theme and colors",
                    Do = () => {
                        f.chkDark.Checked = !f.chkDark.Checked; f.chkDark.Checked = !f.chkDark.Checked;
                        for (int i = 0; i < f.cmbAccent.Items.Count; i++) f.cmbAccent.SelectedIndex = i;
                        f.cmbAccent.SelectedIndex = 0; } },
                new Step { Name = "mini timer",
                    Do = () => {
                        f.ShowMini(); Assert(f.mini.Visible, "mini timer shows");
                        f.cmbMiniSize.SelectedIndex = 2; f.trkOpacity.Value = 50; f.chkClickThrough.Checked = true; f.chkClickThrough.Checked = false;
                        f.ShowMainWindow(); Assert(f.Visible && !f.mini.Visible, "main window comes back"); } },
                new Step { Name = "game mode", Do = () => Assert(!f.TestGameMode("self-test"), "no game: game mode stays off") },
                new Step { Name = "settings",
                    Do = () => {
                        f.SaveSettings();
                        var o = MainForm.ReadSettingsFile(MainForm.SettingsFile);
                        Assert(o != null && Json.Get(o, "awake") != null && Json.Get(o, "wake") != null && Json.Str(o, "mode") != "", "settings saved and read");
                        f.UseSettings(o); } },
                new Step { Name = "profiles", Do = () => { f.UseProfile(f.Profiles[0]); Assert(f.Profiles.Count >= 1, "profile loads"); } },
                new Step { Name = "keep awake and wake timer",
                    Do = () => {
                        f.SetMode("COUNTDOWN"); f.SetCountdownValue(30); f.cmbCommand.Text = ""; f.StartTimer();
                        Assert(f.AwakeOn, "PC kept awake");
                        Assert(f.WakeAt == f.EndTime, "wake timer set");
                        f.StopTimer();
                        Assert(!f.AwakeOn && f.WakeAt == DateTime.MinValue, "awake and wake removed after cancel"); } },
                new Step { Name = "download in the background", Timeout = 25,
                    Do = () => Fetch("https://api.github.com/repos/" + MainForm.Repo + "/releases/latest"),
                    Until = () => web != null,
                    Check = () => Assert(web[1] == null && (web[0] as string ?? "").Contains("tag_name"), "GitHub answer read", new LD { { "error", web[1] } }) },
                new Step { Name = "log parts",
                    Do = () => {
                        long old = Log.MaxBytes;
                        Log.MaxBytes = 30 * 1024;
                        for (int i = 0; i < 400; i++) Log.Write("DEBUG", "TEST", "Filler line", new LD { { "i", i }, { "pad", new string('x', 60) } });
                        Log.MaxBytes = old;
                        Assert(File.Exists(Log.File + ".1"), "log moves to timer.log.1");
                        f.UpdateStats();
                        Assert(Timers() >= 3, "statistics read all log parts", new LD { { "timers", f.StatValues[0].Text } }); } },
                new Step { Name = "alarm volume",
                    Do = () => {
                        f.trkVolume.Value = 80; f.Alarm = null; f.NewAlarmSound();
                        Assert(f.Alarm != null, "melody at 80 percent");
                        f.trkVolume.Value = 0; f.PlayAlarm();
                        Assert(LastLine("Alarm off \\(volume 0\\)") != "", "volume 0 is silent");
                        f.trkVolume.Value = 35; } },
                new Step { Name = "quick buttons and days",
                    Do = () => {
                        f.SetMode("COUNTDOWN"); f.QuickButtons[2].PerformClick();
                        Assert(f.GetCountdownSeconds() == 1500, "quick button sets 25 minutes");
                        f.SetClockDays("1,3");
                        Assert(string.Join(",", f.GetClockDays()) == "1,3", "days are kept");
                        f.SetClockDays(""); } },
                new Step { Name = "when the PC is not used", Timeout = 8,
                    Do = () => { f.SetMode("IDLE"); f.cmbCommand.Text = ""; f.StartTimer(); f.IdleNeed = 1; },
                    Until = () => f.State == "idle",
                    Check = () => Assert(LastLine("TIMER    IDLE ") != "", "not used found") },
                new Step { Name = "when downloads finish", Timeout = 8,
                    Do = () => { f.SetMode("NETIDLE"); f.nudNetKb.Value = 100000; f.cmbCommand.Text = ""; f.StartTimer(); f.IdleNeed = 1; },
                    Until = () => f.State == "idle",
                    Check = () => { Assert(LastLine("TIMER    NETIDLE ") != "", "quiet network found"); f.nudNetKb.Value = 100; } },
                new Step { Name = "more timers", Timeout = 8,
                    Do = () => {
                        f.txtExName.Text = "Tea"; f.nudExH.Value = 0; f.nudExM.Value = 0; f.nudExS.Value = 1; f.cmbExCmd.Text = "MSG: tea";
                        f.AddExtra(); Assert(f.Extras.Count == 1 && f.AwakeOn, "more timer runs and keeps the PC awake"); },
                    Until = () => f.Extras.Count == 0,
                    Check = () => {
                        Assert(LastLine("DONE   EXTRA 1 .*profile=Tea") != "", "more timer ends");
                        Assert(!f.AwakeOn, "PC may sleep after the more timer"); } },
                new Step { Name = "mini timer progress",
                    Do = () => {
                        f.SetMode("COUNTDOWN"); f.SetCountdownValue(30); f.cmbMiniSize.SelectedIndex = 1; f.StartTimer(); f.ShowMini(); f.UpdateMiniInfo();
                        Assert(f.miniBar.Visible && f.miniInfo.Visible, "mini shows bar and info");
                        f.ShowMainWindow(); f.StopTimer(); } },
                new Step { Name = "command line", Timeout = 6,
                    Do = () => f.UseTimerArgs(Core.ParseArgs(new[] { "/countdown", "1s", "/cmd", "" })),
                    Until = () => f.State == "idle",
                    Check = () => Assert(LastLine("Started from the command line") != "", "command line starts a timer") },
                new Step { Name = "statistics by profile and 30 days",
                    Do = () => {
                        f.cmbPeriod.SelectedIndex = 3; f.cmbChart.SelectedIndex = 1; f.UpdateStats();
                        Assert(f.lvProfiles.Items.Count >= 1 && f.ChartData.Count == 30, "profiles list and 30-day chart", new LD { { "rows", f.lvProfiles.Items.Count } });
                        f.cmbChart.SelectedIndex = 0; f.cmbPeriod.SelectedIndex = 0; } },
                new Step { Name = "alarm sounds",
                    Do = () => {
                        for (int i = 0; i < 3; i++) { f.cmbMelody.SelectedIndex = i; Assert(f.Alarm != null, "alarm sound " + i); }
                        f.cmbMelody.SelectedIndex = 0; } },
                new Step { Name = "start with Windows and shortcuts",
                    Do = () => {
                        MainForm.SetStartup(true); Assert(MainForm.IsStartup(), "start with Windows on");
                        MainForm.SetStartup(false); Assert(!MainForm.IsStartup(), "start with Windows off");
                        f.chkHotkeys.Checked = true; f.CheckHotkeys(); f.chkHotkeys.Checked = false; } },
                new Step { Name = "export and import",
                    Do = () => {
                        string file = Path.Combine(MainForm.Root, "export-test.json");
                        f.ExportTimerSettings(file);
                        Assert(File.Exists(file), "settings exported");
                        int before = f.Profiles.Count;
                        f.ImportTimerSettings(file);
                        Assert(f.Profiles.Count == before, "settings imported");
                        File.Delete(file); } },
                new Step { Name = "report a problem",
                    Do = () => {
                        string z = f.NewProblemReport(true);
                        Assert(z != null && File.Exists(z), "report zip made", new LD { { "file", z } });
                        try { if (z != null) File.Delete(z); } catch { } } },
                new Step { Name = "go back without an old version", Do = () => { f.UndoUpdate(); Assert(!f.Deleted, "no old version: Timer stays open"); } },
                new Step { Name = "list of versions", Timeout = 25,
                    Do = () => Fetch("https://api.github.com/repos/" + MainForm.Repo + "/releases?per_page=20"),
                    Until = () => web != null,
                    Check = () => {
                        int count = 0;
                        try { count = ((System.Collections.IList)Json.Parse((string)web[0])).Count; } catch { }
                        Assert(count >= 1, "versions listed", new LD { { "count", count }, { "error", web[1] } });
                        string n = Core.GetReleaseNotes((string)web[0], "6.1", "7.0", "");
                        Assert(n.Contains("Timer 7.0") && n.Contains("Timer 6.2"), "notes of all versions in between", new LD { { "chars", n.Length } });
                        Assert(!MainForm.CanSelfUpdate("4.1") && MainForm.CanSelfUpdate("4.2") && MainForm.CanSelfUpdate("9.1"), "versions before 4.2 are marked as not updating");
                        string w = Core.GetWhatsNewSince(WhatsNew.Text, "4.2", MainForm.Version);
                        Assert(Regex.IsMatch(w, "IN 4\\.3") && !Regex.IsMatch(w, "IN 4\\.2\\s") && !w.Contains("CREDITS"), "what is new since 4.2", new LD { { "chars", w.Length } }); } },
                new Step { Name = "add and remove time",
                    Do = () => {
                        f.SetMode("COUNTDOWN"); f.SetCountdownValue(30); f.cmbCommand.Text = ""; f.StartTimer();
                        DateTime e0 = f.EndTime; int t0 = f.Total;
                        f.AddTimerTime(60);
                        Assert(Math.Abs((f.EndTime - e0).TotalSeconds - 60) < 0.01 && f.Total == t0 + 60, "+1 minute moves the end", new LD { { "total", f.Total } });
                        f.AddTimerTime(-60); f.AddTimerTime(-3600);
                        Assert(Math.Abs((f.EndTime - e0).TotalSeconds) < 0.01, "-1 minute, and never below one second", new LD { { "ends", f.EndTime } });
                        f.SwitchPause(); double l0 = f.PauseLeft.TotalSeconds; f.AddTimerTime(60);
                        Assert(Math.Abs(f.PauseLeft.TotalSeconds - l0 - 60) < 0.01, "+1 minute while paused");
                        Assert(f.btnAddMin.Visible, "+1 button shows while a countdown runs");
                        f.StopTimer();
                        Assert(!f.btnAddMin.Visible, "+1 button hides after the timer"); } },
                new Step { Name = "warning before the end", Timeout = 6,
                    Do = () => { f.nudWarn.Value = 1; f.SetCountdownValue(61); f.cmbCommand.Text = ""; f.StartTimer(); },
                    Until = () => f.WarnDone,
                    Check = () => { f.StopTimer(); f.nudWarn.Value = 0; Assert(LastLine("Warning before the end") != "", "warning shown before the end"); } },
                new Step { Name = "snooze",
                    Do = () => {
                        int n0 = f.Extras.Count;
                        f.AddSnoozeTimer("", "self test");
                        var x = f.Extras[f.Extras.Count - 1];
                        Assert(f.Extras.Count == n0 + 1 && x.Cmd == "MSG: self test" && x.Total == (int)f.nudSnooze.Value * 60, "snooze without a command shows the message again", new LD { { "cmd", x.Cmd }, { "total", x.Total } });
                        f.Extras.RemoveAt(f.Extras.Count - 1);
                        f.AddSnoozeTimer("shutdown /a ;; LOOP ;; MSG: hi", "self test");
                        x = f.Extras[f.Extras.Count - 1];
                        Assert(x.Cmd == "shutdown /a ;; MSG: hi", "snooze runs the timer's command again (without LOOP)", new LD { { "cmd", x.Cmd } });
                        f.Extras.RemoveAt(f.Extras.Count - 1); f.UpdateExtraList(); f.SetKeepAwake(f.State != "idle");
                        int before = Application.OpenForms.Count;
                        f.ShowPopup("self test", "Timer", true);
                        var pf = Application.OpenForms[Application.OpenForms.Count - 1];
                        Assert(Application.OpenForms.Count == before + 1 && pf.Controls.Count == 3, "message box has a snooze button", new LD { { "controls", pf.Controls.Count } });
                        pf.Close(); } },
                new Step { Name = "repeat alarm and window on top",
                    Do = () => {
                        f.chkRepeat.Checked = true; f.PlayAlarm(true); f.StopAlarmLoop("self-test");
                        Assert(!f.AlarmLooping, "repeated alarm stops");
                        f.chkRepeat.Checked = false;
                        f.chkTop.Checked = true; Assert(f.TopMost, "window on top");
                        f.chkTop.Checked = false; Assert(!f.TopMost, "window not on top");
                        f.UpdateStats(); Assert(f.lblStreak.Text != "", "today and streak shown", new LD { { "text", f.lblStreak.Text } }); } },
                new Step { Name = "daily goal and close to tray",
                    Do = () => {
                        f.nudGoal.Value = 30; f.UpdateStats();
                        Assert(f.lblStreak.Text.Contains("/"), "daily goal shown", new LD { { "text", f.lblStreak.Text } });
                        f.nudGoal.Value = 0;
                        f.chkCloseTray.Checked = true; f.Close();
                        Assert(!f.IsDisposed && !f.Visible, "close button keeps Timer in the tray");
                        f.ShowMainWindow(); f.chkCloseTray.Checked = false;
                        Assert(f.Visible, "window back from the tray"); } },
                new Step { Name = "page bar, Start button and screenshots",
                    Do = () => {
                        Assert(f.NavButtons.Count == f.tabs.TabPages.Count, "one page button for each page", new LD { { "buttons", f.NavButtons.Count } });
                        f.NavButtons[2].PerformClick();
                        Assert(f.tabs.SelectedIndex == 2 && f.NavButtons[2].Checked && !f.NavButtons[0].Checked, "page button opens its page", new LD { { "tab", f.tabs.SelectedIndex } });
                        f.tabs.SelectedIndex = 0;
                        Assert(f.NavButtons[0].Checked, "page bar follows the open page");
                        Assert(f.btnStart.BackColor.ToArgb() == f.Pal.Accent.ToArgb(), "Start button filled with the accent");
                        // Pictures of the window for the CI artifact (to look at the design)
                        bool wasDark = f.chkDark.Checked;
                        foreach (bool dark in new[] { true, false })
                        {
                            f.chkDark.Checked = dark;
                            foreach (int i in new[] { 0, 4, 2 })
                            {
                                f.tabs.SelectedIndex = i; f.Refresh();
                                using (var bmp = new Bitmap(f.Width, f.Height))
                                {
                                    f.DrawToBitmap(bmp, new Rectangle(0, 0, f.Width, f.Height));
                                    bmp.Save(Path.Combine(MainForm.Root, string.Format("shot-{0}-{1}.png", dark ? "dark" : "light", i)), ImageFormat.Png);
                                }
                            }
                        }
                        f.chkDark.Checked = wasDark; f.tabs.SelectedIndex = 0; } },
                new Step { Name = "other versions",
                    Do = () => {
                        // What the window shows for an older, a batch and this version
                        var asset = new OrderedDict { { "name", "Timer.exe" }, { "size", 470000 }, { "digest", "sha256:00" } };
                        Func<string, object, IDictionary<string, object>> rel = (tag, a) => new OrderedDict { { "tag_name", "v" + tag }, { "name", "Timer " + tag },
                            { "published_at", "2026-12-08T00:00:00Z" }, { "body", "- Added something" }, { "assets", new List<object> { a } } };
                        string d81 = f.VersionDetails(rel("8.1", asset), "9.2", false);
                        string d23 = f.VersionDetails(rel("2.3", new OrderedDict { { "name", "Timer-2.3.zip" }, { "size", 6000 } }), "9.2", false);
                        string dNow = f.VersionDetails(rel(MainForm.Version, asset), MainForm.Version, false);
                        Assert(d81.Contains(f.T("verKind_psexe")) && d81.Contains(f.T("verUpdBack")) && d81.Contains(f.TF("verNotes", "8.1")), "details of 8.1", new LD { { "text", d81 } });
                        Assert(d23.Contains(f.T("verKind_batch")) && d23.Contains(f.T("verVia60")) && !MainForm.HasExe(rel("2.3", new OrderedDict { { "name", "Timer-2.3.zip" } })), "details of the batch version", new LD { { "text", d23 } });
                        Assert(dNow.Contains(f.T("verNowTag")) && dNow.Contains(f.T("verReinstall")), "details of the version in use", new LD { { "text", dNow } });
                        // Saved copies: this exe is listed when GitHub cannot be reached
                        f.SaveToCache(MainForm.ExePath, MainForm.Version, MainForm.FileSha256(MainForm.ExePath));
                        Assert(f.CachedReleases().Any(r => Json.Str(r, "tag_name") == "v" + MainForm.Version), "saved copy listed for offline use");
                        // Back from an older version: what it did not know comes back
                        f.SaveSettings(); f.SaveProfiles();
                        File.Copy(MainForm.SettingsFile, Path.Combine(MainForm.VersionsDir, "settings-before.json"), true);
                        File.Copy(MainForm.ProfileFile, Path.Combine(MainForm.VersionsDir, "profiles-before.json"), true);
                        File.WriteAllText(MainForm.SwitchFile, "{\"from\":\"" + MainForm.Version + "\",\"to\":\"8.1\",\"at\":\"2026-12-10T10:00:00\",\"startup\":false}");
                        var older = MainForm.ReadSettingsFile(MainForm.SettingsFile);
                        older.Remove("uiSize"); older.Remove("autoTheme"); older["mode"] = "CLOCK";   // what 8.1 would leave
                        File.WriteAllText(MainForm.SettingsFile, Json.Write(older));
                        f.ComeBackFromOlder();
                        var back = MainForm.ReadSettingsFile(MainForm.SettingsFile);
                        Assert(back != null && Json.Get(back, "uiSize") != null && Json.Get(back, "autoTheme") != null && Json.Str(back, "mode") == "CLOCK" && !File.Exists(MainForm.SwitchFile),
                            "settings the older version did not know come back", new LD { { "back", f.BackCount }, { "from", f.BackFrom } });
                        f.UseSettings(MainForm.ReadSettingsFile(MainForm.SettingsFile));
                        // Taskbar preview buttons and the Windows theme do not break anything
                        f.UpdateThumbButtons();
                        f.chkAutoTheme.Checked = true;
                        Assert(f.chkDark.Checked == MainForm.WindowsIsDark(), "theme follows Windows");
                        f.chkAutoTheme.Checked = false;
                        string lid = Native.ReadLid();
                        Log.Write("INFO", "TEST", "Lid setting of this PC", new LD { { "lid", lid }, { "has_lid", Native.HasLid() } }); } },
                new Step { Name = "window size and font",
                    Do = () => {
                        float pt = f.lblTime.Font.SizeInPoints;
                        f.cmbUiSize.SelectedIndex = Array.IndexOf(MainForm.UiScales, 1.25f);
                        f.cmbFont.SelectedIndex = Math.Max(0, f.cmbFont.Items.IndexOf("Arial"));
                        f.cmbFontSize.SelectedIndex = Array.IndexOf(MainForm.FontSizes, 10);
                        int want = (int)Math.Round(MainForm.BaseDpi * 1.25 * MainForm.BaseW);
                        Assert(Math.Abs(f.ClientSize.Width - want) <= 1, "window grows with the size", new LD { { "width", f.ClientSize.Width }, { "want", want } });
                        Assert(f.lblTime.Font.SizeInPoints > pt * 1.3, "text grows with the window and the text size", new LD { { "before", pt }, { "after", f.lblTime.Font.SizeInPoints }, { "font", f.lblTime.Font.Name } });
                        Assert(f.btnStart.Right <= f.ClientSize.Width && f.btnStart.Width > 0, "Start button still in the window");
                        foreach (int i in new[] { 0, 4 })
                        {
                            f.tabs.SelectedIndex = i; f.Refresh();
                            using (var bmp = new Bitmap(f.Width, f.Height))
                            {
                                f.DrawToBitmap(bmp, new Rectangle(0, 0, f.Width, f.Height));
                                bmp.Save(Path.Combine(MainForm.Root, string.Format("shot-big-{0}.png", i)), ImageFormat.Png);
                            }
                        }
                        f.cmbUiSize.SelectedIndex = Array.IndexOf(MainForm.UiScales, 1f);
                        f.cmbFont.SelectedIndex = 0;
                        f.cmbFontSize.SelectedIndex = Array.IndexOf(MainForm.FontSizes, 9);
                        f.tabs.SelectedIndex = 0;
                        Assert(Math.Abs(f.ClientSize.Width - (int)Math.Round(MainForm.BaseDpi * MainForm.BaseW)) <= 1 && Math.Abs(f.lblTime.Font.SizeInPoints - pt) < 0.1, "back to the normal size",
                            new LD { { "width", f.ClientSize.Width }, { "pt", f.lblTime.Font.SizeInPoints } }); } },
                new Step { Name = "clean-up after closing",
                    Do = () => {
                        string d = Path.Combine(MainForm.Root, "cleanup-test");
                        Directory.CreateDirectory(d);
                        File.WriteAllText(Path.Combine(d, "a.txt"), "x");
                        // Run-SelfTest.ps1 checks that this folder is gone after Timer has closed
                        MainForm.StartCleanupAfterExit(new[] { Path.Combine(d, "a.txt") }, d, false);
                        Assert(File.Exists(Path.Combine(d, "a.txt")), "nothing deleted while Timer runs"); } },
                new Step { Name = "clock change",
                    Do = () => {
                        f.SetMode("COUNTDOWN"); f.SetCountdownValue(30); f.cmbCommand.Text = ""; f.StartTimer();
                        DateTime e0 = f.EndTime;
                        f.ShiftTimes(TimeSpan.FromHours(8));
                        Assert(f.State == "running" && Math.Abs((f.EndTime - e0).TotalHours - 8) < 0.001, "clock change: the countdown keeps its time left");
                        f.StopTimer();
                        f.ShiftTimes(TimeSpan.FromHours(-8));
                        Assert(f.State == "idle", "clock change back: nothing breaks"); } },
                new Step { Name = "memory", Do = () => f.TrimMemory("self-test") },
            };
            index = -1;
            waiting = false;
            stepStart = DateTime.Now;
            timer = new Timer { Interval = 200 };
            timer.Tick += (s, e) => Next();
            timer.Start();
            // Never longer than 3 minutes
            dog = new Timer { Interval = 180000 };
            dog.Tick += (s, e) => { dog.Stop(); fails++; Log.Write("ERROR", "TEST", "Self-test took too long"); Stop(); };
            dog.Start();
        }

        static void Ping(int n)
        {
            Process.Start(new ProcessStartInfo("ping.exe", "-n " + n + " 127.0.0.1") { WindowStyle = ProcessWindowStyle.Hidden, CreateNoWindow = true, UseShellExecute = false });
        }

        static void Next()
        {
            timer.Stop();
            try
            {
                if (waiting)
                {
                    var st = steps[index];
                    if (st.Until != null && !st.Until())
                    {
                        if ((DateTime.Now - stepStart).TotalSeconds <= st.Timeout) { timer.Start(); return; }
                        Assert(false, st.Name + ": did not finish", new LD { { "state", f.State }, { "mode", f.RunMode } });
                        if (f.State != "idle") f.StopTimer();
                    }
                    else if (st.Check != null) st.Check();
                    waiting = false;
                }
                index++;
                if (index >= steps.Count) { Stop(); return; }
                var step = steps[index];
                Log.Write("INFO", "TEST", "Step: " + step.Name);
                stepStart = DateTime.Now;
                step.Do();
                waiting = true;
            }
            catch (Exception e)
            {
                fails++;
                Log.Write("ERROR", "TEST", "Step failed with an error", Log.Error(e).With("step", steps[Math.Max(0, index)].Name));
                waiting = false;
                if (f.State != "idle") { try { f.StopTimer(); } catch { } }
            }
            timer.Start();
        }

        static void Stop()
        {
            timer.Stop();
            dog.Stop();
            var mine = Log.Recent.Where(l => l.Contains(" #" + Log.SessionId + " ")).ToList();
            int problems = mine.Count(l => Regex.IsMatch(l, "^\\[[^\\]]+\\] ERROR "));
            if (fails == 0 && problems == 0) Log.Write("INFO", "TEST", "SELFTEST PASSED", new LD { { "steps", steps.Count } });
            else Log.Write("ERROR", "TEST", "SELFTEST FAILED", new LD { { "failed_checks", fails }, { "problem_lines", problems } });
            foreach (Form x in Application.OpenForms.Cast<Form>().ToList()) if (x != f && x != f.mini) { try { x.Close(); } catch { } }
            f.ExitReason = "self-test finished";
            f.Deleted = true;
            f.Close();
        }
    }
}
