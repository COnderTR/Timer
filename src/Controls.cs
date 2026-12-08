// ============================================================
//  Timer by CanOnder - own controls of the 9.1 design:
//  rounded buttons, switches, day chips, the page bar, cards,
//  the progress bar under the time
// ============================================================
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace TimerApp
{
    static class Draw
    {
        // The colors of the theme now in use (set by MainForm.SetPalette)
        public static Palette P = new Palette
        {
            Back = SystemColors.Control, Fore = SystemColors.ControlText, Field = SystemColors.Window, Button = SystemColors.Control,
            Border = SystemColors.ControlDark, Hover = SystemColors.ControlLight, Press = SystemColors.ControlDark, Nav = SystemColors.Control,
            Accent = Color.Teal, Muted = SystemColors.GrayText, Card = SystemColors.Window, OnAccent = Color.White
        };

        public static GraphicsPath Round(RectangleF r, float radius)
        {
            var path = new GraphicsPath();
            float d = Math.Min(radius * 2, Math.Min(r.Width, r.Height));
            if (d <= 1) { path.AddRectangle(r); return path; }
            path.AddArc(r.X, r.Y, d, d, 180, 90);
            path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        public static Color Mix(Color a, Color b, double t)
        {
            t = Math.Max(0, Math.Min(1, t));
            return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
        }

        public static Color ParentBack(Control c) { return c.Parent != null ? c.Parent.BackColor : P.Back; }

        public static void Smooth(Graphics g)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        }

        public const TextFormatFlags Center = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix;
        public const TextFormatFlags Left = TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix;
    }

    // A button with round corners; colors come from BackColor and FlatAppearance (set by the theme)
    class RoundButton : Button
    {
        bool hover, down;

        public RoundButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
        }

        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; down = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; Invalidate(); } base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Draw.ParentBack(this));
            Draw.Smooth(g);
            Color fill = BackColor;
            if (Enabled && down) fill = FlatAppearance.MouseDownBackColor.IsEmpty ? BackColor : FlatAppearance.MouseDownBackColor;
            else if (Enabled && hover) fill = FlatAppearance.MouseOverBackColor.IsEmpty ? BackColor : FlatAppearance.MouseOverBackColor;
            var r = new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f);
            using (var path = Draw.Round(r, MainForm.S(7)))
            using (var b = new SolidBrush(fill))
            using (var pen = new Pen(Focused && ShowFocusCues ? Draw.P.Accent : FlatAppearance.BorderColor))
            {
                g.FillPath(b, path);
                if (FlatAppearance.BorderSize > 0) g.DrawPath(pen, path);
            }
            Color text = Enabled ? ForeColor : Draw.Mix(fill, ForeColor, 0.45);
            var tr = new Rectangle(MainForm.S(4), 0, Width - MainForm.S(8), Height);
            TextRenderer.DrawText(g, Text, Font, tr, text, Draw.Center);
        }
    }

    // A switch instead of a check box: the knob slides when it changes
    class Toggle : CheckBox
    {
        float pos;          // 0 = off, 1 = on (moves while it slides)
        Timer anim;
        bool hover;

        public Toggle()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
        }

        protected override void OnCheckedChanged(EventArgs e)
        {
            base.OnCheckedChanged(e);
            if (!IsHandleCreated || !Visible) { pos = Checked ? 1 : 0; Invalidate(); return; }
            if (anim == null)
            {
                anim = new Timer { Interval = 15 };
                anim.Tick += (s, a) =>
                {
                    float target = Checked ? 1 : 0;
                    pos += (target - pos) * 0.35f;
                    if (Math.Abs(target - pos) < 0.02f) { pos = target; anim.Stop(); }
                    Invalidate();
                };
            }
            anim.Start();
        }

        protected override void OnHandleCreated(EventArgs e) { pos = Checked ? 1 : 0; base.OnHandleCreated(e); }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
        protected override void Dispose(bool disposing) { if (disposing && anim != null) anim.Dispose(); base.Dispose(disposing); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            Draw.Smooth(g);
            var p = Draw.P;
            int w = MainForm.S(34), h = MainForm.S(18);
            float y = (Height - h) / 2f;
            var pill = new RectangleF(1, y, w, h);
            Color on = p.Accent, off = hover && Enabled ? p.Fore : p.Muted;
            Color track = Draw.Mix(BackColor, on, pos);
            if (!Enabled) { track = Draw.Mix(BackColor, track, 0.5); off = Draw.Mix(BackColor, off, 0.5); }
            using (var path = Draw.Round(pill, h / 2f))
            {
                using (var b = new SolidBrush(track)) g.FillPath(b, path);
                using (var pen = new Pen(Draw.Mix(off, on, pos), 1.2f)) g.DrawPath(pen, path);
                if (Focused && ShowFocusCues)
                    using (var ring = Draw.Round(new RectangleF(pill.X - 2, pill.Y - 2, pill.Width + 4, pill.Height + 4), h / 2f + 2))
                    using (var fp = new Pen(p.Accent)) g.DrawPath(fp, ring);
            }
            float k = h - MainForm.S(8) + (hover && Enabled ? 2 : 0);
            float kx = pill.X + MainForm.S(4) + (w - MainForm.S(8) - k) * pos;
            using (var kb = new SolidBrush(Draw.Mix(off, p.OnAccent, pos)))
                g.FillEllipse(kb, kx, y + (h - k) / 2f, k, k);
            var tr = new Rectangle(w + MainForm.S(9), 0, Width - w - MainForm.S(9), Height);
            TextRenderer.DrawText(g, Text, Font, tr, Enabled ? ForeColor : p.Muted, Draw.Left);
        }
    }

    // A round chip that can be on or off (the days of "At a time")
    class Chip : CheckBox
    {
        bool hover;

        public Chip()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
        }

        protected override void OnCheckedChanged(EventArgs e) { Invalidate(); base.OnCheckedChanged(e); }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            Draw.Smooth(g);
            var p = Draw.P;
            var r = new RectangleF(1, 1, Width - 3, Height - 3);
            Color fill = Checked ? p.Accent : (hover ? p.Hover : p.Field);
            using (var path = Draw.Round(r, r.Height / 2))
            using (var b = new SolidBrush(fill))
            using (var pen = new Pen(Checked ? p.Accent : (Focused && ShowFocusCues ? p.Accent : p.Border)))
            {
                g.FillPath(b, path);
                g.DrawPath(pen, path);
            }
            TextRenderer.DrawText(g, Text, Font, Rectangle.Round(r), Checked ? p.OnAccent : ForeColor, Draw.Center);
        }
    }

    // One button of the page bar: the open page is a rounded tab with an accent line
    class NavButton : RadioButton
    {
        bool hover;

        public NavButton()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Cursor = Cursors.Hand;
        }

        protected override void OnCheckedChanged(EventArgs e) { Invalidate(); base.OnCheckedChanged(e); }
        protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            var p = Draw.P;
            g.Clear(p.Nav);
            Draw.Smooth(g);
            var r = new RectangleF(1, 1, Width - 2, Height - 2);
            if (Checked || hover)
                using (var path = Draw.Round(r, MainForm.S(8)))
                using (var b = new SolidBrush(Checked ? p.Back : p.Hover)) g.FillPath(b, path);
            if (Checked)
            {
                float lw = Math.Min(MainForm.S(22), Width / 3f), lh = MainForm.S(3);
                using (var path = Draw.Round(new RectangleF((Width - lw) / 2, Height - lh - MainForm.S(2), lw, lh), lh / 2))
                using (var b = new SolidBrush(p.Accent)) g.FillPath(b, path);
            }
            var tr = new Rectangle(MainForm.S(2), 0, Width - MainForm.S(4), Height - MainForm.S(2));
            TextRenderer.DrawText(g, Text, Font, tr, ForeColor, Draw.Center);
        }
    }

    // A rounded card (the statistics tiles, About)
    class Tile : Panel
    {
        public Tile()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Draw.ParentBack(this));
            Draw.Smooth(g);
            using (var path = Draw.Round(new RectangleF(0.5f, 0.5f, Width - 1.5f, Height - 1.5f), MainForm.S(10)))
            using (var b = new SolidBrush(BackColor))
            using (var pen = new Pen(Draw.P.Border))
            {
                g.FillPath(b, path);
                g.DrawPath(pen, path);
            }
        }
    }

    // The thin bar under the big time: how much of the timer is done
    class ProgressPill : Control
    {
        double value = -1;

        public ProgressPill()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        }

        // -1 = nothing to show
        public double Value
        {
            get { return value; }
            set
            {
                double v = value < 0 ? -1 : Math.Min(1, value);
                if (Math.Abs(v - this.value) < 0.0005) return;
                this.value = v;
                Invalidate();
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(Draw.ParentBack(this));
            if (value < 0) return;
            Draw.Smooth(g);
            var p = Draw.P;
            var r = new RectangleF(0, 0, Width - 1, Height - 1);
            using (var path = Draw.Round(r, r.Height / 2))
            using (var b = new SolidBrush(p.Border)) g.FillPath(b, path);
            float w = (float)(r.Width * value);
            if (w < r.Height) w = Math.Min(r.Width, r.Height);
            var fr = new RectangleF(0, 0, w, r.Height);
            using (var path = Draw.Round(fr, r.Height / 2))
            using (var b = new LinearGradientBrush(new RectangleF(0, 0, r.Width + 1, r.Height + 1), Draw.Mix(p.Accent, p.Back, 0.35), p.Accent, LinearGradientMode.Horizontal))
                g.FillPath(b, path);
        }
    }
}
