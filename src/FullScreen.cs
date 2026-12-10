// Timer - full screen mode (F11): the time as big as the screen
using System;
using System.Drawing;
using System.Windows.Forms;

namespace TimerApp
{
    partial class MainForm
    {
        Form full;
        Label fullTime, fullInfo, fullHint;
        Panel fullBar, fullFill;

        public void ShowFullScreen()
        {
            if (full != null && !full.IsDisposed) { CloseFullScreen(); return; }
            var screen = Screen.FromControl(this).Bounds;
            full = new Form
            {
                FormBorderStyle = FormBorderStyle.None, StartPosition = FormStartPosition.Manual, Bounds = screen,
                BackColor = Pal.Back, Icon = AppIcon, Text = "Timer", KeyPreview = true, ShowInTaskbar = true, AutoScaleMode = AutoScaleMode.None
            };
            fullInfo = new Label { Dock = DockStyle.Top, Height = screen.Height / 9, TextAlign = ContentAlignment.BottomCenter, ForeColor = Pal.Muted, AutoEllipsis = true,
                Font = new Font("Segoe UI", Math.Max(12, screen.Height / 40f), GraphicsUnit.Pixel) };
            fullHint = new Label { Dock = DockStyle.Bottom, Height = screen.Height / 16, TextAlign = ContentAlignment.MiddleCenter, ForeColor = Pal.Muted, Text = T("fullHint"),
                Font = new Font("Segoe UI", Math.Max(10, screen.Height / 70f), GraphicsUnit.Pixel) };
            fullBar = new Panel { Dock = DockStyle.Bottom, Height = Math.Max(4, screen.Height / 120), BackColor = Pal.Card };
            fullFill = new Panel { Dock = DockStyle.Left, Width = 0, BackColor = Pal.Accent };
            fullBar.Controls.Add(fullFill);
            fullTime = new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter, ForeColor = lblTime.ForeColor, Text = lblTime.Text, UseMnemonic = false };
            full.Controls.Add(fullTime);
            full.Controls.Add(fullInfo);
            full.Controls.Add(fullBar);
            full.Controls.Add(fullHint);
            full.KeyDown += (s, e) =>
            {
                var k = e.KeyCode;
                if (k == Keys.Escape || k == Keys.F11) CloseFullScreen();
                else if (k == Keys.Space || k == Keys.P) { if (btnPause.Enabled) SwitchPause(); else if (State == "idle") StartTimer(); }
                else if ((k == Keys.Add || k == Keys.Oemplus) && State != "idle") AddTimerTime(60);
                else if ((k == Keys.Subtract || k == Keys.OemMinus) && State != "idle") AddTimerTime(-60);
                else return;
                e.Handled = true; e.SuppressKeyPress = true;
            };
            fullTime.DoubleClick += (s, e) => CloseFullScreen();
            full.FormClosed += (s, e) => { full = null; Log.Write("INFO", "UI", "Full screen closed"); };
            full.Resize += (s, e) => FitFullFont();
            full.Show();
            full.Activate();
            FitFullFont();
            UpdateFullScreen(lblTime.Text, lblTime.ForeColor);
            Log.Write("INFO", "UI", "Full screen opened", new LD { { "screen", screen.Width + "x" + screen.Height }, { "state", State } });
        }

        public void CloseFullScreen()
        {
            if (full == null || full.IsDisposed) { full = null; return; }
            var f = full; full = null;
            f.Close();
            if (Visible) Activate();
        }

        // The biggest font with which "00:00:00" still fits
        void FitFullFont()
        {
            if (full == null || fullTime == null) return;
            int w = full.ClientSize.Width * 9 / 10, h = fullTime.Height * 9 / 10;
            if (w <= 0 || h <= 0) return;
            string sample = lblTime.Text.Length > 5 ? "00:00:00" : "00:00";
            float size = 100f;
            using (var probe = new Font(lblTime.Font.FontFamily, size, FontStyle.Bold, GraphicsUnit.Pixel))
            {
                var m = TextRenderer.MeasureText(sample, probe);
                size = Math.Max(20f, Math.Min(size * w / m.Width, size * h / m.Height));
            }
            if (fullTime.Font != null && Math.Abs(fullTime.Font.Size - size) < 1 && fullTime.Tag as string == sample) return;
            fullTime.Font = new Font(lblTime.Font.FontFamily, size, FontStyle.Bold, GraphicsUnit.Pixel);
            fullTime.Tag = sample;
        }

        void UpdateFullScreen(string text, Color color)
        {
            if (full == null || full.IsDisposed) return;
            bool longer = (text.Length > 5) != ((fullTime.Tag as string ?? "").Length > 5);
            fullTime.Text = text;
            fullTime.ForeColor = color;
            if (longer) FitFullFont();
            string info = State == "idle" ? lblStatus.Text : lblStatus.Text + (State == "paused" ? "  ·  " + T("pause") : "");
            if (fullInfo.Text != info) fullInfo.Text = info;
            double frac = TimerFraction();
            fullBar.Visible = frac >= 0;
            if (frac >= 0) fullFill.Width = (int)(fullBar.ClientSize.Width * frac);
        }
    }
}
