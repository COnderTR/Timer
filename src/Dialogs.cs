// ============================================================
//  Timer by CanOnder - small windows: message with snooze,
//  long text, name input, CMD Helper, versions, setup
// ============================================================
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Windows.Forms;

namespace TimerApp
{
    partial class MainForm
    {
        public static readonly List<Form> OpenPopups = new List<Form>();

        public void ShowPopup(string text, string title = "Timer", bool snooze = false, string snoozeCmd = "")
        {
            // A small window on top of everything. It does not stop the timer.
            // In game mode during a full-screen app: no message box, the mini timer shows instead.
            if (TestGameMode("message box"))
            {
                // No box to close in the game: the alarm plays only once
                if (AlarmLooping) { StopAlarmLoop("game mode"); try { Alarm.Play(); } catch { } }
                Log.Write("INFO", "UI", "Message box replaced by the mini timer (game mode)", new LD { { "title", title }, { "text", text } });
                lblStatus.Text = text;
                if (!mini.Visible) ShowMini(true);
                return;
            }
            Log.Write("INFO", "UI", "Message box shown", new LD { { "title", title }, { "text", text } });
            var p = NewDialog(title, 380, 150, FormStartPosition.CenterScreen);
            p.TopMost = true;
            var l = new Label { Text = text, Font = MainForm.UF("Segoe UI", 11), TextAlign = ContentAlignment.MiddleCenter };
            l.SetBounds(S(10), S(10), S(360), S(88));
            var b = new RoundButton { Text = T("ok") };
            b.SetBounds(S(140), S(106), S(100), S(32));
            b.Click += (s, e) => p.Close();
            p.Controls.AddRange(new Control[] { l, b });
            // Snooze: the timer's command runs again after a few minutes (as one of More timers)
            int mins = (int)nudSnooze.Value;
            if (snooze && mins > 0)
            {
                b.SetBounds(S(60), S(106), S(110), S(32));
                var z = new RoundButton { Text = TF("snooze", mins), AutoEllipsis = true };
                z.SetBounds(S(180), S(106), S(140), S(32));
                z.Click += (s, e) => { AddSnoozeTimer(snoozeCmd, text); p.Close(); };
                p.Controls.Add(z);
            }
            p.AcceptButton = b;
            p.FormClosed += (s, e) => { OpenPopups.Remove(p); StopAlarmLoop("message closed"); p.Dispose(); };
            SetControlTheme(p);
            OpenPopups.Add(p);
            p.Show();
            p.Activate();
        }
    }

    static class Dialogs
    {
        static int S(double v) { return MainForm.S(v); }

        static T C<T>(int x, int y, int w, int h, string text = null) where T : Control, new() { return MainForm.C<T>(x, y, w, h, text); }

        public static bool TextDialog(MainForm m, string title, string head, string body, bool yesNo)
        {
            // A window with a heading and a long text that can be scrolled. yesNo: returns true for Yes.
            using (var f = MainForm.NewDialog(title, 470, 440, FormStartPosition.CenterScreen))
            {
                f.TopMost = true;
                var h = C<Label>(12, 10, 446, 50, head);
                var t = C<TextBox>(12, 64, 446, 320, body);
                t.Multiline = true; t.ReadOnly = true; t.ScrollBars = ScrollBars.Vertical;
                t.Font = MainForm.UF("Segoe UI", 9.5f);
                Button ok;
                if (yesNo)
                {
                    ok = C<RoundButton>(228, 394, 120, 34, m.T("updNow"));
                    var no = C<RoundButton>(353, 394, 105, 34, m.T("updLater"));
                    no.DialogResult = DialogResult.Cancel;
                    f.CancelButton = no;
                    f.Controls.Add(no);
                }
                else
                {
                    ok = C<RoundButton>(353, 394, 105, 34, m.T("ok"));
                    f.CancelButton = ok;
                }
                ok.DialogResult = DialogResult.OK;
                f.AcceptButton = ok;
                f.Controls.AddRange(new Control[] { h, t, ok });
                m.SetControlTheme(f);
                f.Shown += (s, e) => f.ActiveControl = ok;
                return f.ShowDialog() == DialogResult.OK;
            }
        }

        public static string InputBox(MainForm m, string prompt, string title, string def)
        {
            // Name for a profile
            using (var f = MainForm.NewDialog(title, 380, 130))
            {
                var l = C<Label>(12, 10, 356, 40, prompt);
                var t = C<TextBox>(12, 52, 356, 24, def);
                var ok = C<RoundButton>(168, 88, 100, 32, m.T("ok"));
                var no = C<RoundButton>(273, 88, 95, 32, m.T("cancel"));
                ok.DialogResult = DialogResult.OK; no.DialogResult = DialogResult.Cancel;
                f.Controls.AddRange(new Control[] { l, t, ok, no });
                f.AcceptButton = ok; f.CancelButton = no;
                m.SetControlTheme(f);
                f.Shown += (s, e) => { t.Focus(); t.SelectAll(); };
                return f.ShowDialog(m) == DialogResult.OK ? t.Text : null;
            }
        }

