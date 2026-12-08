// ============================================================
//  Timer by CanOnder - the main window: controls, theme, language
// ============================================================
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Media;
using System.Windows.Forms;

namespace TimerApp
{
    class Palette
    {
        public Color Back, Fore, Field, Button, Border, Hover, Press, Nav, Accent, Muted, Danger, Pause, Warn, OnAccent;
    }

    class Extra
    {
        public string Name;
        public DateTime End;
        public string Cmd;
        public int Total;
    }

    // A panel that draws without flicker (the chart)
    class BufferedPanel : Panel
    {
        public BufferedPanel() { DoubleBuffered = true; ResizeRedraw = true; }
    }

    partial class MainForm : Form
    {
        // ---------- paths ----------
        public static string Root, ExePath, SettingsFile, SettingsBak, ProfileFile;
        public const string Repo = "COnderTR/Timer";
        public static readonly string InstallDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Timer");
        public const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\CanOnderTimer";
        public const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public static string Version = "9.0";
        public static string VersionDate = "08/12/2026";
        public static readonly string[] ModeKeys = { "COUNTDOWN", "CLOCK", "POMODORO", "STOPWATCH", "PROCESS", "PSTART", "IDLE", "NETIDLE" };
        static readonly int[][] Accents = {
            new[] { 0, 128, 128, 77, 208, 225 }, new[] { 25, 103, 210, 110, 175, 255 }, new[] { 34, 139, 34, 110, 220, 120 },
            new[] { 215, 100, 0, 255, 170, 70 }, new[] { 200, 30, 120, 255, 120, 190 }, new[] { 110, 60, 180, 185, 145, 255 } };
        static readonly string[] AccentKeys = { "acTeal", "acBlue", "acGreen", "acOrange", "acPink", "acPurple" };

        public static float DpiScale = 1f;
        public static Icon AppIcon;
        public static bool TestMode;          // self-test on GitHub: no questions, no message boxes
        public static Stopwatch BootWatch = Stopwatch.StartNew();
        public static readonly Dictionary<string, long> Boot = new Dictionary<string, long>();

        // ---------- language and theme ----------
        public string LangCode = "en";
        public bool Dark;
        public int AccentIndex;
        public Palette Pal;
        public Color AccentMini;
        public bool Loading;

        // ---------- controls ----------
        public TabControl tabs;
        public TabPage tabTimer, tabExtra, tabStats, tabLog, tabTools, tabAbout;
        public TableLayoutPanel nav;
        public Panel pnlPages;
        public List<RadioButton> NavButtons = new List<RadioButton>();
        Font NavFont, NavFontOn, GroupFont;
        public ToolTip tips;

        public Label lblTime, lblStatus, lblMode, lblH, lblM, lblS, lblClockHint, lblWork, lblBreak, lblLong, lblRounds, lblLapHint,
            lblProc, lblProcHint, lblIdleMin, lblNetKb, lblIdleHint, lblCommand, lblKeys;
        public Button btnMini, btnAddMin, btnHelper, btnSaveProfile, btnDelProfile, btnStart, btnPause, btnLap, btnCancel, btnProcRefresh;
        public GroupBox grpMode, grpProfile;
        public ComboBox cmbMode, cmbProc, cmbCommand, cmbProfile;
        public Panel pnlCountdown, pnlClock, pnlPomo, pnlStopwatch, pnlProcess, pnlIdle;
        public NumericUpDown nudH, nudM, nudS, nudWork, nudBreak, nudLong, nudRounds, nudIdleMin, nudNetKb;
        public List<Button> QuickButtons = new List<Button>();
        public List<CheckBox> DayBoxes = new List<CheckBox>();
        public DateTimePicker dtClock;
        public ListBox lstLaps;
        public CheckBox chkSound, chkBeep, chkTray, chkPopup;

        public Label lblExName, lblExTime, lblExUnits, lblExCmd, lblExHint;
        public TextBox txtExName;
        public NumericUpDown nudExH, nudExM, nudExS;
        public ComboBox cmbExCmd;
        public Button btnExAdd, btnExRemove;
        public ListView lvExtra;

        public Label lblPeriod, lblStreak, lblStatsNote, lblSProfiles;
        public ComboBox cmbPeriod, cmbChart;
        public Label[] StatLabels = new Label[6], StatValues = new Label[6];
        public BufferedPanel pnlChart;
        public ListView lvProfiles;
        public Button btnCsv;

        public Label lblLogInfo;
        public ComboBox cmbLogFilter;
        public TextBox txtLog;
        public Button btnLogRefresh, btnLogClear, btnLogOpen, btnReport;

        public Button btnAbort, btnRestore, btnFolder, btnDelete, btnInstall;
        public List<Label> ToolHelp = new List<Label>();
        public GroupBox grpSettings, grpMini, grpMore, grpAlerts;
        public Label lblLanguage, lblAccent, lblVolume, lblVolumeVal, lblMiniSize, lblOpacity, lblOpacityVal, lblMelody, lblWarn, lblSnooze, lblGoal;
        public ComboBox cmbLanguage, cmbAccent, cmbMiniSize, cmbMelody;
        public CheckBox chkDark, chkGame, chkAwake, chkWake, chkUpdates, chkClickThrough, chkStartup, chkHotkeys, chkTop, chkRepeat, chkAskCancel, chkCloseTray;
        public TrackBar trkVolume, trkOpacity;
        public Button btnUpdate, btnSoundFile, btnExport, btnImport, btnUndoUpdate, btnVersions;
        public NumericUpDown nudWarn, nudSnooze, nudGoal;

        public TextBox txtAbout;

        public Form mini;
        public Label miniTime, miniInfo;
        public Panel miniBar, miniFill;
        public ContextMenuStrip miniMenu, trayMenu;
        public ToolStripItem miniOpen, miniPause, miniAdd, miniCancel;
        public NotifyIcon tray;
        public ToolStripItem menuShow, menuMini, menuPause, menuAdd, menuSub, menuCancel, menuExit;

        public Timer ticker, endTimer, alarmStop, saveTimer, volTimer, trimTimer, updTimer;

        // ============================================================
        //  Helpers
        // ============================================================
        public static int S(double v) { return (int)Math.Round(v * DpiScale); }

        public static T C<T>(int x, int y, int w, int h, string text = null) where T : Control, new()
        {
            var c = new T();
            c.SetBounds(S(x), S(y), S(w), S(h));
            if (text != null) c.Text = text;
            return c;
        }

