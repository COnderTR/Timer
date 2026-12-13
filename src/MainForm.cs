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
        public Color Back, Fore, Field, Button, Border, Hover, Press, Nav, Accent, Muted, Danger, Pause, Warn, OnAccent, Card;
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
        public const string Website = "https://condertr.github.io/Timer/";
        public static readonly string InstallDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Timer");
        public const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\CanOnderTimer";
        public const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public static string Version = "9.2";
        public static string VersionDate = "10/12/2026";
        public static readonly string[] ModeKeys = { "COUNTDOWN", "CLOCK", "POMODORO", "STOPWATCH", "PROCESS", "PSTART", "IDLE", "NETIDLE" };
        static readonly int[][] Accents = {
            new[] { 0, 128, 128, 77, 208, 225 }, new[] { 25, 103, 210, 110, 175, 255 }, new[] { 34, 139, 34, 110, 220, 120 },
            new[] { 215, 100, 0, 255, 170, 70 }, new[] { 200, 30, 120, 255, 120, 190 }, new[] { 110, 60, 180, 185, 145, 255 } };
        static readonly string[] AccentKeys = { "acTeal", "acBlue", "acGreen", "acOrange", "acPink", "acPurple" };

        public static float DpiScale = 1f;
        // Window size (Settings > Appearance or dragging the border) and font: DpiScale = BaseDpi * UiScale
        public static float BaseDpi = 1f, UiScale = 1f, FontPt = 9f;
        public static string FontName = "";
        public const int BaseW = 490, BaseH = 654;
        public static readonly float[] UiScales = { 0.75f, 0.9f, 1f, 1.1f, 1.25f, 1.5f, 1.75f, 2f };
        public const float MinScale = 0.6f, MaxScale = 3f;
        public static readonly int[] FontSizes = { 8, 9, 10, 11, 12 };
        static readonly Dictionary<Font, Tuple<string, float, FontStyle>> FontSpecs = new Dictionary<Font, Tuple<string, float, FontStyle>>();

        // A font of the main window: the chosen font (Consolas stays for lists of numbers), grown with the window and the font size
        public static Font UF(string family, float size, FontStyle style = FontStyle.Regular)
        {
            bool mono = family == "Consolas";
            string fam = family;
            FontStyle st = style;
            if (!mono && FontName != "")
            {
                if (family.EndsWith(" Semibold")) st |= FontStyle.Bold;
                fam = FontName;
            }
            var f = new Font(fam, Math.Max(5f, size * UiScale * FontPt / 9f), st);
            lock (FontSpecs) FontSpecs[f] = Tuple.Create(family, size, style);
            return f;
        }
        static Font ReFont(Font f)
        {
            Tuple<string, float, FontStyle> sp;
            lock (FontSpecs) if (f == null || !FontSpecs.TryGetValue(f, out sp)) return f;
            return UF(sp.Item1, sp.Item2, sp.Item3);
        }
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

        public ProgressPill heroBar;
        public List<Tile> StatTiles = new List<Tile>();
        public Tile aboutCard;
        public Label lblAboutName, lblAboutVer;
        public LinkLabel lnkSite;
        public PictureBox picAbout;
        public Label lblTime, lblStatus, lblMode, lblH, lblM, lblS, lblClockHint, lblWork, lblBreak, lblLong, lblRounds, lblLapHint,
            lblProc, lblProcHint, lblIdleMin, lblNetKb, lblIdleHint, lblCommand, lblKeys;
        public Button btnFull;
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
        public GroupBox grpSettings, grpMini, grpMore, grpAlerts, grpLook;
        public Label lblUiSize, lblFont, lblFontSize;
        public Label lblLanguage, lblAccent, lblVolume, lblVolumeVal, lblMiniSize, lblOpacity, lblOpacityVal, lblMelody, lblWarn, lblSnooze, lblGoal;
        public ComboBox cmbLanguage, cmbAccent, cmbMiniSize, cmbMelody, cmbUiSize, cmbFont, cmbFontSize;
        public CheckBox chkLid, chkAutoTheme, chkPhone;
        public GroupBox grpPhone;
        public Label lblTopic, lblPhoneHelp;
        public TextBox txtTopic;
        public Button btnPhoneTest;
        public LinkLabel lnkNtfy;
        public ToolStripItem menuStart;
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
        public ToolStripItem menuFull;
        public ToolStripItem menuShow, menuMini, menuPause, menuAdd, menuSub, menuCancel, menuExit;

        public Timer ticker, endTimer, alarmStop, saveTimer, volTimer, trimTimer, updTimer;

        // ============================================================
        //  Helpers
        // ============================================================
        public static int S(double v) { return (int)Math.Round(v * DpiScale); }

        // Changes the window size and the font of everything at once (Settings > Appearance, or dragging the border)
        // Every control's place at size 100% (taken once), so any size is exact and nothing drifts
        class BaseLayout { public RectangleF Bounds; public Padding Pad, Margin; public Rectangle LastSet; }
        readonly Dictionary<Control, BaseLayout> baseLayout = new Dictionary<Control, BaseLayout>();
        readonly Dictionary<ColumnHeader, float> baseColumns = new Dictionary<ColumnHeader, float>();
        public float NormalScale = 1f;   // the size of the normal (not maximized) window, saved in the settings
        static Padding Mul(Padding p, float k) { return new Padding((int)Math.Round(p.Left * k), (int)Math.Round(p.Top * k), (int)Math.Round(p.Right * k), (int)Math.Round(p.Bottom * k)); }

        // Changes the window size and the font of everything at once (Settings > Appearance, dragging the border, maximize)
        public void ApplyLook(float scale, string font, float pt, bool fitWindow = true)
        {
            scale = Math.Max(MinScale, Math.Min(MaxScale, scale));
            bool same = Math.Abs(scale - UiScale) < 0.002f && font == FontName && Math.Abs(pt - FontPt) < 0.001f;
            if (!same)
            {
                var sw = Stopwatch.StartNew();
                float old = UiScale;
                SuspendLayout();
                foreach (TabPage tp in tabs.TabPages) tp.AutoScrollPosition = Point.Empty;   // places are measured from the top of each page
                foreach (var gone in baseLayout.Keys.Where(c => c.IsDisposed).ToList()) baseLayout.Remove(gone);
                // New controls (made after the last change) are taken at the size they were made
                // and so are controls that Timer moved itself since then (their place changed after the last change)
                foreach (var c in AllControls(this))
                {
                    BaseLayout bl;
                    if (!baseLayout.TryGetValue(c, out bl))
                        baseLayout[c] = new BaseLayout { Bounds = new RectangleF(c.Left / old, c.Top / old, c.Width / old, c.Height / old), Pad = Mul(c.Padding, 1 / old), Margin = Mul(c.Margin, 1 / old) };
                    else if (c.Bounds != bl.LastSet)
                        bl.Bounds = new RectangleF(c.Left / old, c.Top / old, c.Width / old, c.Height / old);
                }
                foreach (var lv in AllControls(this).OfType<ListView>())
                    foreach (ColumnHeader h in lv.Columns) if (!baseColumns.ContainsKey(h)) baseColumns[h] = h.Width / old;
                UiScale = scale; FontName = font; FontPt = pt;
                DpiScale = BaseDpi * UiScale;
                Font = ReFont(Font);
                ReFontAll(this);
                HeadFont = ReFont(HeadFont); GroupFont = ReFont(GroupFont);
                NavFont = ReFont(NavFont); NavFontOn = ReFont(NavFontOn);
                foreach (var b in NavButtons) b.Font = b.Checked ? NavFontOn : NavFont;
                foreach (var kv in baseLayout)
                {
                    var c = kv.Key; var r = kv.Value.Bounds;
                    if (c.IsDisposed) continue;
                    if (!(c is TabPage))
                        c.SetBounds((int)Math.Round(r.X * scale), (int)Math.Round(r.Y * scale), (int)Math.Round(r.Width * scale), (int)Math.Round(r.Height * scale));
                    c.Padding = Mul(kv.Value.Pad, scale);
                    c.Margin = Mul(kv.Value.Margin, scale);
                }
                foreach (var kv in baseColumns) kv.Key.Width = (int)Math.Round(kv.Value * scale);
                ResumeLayout(true);
                foreach (var kv in baseLayout) if (!kv.Key.IsDisposed) kv.Value.LastSet = kv.Key.Bounds;
                Log.Write(Math.Abs(scale - old) > 0.05f || font != FontName ? "INFO" : "DEBUG", "UI", "Look changed", new LD { { "size_pct", (int)Math.Round(UiScale * 100) },
                    { "font", FontName == "" ? "default" : FontName }, { "font_pt", FontPt }, { "state", WindowState.ToString() }, { "ms", sw.ElapsedMilliseconds } });
            }
            if (WindowState == FormWindowState.Normal)
            {
                NormalScale = UiScale;
                Padding = Padding.Empty;
                if (fitWindow) ClientSize = new Size(S(BaseW), S(BaseH));
            }
            CenterContent();
            SetPagesBounds();
            if (!same) Invalidate(true);
        }

        // A maximized (or wider / taller) window: the pages keep their shape in the middle
        void CenterContent()
        {
            int w = S(BaseW), h = S(BaseH);
            int dx = Math.Max(0, (ClientSize.Width - w) / 2), dy = Math.Max(0, (ClientSize.Height - h) / 2);
            var p = new Padding(dx, dy, dx, dy);
            if (Padding != p) Padding = p;
        }

        // The size that fills the window (the shape stays)
        float FitScale()
        {
            return Math.Min(ClientSize.Width / (BaseDpi * BaseW), ClientSize.Height / (BaseDpi * BaseH));
        }

        // ---------- Buttons in the taskbar preview ----------
        bool thumbsAdded;
        IntPtr[] thumbIcons;
        static IntPtr ThumbIcon(int kind, bool light)
        {
            // 0 pause, 1 play, 2 +1 min, 3 stop: simple shapes, dark on a light taskbar and white on a dark one
            using (var bmp = new Bitmap(16, 16))
            using (var g = Graphics.FromImage(bmp))
            using (var br = new SolidBrush(light ? Color.FromArgb(30, 30, 30) : Color.White))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                if (kind == 0) { g.FillRectangle(br, 3, 2, 4, 12); g.FillRectangle(br, 9, 2, 4, 12); }
                else if (kind == 1) g.FillPolygon(br, new[] { new PointF(4, 2), new PointF(14, 8), new PointF(4, 14) });
                else if (kind == 2) { g.FillRectangle(br, 6.5f, 2, 3, 12); g.FillRectangle(br, 2, 6.5f, 12, 3); }
                else g.FillRectangle(br, 3, 3, 10, 10);
                return bmp.GetHicon();
            }
        }
        public void UpdateThumbButtons(bool add = false)
        {
            if (!add && !thumbsAdded) return;
            try
            {
                if (thumbIcons == null)
                {
                    object v = null;
                    try { v = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 0); } catch { }
                    bool light = v is int && (int)v == 1;
                    thumbIcons = new[] { ThumbIcon(0, light), ThumbIcon(1, light), ThumbIcon(2, light), ThumbIcon(3, light) };
                }
                bool running = State != "idle";
                string mode = running ? RunMode : "";
                bool canPause = running && (mode == "COUNTDOWN" || mode == "POMODORO" || mode == "STOPWATCH");
                bool canAdd = running && (mode == "COUNTDOWN" || mode == "POMODORO");
                bool ok = Native.ThumbButtons(Handle, add,
                    new[] { State == "paused" ? thumbIcons[1] : thumbIcons[0], thumbIcons[2], thumbIcons[3] },
                    new[] { State == "paused" ? T("resume") : T("pause"), T("addMin"), mode == "STOPWATCH" ? T("stop") : T("cancel") },
                    new[] { canPause, canAdd, running }, new[] { true, true, true });
                if (add) { thumbsAdded = ok; Log.Write("DEBUG", "UI", "Taskbar preview buttons added", new LD { { "ok", ok } }); }
            }
            catch (Exception e) { Log.Write("WARN", "UI", "Taskbar preview buttons failed", Log.Error(e)); }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == (int)Native.TaskbarButtonCreated && Native.TaskbarButtonCreated != 0) UpdateThumbButtons(true);
            if (m.Msg == 0x0111 && ((m.WParam.ToInt64() >> 16) & 0xFFFF) == 0x1800)   // WM_COMMAND from a preview button
            {
                int id = (int)(m.WParam.ToInt64() & 0xFFFF);
                Log.Write("INFO", "UI", "Taskbar preview button", new LD { { "button", id == 1 ? "pause" : id == 2 ? "add minute" : "cancel" } });
                if (id == 1) SwitchPause(); else if (id == 2) AddTimerTime(60); else if (id == 3) StopTimer();
                return;
            }
            if (m.Msg == 0x0214 && WindowState == FormWindowState.Normal)   // WM_SIZING: keep the window's shape
                try { Native.KeepAspect(ref m, (double)BaseH / BaseW, Width - ClientSize.Width, Height - ClientSize.Height); } catch { }
            base.WndProc(ref m);
        }

        static IEnumerable<Control> AllControls(Control root)
        {
            foreach (Control c in root.Controls)
            {
                yield return c;
                foreach (var d in AllControls(c)) yield return d;
            }
        }
        static void ReFontAll(Control root)
        {
            foreach (Control c in root.Controls)
            {
                // A font of its own (not the one it takes from its parent)
                if (c.Parent != null && !ReferenceEquals(c.Font, c.Parent.Font)) c.Font = ReFont(c.Font);
                ReFontAll(c);
            }
        }

        public static T C<T>(int x, int y, int w, int h, string text = null) where T : Control, new()
        {
            var c = new T();
            c.SetBounds(S(x), S(y), S(w), S(h));
            if (text != null) c.Text = text;
            return c;
        }

        static Font HeadFont = UF("Segoe UI Semibold", 8.25f);

        void ModernList(ListView lv)
        {
            // No white frame; the column titles are drawn in the theme colors (the Windows ones stay dark grey)
            lv.BorderStyle = BorderStyle.None;
            lv.OwnerDraw = true;
            lv.DrawItem += (s, e) => e.DrawDefault = true;
            lv.DrawSubItem += (s, e) => e.DrawDefault = true;
            lv.DrawColumnHeader += (s, e) =>
            {
                var p = Pal ?? Draw.P;
                using (var b = new SolidBrush(p.Card)) e.Graphics.FillRectangle(b, e.Bounds);
                using (var pen = new Pen(p.Border))
                {
                    e.Graphics.DrawLine(pen, e.Bounds.Left, e.Bounds.Bottom - 1, e.Bounds.Right, e.Bounds.Bottom - 1);
                    if (e.ColumnIndex > 0) e.Graphics.DrawLine(pen, e.Bounds.Left, e.Bounds.Top + S(4), e.Bounds.Left, e.Bounds.Bottom - S(5));
                }
                var r = new Rectangle(e.Bounds.X + S(6), e.Bounds.Y, e.Bounds.Width - S(8), e.Bounds.Height);
                TextRenderer.DrawText(e.Graphics, e.Header.Text, HeadFont, r, p.Muted, Draw.Left);
            };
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
            f.Font = UF("Segoe UI", 9);
            return f;
        }

        // ============================================================
        //  Window
        // ============================================================
        public MainForm()
        {
            Text = "Timer " + Version + " by CanOnder";
            AutoScaleMode = AutoScaleMode.None;   // sizes are scaled by S
            ClientSize = new Size(S(BaseW), S(BaseH));
            FormBorderStyle = FormBorderStyle.Sizable;   // dragging the border makes everything bigger or smaller
            MaximizeBox = true;   // maximized: everything grows to fill the screen
            StartPosition = FormStartPosition.CenterScreen;
            Icon = AppIcon;
            Font = UF("Segoe UI", 9);
            KeyPreview = true;
            tips = new ToolTip { AutoPopDelay = 15000 };
            GroupFont = UF("Segoe UI Semibold", 7.5f);

            BuildPages();
            BuildTimerTab();
            BuildExtraTab();
            BuildStatsTab();
            BuildLogTab();
            BuildToolsTab();
            // About: the app icon, name and version on top, the text in a card under it
            picAbout = C<PictureBox>(14, 10, 48, 48);
            picAbout.SizeMode = PictureBoxSizeMode.Zoom;
            try { picAbout.Image = new Icon(AppIcon, S(48), S(48)).ToBitmap(); } catch { }
            lblAboutName = C<Label>(72, 6, 250, 34, "Timer");
            lblAboutName.Font = UF("Segoe UI Semibold", 18);
            lblAboutVer = C<Label>(74, 40, 250, 20, Version + "  by CanOnder");
            lnkSite = C<LinkLabel>(280, 40, 185, 20, "condertr.github.io/Timer");
            lnkSite.TextAlign = ContentAlignment.MiddleRight;
            lnkSite.LinkBehavior = LinkBehavior.HoverUnderline;
            lnkSite.LinkClicked += (s, e) => { try { Process.Start(Website); } catch { } };
            aboutCard = C<Tile>(10, 70, 455, 480);
            txtAbout = C<TextBox>(12, 10, 431, 460, "");
            txtAbout.Multiline = true; txtAbout.ReadOnly = true; txtAbout.ScrollBars = ScrollBars.Vertical;
            txtAbout.BorderStyle = BorderStyle.None;
            aboutCard.Controls.Add(txtAbout);
            tabAbout.Controls.AddRange(new Control[] { picAbout, lblAboutName, lblAboutVer, lnkSite, aboutCard });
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
            nav = new TableLayoutPanel { Dock = DockStyle.Top, Height = S(42), RowCount = 1, ColumnCount = tabs.TabPages.Count };
            nav.Padding = new Padding(S(6), S(5), S(6), S(3));
            NavFont = UF("Segoe UI", 8.75f);
            NavFontOn = UF("Segoe UI Semibold", 8.75f);
            for (int i = 0; i < tabs.TabPages.Count; i++)
            {
                nav.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f / tabs.TabPages.Count));
                var b = new NavButton
                {
                    Appearance = Appearance.Button, TextAlign = ContentAlignment.MiddleCenter,
                    AutoEllipsis = true, Dock = DockStyle.Fill, Margin = new Padding(S(1), 0, S(1), 0), TabStop = false, Tag = i, Font = NavFont
                };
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
            lblTime = C<Label>(10, 0, 455, 64, "00:00");
            lblTime.Font = UF("Segoe UI Semibold", 36);
            lblTime.TextAlign = ContentAlignment.MiddleCenter;
            btnMini = C<RoundButton>(405, 6, 60, 24, "Mini");
            btnFull = C<RoundButton>(320, 6, 80, 24, "");
            btnFull.AutoEllipsis = true;
            btnAddMin = C<RoundButton>(10, 6, 60, 24, "+1");
            btnAddMin.Visible = false;
            // A thin bar under the time fills up while a timer runs
            heroBar = C<ProgressPill>(118, 64, 240, 6);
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
                var qb = C<RoundButton>(qx, 44, 70, 26, "");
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
                var db = C<Chip>(dx, 56, 56, 26, "");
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
            lstLaps.Font = UF("Consolas", 9.5f);
            lstLaps.IntegralHeight = false;
            lstLaps.Visible = false;
            lblLapHint = C<Label>(5, 8, 430, 40, "");
            pnlStopwatch.Controls.AddRange(new Control[] { lstLaps, lblLapHint });

            pnlProcess = C<Panel>(8, 52, 440, 96);
            lblProc = C<Label>(5, 11, 80, 20, "");
            cmbProc = C<ComboBox>(88, 8, 240, 24);
            btnProcRefresh = C<RoundButton>(335, 7, 100, 26, "");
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
            btnHelper = C<RoundButton>(350, 275, 115, 26, "");

            chkSound = C<Toggle>(10, 310, 228, 22, ""); chkBeep = C<Toggle>(240, 310, 228, 22, "");
            chkTray = C<Toggle>(10, 334, 228, 22, ""); chkPopup = C<Toggle>(240, 334, 228, 22, "");
            foreach (var c in new[] { chkSound, chkBeep, chkTray, chkPopup }) c.AutoEllipsis = true;
            chkSound.Checked = true; chkBeep.Checked = true; chkPopup.Checked = true;

            grpProfile = C<GroupBox>(10, 362, 455, 58, "");
            cmbProfile = C<ComboBox>(10, 22, 235, 24);
            cmbProfile.DropDownStyle = ComboBoxStyle.DropDownList;
            btnSaveProfile = C<RoundButton>(252, 21, 100, 26, "");
            btnDelProfile = C<RoundButton>(357, 21, 88, 26, "");
            grpProfile.Controls.AddRange(new Control[] { cmbProfile, btnSaveProfile, btnDelProfile });

            btnStart = C<RoundButton>(10, 432, 110, 44, "");
            btnPause = C<RoundButton>(125, 432, 110, 44, "");
            btnLap = C<RoundButton>(240, 432, 110, 44, "");
            btnCancel = C<RoundButton>(355, 432, 110, 44, "");
            btnStart.Font = UF("Segoe UI", 10, FontStyle.Bold);
            foreach (var b in new[] { btnStart, btnPause, btnLap, btnCancel, btnHelper, btnSaveProfile, btnDelProfile, btnProcRefresh }) b.AutoEllipsis = true;
            lblKeys = C<Label>(10, 486, 455, 60, "");

            tabTimer.Controls.AddRange(new Control[] { btnMini, btnFull, btnAddMin, heroBar, lblTime, lblStatus, grpMode, lblCommand, cmbCommand, btnHelper,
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
            btnExAdd = C<RoundButton>(100, 108, 170, 30, "");
            btnExRemove = C<RoundButton>(280, 108, 120, 30, "");
            lvExtra = C<ListView>(10, 148, 455, 300);
            ModernList(lvExtra);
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
            lblStreak.Font = UF("Segoe UI", 8.5f);
            lblStreak.TextAlign = ContentAlignment.MiddleRight;
            lblStreak.AutoEllipsis = true;
            tabStats.Controls.AddRange(new Control[] { lblPeriod, cmbPeriod, lblStreak });
            // Six tiles: a big number and what it is
            for (int i = 0; i < 6; i++)
            {
                var t = C<Tile>(10 + (i % 3) * 153, 44 + (i / 3) * 84, 149, 78);
                var v = C<Label>(10, 8, 129, 32, "0");
                v.Font = UF("Segoe UI Semibold", 16);
                v.AutoEllipsis = true;
                var l = C<Label>(10, 40, 131, 34, "");
                l.Font = UF("Segoe UI", 8.25f);
                t.Controls.AddRange(new Control[] { v, l });
                tabStats.Controls.Add(t);
                StatTiles.Add(t);
                StatLabels[i] = l; StatValues[i] = v;
            }
            pnlChart = C<BufferedPanel>(10, 244, 455, 230);
            lblStatsNote = C<Label>(10, 670, 455, 34, "");
            cmbChart = C<ComboBox>(285, 216, 180, 24);
            cmbChart.DropDownStyle = ComboBoxStyle.DropDownList;
            lblSProfiles = C<Label>(10, 482, 300, 20, "");
            lblSProfiles.Font = UF("Segoe UI", 9, FontStyle.Bold);
            lvProfiles = C<ListView>(10, 504, 455, 120);
            ModernList(lvProfiles);
            lvProfiles.View = View.Details; lvProfiles.FullRowSelect = true; lvProfiles.HeaderStyle = ColumnHeaderStyle.Nonclickable;
            lvProfiles.Columns.Add("", S(255)); lvProfiles.Columns.Add("", S(80)); lvProfiles.Columns.Add("", S(95));
            btnCsv = C<RoundButton>(10, 632, 180, 30, "");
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
            txtLog.Font = UF("Consolas", 9);
            btnLogRefresh = C<RoundButton>(10, 514, 110, 30, "");
            btnLogClear = C<RoundButton>(130, 514, 120, 30, "");
            btnLogOpen = C<RoundButton>(260, 514, 160, 30, "");
            btnReport = C<RoundButton>(10, 550, 200, 30, "");
            tabLog.Controls.AddRange(new Control[] { lblLogInfo, cmbLogFilter, txtLog, btnLogRefresh, btnLogClear, btnLogOpen, btnReport });
        }

        Button ToolRow(int y)
        {
            var b = C<RoundButton>(10, y, 175, 34, "");
            b.AutoEllipsis = true;
            var l = C<Label>(195, y + 1, 270, 36, "");
            tabTools.Controls.AddRange(new Control[] { b, l });
            ToolHelp.Add(l);
            return b;
        }

        void BuildToolsTab()
        {
            btnAbort = ToolRow(8); btnRestore = ToolRow(50); btnFolder = ToolRow(92); btnDelete = ToolRow(134); btnInstall = ToolRow(176);

            grpSettings = C<GroupBox>(10, 218, 455, 316, "");
            lblLanguage = C<Label>(12, 26, 110, 20, "");
            cmbLanguage = C<ComboBox>(125, 23, 180, 24);
            cmbLanguage.DropDownStyle = ComboBoxStyle.DropDownList;
            cmbLanguage.Items.AddRange(Lang.Names);
            lblAccent = C<Label>(12, 56, 110, 20, "");
            cmbAccent = C<ComboBox>(125, 53, 180, 24);
            cmbAccent.DropDownStyle = ComboBoxStyle.DropDownList;
            chkDark = C<Toggle>(12, 84, 430, 22, "");
            chkGame = C<Toggle>(12, 108, 430, 22, ""); chkGame.Checked = true;
            chkAwake = C<Toggle>(12, 132, 430, 22, ""); chkAwake.Checked = true;
            chkWake = C<Toggle>(12, 156, 430, 22, ""); chkWake.Checked = true;
            chkLid = C<Toggle>(12, 180, 430, 22, "");
            lblVolume = C<Label>(12, 212, 110, 20, "");
            lblVolume.AutoEllipsis = true;
            trkVolume = C<TrackBar>(120, 202, 230, 34);
            trkVolume.AutoSize = false;
            trkVolume.Size = new Size(S(230), S(34));
            trkVolume.Minimum = 0; trkVolume.Maximum = 100; trkVolume.TickFrequency = 10; trkVolume.SmallChange = 5; trkVolume.LargeChange = 10;
            trkVolume.Value = 35;
            lblVolumeVal = C<Label>(355, 212, 60, 20, "35%");
            chkUpdates = C<Toggle>(12, 240, 430, 22, ""); chkUpdates.Checked = true;
            btnUpdate = C<RoundButton>(12, 270, 240, 30, "");
            btnUpdate.AutoEllipsis = true;
            foreach (var c in new[] { chkDark, chkGame, chkAwake, chkWake, chkLid, chkUpdates }) c.AutoEllipsis = true;
            grpSettings.Controls.AddRange(new Control[] { lblLanguage, cmbLanguage, lblAccent, cmbAccent, chkDark, chkGame, chkAwake, chkWake, chkLid, lblVolume, trkVolume, lblVolumeVal, chkUpdates, btnUpdate });

            grpMini = C<GroupBox>(10, 540, 455, 122, "");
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
            chkClickThrough = C<Toggle>(12, 88, 430, 26, "");
            chkClickThrough.AutoEllipsis = true;
            grpMini.Controls.AddRange(new Control[] { lblMiniSize, cmbMiniSize, lblOpacity, trkOpacity, lblOpacityVal, chkClickThrough });
            chkClickThrough.BringToFront();

            grpMore = C<GroupBox>(10, 668, 455, 186, "");
            chkStartup = C<Toggle>(12, 22, 430, 22, "");
            chkHotkeys = C<Toggle>(12, 46, 430, 22, "");
            lblMelody = C<Label>(12, 78, 110, 20, "");
            cmbMelody = C<ComboBox>(125, 75, 180, 24);
            cmbMelody.DropDownStyle = ComboBoxStyle.DropDownList;
            btnSoundFile = C<RoundButton>(312, 74, 130, 26, "");
            btnExport = C<RoundButton>(12, 108, 212, 30, ""); btnImport = C<RoundButton>(232, 108, 212, 30, "");
            btnUndoUpdate = C<RoundButton>(12, 144, 212, 30, ""); btnVersions = C<RoundButton>(232, 144, 212, 30, "");
            chkStartup.AutoEllipsis = true; chkHotkeys.AutoEllipsis = true; lblMelody.AutoEllipsis = true;
            foreach (var b in new[] { btnSoundFile, btnExport, btnImport, btnUndoUpdate, btnVersions }) b.AutoEllipsis = true;
            grpMore.Controls.AddRange(new Control[] { chkStartup, chkHotkeys, lblMelody, cmbMelody, btnSoundFile, btnExport, btnImport, btnUndoUpdate, btnVersions });

            grpAlerts = C<GroupBox>(10, 860, 455, 222, "");
            chkTop = C<Toggle>(12, 22, 430, 22, "");
            chkRepeat = C<Toggle>(12, 46, 430, 22, "");
            chkAskCancel = C<Toggle>(12, 70, 430, 22, ""); chkAskCancel.Checked = true;
            chkCloseTray = C<Toggle>(12, 94, 430, 22, "");
            lblWarn = C<Label>(12, 129, 280, 20, ""); nudWarn = Num(300, 126, 0, 120, 0);
            lblSnooze = C<Label>(12, 159, 280, 20, ""); nudSnooze = Num(300, 156, 0, 120, 5);
            lblGoal = C<Label>(12, 189, 280, 20, ""); nudGoal = Num(300, 186, 0, 1440, 0);
            foreach (var c in new[] { chkTop, chkRepeat, chkAskCancel, chkCloseTray }) c.AutoEllipsis = true;
            foreach (var c in new[] { lblWarn, lblSnooze, lblGoal }) c.AutoEllipsis = true;
            grpAlerts.Controls.AddRange(new Control[] { chkTop, chkRepeat, chkAskCancel, chkCloseTray, lblWarn, nudWarn, lblSnooze, nudSnooze, lblGoal, nudGoal });
            grpPhone = C<GroupBox>(10, 1246, 455, 150, "");
            chkPhone = C<Toggle>(12, 22, 430, 22, "");
            lblTopic = C<Label>(12, 56, 110, 20, "");
            txtTopic = C<TextBox>(125, 53, 220, 24);
            txtTopic.MaxLength = 64;
            btnPhoneTest = C<RoundButton>(350, 51, 92, 28, "");
            lblPhoneHelp = C<Label>(12, 86, 430, 34, "");
            lnkNtfy = new LinkLabel { Text = "ntfy.sh", AutoSize = true, Location = new Point(S(12), S(122)) };
            lnkNtfy.LinkClicked += (s, e) => { try { Process.Start("https://ntfy.sh/app"); } catch { } };
            chkPhone.AutoEllipsis = true; lblTopic.AutoEllipsis = true;
            grpPhone.Controls.AddRange(new Control[] { chkPhone, lblTopic, txtTopic, btnPhoneTest, lblPhoneHelp, lnkNtfy });
            grpLook = C<GroupBox>(10, 1088, 455, 152, "");
            lblUiSize = C<Label>(12, 26, 110, 20, "");
            cmbUiSize = C<ComboBox>(125, 23, 180, 24);
            cmbUiSize.DropDownStyle = ComboBoxStyle.DropDownList;
            lblFont = C<Label>(12, 56, 110, 20, "");
            cmbFont = C<ComboBox>(125, 53, 220, 24);
            cmbFont.DropDownStyle = ComboBoxStyle.DropDownList;
            lblFontSize = C<Label>(12, 86, 110, 20, "");
            cmbFontSize = C<ComboBox>(125, 83, 100, 24);
            cmbFontSize.DropDownStyle = ComboBoxStyle.DropDownList;
            foreach (int pt in FontSizes) cmbFontSize.Items.Add(pt + " pt");
            foreach (var l in new[] { lblUiSize, lblFont, lblFontSize }) l.AutoEllipsis = true;
            chkAutoTheme = C<Toggle>(12, 116, 430, 22, "");
            chkAutoTheme.AutoEllipsis = true;
            grpLook.Controls.AddRange(new Control[] { lblUiSize, cmbUiSize, lblFont, cmbFont, lblFontSize, cmbFontSize, chkAutoTheme });
            tabTools.Controls.AddRange(new Control[] { grpSettings, grpMini, grpMore, grpAlerts, grpLook, grpPhone });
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
            menuStart = trayMenu.Items.Add("Start");
            menuMini = trayMenu.Items.Add("Mini");
            menuFull = trayMenu.Items.Add("Full screen");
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
                    Back = Color.FromArgb(28, 28, 30), Fore = Color.FromArgb(242, 242, 242), Field = Color.FromArgb(54, 54, 58),
                    Button = Color.FromArgb(54, 54, 58), Border = Color.FromArgb(62, 62, 66), Hover = Color.FromArgb(66, 66, 70),
                    Press = Color.FromArgb(80, 80, 84), Nav = Color.FromArgb(20, 20, 22), Muted = Color.FromArgb(160, 160, 166),
                    Card = Color.FromArgb(40, 40, 43),
                    Danger = Color.FromArgb(255, 153, 164), Pause = Color.FromArgb(253, 214, 99), Warn = Color.FromArgb(255, 99, 99),
                    OnAccent = Color.FromArgb(20, 20, 20)
                };
            else
                Pal = new Palette
                {
                    Back = Color.FromArgb(242, 243, 245), Fore = Color.FromArgb(27, 27, 30), Field = Color.FromArgb(247, 247, 249),
                    Button = Color.FromArgb(247, 247, 249), Border = Color.FromArgb(221, 222, 226), Hover = Color.FromArgb(234, 235, 238),
                    Press = Color.FromArgb(222, 223, 227), Nav = Color.FromArgb(230, 231, 235), Muted = Color.FromArgb(100, 100, 108),
                    Card = Color.White,
                    Danger = Color.FromArgb(196, 43, 28), Pause = Color.FromArgb(157, 93, 0), Warn = Color.FromArgb(196, 43, 28),
                    OnAccent = Color.White
                };
            int[] a = Accents[Math.Max(0, Math.Min(AccentIndex, Accents.Length - 1))];
            Pal.Accent = Dark ? Color.FromArgb(a[3], a[4], a[5]) : Color.FromArgb(a[0], a[1], a[2]);
            // The mini window is always dark, so it uses the bright version
            AccentMini = Color.FromArgb(a[3], a[4], a[5]);
            Draw.P = Pal;
        }

        public void SetTitleTheme(Form f)
        {
            try { Native.DarkTitle(f.Handle, Dark); } catch { }
            // Windows 11: the title bar has the color of the page bar, so they look like one piece
            try { Native.CaptionColor(f.Handle, f == this ? Pal.Nav : Pal.Back, Pal.Fore, Pal.Border); } catch { }
        }

        public void SetControlTheme(Control root)
        {
            var p = Pal;
            // Things inside a card (group box or tile) get the card color
            var todo = new Stack<KeyValuePair<Control, bool>>();
            todo.Push(new KeyValuePair<Control, bool>(root, false));
            while (todo.Count > 0)
            {
                Control x = todo.Peek().Key;
                bool card = todo.Pop().Value || x is GroupBox || x is Tile;
                if (x is Form) SetTitleTheme((Form)x);
                // Scroll bars: the modern Windows ones, dark in the dark theme
                if ((x is TextBox && ((TextBox)x).Multiline) || x is TabPage || x is ListBox) Native.ModernScroll(x.Handle, Dark, false);
                else if (x is ListView) Native.ModernScroll(x.Handle, Dark, true);
                else if (x is ComboBox) Native.ModernCombo(x.Handle, Dark);
                if (x is TextBox && ((TextBox)x).BorderStyle == BorderStyle.None) x.BackColor = p.Card;
                else if (x is TextBox || x is ComboBox || x is NumericUpDown || x is ListBox || x is DateTimePicker || x is ListView) x.BackColor = p.Field;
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
                else if (x is LinkLabel) { x.BackColor = card ? p.Card : p.Back; ((LinkLabel)x).LinkColor = p.Accent; ((LinkLabel)x).ActiveLinkColor = p.Accent; }
                else if (!(x is NavButton)) x.BackColor = card ? p.Card : p.Back;
                x.ForeColor = p.Fore;
                foreach (Control c in x.Controls) todo.Push(new KeyValuePair<Control, bool>(c, card));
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
            // 9.1: a filled card with round corners; the title is a small heading inside it
            Graphics g = e.Graphics;
            g.Clear(Draw.ParentBack(s));
            Draw.Smooth(g);
            using (var path = Draw.Round(new RectangleF(0.5f, 0.5f, s.Width - 1.5f, s.Height - 1.5f), S(10)))
            using (var b = new SolidBrush(p.Card))
            using (var pen = new Pen(p.Border))
            {
                g.FillPath(b, path);
                g.DrawPath(pen, path);
            }
            if (!string.IsNullOrEmpty(s.Text))
                TextRenderer.DrawText(g, s.Text.ToUpper(CultureInfo.CurrentCulture), GroupFont, new Point(S(11), S(5)), p.Muted, TextFormatFlags.NoPrefix);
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
                bool on = tabs.SelectedIndex == i;
                if (b.Checked != on) b.Checked = on;
                b.BackColor = p.Nav;
                b.ForeColor = on ? p.Accent : p.Fore;
                b.Font = on ? NavFontOn : NavFont;
                b.Invalidate();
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
            foreach (var v in StatValues) v.ForeColor = Pal.Accent;
            foreach (var l in StatLabels) l.ForeColor = Pal.Muted;
            lblAboutVer.ForeColor = Pal.Muted;
            // Own controls draw with the theme colors: draw them again
            Invalidate(true);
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
            chkAutoTheme.Text = T("chkAutoTheme");
            grpPhone.Text = T("grpPhone"); chkPhone.Text = T("chkPhone"); lblTopic.Text = T("phoneTopic");
            btnPhoneTest.Text = T("phoneTest"); lblPhoneHelp.Text = T("phoneHelp"); menuStart.Text = T("trayStart");
            grpLook.Text = T("grpLook"); lblUiSize.Text = T("uiSize"); lblFont.Text = T("fontName"); lblFontSize.Text = T("fontSize");
            tips.SetToolTip(cmbUiSize, T("uiSizeTip")); tips.SetToolTip(lblUiSize, T("uiSizeTip"));
            SetComboItems(cmbUiSize, UiScales.Select(k => (int)Math.Round(k * 100) + "%"), 2);
            if (cmbFont.Items.Count == 0)
            {
                cmbFont.Items.Add(T("fontDefault"));
                try { foreach (var ff in FontFamily.Families) if (ff.IsStyleAvailable(FontStyle.Regular) && !ff.Name.StartsWith("@")) cmbFont.Items.Add(ff.Name); } catch { }
                cmbFont.SelectedIndex = 0;
            }
            else cmbFont.Items[0] = T("fontDefault");
            chkLid.Text = T("chkLid"); tips.SetToolTip(chkLid, T(Native.HasLid() ? "lidTip" : "lidNone"));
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
            menuFull.Text = T("fullScreen") + "  (F11)"; btnFull.Text = T("fullScreen");
            tips.SetToolTip(btnFull, T("fullScreen") + " (F11)");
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