        public static void CmdHelper(MainForm m)
        {
            var f = MainForm.NewDialog(m.T("helperTitle"), 490, 440);
            f.Controls.Add(C<Label>(10, 10, 470, 20, m.T("helperQ")));
            string[,] rows = { { "link", "hLink" }, { "file", "hFile" }, { "kill", "hKill" }, { "loop", "hLoop" },
                { "sleep", "hSleep" }, { "power", "hPower" }, { "msg", "hMsg" }, { "speak", "hSpeak" }, { "lock", "hLock" } };
            var radios = new Dictionary<string, RadioButton>();
            int y = 38;
            for (int i = 0; i < rows.GetLength(0); i++)
            {
                var rb = C<RadioButton>(10, y, 170, 24, m.T(rows[i, 1]));
                rb.Tag = rows[i, 0];
                rb.AutoEllipsis = true;
                radios[rows[i, 0]] = rb;
                f.Controls.Add(rb);
                y += 36;
            }
            radios["link"].Checked = true;

            var txtLink = C<TextBox>(185, 38, 295, 24, "https://");
            var txtFile = C<TextBox>(185, 74, 200, 24, "");
            var btnBrowse = C<RoundButton>(390, 73, 90, 26, m.T("browse"));
            var cmbKill = C<ComboBox>(185, 110, 295, 24);
            cmbKill.DropDownStyle = ComboBoxStyle.DropDown;
            var names = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var p in Process.GetProcesses()) { try { if (!string.IsNullOrEmpty(p.MainWindowTitle)) names.Add(p.ProcessName); } catch { } }
            cmbKill.Items.AddRange(names.Cast<object>().ToArray());
            var cmbPower = C<ComboBox>(185, 218, 130, 24);
            cmbPower.DropDownStyle = ComboBoxStyle.DropDownList;
            cmbPower.Items.AddRange(new object[] { m.T("pShut"), m.T("pRestart"), m.T("pLogout") });
            cmbPower.SelectedIndex = 0;
            var lblExtra = C<Label>(320, 221, 80, 20, m.T("extraSec"));
            var nudExtra = MainForm.Num(400, 218, 0, 3600, 60);
            nudExtra.Width = S(80);
            var txtMsg = C<TextBox>(185, 254, 295, 24, m.T("defMsg"));
            var txtSpeak = C<TextBox>(185, 290, 295, 24, m.T("defSpeak"));
            f.Controls.AddRange(new Control[] { txtLink, txtFile, btnBrowse, cmbKill, cmbPower, lblExtra, nudExtra, txtMsg, txtSpeak });

            txtLink.Enter += (s, e) => radios["link"].Checked = true;
            txtFile.Enter += (s, e) => radios["file"].Checked = true;
            cmbKill.Enter += (s, e) => radios["kill"].Checked = true;
            cmbPower.Enter += (s, e) => radios["power"].Checked = true;
            nudExtra.Enter += (s, e) => radios["power"].Checked = true;
            txtMsg.Enter += (s, e) => radios["msg"].Checked = true;
            txtSpeak.Enter += (s, e) => radios["speak"].Checked = true;
            foreach (var tb in new[] { txtLink, txtFile, txtMsg, txtSpeak }) tb.MouseUp += (s, e) => { var t = (TextBox)s; if (t.SelectionLength == 0) t.SelectAll(); };
            btnBrowse.Click += (s, e) =>
            {
                radios["file"].Checked = true;
                using (var dlg = new OpenFileDialog()) if (dlg.ShowDialog(f) == DialogResult.OK) txtFile.Text = dlg.FileName;
            };

            var chkAppend = C<Toggle>(10, 362, 470, 24, m.T("hAppend"));
            string current = m.cmbCommand.Text.Trim();
            chkAppend.Enabled = current != "" && !current.Equals("LOOP", StringComparison.OrdinalIgnoreCase);
            chkAppend.Checked = chkAppend.Enabled;   // a command is already there: add to it with ;; (can be turned off)
            f.Controls.Add(chkAppend);
            var btnOk = C<RoundButton>(260, 397, 120, 32, m.T("useCmd"));
            var btnNo = C<RoundButton>(385, 397, 95, 32, m.T("cancel"));
            btnOk.DialogResult = DialogResult.OK; btnNo.DialogResult = DialogResult.Cancel;
            f.Controls.AddRange(new Control[] { btnOk, btnNo });
            f.AcceptButton = btnOk; f.CancelButton = btnNo;
            m.SetControlTheme(f);