        public static NumericUpDown Num(int x, int y, int min, int max, int value)
        {
            var n = C<NumericUpDown>(x, y, 55, 24);
            n.Minimum = min; n.Maximum = max; n.Value = value;
            return n;
        }

        public string T(string key)
        {
            Dictionary<string, string> d;
            string v;
            if (Lang.Texts.TryGetValue(LangCode, out d) && d.TryGetValue(key, out v)) return v;
            return Lang.Texts["en"].TryGetValue(key, out v) ? v : key;
        }

        public string TF(string key, params object[] args)
        {
            try { return string.Format(T(key), args); } catch { return T(key); }
        }

        public bool AskYesNo(string text, MessageBoxIcon icon = MessageBoxIcon.Question)
        {
            if (TestMode) { Log.Write("INFO", "TEST", "Question answered yes", new LD { { "text", text } }); return true; }
            return MessageBox.Show(text, "Timer", MessageBoxButtons.YesNo, icon) == DialogResult.Yes;
        }

        public void ShowInfo(string text)
        {
            if (TestMode) { Log.Write("INFO", "TEST", "Info box skipped", new LD { { "text", text } }); return; }
            MessageBox.Show(text, "Timer");
        }

        public static Form NewDialog(string title, int w, int h, FormStartPosition start = FormStartPosition.CenterParent)
        {
            // A small fixed-size window (messages, questions, CMD Helper, setup)
            var f = new Form();
            f.Text = title;
            f.FormBorderStyle = FormBorderStyle.FixedDialog;
            f.MinimizeBox = false; f.MaximizeBox = false;
            f.StartPosition = start;
            f.AutoScaleMode = AutoScaleMode.None;
            f.ClientSize = new Size(S(w), S(h));
            f.Icon = AppIcon;
            f.Font = new Font("Segoe UI", 9);
            return f;
        }

        // ============================================================
        //  Window
        // ============================================================
        public MainForm()
        {
            Text = "Timer " + Version + " by CanOnder";
            AutoScaleMode = AutoScaleMode.None;   // sizes are scaled by S
            ClientSize = new Size(S(490), S(654));
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            Icon = AppIcon;
            Font = new Font("Segoe UI", 9);
            KeyPreview = true;
            tips = new ToolTip { AutoPopDelay = 15000 };
            GroupFont = new Font("Segoe UI Semibold", 9);

            BuildPages();
            BuildTimerTab();
            BuildExtraTab();
            BuildStatsTab();
            BuildLogTab();
            BuildToolsTab();
            txtAbout = C<TextBox>(10, 10, 455, 540, "");
            txtAbout.Multiline = true; txtAbout.ReadOnly = true; txtAbout.ScrollBars = ScrollBars.Vertical;
            tabAbout.Controls.Add(txtAbout);
            BuildMini();
            BuildTray();
            BuildTimers();
            HookEvents();
            Boot["window_ms"] = BootWatch.ElapsedMilliseconds;
        }

