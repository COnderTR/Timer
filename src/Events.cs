// ============================================================
//  Timer by CanOnder - events of the window, the tick, the start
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
        public TimerArgs StartArgs = new TimerArgs();
        public List<string> RawArgs = new List<string>();
        bool autoInstall;

        void HookEvents()
        {
            cmbMode.SelectedIndexChanged += (s, e) =>
            {
                if (Loading) return;
                UpdateModePanels();
                if ((GetMode() == "PROCESS" || GetMode() == "PSTART") && cmbProc.Items.Count == 0) UpdateProcessList();
                RequestSave();
            };
            btnProcRefresh.Click += (s, e) => UpdateProcessList();
            cmbProfile.SelectionChangeCommitted += (s, e) =>
            {
                if (Loading || cmbProfile.SelectedIndex <= 0) return;
                var p = FindProfile((string)cmbProfile.SelectedItem);
                if (p != null) UseProfile(p);
            };
            btnSaveProfile.Click += (s, e) => SaveCurrentAsProfile();
            btnDelProfile.Click += (s, e) => RemoveSelectedProfile();
            btnHelper.Click += (s, e) => Dialogs.CmdHelper(this);
            btnStart.Click += (s, e) =>
            {
                // Enter or Space pressed just as a timer ended would start it again at once
                double ago = (DateTime.Now - EndedAt).TotalMilliseconds;
                if (ago >= 0 && ago < 1000) { Log.Write("DEBUG", "TIMER", "Start ignored: a timer ended less than a second ago"); return; }
                StartTimer();
            };
            btnAddMin.Click += (s, e) => AddTimerTime(60);
            btnPause.Click += (s, e) => SwitchPause();
            btnLap.Click += (s, e) => AddLap();
            btnCancel.Click += (s, e) => StopTimer();
            btnMini.Click += (s, e) => ShowMini();
            btnFull.Click += (s, e) => ShowFullScreen();

            cmbPeriod.SelectedIndexChanged += (s, e) => { if (!Loading) { UpdateStats(); RequestSave(); } };
            pnlChart.Paint += PaintChart;
            btnLogRefresh.Click += (s, e) => { ImportRecentLog(); UpdateLogView(); };
            cmbLogFilter.SelectedIndexChanged += (s, e) => { if (!Loading) UpdateLogView(); };
            btnLogClear.Click += (s, e) => ClearTimerLog();
            btnLogOpen.Click += (s, e) =>
            {
                Log.Write("DEBUG", "UI", "Log opened in Notepad");
                if (File.Exists(Log.File)) Process.Start("notepad.exe", "\"" + Log.File + "\"");
                else ShowInfo(T("logEmpty"));
            };

            btnAbort.Click += (s, e) => StopScheduledShutdown();
            btnRestore.Click += (s, e) => RestoreSettings();
            btnFolder.Click += (s, e) => { Log.Write("DEBUG", "UI", "Folder opened", new LD { { "folder", Root } }); Process.Start("explorer.exe", "\"" + Root + "\""); };
            btnDelete.Click += (s, e) => RemoveTimer();
            btnInstall.Click += (s, e) => InstallFromSettings();
            cmbAccent.SelectedIndexChanged += (s, e) =>
            {
                if (Loading || cmbAccent.SelectedIndex < 0) return;
                AccentIndex = cmbAccent.SelectedIndex;
                SetTheme();
                RequestSave();
            };
            cmbMiniSize.SelectedIndexChanged += (s, e) => { if (!Loading) { if (mini.Visible) SetMiniStyle(); RequestSave(); } };
            trkOpacity.ValueChanged += (s, e) =>
            {
                lblOpacityVal.Text = trkOpacity.Value + "%";
                if (!Loading) { if (mini.Visible) SetMiniStyle(); RequestSave(); }
            };
            chkClickThrough.CheckedChanged += (s, e) => { if (!Loading) { if (mini.Visible) SetMiniStyle(); RequestSave(); } };
            chkGame.CheckedChanged += (s, e) => RequestSave();
            chkAwake.CheckedChanged += (s, e) => { if (!Loading) { SetKeepAwake(State != "idle"); RequestSave(); } };
            chkWake.CheckedChanged += (s, e) => { if (!Loading) { UpdateWakeTimer(); RequestSave(); } };
            chkLid.CheckedChanged += (s, e) => { if (!Loading) { SetKeepAwake(State != "idle"); RequestSave(); } };
            EventHandler look = (s, e) =>
            {
                if (Loading || cmbUiSize.SelectedIndex < 0 || cmbFont.SelectedIndex < 0 || cmbFontSize.SelectedIndex < 0) return;
                if (s == cmbUiSize && WindowState != FormWindowState.Normal) WindowState = FormWindowState.Normal;
                ApplyLook(s == cmbUiSize ? UiScales[cmbUiSize.SelectedIndex] : NormalScale, cmbFont.SelectedIndex == 0 ? "" : (string)cmbFont.SelectedItem, FontSizes[cmbFontSize.SelectedIndex]);
                RequestSave();
            };
            cmbUiSize.SelectedIndexChanged += look; cmbFont.SelectedIndexChanged += look; cmbFontSize.SelectedIndexChanged += look;
            // Dragging the border or maximizing: everything grows or shrinks with the window, while it is dragged
            var resizeTimer = new Timer { Interval = 40 };
            resizeTimer.Tick += (s, e) => { resizeTimer.Stop(); FitToWindow(false); };
            Resize += (s, e) =>
            {
                if (Loading || !Visible || WindowState == FormWindowState.Minimized) return;
                resizeTimer.Stop(); resizeTimer.Start();
            };
            ResizeEnd += (s, e) => { resizeTimer.Stop(); FitToWindow(true); };
            trkVolume.ValueChanged += (s, e) =>
            {
                lblVolumeVal.Text = trkVolume.Value + "%";
                if (Loading) return;
                volTimer.Stop(); volTimer.Start();
                RequestSave();
            };
            btnUpdate.Click += (s, e) => CheckUpdate(true);
            btnExAdd.Click += (s, e) => AddExtra();
            btnExRemove.Click += (s, e) => RemoveExtra();
            btnCsv.Click += (s, e) => ExportStatsCsv();
            cmbChart.SelectedIndexChanged += (s, e) => { if (!Loading) { UpdateStats(); RequestSave(); } };
            btnReport.Click += (s, e) => NewProblemReport();
            chkStartup.CheckedChanged += (s, e) => { if (!Loading) SetStartup(chkStartup.Checked); };
            chkHotkeys.CheckedChanged += (s, e) => RequestSave();
            cmbMelody.SelectedIndexChanged += (s, e) =>
            {
                if (Loading) return;
                // Own file chosen but none yet: ask for one
                if (cmbMelody.SelectedIndex == 3 && !(SoundFile != "" && File.Exists(SoundFile))) { SelectSoundFile(); return; }
                Alarm = null; NewAlarmSound(); PlayAlarm(); RequestSave();
            };
            btnSoundFile.Click += (s, e) => SelectSoundFile();
            btnExport.Click += (s, e) => ExportTimerSettings();
            btnImport.Click += (s, e) => ImportTimerSettings();
            btnUndoUpdate.Click += (s, e) => UndoUpdate();
            btnVersions.Click += (s, e) => ShowVersions();

            // Every setting is saved right after it changes
            foreach (var c in new[] { chkSound, chkBeep, chkTray, chkPopup, chkUpdates, chkRepeat, chkAskCancel, chkCloseTray }) c.CheckedChanged += (s, e) => RequestSave();
            foreach (var n in new[] { nudH, nudM, nudS, nudWork, nudBreak, nudLong, nudRounds, nudIdleMin, nudNetKb, nudWarn, nudSnooze }) n.ValueChanged += (s, e) => RequestSave();
            dtClock.ValueChanged += (s, e) => RequestSave();
            cmbCommand.TextChanged += (s, e) => RequestSave();
            cmbProc.TextChanged += (s, e) => RequestSave();
            chkTop.CheckedChanged += (s, e) => { if (!Loading) { TopMost = chkTop.Checked; RequestSave(); } };
            nudGoal.ValueChanged += (s, e) => { if (!Loading) { RequestSave(); if (tabs.SelectedTab == tabStats) UpdateStats(); } };

            cmbLanguage.SelectedIndexChanged += (s, e) =>
            {
                if (Loading || cmbLanguage.SelectedIndex < 0) return;
                SetLanguage(Lang.Codes[cmbLanguage.SelectedIndex]);
                SaveSettings();
            };
            chkDark.CheckedChanged += (s, e) =>
            {
                if (Loading) return;
                Dark = chkDark.Checked;
                SetTheme();
                // Chosen by hand: no longer follows Windows
                if (!followingWindows && chkAutoTheme.Checked) { Loading = true; chkAutoTheme.Checked = false; Loading = false; }
                SaveSettings();
            };
            chkAutoTheme.CheckedChanged += (s, e) => { if (!Loading) { FollowWindowsTheme("setting"); RequestSave(); } };
            // Windows switched between light and dark: follow it (Settings > Appearance)
            Microsoft.Win32.SystemEvents.UserPreferenceChanged += (s, e) =>
            {
                if (e.Category == Microsoft.Win32.UserPreferenceCategory.General) try { BeginInvoke((Action)(() => FollowWindowsTheme("windows"))); } catch { }
            };

            btnStart.EnabledChanged += (s, e) => SetStartStyle();
            tabs.SelectedIndexChanged += (s, e) =>
            {
                Log.Write("DEBUG", "UI", "Tab opened", new LD { { "tab", tabs.SelectedIndex } });
                UpdateNav();
                if (tabs.SelectedTab == tabLog) UpdateLogView();
                if (tabs.SelectedTab == tabStats) UpdateStats();
                if (tabs.SelectedTab == tabAbout) UpdateAbout();
                if (tabs.SelectedTab == tabExtra) UpdateExtraList();
            };

            KeyDown += OnKeys;
            ticker.Tick += OnTick;

            // Mini window: drag to move, double-click to go back.
            foreach (Control mc in new Control[] { miniTime, miniInfo })
            {
                mc.MouseDown += (s, e) => { if (e.Button == MouseButtons.Left) drag = new Point(e.X, e.Y); };
                mc.MouseMove += (s, e) =>
                {
                    if (drag.HasValue && e.Button == MouseButtons.Left)
                    {
                        Point p = Control.MousePosition;
                        mini.Location = new Point(p.X - drag.Value.X, p.Y - drag.Value.Y);
                    }
                };
                mc.MouseUp += (s, e) =>
                {
                    if (drag.HasValue) Log.Write("DEBUG", "MINI", "Mini timer moved", new LD { { "pos", mini.Left + "," + mini.Top } });
                    drag = null;
                    MiniPos = mini.Location;
                    RequestSave();
                };
                mc.DoubleClick += (s, e) => ShowMainWindow();
            }
            miniOpen.Click += (s, e) => ShowMainWindow();
            miniPause.Click += (s, e) => SwitchPause();
            miniCancel.Click += (s, e) => StopTimer();
            miniAdd.Click += (s, e) => AddTimerTime(60);

            tray.DoubleClick += (s, e) => ShowMainWindow();
            menuShow.Click += (s, e) => ShowMainWindow();
            menuMini.Click += (s, e) => ShowMini();
            menuFull.Click += (s, e) => { ShowMainWindow(); ShowFullScreen(); };
            menuPause.Click += (s, e) => SwitchPause();
            menuCancel.Click += (s, e) => StopTimer();
            menuStart.Click += (s, e) => { if (State == "idle") StartTimer(); };
            chkPhone.CheckedChanged += (s, e) =>
            {
                if (Loading) return;
                // A topic nobody can guess is made the first time
                if (chkPhone.Checked && !ValidTopic(txtTopic.Text.Trim()))
                    txtTopic.Text = "timer-" + Guid.NewGuid().ToString("N").Substring(0, 12);
                RequestSave();
            };
            txtTopic.TextChanged += (s, e) => { if (!Loading) RequestSave(); };
            btnPhoneTest.Click += (s, e) =>
            {
                if (!ValidTopic(txtTopic.Text.Trim())) txtTopic.Text = "timer-" + Guid.NewGuid().ToString("N").Substring(0, 12);
                NotifyPhone(T("phoneTestMsg"), true);
                ShowBalloon(TF("phoneSent", txtTopic.Text.Trim()));
            };
            menuAdd.Click += (s, e) => AddTimerTime(60);
            menuSub.Click += (s, e) => AddTimerTime(-60);
            menuExit.Click += (s, e) => { ExitReason = "tray menu Exit"; Close(); };

            Move += (s, e) => { if (WindowState == FormWindowState.Normal && Visible) { WinPos = Location; RequestSave(); } };
            Resize += (s, e) =>
            {
                if (WindowState == FormWindowState.Minimized && chkTray.Checked)
                {
                    Log.Write("INFO", "UI", "Minimized to the tray");
                    Hide();
                    TrimMemory("minimized to the tray");
                    ShowBalloon(T("trayBalloon"));
                }
            };
            FormClosing += OnClosing;
            Shown += OnShown;
        }

        void FitToWindow(bool end)
        {
            if (WindowState == FormWindowState.Minimized) return;
            float k = FitScale();
            bool normal = WindowState == FormWindowState.Normal;
            ApplyLook(k, FontName, FontPt, normal && end);
            if (normal && end)
            {
                // The list in Settings shows the nearest size; the exact one is kept
                int best = 0;
                for (int i = 1; i < UiScales.Length; i++) if (Math.Abs(UiScales[i] - UiScale) < Math.Abs(UiScales[best] - UiScale)) best = i;
                Loading = true; cmbUiSize.SelectedIndex = best; Loading = false;
                Log.Write("INFO", "UI", "Window size changed", new LD { { "size_pct", (int)Math.Round(UiScale * 100) }, { "width", ClientSize.Width } });
                RequestSave();
            }
        }

        void OnKeys(object sender, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.F11) { ShowFullScreen(); e.Handled = true; return; }
            if (cmbCommand.Focused || cmbProc.Focused || tabs.SelectedTab != tabTimer) return;
            if (State == "idle") return;
            var k = e.KeyCode;
            if (k == Keys.P || k == Keys.L || k == Keys.Escape || k == Keys.Add || k == Keys.Subtract || k == Keys.Oemplus || k == Keys.OemMinus)
                Log.Write("DEBUG", "UI", "Key pressed", new LD { { "key", k.ToString() } });
            if (k == Keys.P) { SwitchPause(); e.Handled = true; e.SuppressKeyPress = true; }
            else if (k == Keys.Add || k == Keys.Oemplus) { AddTimerTime(60); e.Handled = true; e.SuppressKeyPress = true; }
            else if (k == Keys.Subtract || k == Keys.OemMinus) { AddTimerTime(-60); e.Handled = true; e.SuppressKeyPress = true; }
            else if (k == Keys.L) { AddLap(); e.Handled = true; e.SuppressKeyPress = true; }
            else if (k == Keys.Escape) { StopTimer(); e.Handled = true; }
        }

        void OnTick(object sender, EventArgs e)
        {
            DateTime now = DateTime.Now;
            double wall = (now - TickLast).TotalMilliseconds;
            double mono = tickWatch.Elapsed.TotalMilliseconds;
            tickWatch.Restart();
            // Real time that passed, sleep included (Windows tick count; the wall clock can be changed by hand)
            int tickNow = Environment.TickCount;
            double real = unchecked(tickNow - TickMs);
            TickMs = tickNow;
            TickLast = now;
            double jump = wall - real;
            if (Math.Abs(jump) > 2000)
            {
                // The Windows clock was changed: timers keep their real time left (At a time follows the new clock)
                ShiftTimes(TimeSpan.FromMilliseconds(jump));
                Log.Write(State == "idle" && Extras.Count == 0 ? "DEBUG" : "WARN", "APP", "Windows clock changed, timers keep their time left",
                    new LD { { "jump_s", Math.Round(jump / 1000, 1) }, { "state", State }, { "mode", RunMode }, { "ends", State == "idle" ? null : (object)EndTime } });
                // Tell the user once, when something is running
                if (State != "idle" || Extras.Count > 0) ShowBalloon(T(State != "idle" && RunMode == "CLOCK" ? "clockChangedClock" : "clockChanged"));
            }
            // A long gap: the PC slept or the window was busy
            else if (wall > 3000 || mono > 3000)
            {
                // Nothing running: only a detail (the window was busy or Windows slowed it down in the background)
                string lvl = State == "idle" && Extras.Count == 0 ? "DEBUG" : "WARN";
                Log.Write(lvl, "APP", "Long pause between ticks (sleep or freeze)", new LD {
                    { "wall_ms", (int)Math.Min(wall, int.MaxValue) }, { "real_ms", (int)real }, { "monotonic_ms", (int)mono }, { "state", State }, { "mode", RunMode } });
            }
            UpdateDisplay();
            TickCount++;
            CheckHotkeys();
            if (TickCount % 5 == 0) UpdateExtraTimes();
            if (Log.Dirty && Visible && tabs.SelectedTab == tabLog && (now - LogViewAt).TotalMilliseconds >= 700) UpdateLogView();
        }

        void WriteExitLog(string closeReason)
        {
            Log.Write("INFO", "APP", "Timer closed", new LD {
                { "reason", ExitReason != "" ? ExitReason : "window closed" }, { "close_reason", closeReason },
                { "ran_s", SessionRan }, { "timers_started", RunId }, { "log_lines", Log.Writes },
                { "memory_mb", Math.Round(Process.GetCurrentProcess().WorkingSet64 / 1048576.0, 1) } });
        }

        void OnClosing(object sender, FormClosingEventArgs e)
        {
            if (Deleted) { if (LidRestore != "") SetLid(false); WriteExitLog(e.CloseReason.ToString()); tray.Visible = false; tray.Dispose(); return; }
            // Settings > Close button keeps Timer in the tray (Exit in the tray menu still closes it)
            if (chkCloseTray.Checked && ExitReason == "" && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Log.Write("INFO", "UI", "Window closed to the tray");
                Hide();
                TrimMemory("closed to the tray");
                ShowBalloon(T("trayBalloon"));
                return;
            }
            if (State != "idle" && RunMode != "STOPWATCH")
            {
                if (!AskYesNo(T("runningClose"), MessageBoxIcon.Warning)) { Log.Write("DEBUG", "APP", "Close asked while a timer runs, user said no"); e.Cancel = true; return; }
                TimerLog("CANCEL (window closed)", new LD { { "mode", RunMode }, { "reason", "window closed" }, { "close_reason", e.CloseReason.ToString() } });
            }
            else if (State != "idle")
                TimerLog("SWATCH " + (int)StopwatchElapsed().TotalSeconds, new LD { { "elapsed_s", StopwatchElapsed() }, { "reason", "window closed" } });
            WriteExitLog(e.CloseReason.ToString());
            State = "idle";
            SetKeepAwake(false);
            UpdateWakeTimer();
            SaveSettings();
            ticker.Stop();
            tray.Visible = false;
            tray.Dispose();
            mini.Close();
        }

        // ============================================================
        //  Start: everything before the window shows
        // ============================================================
        public void Prepare()
        {
            ComeBackFromOlder();   // before settings and profiles are read
            ImportRecentLog();
            ImportProfiles();
            Saved = ReadSettingsFile(SettingsFile);
            var saved = Saved;

            // Language: saved one, else the Windows language, else English.
            // Theme: saved one, else the Windows app theme (one log line for both)
            string langCode = ChooseLanguage(saved);

            Loading = true;
            cmbLanguage.SelectedIndex = Array.IndexOf(Lang.Codes, langCode);
            chkDark.Checked = Dark;
            Loading = false;

            SetPalette();
            SetLanguage(langCode);
            Loading = true;
            cmbAccent.SelectedIndex = AccentIndex;
            Loading = false;
            // Keep the version shown in Windows apps up to date after an automatic update
            if (IsInstalled()) { try { SetUninstallInfo(ExePath); } catch { } }
            if (saved != null)
            {
                UseSettings(saved);
                // Window position, if it is still on a screen
                var w = Json.Obj(saved, "window");
                if (w != null)
                {
                    var pt = new Point(Json.Int(w, "x"), Json.Int(w, "y"));
                    if (Screen.AllScreens.Any(sc => sc.WorkingArea.Contains(pt)))
                    {
                        StartPosition = FormStartPosition.Manual;
                        Location = pt;
                        WinPos = pt;
                    }
                }
            }
            Loading = true;
            chkStartup.Checked = IsStartup();
            Loading = false;
            // "Start with Windows" of the PowerShell version (Timer.bat) starts this exe from now on
            if (IsStartup() && !TestMode)
            {
                string run = "";
                try { using (var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(RunKey)) run = Convert.ToString(k.GetValue("CanOnderTimer")); } catch { }
                if (run.IndexOf("powershell", StringComparison.OrdinalIgnoreCase) >= 0) SetStartup(true);
            }
            // Updated from an older version that was not installed (it already has settings):
            // install it once, with shortcuts, and continue in the installed copy.
            autoInstall = saved != null && !IsInstalled() && !File.Exists(Path.Combine(InstallDir, "Timer.exe")) && !TestMode;
            Log.Write("INFO", "INSTALL", "Install state", new LD {
                { "installed", IsInstalled() }, { "install_dir", InstallDir }, { "auto_install", autoInstall },
                { "installed_exe_exists", File.Exists(Path.Combine(InstallDir, "Timer.exe")) } });

            UpdateModePanels();
            SetTheme();
            lblTime.ForeColor = Pal.Accent;
            TickLast = DateTime.Now;
            TickMs = Environment.TickCount;
            LogViewAt = DateTime.Now;
            Boot["settings_ms"] = BootWatch.ElapsedMilliseconds;
        }

        bool followingWindows;
        public static bool WindowsIsDark()
        {
            object light = null;
            try { light = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", null); } catch { }
            return light != null && Convert.ToInt32(light) == 0;
        }
        public void FollowWindowsTheme(string why)
        {
            if (!chkAutoTheme.Checked) return;
            bool dark = WindowsIsDark();
            if (dark == chkDark.Checked) return;
            Log.Write("INFO", "SETTINGS", "Theme follows Windows", new LD { { "dark", dark }, { "why", why } });
            followingWindows = true;
            try { chkDark.Checked = dark; } finally { followingWindows = false; }
        }

        public string ChooseLanguage(IDictionary<string, object> saved)
        {
            string langCode = "en";
            string sys = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
            if (Lang.Texts.ContainsKey(sys)) langCode = sys;
            string sl = Json.Str(saved, "lang");
            if (sl != "" && Lang.Texts.ContainsKey(sl)) langCode = sl;
            object light = null;
            try { light = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", null); } catch { }
            Dark = light != null && Convert.ToInt32(light) == 0;
            if (saved != null && Json.Get(saved, "dark") != null) Dark = Json.Bool(saved, "dark");
            if (saved != null && Json.Get(saved, "accent") != null) AccentIndex = Math.Max(0, Math.Min(5, Json.Int(saved, "accent")));
            Log.Write("INFO", "SETTINGS", "Language and theme chosen", new LD {
                { "lang", langCode }, { "windows_lang", sys }, { "saved_lang", sl }, { "dark", Dark }, { "windows_light_theme", light }, { "accent", AccentIndex } });
            LangCode = langCode;
            return langCode;
        }

        void OnShown(object sender, EventArgs e)
        {
            Boot["shown_ms"] = BootWatch.ElapsedMilliseconds;
            FollowWindowsTheme("start");
            Log.Write("INFO", "UI", "Window shown", new LD {
                { "startup_ms", (int)(DateTime.Now - Process.GetCurrentProcess().StartTime).TotalMilliseconds },
                { "pos", Left + "," + Top }, { "size", Width + "x" + Height }, { "profiles", Profiles.Count } });
            var bd = new LD();
            foreach (var kv in Boot) bd.Add(kv.Key, kv.Value);
            Log.Write("INFO", "APP", "Start times", bd);
            // What the last update script did, step by step
            string ulog = Path.Combine(Root, "timer.update.log");
            if (File.Exists(ulog))
            {
                try
                {
                    foreach (string l in File.ReadAllLines(ulog, Oem))
                        if (l.Trim() != "") Log.Write("INFO", "UPDATE", "Update script: " + l.Trim());
                    File.Delete(ulog);
                }
                catch { }
            }
            // An update to this version: it opened, so the update script does not go back
            string pending = Path.Combine(Root, "timer.update-pending");
            if (File.Exists(pending))
            {
                string want = "";
                try { want = File.ReadAllText(pending).Trim(); File.Delete(pending); } catch { }
                if (want == "" || want == Version) Log.Write("INFO", "UPDATE", "New version opened fine");
                else Log.Write("WARN", "UPDATE", "Update did not happen: this is still the old version", new LD { { "wanted", want }, { "now", Version } });
            }
            // The update script could not put the new Timer.exe in place (it stayed in use)
            string notDone = Path.Combine(Root, "timer.update-notdone");
            if (File.Exists(notDone))
            {
                string want = "";
                try { want = File.ReadAllText(notDone).Trim(); File.Delete(notDone); } catch { }
                try { File.Delete(ExePath + ".new"); } catch { }
                Log.Write("WARN", "UPDATE", "Update not done: Timer.exe stayed in use", new LD { { "wanted", want }, { "now", Version } });
                if (want != Version) ShowInfo(TF("updNotDone", want));
            }
            // The update to a newer version did not open, and the update script came back here
            string failed = Path.Combine(Root, "timer.update-failed");
            if (File.Exists(failed))
            {
                string bad = "";
                try { bad = File.ReadAllText(failed).Trim(); File.Delete(failed); } catch { }
                SkipVersion = bad;
                SaveSettings();
                Log.Write("WARN", "UPDATE", "The new version did not open, went back", new LD { { "failed", bad }, { "now", Version } });
                ShowInfo(TF("updWentBack", bad, Version));
            }
            if (autoInstall)
            {
                try
                {
                    Log.Write("INFO", "INSTALL", "Automatic install (updated from a copy that was not installed)");
                    SaveSettings();
                    string exe = InstallTimer(true, T);
                    MessageBox.Show(T("setupDone"), T("setupTitle"));
                    StartExe(exe);
                    ExitReason = "automatic install, continuing in the installed copy";
                    Deleted = true;   // close this copy; the installed one is open now
                    Close();
                    return;
                }
                catch (Exception ex)
                {
                    Log.Write("ERROR", "INSTALL", "Automatic install failed", Log.Error(ex));
                    ShowInfo(TF("setupFailed", ex.Message));
                }
            }
            // Back from an older version: say what came back
            if (BackCount > 0) ShowBalloon(TF("settingsBack", BackFrom));
            // Files of the batch version (2.x): they come over only through Timer 6.0
            if (!TestMode && !OldDataAsked && OfferRouteVia60()) return;
            // Updated from an older version: show everything that is new since then (once)
            if (Saved != null && !TestMode)
            {
                string prev = Core.GetPreviousVersion(Json.Str(Saved, "lastVersion"), Log.Recent, Saved.Keys, Version);
                System.Version pv;
                if (prev != "" && System.Version.TryParse(prev, out pv) && pv < System.Version.Parse(Version))
                {
                    string txt = Core.GetWhatsNewSince(WhatsNew.Text, prev, Version);
                    Log.Write("INFO", "APP", "What is new since the old version shown", new LD { { "from", prev }, { "to", Version },
                        { "known_from", Json.Str(Saved, "lastVersion") != "" ? "settings" : "log or settings keys" } });
                    if (txt != "") Dialogs.TextDialog(this, T("newTitle"), TF("newHead", prev, Version), txt, false);
                }
            }
            // This copy is not the installed one: offer the installed Timer (asked once)
            string inst = Path.Combine(InstallDir, "Timer.exe");
            if (!TestMode && AskInstalled && !IsInstalled() && File.Exists(inst) && !string.Equals(inst, ExePath, StringComparison.OrdinalIgnoreCase))
            {
                bool yes = AskYesNo(TF("installedQ", inst));
                Log.Write("INFO", "INSTALL", "Installed Timer offered", new LD { { "installed", inst }, { "open_it", yes } });
                if (yes)
                {
                    StartExe(inst);
                    ExitReason = "opened the installed Timer instead";
                    Deleted = true;
                    Close();
                    return;
                }
                AskInstalled = false;
            }
            SaveSettings();
            if (!TestMode && RawArgs.Count > 0)
            {
                Log.Write("INFO", "APP", "Command line", new LD { { "args", RawArgs } });
                UseTimerArgs(StartArgs);
            }
            var aw = Stopwatch.StartNew();
            NewAlarmSound();
            Log.Write("DEBUG", "APP", "Alarm ready", new LD { { "ms", aw.ElapsedMilliseconds } });
            if (TestMode) SelfTest.Start(this);
            else updTimer.Start();
            trimTimer.Start();
        }
    }
}