            while (true)
            {
                if (f.ShowDialog(m) != DialogResult.OK) { f.Dispose(); return; }
                string key = (string)radios.Values.First(r => r.Checked).Tag;
                string cmd = null, err = null;
                switch (key)
                {
                    case "link":
                        {
                            string u = txtLink.Text.Trim().Replace("\"", "");
                            if (u == "" || u == "https://") err = m.T("errLink");
                            else
                            {
                                if (!System.Text.RegularExpressions.Regex.IsMatch(u, "^[a-zA-Z][a-zA-Z0-9+.-]*:")) u = "https://" + u;
                                cmd = "start \"\" \"" + u + "\"";
                            }
                            break;
                        }
                    case "file":
                        {
                            string p = txtFile.Text.Trim().Replace("\"", "");
                            if (p == "" || !(File.Exists(p) || Directory.Exists(p))) err = m.T("errFile");
                            else cmd = "start \"\" \"" + p + "\"";
                            break;
                        }
                    case "kill":
                        {
                            string n = cmbKill.Text.Trim().Replace("\"", "");
                            if (n.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) n = n.Substring(0, n.Length - 4);
                            if (n == "") err = m.T("errProc"); else cmd = "taskkill /F /IM \"" + n + ".exe\"";
                            break;
                        }
                    case "loop": cmd = "LOOP"; break;
                    case "sleep": cmd = "rundll32.exe powrprof.dll,SetSuspendState 0,1,0"; break;
                    case "power":
                        {
                            int sec = (int)nudExtra.Value;
                            switch (cmbPower.SelectedIndex)
                            {
                                case 0: cmd = "shutdown /s /t " + sec; break;
                                case 1: cmd = "shutdown /r /t " + sec; break;
                                // shutdown /l does not accept /t, so wait first
                                default: cmd = "timeout /t " + sec + " /nobreak & shutdown /l"; break;
                            }
                            break;
                        }
                    case "msg":
                        {
                            string t = txtMsg.Text.Trim();
                            if (t == "") t = m.T("defMsg");
                            cmd = "MSG: " + t;
                            break;
                        }
                    case "speak":
                        {
                            string t = txtSpeak.Text.Trim();
                            if (t == "") t = m.T("defSpeak");
                            cmd = "SPEAK: " + t;
                            break;
                        }
                    case "lock": cmd = "rundll32.exe user32.dll,LockWorkStation"; break;
                }
                if (err != null) { m.ShowInfo(err); continue; }
                bool append = chkAppend.Checked && chkAppend.Enabled && cmd != "LOOP";
                if (append) cmd = current + " ;; " + cmd;
                Log.Write("INFO", "TOOLS", "Command helper filled in a command", new LD { { "command", cmd }, { "appended", append } });
                m.cmbCommand.Text = cmd;
                f.Dispose();
                return;
            }
        }

        // The list of versions, with what each one is, what happens when it is installed and what is new in it
        public static int PickVersion(MainForm m, List<IDictionary<string, object>> rels, Func<int, string> details, string note)
        {
            using (var f = MainForm.NewDialog(m.T("versions"), 620, 440))
            {
                var l = C<Label>(12, 8, 596, 44, note ?? m.T("verText"));
                var list = C<ListBox>(12, 56, 170, 332);
                list.IntegralHeight = false;
                foreach (var r in rels)
                {
                    string tag = Json.Str(r, "tag_name").TrimStart('v', 'V');
                    string mark = tag == MainForm.Version ? "  <" : !MainForm.HasExe(r) ? "  " + m.T("verBatchTag") : MainForm.CanSelfUpdate(tag) ? "" : "  " + m.T("verNoUpd");
                    list.Items.Add("Timer " + tag + mark);
                }
                var info = C<TextBox>(190, 56, 418, 332);
                info.Multiline = true; info.ReadOnly = true; info.ScrollBars = ScrollBars.Vertical; info.WordWrap = true;
                var ok = C<RoundButton>(383, 398, 130, 32, m.T("verInstall"));
                var no = C<RoundButton>(518, 398, 90, 32, m.T("cancel"));
                ok.DialogResult = DialogResult.OK; no.DialogResult = DialogResult.Cancel;
                list.SelectedIndexChanged += (s, e) =>
                {
                    int i = list.SelectedIndex;
                    if (i < 0) return;
                    try { info.Text = details(i); } catch (Exception ex) { info.Text = ex.Message; }
                    info.SelectionStart = 0; info.ScrollToCaret();
                    string tag = Json.Str(rels[i], "tag_name").TrimStart('v', 'V');
                    ok.Text = tag == MainForm.Version ? m.T("verReinstallBtn") : m.TF("verInstallTag", tag);
                };
                list.DoubleClick += (s, e) => { if (list.SelectedIndex >= 0) { f.DialogResult = DialogResult.OK; f.Close(); } };
                // Start on the version after the one in use (the usual way back), else the newest
                int cur = rels.FindIndex(r => Json.Str(r, "tag_name").TrimStart('v', 'V') == MainForm.Version);
                list.SelectedIndex = cur >= 0 && cur + 1 < rels.Count ? cur + 1 : 0;
                f.Controls.AddRange(new Control[] { l, list, info, ok, no });
                f.AcceptButton = ok; f.CancelButton = no;
                m.SetControlTheme(f);
                int pick = f.ShowDialog(m) == DialogResult.OK ? list.SelectedIndex : -1;
                Log.Write("INFO", "UPDATE", "List of versions closed", new LD { { "chosen", pick < 0 ? "" : Json.Str(rels[pick], "tag_name") }, { "versions", rels.Count } });
                return pick;
            }
        }