        void BuildPages()
        {
            tabs = new TabControl();
            tabTimer = new TabPage(); tabExtra = new TabPage(); tabStats = new TabPage();
            tabLog = new TabPage(); tabTools = new TabPage(); tabAbout = new TabPage();
            tabs.TabPages.AddRange(new[] { tabTimer, tabExtra, tabStats, tabLog, tabTools, tabAbout });
            foreach (TabPage tp in tabs.TabPages) tp.AutoScroll = true;
            // The old tab headers are hidden; a flat bar of page buttons is above the pages instead
            tabs.Appearance = TabAppearance.FlatButtons;
            tabs.ItemSize = new Size(0, 1);
            tabs.SizeMode = TabSizeMode.Fixed;
            nav = new TableLayoutPanel { Dock = DockStyle.Top, Height = S(38), RowCount = 1, ColumnCount = tabs.TabPages.Count };
            nav.Padding = new Padding(S(4), S(4), S(4), S(2));
            NavFont = new Font("Segoe UI", 8.75f);
            NavFontOn = new Font("Segoe UI Semibold", 8.75f);
            for (int i = 0; i < tabs.TabPages.Count; i++)
            {
                nav.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f / tabs.TabPages.Count));
                var b = new RadioButton
                {
                    Appearance = Appearance.Button, FlatStyle = FlatStyle.Flat, TextAlign = ContentAlignment.MiddleCenter,
                    AutoEllipsis = true, Dock = DockStyle.Fill, Margin = new Padding(S(1), 0, S(1), 0), TabStop = false, Tag = i, Font = NavFont
                };
                b.FlatAppearance.BorderSize = 0;
                b.Click += (s, e) => tabs.SelectedIndex = (int)((Control)s).Tag;
                nav.Controls.Add(b, i, 0);
                NavButtons.Add(b);
            }
            // The tab control sits a little outside this panel, so its old borders are not seen
            pnlPages = new Panel { Dock = DockStyle.Fill };
            pnlPages.Controls.Add(tabs);
            pnlPages.Resize += (s, e) => SetPagesBounds();
            Controls.Add(pnlPages);
            Controls.Add(nav);
            pnlPages.BringToFront();
        }

        void BuildTimerTab()
        {
            lblTime = C<Label>(10, 4, 455, 66, "00:00");
            lblTime.Font = new Font("Segoe UI Semibold", 36);
            lblTime.TextAlign = ContentAlignment.MiddleCenter;
            btnMini = C<Button>(405, 6, 60, 24, "Mini");
            btnAddMin = C<Button>(10, 6, 60, 24, "+1");
            btnAddMin.Visible = false;
            lblStatus = C<Label>(10, 72, 455, 20, "");
            lblStatus.TextAlign = ContentAlignment.MiddleCenter;
            lblStatus.AutoEllipsis = true;

            grpMode = C<GroupBox>(10, 94, 455, 154, "");
            lblMode = C<Label>(12, 20, 70, 22, "");
            lblMode.TextAlign = ContentAlignment.MiddleLeft;
            cmbMode = C<ComboBox>(85, 19, 250, 24);
            cmbMode.DropDownStyle = ComboBoxStyle.DropDownList;

            pnlCountdown = C<Panel>(8, 52, 440, 96);
            nudH = Num(5, 8, 0, 240, 0); nudM = Num(125, 8, 0, 59, 5); nudS = Num(245, 8, 0, 59, 0);
            lblH = C<Label>(62, 11, 60, 20, ""); lblM = C<Label>(182, 11, 60, 20, ""); lblS = C<Label>(302, 11, 70, 20, "");
            pnlCountdown.Controls.AddRange(new Control[] { nudH, lblH, nudM, lblM, nudS, lblS });
            // Quick buttons: set the time with one click
            int qx = 5;
            foreach (int qm in new[] { 5, 10, 25, 60 })
            {
                var qb = C<Button>(qx, 44, 70, 26, "");
                qb.Tag = qm;
                qb.Click += (s, e) => { int m = (int)((Control)s).Tag; SetCountdownValue(m * 60); Log.Write("DEBUG", "UI", "Quick time", new LD { { "minutes", m } }); };
                pnlCountdown.Controls.Add(qb);
                QuickButtons.Add(qb);
                qx += 76;
            }

            pnlClock = C<Panel>(8, 52, 440, 96);
            dtClock = C<DateTimePicker>(5, 8, 90, 24);
            dtClock.Format = DateTimePickerFormat.Custom; dtClock.CustomFormat = "HH:mm"; dtClock.ShowUpDown = true;
            dtClock.Value = DateTime.Now.AddHours(1);
            lblClockHint = C<Label>(105, 11, 330, 40, "");
            pnlClock.Controls.AddRange(new Control[] { dtClock, lblClockHint });
            // Days for "At a time": Monday ... Sunday (none ticked = the next time it comes)
            int dx = 5;
            foreach (int dw in new[] { 1, 2, 3, 4, 5, 6, 0 })
            {
                var db = C<CheckBox>(dx, 58, 60, 22, "");
                db.Tag = dw;
                db.CheckedChanged += (s, e) => RequestSave();
                pnlClock.Controls.Add(db);
                DayBoxes.Add(db);
                dx += 61;
            }

            pnlPomo = C<Panel>(8, 52, 440, 96);
            nudWork = Num(5, 38, 1, 999, 25); nudBreak = Num(115, 38, 1, 999, 5); nudLong = Num(225, 38, 1, 999, 15); nudRounds = Num(335, 38, 0, 999, 4);
            // Two lines high, so long translations wrap instead of being cut
            lblWork = C<Label>(5, 2, 108, 34, ""); lblBreak = C<Label>(115, 2, 108, 34, ""); lblLong = C<Label>(225, 2, 108, 34, ""); lblRounds = C<Label>(335, 2, 105, 34, "");
            pnlPomo.Controls.AddRange(new Control[] { lblWork, nudWork, lblBreak, nudBreak, lblLong, nudLong, lblRounds, nudRounds });

            pnlStopwatch = C<Panel>(8, 52, 440, 96);
            lstLaps = C<ListBox>(5, 2, 430, 92);
            lstLaps.Font = new Font("Consolas", 9.5f);
            lstLaps.IntegralHeight = false;
            lstLaps.Visible = false;
            lblLapHint = C<Label>(5, 8, 430, 40, "");
            pnlStopwatch.Controls.AddRange(new Control[] { lstLaps, lblLapHint });

            pnlProcess = C<Panel>(8, 52, 440, 96);
            lblProc = C<Label>(5, 11, 80, 20, "");
            cmbProc = C<ComboBox>(88, 8, 240, 24);
            btnProcRefresh = C<Button>(335, 7, 100, 26, "");
            lblProcHint = C<Label>(5, 42, 430, 40, "");
            pnlProcess.Controls.AddRange(new Control[] { lblProc, cmbProc, btnProcRefresh, lblProcHint });

            pnlIdle = C<Panel>(8, 52, 440, 96);
            lblIdleMin = C<Label>(5, 11, 75, 20, "");
            nudIdleMin = Num(82, 8, 1, 1440, 10);
            lblNetKb = C<Label>(150, 11, 95, 20, "");
            nudNetKb = Num(248, 8, 1, 100000, 100);
            nudNetKb.Width = S(70);
            lblIdleHint = C<Label>(5, 40, 430, 52, "");
            pnlIdle.Controls.AddRange(new Control[] { lblIdleMin, nudIdleMin, lblNetKb, nudNetKb, lblIdleHint });

            grpMode.Controls.AddRange(new Control[] { lblMode, cmbMode, pnlCountdown, pnlClock, pnlPomo, pnlStopwatch, pnlProcess, pnlIdle });

            lblCommand = C<Label>(10, 254, 455, 20, "");
            lblCommand.AutoEllipsis = true;
            cmbCommand = C<ComboBox>(10, 276, 335, 24);
            cmbCommand.Items.AddRange(new object[] { "LOOP", "MSG: Time is out.", "shutdown /s /t 60", "shutdown /r /t 60",
                "rundll32.exe powrprof.dll,SetSuspendState 0,1,0", "rundll32.exe user32.dll,LockWorkStation", "start \"\" \"https://www.youtube.com\"" });
            btnHelper = C<Button>(350, 275, 115, 26, "");

            chkSound = C<CheckBox>(10, 310, 228, 22, ""); chkBeep = C<CheckBox>(240, 310, 228, 22, "");
            chkTray = C<CheckBox>(10, 334, 228, 22, ""); chkPopup = C<CheckBox>(240, 334, 228, 22, "");
            foreach (var c in new[] { chkSound, chkBeep, chkTray, chkPopup }) c.AutoEllipsis = true;
            chkSound.Checked = true; chkBeep.Checked = true; chkPopup.Checked = true;

            grpProfile = C<GroupBox>(10, 362, 455, 58, "");
            cmbProfile = C<ComboBox>(10, 22, 235, 24);
            cmbProfile.DropDownStyle = ComboBoxStyle.DropDownList;
            btnSaveProfile = C<Button>(252, 21, 100, 26, "");
            btnDelProfile = C<Button>(357, 21, 88, 26, "");
            grpProfile.Controls.AddRange(new Control[] { cmbProfile, btnSaveProfile, btnDelProfile });

            btnStart = C<Button>(10, 432, 110, 44, "");
            btnPause = C<Button>(125, 432, 110, 44, "");
            btnLap = C<Button>(240, 432, 110, 44, "");
            btnCancel = C<Button>(355, 432, 110, 44, "");
            btnStart.Font = new Font("Segoe UI", 10, FontStyle.Bold);
            foreach (var b in new[] { btnStart, btnPause, btnLap, btnCancel, btnHelper, btnSaveProfile, btnDelProfile, btnProcRefresh }) b.AutoEllipsis = true;
            lblKeys = C<Label>(10, 486, 455, 60, "");

            tabTimer.Controls.AddRange(new Control[] { btnMini, btnAddMin, lblTime, lblStatus, grpMode, lblCommand, cmbCommand, btnHelper,
                chkSound, chkBeep, chkTray, chkPopup, grpProfile, btnStart, btnPause, btnLap, btnCancel, lblKeys });
        }

        void BuildExtraTab()
        {
            lblExName = C<Label>(10, 14, 90, 20, "");
            txtExName = C<TextBox>(100, 11, 180, 24, "");
            lblExTime = C<Label>(10, 46, 90, 20, "");
            nudExH = Num(100, 43, 0, 240, 0); nudExM = Num(165, 43, 0, 59, 10); nudExS = Num(230, 43, 0, 59, 0);
            lblExUnits = C<Label>(290, 46, 170, 20, "h : m : s");
            lblExCmd = C<Label>(10, 78, 90, 20, "");
            cmbExCmd = C<ComboBox>(100, 75, 365, 24);
            cmbExCmd.Items.AddRange(new object[] { "MSG: Time is out.", "shutdown /s /t 60", "rundll32.exe user32.dll,LockWorkStation", "start \"\" \"https://www.youtube.com\"" });
            btnExAdd = C<Button>(100, 108, 170, 30, "");
            btnExRemove = C<Button>(280, 108, 120, 30, "");
            lvExtra = C<ListView>(10, 148, 455, 300);
            lvExtra.View = View.Details; lvExtra.FullRowSelect = true; lvExtra.HideSelection = false; lvExtra.HeaderStyle = ColumnHeaderStyle.Nonclickable;
            lvExtra.Columns.Add("", S(150)); lvExtra.Columns.Add("", S(80)); lvExtra.Columns.Add("", S(60)); lvExtra.Columns.Add("", S(140));
            lblExHint = C<Label>(10, 456, 455, 60, "");
            tabExtra.Controls.AddRange(new Control[] { lblExName, txtExName, lblExTime, nudExH, nudExM, nudExS, lblExUnits, lblExCmd, cmbExCmd, btnExAdd, btnExRemove, lvExtra, lblExHint });
        }

        void BuildStatsTab()
        {
            lblPeriod = C<Label>(10, 14, 80, 20, "");
            cmbPeriod = C<ComboBox>(95, 11, 180, 24);
            cmbPeriod.DropDownStyle = ComboBoxStyle.DropDownList;
            lblStreak = C<Label>(280, 14, 185, 20, "");
            lblStreak.Font = new Font("Segoe UI", 8.5f);
            lblStreak.TextAlign = ContentAlignment.MiddleRight;
            lblStreak.AutoEllipsis = true;
            tabStats.Controls.AddRange(new Control[] { lblPeriod, cmbPeriod, lblStreak });
            for (int i = 0; i < 6; i++)
            {
                int y = 50 + i * 26;
                var l = C<Label>(20, y, 260, 22, "");
                var v = C<Label>(290, y, 160, 22, "0");
                v.Font = new Font("Segoe UI", 10, FontStyle.Bold);
                v.TextAlign = ContentAlignment.MiddleRight;
                l.TextAlign = ContentAlignment.MiddleLeft;
                tabStats.Controls.AddRange(new Control[] { l, v });
                StatLabels[i] = l; StatValues[i] = v;
            }
            pnlChart = C<BufferedPanel>(10, 244, 455, 230);
            lblStatsNote = C<Label>(10, 670, 455, 34, "");
            cmbChart = C<ComboBox>(285, 216, 180, 24);
            cmbChart.DropDownStyle = ComboBoxStyle.DropDownList;
            lblSProfiles = C<Label>(10, 482, 300, 20, "");
            lblSProfiles.Font = new Font("Segoe UI", 9, FontStyle.Bold);
            lvProfiles = C<ListView>(10, 504, 455, 120);
            lvProfiles.View = View.Details; lvProfiles.FullRowSelect = true; lvProfiles.HeaderStyle = ColumnHeaderStyle.Nonclickable;
            lvProfiles.Columns.Add("", S(255)); lvProfiles.Columns.Add("", S(80)); lvProfiles.Columns.Add("", S(95));
            btnCsv = C<Button>(10, 632, 180, 30, "");
            tabStats.Controls.AddRange(new Control[] { cmbChart, pnlChart, lblSProfiles, lvProfiles, btnCsv, lblStatsNote });
        }

        void BuildLogTab()
        {
            lblLogInfo = C<Label>(10, 10, 265, 20, "");
            lblLogInfo.AutoEllipsis = true;
            cmbLogFilter = C<ComboBox>(280, 6, 185, 24);
            cmbLogFilter.DropDownStyle = ComboBoxStyle.DropDownList;
            txtLog = C<TextBox>(10, 34, 455, 470, "");
            txtLog.Multiline = true; txtLog.ReadOnly = true; txtLog.ScrollBars = ScrollBars.Both; txtLog.WordWrap = false;
            txtLog.Font = new Font("Consolas", 9);
            btnLogRefresh = C<Button>(10, 514, 110, 30, "");
            btnLogClear = C<Button>(130, 514, 120, 30, "");
            btnLogOpen = C<Button>(260, 514, 160, 30, "");
            btnReport = C<Button>(10, 550, 200, 30, "");
            tabLog.Controls.AddRange(new Control[] { lblLogInfo, cmbLogFilter, txtLog, btnLogRefresh, btnLogClear, btnLogOpen, btnReport });
        }

        Button ToolRow(int y)
        {
            var b = C<Button>(10, y, 175, 34, "");
            b.AutoEllipsis = true;
            var l = C<Label>(195, y + 1, 270, 36, "");
            tabTools.Controls.AddRange(new Control[] { b, l });
            ToolHelp.Add(l);
            return b;
        }

        void BuildToolsTab()
        {
            btnAbort = ToolRow(8); btnRestore = ToolRow(50); btnFolder = ToolRow(92); btnDelete = ToolRow(134); btnInstall = ToolRow(176);

            grpSettings = C<GroupBox>(10, 218, 455, 292, "");
            lblLanguage = C<Label>(12, 26, 110, 20, "");
            cmbLanguage = C<ComboBox>(125, 23, 180, 24);
            cmbLanguage.DropDownStyle = ComboBoxStyle.DropDownList;
            cmbLanguage.Items.AddRange(Lang.Names);
            lblAccent = C<Label>(12, 56, 110, 20, "");
            cmbAccent = C<ComboBox>(125, 53, 180, 24);
            cmbAccent.DropDownStyle = ComboBoxStyle.DropDownList;
            chkDark = C<CheckBox>(12, 84, 430, 22, "");
            chkGame = C<CheckBox>(12, 108, 430, 22, ""); chkGame.Checked = true;
            chkAwake = C<CheckBox>(12, 132, 430, 22, ""); chkAwake.Checked = true;
            chkWake = C<CheckBox>(12, 156, 430, 22, ""); chkWake.Checked = true;
            lblVolume = C<Label>(12, 188, 110, 20, "");
            lblVolume.AutoEllipsis = true;
            trkVolume = C<TrackBar>(120, 178, 230, 34);
            trkVolume.AutoSize = false;
            trkVolume.Size = new Size(S(230), S(34));
            trkVolume.Minimum = 0; trkVolume.Maximum = 100; trkVolume.TickFrequency = 10; trkVolume.SmallChange = 5; trkVolume.LargeChange = 10;
            trkVolume.Value = 35;
            lblVolumeVal = C<Label>(355, 188, 60, 20, "35%");
            chkUpdates = C<CheckBox>(12, 216, 430, 22, ""); chkUpdates.Checked = true;
            btnUpdate = C<Button>(12, 246, 240, 30, "");
            btnUpdate.AutoEllipsis = true;
            foreach (var c in new[] { chkDark, chkGame, chkAwake, chkWake, chkUpdates }) c.AutoEllipsis = true;
            grpSettings.Controls.AddRange(new Control[] { lblLanguage, cmbLanguage, lblAccent, cmbAccent, chkDark, chkGame, chkAwake, chkWake, lblVolume, trkVolume, lblVolumeVal, chkUpdates, btnUpdate });

            grpMini = C<GroupBox>(10, 516, 455, 122, "");
            lblMiniSize = C<Label>(12, 26, 110, 20, "");
            cmbMiniSize = C<ComboBox>(125, 23, 180, 24);
            cmbMiniSize.DropDownStyle = ComboBoxStyle.DropDownList;
            lblOpacity = C<Label>(12, 58, 110, 20, "");
            // AutoSize off: a TrackBar is 45 px high by itself and covered the checkbox under it
            trkOpacity = C<TrackBar>(120, 48, 230, 34);
            trkOpacity.AutoSize = false;
            trkOpacity.Size = new Size(S(230), S(34));
            trkOpacity.Minimum = 40; trkOpacity.Maximum = 100; trkOpacity.TickFrequency = 10; trkOpacity.SmallChange = 5; trkOpacity.LargeChange = 10;
            trkOpacity.Value = 85;
            lblOpacityVal = C<Label>(355, 58, 60, 20, "85%");
            chkClickThrough = C<CheckBox>(12, 88, 430, 26, "");
            chkClickThrough.AutoEllipsis = true;
            grpMini.Controls.AddRange(new Control[] { lblMiniSize, cmbMiniSize, lblOpacity, trkOpacity, lblOpacityVal, chkClickThrough });
            chkClickThrough.BringToFront();

            grpMore = C<GroupBox>(10, 644, 455, 186, "");
            chkStartup = C<CheckBox>(12, 22, 430, 22, "");
            chkHotkeys = C<CheckBox>(12, 46, 430, 22, "");
            lblMelody = C<Label>(12, 78, 110, 20, "");
            cmbMelody = C<ComboBox>(125, 75, 180, 24);
            cmbMelody.DropDownStyle = ComboBoxStyle.DropDownList;
            btnSoundFile = C<Button>(312, 74, 130, 26, "");
            btnExport = C<Button>(12, 108, 212, 30, ""); btnImport = C<Button>(232, 108, 212, 30, "");
            btnUndoUpdate = C<Button>(12, 144, 212, 30, ""); btnVersions = C<Button>(232, 144, 212, 30, "");
            chkStartup.AutoEllipsis = true; chkHotkeys.AutoEllipsis = true; lblMelody.AutoEllipsis = true;
            foreach (var b in new[] { btnSoundFile, btnExport, btnImport, btnUndoUpdate, btnVersions }) b.AutoEllipsis = true;
            grpMore.Controls.AddRange(new Control[] { chkStartup, chkHotkeys, lblMelody, cmbMelody, btnSoundFile, btnExport, btnImport, btnUndoUpdate, btnVersions });

            grpAlerts = C<GroupBox>(10, 836, 455, 222, "");
            chkTop = C<CheckBox>(12, 22, 430, 22, "");
            chkRepeat = C<CheckBox>(12, 46, 430, 22, "");
            chkAskCancel = C<CheckBox>(12, 70, 430, 22, ""); chkAskCancel.Checked = true;
            chkCloseTray = C<CheckBox>(12, 94, 430, 22, "");
            lblWarn = C<Label>(12, 129, 280, 20, ""); nudWarn = Num(300, 126, 0, 120, 0);
            lblSnooze = C<Label>(12, 159, 280, 20, ""); nudSnooze = Num(300, 156, 0, 120, 5);
            lblGoal = C<Label>(12, 189, 280, 20, ""); nudGoal = Num(300, 186, 0, 1440, 0);
            foreach (var c in new[] { chkTop, chkRepeat, chkAskCancel, chkCloseTray }) c.AutoEllipsis = true;
            foreach (var c in new[] { lblWarn, lblSnooze, lblGoal }) c.AutoEllipsis = true;
            grpAlerts.Controls.AddRange(new Control[] { chkTop, chkRepeat, chkAskCancel, chkCloseTray, lblWarn, nudWarn, lblSnooze, nudSnooze, lblGoal, nudGoal });
            tabTools.Controls.AddRange(new Control[] { grpSettings, grpMini, grpMore, grpAlerts });
        }

        void BuildMini()
        {
            mini = new Form
            {
                FormBorderStyle = FormBorderStyle.None, ShowInTaskbar = false, TopMost = true, StartPosition = FormStartPosition.Manual,
                Size = new Size(S(190), S(62)), BackColor = Color.FromArgb(20, 20, 20), Icon = AppIcon, AutoScaleMode = AutoScaleMode.None
            };
            miniTime = new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter, ForeColor = Color.White, Text = "00:00", Font = new Font("Segoe UI Semibold", 22) };
            miniInfo = new Label { Dock = DockStyle.Top, TextAlign = ContentAlignment.MiddleCenter, ForeColor = Color.Silver, Font = new Font("Segoe UI", 7.5f), AutoEllipsis = true };
            miniBar = new Panel { Dock = DockStyle.Bottom, Height = Math.Max(3, S(4)) };
            miniFill = new Panel { Dock = DockStyle.Left, Width = 0 };
            miniBar.Controls.Add(miniFill);
            mini.Controls.Add(miniTime);
            mini.Controls.Add(miniInfo);
            mini.Controls.Add(miniBar);
            miniMenu = new ContextMenuStrip();
            miniOpen = miniMenu.Items.Add("Open");
            miniPause = miniMenu.Items.Add("Pause");
            miniAdd = miniMenu.Items.Add("+1 min");
            miniCancel = miniMenu.Items.Add("Cancel");
            miniTime.ContextMenuStrip = miniMenu;
            miniInfo.ContextMenuStrip = miniMenu;
        }

        void BuildTray()
        {
            tray = new NotifyIcon { Icon = AppIcon, Text = "Timer " + Version, Visible = true };
            trayMenu = new ContextMenuStrip();
            menuShow = trayMenu.Items.Add("Open");
            menuMini = trayMenu.Items.Add("Mini");
            menuPause = trayMenu.Items.Add("Pause");
            menuAdd = trayMenu.Items.Add("+1 min");
            menuSub = trayMenu.Items.Add("-1 min");
            menuCancel = trayMenu.Items.Add("Cancel");
            trayMenu.Items.Add(new ToolStripSeparator());
            menuExit = trayMenu.Items.Add("Exit");
            tray.ContextMenuStrip = trayMenu;
        }

        void BuildTimers()
        {
            // Tick: 10 times a second (the stopwatch shows tenths); time comes from the real clock
            ticker = new Timer { Interval = 100 };
            // Fires once at the exact end of a countdown (set in UpdateDisplay)
            endTimer = new Timer();
            endTimer.Tick += (s, e) => { endTimer.Stop(); EndArmed = false; UpdateDisplay(); };
            // A repeated alarm stops by itself after one minute
            alarmStop = new Timer { Interval = 60000 };
            alarmStop.Tick += (s, e) => StopAlarmLoop("one minute passed");
            // Every setting is saved right after it changes
            saveTimer = new Timer { Interval = 500 };
            saveTimer.Tick += (s, e) => { saveTimer.Stop(); SaveSettings(); };
            // Volume: a new melody at the new volume, played once as a sample when the slider stops
            volTimer = new Timer { Interval = 400 };
            volTimer.Tick += (s, e) => { volTimer.Stop(); Alarm = null; NewAlarmSound(); PlayAlarm(); };
            // 10 seconds after the start: give back memory that was only needed while starting
            trimTimer = new Timer { Interval = 10000 };
            trimTimer.Tick += (s, e) => { trimTimer.Stop(); TrimMemory("after start"); };
            // Check for updates 2 seconds after the window opens
            updTimer = new Timer { Interval = 2000 };
            updTimer.Tick += (s, e) => { updTimer.Stop(); if (chkUpdates.Checked) CheckUpdate(false); };
        }

        // ============================================================
        //  Theme
        // ============================================================
        public void SetPalette()
        {
            // Flat colors in the style of Windows 11. Border, Hover and Press are for the flat buttons.
            if (Dark)
                Pal = new Palette
                {
                    Back = Color.FromArgb(32, 32, 32), Fore = Color.FromArgb(240, 240, 240), Field = Color.FromArgb(45, 45, 45),
                    Button = Color.FromArgb(45, 45, 45), Border = Color.FromArgb(68, 68, 68), Hover = Color.FromArgb(58, 58, 58),
                    Press = Color.FromArgb(72, 72, 72), Nav = Color.FromArgb(25, 25, 25), Muted = Color.FromArgb(160, 160, 160),
                    Danger = Color.FromArgb(255, 153, 164), Pause = Color.FromArgb(253, 214, 99), Warn = Color.FromArgb(255, 99, 99),
                    OnAccent = Color.FromArgb(20, 20, 20)
                };
            else
                Pal = new Palette
                {
                    Back = Color.FromArgb(243, 243, 243), Fore = Color.FromArgb(27, 27, 27), Field = Color.White,
                    Button = Color.FromArgb(251, 251, 251), Border = Color.FromArgb(206, 206, 206), Hover = Color.FromArgb(236, 236, 236),
                    Press = Color.FromArgb(222, 222, 222), Nav = Color.FromArgb(232, 232, 232), Muted = Color.FromArgb(105, 105, 105),
                    Danger = Color.FromArgb(196, 43, 28), Pause = Color.FromArgb(157, 93, 0), Warn = Color.FromArgb(196, 43, 28),
                    OnAccent = Color.White
                };
            int[] a = Accents[Math.Max(0, Math.Min(AccentIndex, Accents.Length - 1))];
            Pal.Accent = Dark ? Color.FromArgb(a[3], a[4], a[5]) : Color.FromArgb(a[0], a[1], a[2]);
            // The mini window is always dark, so it uses the bright version
            AccentMini = Color.FromArgb(a[3], a[4], a[5]);
        }

        public void SetTitleTheme(Form f)
        {
            try { Native.DarkTitle(f.Handle, Dark); } catch { }
        }

        public void SetControlTheme(Control root)
        {
            var p = Pal;
            var todo = new Stack<Control>();
            todo.Push(root);
            while (todo.Count > 0)
            {
                Control x = todo.Pop();
                if (x is Form) SetTitleTheme((Form)x);
                if (x is TextBox || x is ComboBox || x is NumericUpDown || x is ListBox || x is DateTimePicker || x is ListView) x.BackColor = p.Field;
                else if (x is Button)
                {
                    var b = (Button)x;
                    b.FlatStyle = FlatStyle.Flat;
                    b.UseVisualStyleBackColor = false;
                    b.FlatAppearance.BorderSize = 1;
                    b.FlatAppearance.BorderColor = p.Border;
                    b.FlatAppearance.MouseOverBackColor = p.Hover;
                    b.FlatAppearance.MouseDownBackColor = p.Press;
                    b.BackColor = p.Button;
                }
                else if (!(x is RadioButton && NavButtons.Contains((RadioButton)x))) x.BackColor = p.Back;
                x.ForeColor = p.Fore;
                foreach (Control c in x.Controls) todo.Push(c);
            }
        }

        public void SetStartStyle()
        {
            // Start: a filled accent button while it can be pressed
            var p = Pal;
            if (p == null) return;
            if (btnStart.Enabled)
            {
                btnStart.BackColor = p.Accent;
                btnStart.ForeColor = p.OnAccent;
                btnStart.FlatAppearance.BorderColor = p.Accent;
                btnStart.FlatAppearance.MouseOverBackColor = Dark ? ControlPaint.Light(p.Accent, 0.3f) : ControlPaint.Dark(p.Accent, 0.1f);
                btnStart.FlatAppearance.MouseDownBackColor = Dark ? ControlPaint.Light(p.Accent, 0.6f) : ControlPaint.Dark(p.Accent, 0.2f);
            }
            else
            {
                btnStart.BackColor = p.Button;
                btnStart.ForeColor = p.Muted;
                btnStart.FlatAppearance.BorderColor = p.Border;
            }
        }

        public void SetPagesBounds()
        {
            // Pages fill the panel; the tab control's own border and header strip are outside it
            Rectangle dr = tabs.DisplayRectangle;
            tabs.SetBounds(-dr.X, -dr.Y, pnlPages.ClientSize.Width + (tabs.Width - dr.Width), pnlPages.ClientSize.Height + (tabs.Height - dr.Height));
        }

        void PaintGroup(object sender, PaintEventArgs e)
        {
            // Group boxes: a thin rounded border in the theme color (the Windows one is white in the dark theme)
            var s = (GroupBox)sender;
            var p = Pal;
            if (p == null) return;
            Graphics g = e.Graphics;
            g.Clear(s.BackColor);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            int h = TextRenderer.MeasureText("Ag", GroupFont).Height;
            int top = h / 2, d = S(12), w = s.Width - 1, bottom = s.Height - 1;
            using (var path = new GraphicsPath())
            using (var pen = new Pen(p.Border))
            {
                path.AddArc(0, top, d, d, 180, 90);
                path.AddArc(w - d, top, d, d, 270, 90);
                path.AddArc(w - d, bottom - d, d, d, 0, 90);
                path.AddArc(0, bottom - d, d, d, 90, 90);
                path.CloseFigure();
                g.DrawPath(pen, path);
            }
            if (!string.IsNullOrEmpty(s.Text))
            {
                int tw = TextRenderer.MeasureText(s.Text, GroupFont).Width;
                using (var bg = new SolidBrush(s.BackColor)) g.FillRectangle(bg, S(8), 0, tw, h);
                TextRenderer.DrawText(g, s.Text, GroupFont, new Point(S(8), 0), s.ForeColor);
            }
        }

        public void UpdateNav()
        {
            // The bar of page buttons above the pages: texts, the open page in the accent color
            var p = Pal;
            if (p == null) return;
            nav.BackColor = p.Nav;
            for (int i = 0; i < NavButtons.Count; i++)
            {
                var b = NavButtons[i];
                b.Text = tabs.TabPages[i].Text;
                tips.SetToolTip(b, b.Text);
                bool on = tabs.SelectedIndex == i;
                if (b.Checked != on) b.Checked = on;
                b.BackColor = p.Nav;
                b.FlatAppearance.CheckedBackColor = p.Back;
                b.FlatAppearance.MouseOverBackColor = p.Hover;
                b.FlatAppearance.MouseDownBackColor = p.Press;
                b.ForeColor = on ? p.Accent : p.Fore;
                b.Font = on ? NavFontOn : NavFont;
            }
        }

        bool groupsPainted;

        public void SetTheme()
        {
            SetPalette();
            SetControlTheme(this);
            if (!groupsPainted)
            {
                groupsPainted = true;
                var todo = new Stack<Control>();
                todo.Push(this);
                while (todo.Count > 0)
                {
                    Control x = todo.Pop();
                    if (x is GroupBox) x.Paint += PaintGroup;
                    foreach (Control c in x.Controls) todo.Push(c);
                }
                SetPagesBounds();
            }
            // The title bar repaints when the window is redrawn
            if (Visible) { Width += 1; Width -= 1; }
            foreach (var l in new[] { lblKeys, lblStatsNote, lblLapHint }.Concat(ToolHelp)) l.ForeColor = Pal.Muted;
            btnDelete.ForeColor = Pal.Danger;
            if (State == "idle") lblTime.ForeColor = Pal.Accent;
            SetStartStyle();
            UpdateNav();
            pnlChart.Invalidate();
            if (mini.Visible) SetMiniStyle();
        }

        // ============================================================
        //  Language
        // ============================================================
        static void SetComboItems(ComboBox combo, IEnumerable<string> items, int def = 0)
        {
            // New texts for a list; the item that was selected stays selected
            int i = combo.SelectedIndex;
            combo.Items.Clear();
            combo.Items.AddRange(items.Cast<object>().ToArray());
            combo.SelectedIndex = i >= 0 && i < combo.Items.Count ? i : def;
        }

        public string Culture { get { return Lang.Cultures[Math.Max(0, Array.IndexOf(Lang.Codes, LangCode))]; } }

        public void SetLanguage(string code)
        {
            if (!Lang.Texts.ContainsKey(code)) code = "en";
            LangCode = code;
            Loading = true;

            tabTimer.Text = T("tabTimer"); tabStats.Text = T("tabStats"); tabLog.Text = T("tabLog");
            tabTools.Text = T("tabTools"); tabAbout.Text = T("tabAbout"); tabExtra.Text = T("tabExtra");

            lblMode.Text = T("mode");
            SetComboItems(cmbMode, new[] { "mCountdown", "mClock", "mPomo", "mStopwatch", "mProcess", "mProcStart", "mIdle", "mNetIdle" }.Select(T));
            lblH.Text = T("hours"); lblM.Text = T("minutes"); lblS.Text = T("seconds");
            lblClockHint.Text = T("clockHint");
            lblWork.Text = T("pWork"); lblBreak.Text = T("pBreak"); lblLong.Text = T("pLong"); lblRounds.Text = T("pRounds");
            lblLapHint.Text = T("lapHint");
            lblProc.Text = T("procLabel"); btnProcRefresh.Text = T("procRefresh");
            lblProcHint.Text = GetMode() == "PSTART" ? T("procStartHint") : T("procHint");
            lblCommand.Text = T("cmdLabel"); btnHelper.Text = T("cmdHelper");
            string cmdTip = T("cmdTip") + "\n" + T("speakTip");
            tips.SetToolTip(cmbCommand, cmdTip); tips.SetToolTip(lblCommand, cmdTip);
            chkSound.Text = T("chkSound"); chkBeep.Text = T("chkBeep"); chkTray.Text = T("chkTray"); chkPopup.Text = T("chkPopup");
            grpProfile.Text = T("grpProfile"); btnSaveProfile.Text = T("saveAs"); btnDelProfile.Text = T("delete");
            btnStart.Text = T("start"); btnLap.Text = T("lap"); btnMini.Text = T("mini");
            lblKeys.Text = T("keys") + "\n" + T("keysTime");
            btnAddMin.Text = T("addMin");
            grpAlerts.Text = T("grpAlerts"); chkTop.Text = T("chkTop"); chkRepeat.Text = T("chkRepeat");
            lblWarn.Text = T("warnBefore"); lblSnooze.Text = T("snoozeMin"); lblGoal.Text = T("goalMin");
            chkAskCancel.Text = T("chkAskCancel"); chkCloseTray.Text = T("chkCloseTray");
            tips.SetToolTip(nudGoal, T("goalTip")); tips.SetToolTip(lblGoal, T("goalTip"));
            tips.SetToolTip(nudWarn, T("warnTip")); tips.SetToolTip(lblWarn, T("warnTip"));
            tips.SetToolTip(nudSnooze, T("snoozeTip")); tips.SetToolTip(lblSnooze, T("snoozeTip"));
            foreach (var qb in QuickButtons) qb.Text = TF("minShort", qb.Tag);
            string[] dayNames = CultureInfo.GetCultureInfo(Culture).DateTimeFormat.AbbreviatedDayNames;
            foreach (var db in DayBoxes) { db.Text = dayNames[(int)db.Tag]; tips.SetToolTip(db, T("daysTip")); }
            lblIdleMin.Text = T("idleMin"); lblNetKb.Text = T("netKb");
            lblExName.Text = T("exName"); lblExTime.Text = T("exTime"); lblExCmd.Text = T("exCmd");
            btnExAdd.Text = T("exAdd"); btnExRemove.Text = T("exRemove"); lblExHint.Text = T("exHint");
            lvExtra.Columns[0].Text = T("colName"); lvExtra.Columns[1].Text = T("colLeft"); lvExtra.Columns[2].Text = T("colEnds"); lvExtra.Columns[3].Text = T("colCmd");
            btnReport.Text = T("report");
            grpMore.Text = T("grpMore"); chkStartup.Text = T("chkStartup"); chkHotkeys.Text = T("chkHotkeys");
            lblMelody.Text = T("melody"); btnSoundFile.Text = T("soundFile");
            SetComboItems(cmbMelody, new[] { T("mel1"), T("mel2"), T("mel3"), T("melFile") });
            btnExport.Text = T("export"); btnImport.Text = T("import"); btnUndoUpdate.Text = T("undoUpdate"); btnVersions.Text = T("versions");
            UpdateButtons();

            lblPeriod.Text = T("period");
            SetComboItems(cmbPeriod, new[] { T("thisWeek"), T("thisMonth"), T("allTime"), T("last30") });
            lblStatsNote.Text = T("statsNote");
            SetComboItems(cmbChart, new[] { T("chart7"), T("chart30") });
            lblSProfiles.Text = T("sProfiles"); btnCsv.Text = T("exportCsv");
            lvProfiles.Columns[0].Text = T("colProfile"); lvProfiles.Columns[1].Text = T("colTimers"); lvProfiles.Columns[2].Text = T("colTime");
            string[] statKeys = { "sTimers", "sTimerTime", "sPomo", "sFocus", "sSw", "sCancel" };
            for (int i = 0; i < 6; i++) StatLabels[i].Text = T(statKeys[i]);

            btnLogRefresh.Text = T("logRefresh"); btnLogClear.Text = T("logClear"); btnLogOpen.Text = T("logOpen");
            SetComboItems(cmbLogFilter, new[] { T("lfAll"), T("lfNoDebug"), T("lfTimers"), T("lfWarn") }, 1);

            btnAbort.Text = T("abort"); ToolHelp[0].Text = T("abortHelp");
            btnRestore.Text = T("restore"); ToolHelp[1].Text = T("restoreHelp");
            btnFolder.Text = T("folder"); ToolHelp[2].Text = T("folderHelp");
            btnDelete.Text = T("del"); ToolHelp[3].Text = T("delHelp");
            UpdateInstallRow();
            lblAccent.Text = T("accent"); chkGame.Text = T("chkGame"); tips.SetToolTip(chkGame, T("gameTip"));
            chkAwake.Text = T("chkAwake"); chkWake.Text = T("chkWake"); tips.SetToolTip(chkWake, T("wakeTip")); lblVolume.Text = T("volume");
            SetComboItems(cmbAccent, AccentKeys.Select(T), Math.Max(0, AccentIndex));
            grpMini.Text = T("grpMini"); lblMiniSize.Text = T("miniSize"); lblOpacity.Text = T("miniOpacity"); chkClickThrough.Text = T("miniClick");
            SetComboItems(cmbMiniSize, new[] { T("sizeS"), T("sizeM"), T("sizeL") }, 1);
            grpSettings.Text = T("grpSettings"); lblLanguage.Text = T("language"); chkDark.Text = T("dark");
            chkUpdates.Text = T("chkUpdates"); btnUpdate.Text = T("btnUpdate");

            menuShow.Text = T("trayOpen"); menuCancel.Text = T("trayCancel"); menuExit.Text = T("trayExit");
            menuMini.Text = T("mini");
            miniOpen.Text = T("trayOpen"); miniCancel.Text = T("trayCancel");
            menuAdd.Text = T("addMin"); menuSub.Text = T("subMin"); miniAdd.Text = T("addMin");

            Loading = false;
            UpdateNav();
            UpdateProfileList(cmbProfile.SelectedIndex > 0 ? (string)cmbProfile.SelectedItem : null);
            if (State == "idle") lblStatus.Text = T("ready");
            if (tabs.SelectedTab == tabStats) UpdateStats();
            if (tabs.SelectedTab == tabAbout) UpdateAbout();
            if (tabs.SelectedTab == tabLog) UpdateLogView();
        }

        public void UpdateAbout()
        {
            long logSize = File.Exists(Log.File) ? new FileInfo(Log.File).Length : 0;
            string info = string.Join("\r\n", new[] {
                T("aInfo"),
                T("aVersion") + ": " + Version,
                T("aVDate") + ": " + VersionDate + " (DD/MM/YYYY)",
                T("aPDate") + ": 09/05/2021 (DD/MM/YYYY)",
                T("aUser") + ": " + Environment.UserName,
                T("aFolder") + ": " + Root,
                T("aProfiles") + ": " + Profiles.Count,
                T("aLog") + ": " + logSize + " " + T("bytes") });
            txtAbout.Text = info + "\r\n\r\n" + WhatsNew.Text.Replace("\n", "\r\n");
        }
    }
}