        // ---------- TimerSetup.exe and "Uninstall" in Windows apps ----------
        public static void Setup(MainForm m)
        {
            // TimerSetup.exe: a small window that installs Timer for this user
            using (var f = MainForm.NewDialog(m.T("setupTitle"), 440, 190, FormStartPosition.CenterScreen))
            {
                var l = C<Label>(15, 15, 410, 70, m.TF("setupText", MainForm.Version, MainForm.InstallDir));
                var c = C<Toggle>(15, 95, 410, 24, m.T("setupDesktop"));
                c.Checked = true;
                var ok = C<RoundButton>(215, 140, 110, 34, m.T("setupInstall"));
                var no = C<RoundButton>(330, 140, 95, 34, m.T("cancel"));
                ok.DialogResult = DialogResult.OK; no.DialogResult = DialogResult.Cancel;
                f.Controls.AddRange(new Control[] { l, c, ok, no });
                f.AcceptButton = ok; f.CancelButton = no;
                m.SetControlTheme(f);
                Log.Write("INFO", "INSTALL", "Setup window opened");
                if (f.ShowDialog() != DialogResult.OK) { Log.Write("INFO", "INSTALL", "Setup cancelled by the user"); return; }
                try
                {
                    // From here on the log goes to the install folder, not next to TimerSetup.exe
                    Directory.CreateDirectory(MainForm.InstallDir);
                    Log.File = Path.Combine(MainForm.InstallDir, "timer.log");
                    Log.HistoryFile = Path.Combine(MainForm.InstallDir, "timer.history.log");
                    Log.NoLog = false;
                    string exe = MainForm.InstallTimer(c.Checked, m.T);
                    MainForm.StartExe(exe);
                    MessageBox.Show(m.T("setupDone"), m.T("setupTitle"));
                }
                catch (Exception e)
                {
                    Log.Write("ERROR", "INSTALL", "Setup failed", Log.Error(e));
                    MessageBox.Show(m.TF("setupFailed", e.Message), m.T("setupTitle"));
                }
            }
        }

        public static void Uninstall(MainForm m)
        {
            // Started by Windows "Apps" > Uninstall (Timer.exe /uninstall)
            Log.Write("INFO", "INSTALL", "Uninstall started", new LD { { "exe", MainForm.ExePath } });
            if (MainForm.OtherTimers(MainForm.ExePath).Count > 0) { Log.Write("WARN", "INSTALL", "Uninstall stopped: Timer is open"); m.ShowInfo(m.T("closeTimerFirst")); return; }
            if (!m.AskYesNo(m.T("uninstallQ"), MessageBoxIcon.Warning)) { Log.Write("INFO", "INSTALL", "Uninstall cancelled by the user"); return; }
            Log.Write("INFO", "INSTALL", "Uninstalled (shortcuts and Windows apps entry removed, folder removed after closing)");
            MainForm.RemoveInstallInfo();
            MainForm.SetStartup(false);
            string dir = Path.GetDirectoryName(MainForm.ExePath);
            if (string.Equals(dir.TrimEnd('\\'), MainForm.InstallDir.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase))
            {
                // Only our own folder is removed, after this program has closed
                MainForm.StartCleanupAfterExit(new List<string>(), dir, true);
                Log.NoLog = true;
            }
            MessageBox.Show(m.T("uninstalled"), "Timer");
        }
    }
}
