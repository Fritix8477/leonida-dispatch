// Leonida Patrol Launcher: one self-contained, custom-drawn window.
// The mod files and the logo are embedded. Finds the VISE folder, installs or
// removes the mod, sets the vise.ini values it needs and starts the game runner.
// Silent use: LeonidaPatrolLauncher.exe -Target "D:\Game" [-Uninstall]
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class Theme
{
    public static readonly Color Bg = Color.FromArgb(12, 14, 26);
    public static readonly Color Panel = Color.FromArgb(20, 22, 38);
    public static readonly Color Border = Color.FromArgb(42, 46, 76);
    public static readonly Color Text = Color.FromArgb(236, 238, 248);
    public static readonly Color Muted = Color.FromArgb(146, 152, 184);
    public static readonly Color Blue = Color.FromArgb(70, 120, 255);
    public static readonly Color Pink = Color.FromArgb(255, 58, 158);
    public static readonly Color Red = Color.FromArgb(240, 70, 84);
    public static readonly Color Green = Color.FromArgb(61, 214, 140);

    public static GraphicsPath Round(RectangleF r, float rad)
    {
        float d = rad * 2;
        var p = new GraphicsPath();
        p.AddArc(r.X, r.Y, d, d, 180, 90);
        p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    // App icon: dark neon tile with an italic "LP" (L white, P pink) and a pink underline.
    public static Bitmap TileBitmap(int size)
    {
        var bmp = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            var r = new RectangleF(size * 0.03f, size * 0.03f, size * 0.94f, size * 0.94f);
            using (var p = Round(r, size * 0.2f))
            {
                using (var b = new LinearGradientBrush(r, Color.FromArgb(20, 30, 84), Color.FromArgb(84, 18, 92), 60f)) g.FillPath(b, p);
                using (var pen = new Pen(Color.FromArgb(200, Pink), Math.Max(1f, size * 0.035f))) g.DrawPath(pen, p);
            }
            Bitmap emblem = null;
            try { using (var rs = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon.png")) if (rs != null) emblem = new Bitmap(rs); } catch { }
            if (emblem != null)
            {
                // the star of the logo, cut out by the build script
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                using (var p = Round(r, size * 0.2f))
                {
                    g.SetClip(p);
                    g.DrawImage(emblem, r);
                    g.ResetClip();
                    using (var pen = new Pen(Color.FromArgb(200, Pink), Math.Max(1f, size * 0.035f))) g.DrawPath(pen, p);
                }
                emblem.Dispose();
                return bmp;
            }
            using (var f = new Font("Segoe UI Black", size * 0.46f, FontStyle.Italic, GraphicsUnit.Pixel))
            {
                var sf = StringFormat.GenericTypographic;
                float wl = g.MeasureString("L", f, 9999, sf).Width, wp = g.MeasureString("P", f, 9999, sf).Width;
                float x = (size - (wl + wp)) / 2f - size * 0.01f, y = size * 0.16f;
                using (var b = new SolidBrush(Color.FromArgb(240, 244, 255))) g.DrawString("L", f, b, x, y, sf);
                using (var b = new SolidBrush(Pink)) g.DrawString("P", f, b, x + wl - size * 0.02f, y, sf);
            }
            using (var pen = new Pen(Pink, Math.Max(1.2f, size * 0.045f)) { StartCap = LineCap.Round, EndCap = LineCap.Round })
                g.DrawLine(pen, size * 0.2f, size * 0.8f, size * 0.8f, size * 0.74f);
        }
        return bmp;
    }

    public static void MakeIcon(string path)
    {
        int[] sizes = { 16, 32, 48, 64, 128, 256 };
        var pngs = new List<byte[]>();
        foreach (int s in sizes)
            using (var bmp = TileBitmap(s))
            using (var ms = new MemoryStream()) { bmp.Save(ms, System.Drawing.Imaging.ImageFormat.Png); pngs.Add(ms.ToArray()); }
        using (var fs = File.Create(path))
        using (var w = new BinaryWriter(fs))
        {
            w.Write((short)0); w.Write((short)1); w.Write((short)sizes.Length);
            int offset = 6 + 16 * sizes.Length;
            for (int i = 0; i < sizes.Length; i++)
            {
                byte b = (byte)(sizes[i] == 256 ? 0 : sizes[i]);
                w.Write(b); w.Write(b);
                w.Write((byte)0); w.Write((byte)0); w.Write((short)1); w.Write((short)32);
                w.Write(pngs[i].Length); w.Write(offset);
                offset += pngs[i].Length;
            }
            foreach (var bytes in pngs) w.Write(bytes);
        }
    }
}

// Custom-drawn button with hover / pressed / disabled / keyboard-focus states.
class PBtn : Control
{
    public enum K { Primary, Secondary, Accent, Minimize, Close }
    public K Kind = K.Secondary;
    bool hot, down;

    public PBtn()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
            | ControlStyles.Selectable | ControlStyles.SupportsTransparentBackColor | ControlStyles.StandardClick, true);
        BackColor = Color.Transparent;
        Cursor = Cursors.Hand;
        TabStop = true;
    }
    protected override void OnMouseEnter(EventArgs e) { hot = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; down = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { down = true; Focus(); Invalidate(); } base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { OnClick(EventArgs.Empty); e.Handled = true; }
        base.OnKeyDown(e);
    }

    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        var r = new RectangleF(1, 1, Width - 3, Height - 3);
        bool chrome = Kind == K.Minimize || Kind == K.Close;
        float rad = chrome ? 8 : 11;
        using (var path = Theme.Round(r, rad))
        {
            Color textCol = Theme.Text;
            if (!Enabled)
            {
                using (var b = new SolidBrush(Color.FromArgb(28, 30, 48))) g.FillPath(b, path);
                using (var p = new Pen(Color.FromArgb(44, 48, 74))) g.DrawPath(p, path);
                textCol = Color.FromArgb(104, 110, 140);
            }
            else if (Kind == K.Primary)
            {
                Color top = down ? Color.FromArgb(190, 30, 120) : hot ? Color.FromArgb(255, 96, 184) : Color.FromArgb(255, 58, 158);
                Color bot = down ? Color.FromArgb(110, 24, 120) : hot ? Color.FromArgb(150, 50, 220) : Color.FromArgb(120, 50, 230);
                if (hot && !down)
                    for (int i = 4; i >= 1; i--)
                        using (var gp = Theme.Round(new RectangleF(r.X - i * 1.5f, r.Y - i * 1.5f, r.Width + i * 3, r.Height + i * 3), rad + i))
                        using (var gb = new SolidBrush(Color.FromArgb(16, 255, 70, 170))) g.FillPath(gb, gp);
                using (var b = new LinearGradientBrush(new RectangleF(0, 0, Width, Height), top, bot, 0f)) g.FillPath(b, path);
                using (var p = new Pen(Color.FromArgb(90, 255, 255, 255))) g.DrawPath(p, path);
            }
            else if (Kind == K.Accent)
            {
                int a = down ? 70 : hot ? 52 : 26;
                using (var b = new SolidBrush(Color.FromArgb(a, Theme.Blue))) g.FillPath(b, path);
                using (var p = new Pen(Theme.Blue, 1.5f)) g.DrawPath(p, path);
                textCol = Color.FromArgb(150, 185, 255);
            }
            else if (Kind == K.Close)
            {
                if (hot) using (var b = new SolidBrush(down ? Color.FromArgb(180, 50, 60) : Theme.Red)) g.FillPath(b, path);
            }
            else if (Kind == K.Minimize)
            {
                if (hot) using (var b = new SolidBrush(Color.FromArgb(down ? 60 : 40, 255, 255, 255))) g.FillPath(b, path);
            }
            else
            {
                using (var b = new SolidBrush(down ? Color.FromArgb(34, 38, 62) : hot ? Color.FromArgb(40, 44, 72) : Color.FromArgb(26, 29, 48))) g.FillPath(b, path);
                using (var p = new Pen(hot ? Color.FromArgb(100, 108, 160) : Theme.Border)) g.DrawPath(p, path);
            }
            if (Focused && Enabled && ShowFocusCues)
                using (var fp = new Pen(Color.FromArgb(200, 255, 255, 255), 1.5f) { DashStyle = DashStyle.Dot })
                using (var fpath = Theme.Round(new RectangleF(r.X + 3, r.Y + 3, r.Width - 6, r.Height - 6), rad - 2)) g.DrawPath(fp, fpath);

            if (chrome)
            {
                using (var pen = new Pen(Color.FromArgb(hot ? 255 : 190, 236, 238, 248), 1.6f))
                {
                    float cx = Width / 2f, cy = Height / 2f;
                    if (Kind == K.Close) { g.DrawLine(pen, cx - 5, cy - 5, cx + 5, cy + 5); g.DrawLine(pen, cx - 5, cy + 5, cx + 5, cy - 5); }
                    else g.DrawLine(pen, cx - 5, cy + 3, cx + 5, cy + 3);
                }
            }
            else
            {
                var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
                using (var b = new SolidBrush(textCol)) g.DrawString(Text, Font, b, new RectangleF(0, down ? 1 : 0, Width, Height), sf);
            }
        }
    }
}

class Chip : Control
{
    public Color Tone = Theme.Muted;
    public Chip()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
    }
    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        var r = new RectangleF(0.5f, 0.5f, Width - 2, Height - 2);
        using (var p = Theme.Round(r, Height / 2f - 1))
        {
            using (var b = new SolidBrush(Color.FromArgb(34, Tone))) g.FillPath(b, p);
            using (var pen = new Pen(Color.FromArgb(110, Tone))) g.DrawPath(pen, p);
        }
        using (var b = new SolidBrush(Tone)) g.FillEllipse(b, 11, Height / 2f - 4, 8, 8);
        using (var b = new SolidBrush(Tone)) g.DrawString(Text, Font, b, 26, (Height - Font.Height) / 2f);
    }
}

class PBar : Control
{
    float val;
    public float Value { get { return val; } set { val = Math.Max(0, Math.Min(1, value)); Invalidate(); } }
    public PBar()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.SupportsTransparentBackColor, true);
        BackColor = Color.Transparent;
    }
    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var r = new RectangleF(0, 0, Width - 1, Height - 1);
        using (var p = Theme.Round(r, Height / 2f)) using (var b = new SolidBrush(Color.FromArgb(28, 30, 50))) g.FillPath(b, p);
        if (val > 0.001f)
        {
            var f = new RectangleF(0, 0, Math.Max(Height, (Width - 1) * val), Height - 1);
            using (var p = Theme.Round(f, Height / 2f))
            using (var b = new LinearGradientBrush(new RectangleF(0, 0, Math.Max(2, Width), Height), Theme.Blue, Theme.Pink, 0f)) g.FillPath(b, p);
        }
    }
}

// ---- launcher pages -------------------------------------------------------------------------------

class DPanel : Panel
{
    public DPanel()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        BackColor = Theme.Bg;
    }
}

// One row of the settings page: an on/off switch, or a pill that cycles through a few choices.
class SettingRow : Control
{
    public string Title = "", Desc = "";
    public bool IsToggle = true, On;
    public string[] Choices;
    public int Idx;
    public event EventHandler Changed;
    bool hot;
    public SettingRow()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable, true);
        Cursor = Cursors.Hand; TabStop = true; BackColor = Theme.Bg;
    }
    void Flip(int dir)
    {
        if (!Enabled) return;
        if (IsToggle) On = !On;
        else if (Choices != null && Choices.Length > 0) Idx = (Idx + dir + Choices.Length) % Choices.Length;
        Invalidate();
        if (Changed != null) Changed(this, EventArgs.Empty);
    }
    protected override void OnMouseEnter(EventArgs e) { hot = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left) Flip(1); else if (e.Button == MouseButtons.Right) Flip(-1);
        base.OnMouseUp(e);
    }
    protected override bool IsInputKey(Keys k) { return k == Keys.Enter || k == Keys.Space || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { Flip(1); e.Handled = true; }
        base.OnKeyDown(e);
    }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        var r = new RectangleF(0.5f, 0.5f, Width - 2, Height - 2);
        using (var p = Theme.Round(r, 10))
        {
            using (var b = new SolidBrush(hot && Enabled ? Color.FromArgb(24, 27, 48) : Theme.Panel)) g.FillPath(b, p);
            using (var pen = new Pen(Focused && ShowFocusCues ? Theme.Blue : Theme.Border)) g.DrawPath(pen, p);
        }
        Color tc = Enabled ? Theme.Text : Color.FromArgb(104, 110, 140);
        using (var f = new Font("Segoe UI Semibold", 10.5f)) using (var b = new SolidBrush(tc)) g.DrawString(Title, f, b, 16, 6);
        using (var f = new Font("Segoe UI", 8.5f)) using (var b = new SolidBrush(Theme.Muted)) g.DrawString(Desc, f, b, 16, 25);
        if (IsToggle)
        {
            var t = new RectangleF(Width - 70, (Height - 24) / 2f, 46, 24);
            using (var p = Theme.Round(t, 12))
            {
                if (On && Enabled)
                    using (var b = new LinearGradientBrush(t, Theme.Pink, Color.FromArgb(124, 77, 255), 0f)) g.FillPath(b, p);
                else using (var b = new SolidBrush(Color.FromArgb(38, 42, 70))) g.FillPath(b, p);
            }
            float kx = On ? t.Right - 21 : t.X + 3;
            using (var b = new SolidBrush(Enabled ? Color.White : Color.FromArgb(120, 126, 156))) g.FillEllipse(b, kx, t.Y + 3, 18, 18);
        }
        else
        {
            string txt = Choices != null && Choices.Length > 0 ? Choices[Idx] : "";
            using (var f = new Font("Segoe UI Semibold", 9.5f))
            {
                var sz = g.MeasureString(txt, f);
                var t = new RectangleF(Width - 30 - sz.Width - 22, (Height - 26) / 2f, sz.Width + 22, 26);
                using (var p = Theme.Round(t, 13))
                {
                    using (var b = new SolidBrush(Color.FromArgb(40, Theme.Blue))) g.FillPath(b, p);
                    using (var pen = new Pen(Color.FromArgb(150, Theme.Blue))) g.DrawPath(pen, p);
                }
                using (var b = new SolidBrush(Color.FromArgb(170, 198, 255))) g.DrawString(txt, f, b, t.X + 11, t.Y + 4);
            }
        }
    }
}

// One row of the controls page: the action, a key cap you click to re-map, and the (fixed) controller button.
class KeyRow : Control
{
    public string Title = "", Pad = "", Default = "", Binding = "", Note = "";
    public bool Listening, Conflict;
    public event EventHandler Changed;
    bool hot;
    public KeyRow()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable, true);
        Cursor = Cursors.Hand; TabStop = true; BackColor = Theme.Bg;
    }
    public static string KeyName(Keys k)
    {
        if (k >= Keys.A && k <= Keys.Z) return k.ToString();
        if (k >= Keys.D0 && k <= Keys.D9) return ((char)('0' + (k - Keys.D0))).ToString();
        if (k >= Keys.F1 && k <= Keys.F12) return k.ToString();
        if (k >= Keys.NumPad0 && k <= Keys.NumPad9) return "NUMPAD" + (k - Keys.NumPad0);
        return null;
    }
    void SetBinding(string b) { Binding = b; Listening = false; Note = ""; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
    public void ResetToDefault() { SetBinding(Default); }
    protected override void OnMouseEnter(EventArgs e) { hot = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left) { Listening = true; Note = ""; Focus(); Invalidate(); }
        else if (e.Button == MouseButtons.Right) ResetToDefault();
        base.OnMouseUp(e);
    }
    protected override void OnLostFocus(EventArgs e) { Listening = false; Invalidate(); base.OnLostFocus(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override bool IsInputKey(Keys k) { return Listening || base.IsInputKey(k); }
    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (!Listening)
        {
            if (keyData == Keys.Enter || keyData == Keys.Space) { Listening = true; Note = ""; Invalidate(); return true; }
            return base.ProcessCmdKey(ref msg, keyData);
        }
        Keys key = keyData & Keys.KeyCode, mods = keyData & Keys.Modifiers;
        if (key == Keys.ControlKey || key == Keys.ShiftKey || key == Keys.Menu || key == Keys.LMenu || key == Keys.RMenu) return true; // wait for the real key
        if (key == Keys.Escape) { Listening = false; Note = ""; Invalidate(); return true; }
        if (key == Keys.F4) { Note = "F4 opens the VISE menu"; Invalidate(); return true; }
        string name = KeyName(key);
        if (name == null) { Note = "Use a letter, digit, F-key or numpad key"; Invalidate(); return true; }
        string b = "";
        if ((mods & Keys.Control) != 0) b += "Ctrl+";
        if ((mods & Keys.Shift) != 0) b += "Shift+";
        if ((mods & Keys.Alt) != 0) b += "Alt+";
        SetBinding(b + name);
        return true;
    }
    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        var r = new RectangleF(0.5f, 0.5f, Width - 2, Height - 2);
        using (var p = Theme.Round(r, 10))
        {
            using (var b = new SolidBrush(hot ? Color.FromArgb(24, 27, 48) : Theme.Panel)) g.FillPath(b, p);
            using (var pen = new Pen(Focused && ShowFocusCues ? Theme.Blue : Theme.Border)) g.DrawPath(pen, p);
        }
        using (var f = new Font("Segoe UI Semibold", 10.5f)) using (var b = new SolidBrush(Theme.Text)) g.DrawString(Title, f, b, 16, 11);
        var cap = new RectangleF(300, 7, 190, 28);
        Color tone = Listening ? Theme.Pink : Conflict ? Theme.Red : Theme.Blue;
        using (var p = Theme.Round(cap, 8))
        {
            using (var b = new SolidBrush(Color.FromArgb(Listening ? 50 : 30, tone))) g.FillPath(b, p);
            using (var pen = new Pen(Color.FromArgb(Listening || Conflict ? 255 : 150, tone), Listening ? 1.6f : 1f)) g.DrawPath(pen, p);
        }
        string txt = Listening ? (Note.Length > 0 ? Note : "PRESS A KEY ...") : Binding;
        using (var f = new Font("Segoe UI Semibold", Listening && Note.Length > 0 ? 8f : 10f))
        using (var b = new SolidBrush(Listening ? Color.FromArgb(255, 150, 205) : Conflict ? Color.FromArgb(255, 150, 160) : Color.FromArgb(200, 218, 255)))
        {
            var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
            g.DrawString(txt, f, b, cap, sf);
        }
        using (var f = new Font("Segoe UI", 9f)) using (var b = new SolidBrush(Theme.Muted)) g.DrawString(Pad, f, b, 512, 13);
    }
}

// Reads and edits the mod's saved-data file (top-level keys only) without touching any other value.
class StoreFile
{
    public List<KeyValuePair<string, string>> Items = new List<KeyValuePair<string, string>>();

    public static StoreFile Load(string path)
    {
        var s = new StoreFile();
        string t;
        try { t = File.Exists(path) ? File.ReadAllText(path, Encoding.UTF8) : ""; } catch { return null; }
        if (t.Trim().Length == 0) return s;
        int i = 0;
        Func<bool> ws = () => { while (i < t.Length && char.IsWhiteSpace(t[i])) i++; return i < t.Length; };
        if (!ws() || t[i] != '{') return null;
        i++;
        while (true)
        {
            if (!ws()) return null;
            if (t[i] == '}') break;
            if (t[i] == ',') { i++; continue; }
            if (t[i] != '"') return null;
            int ks = ++i;
            while (i < t.Length && t[i] != '"') { if (t[i] == '\\') i++; i++; }
            if (i >= t.Length) return null;
            string key = t.Substring(ks, i - ks);
            i++;
            if (!ws() || t[i] != ':') return null;
            i++; ws();
            int vs = i, depth = 0; bool str = false;
            while (i < t.Length)
            {
                char c = t[i];
                if (str) { if (c == '\\') i++; else if (c == '"') str = false; }
                else if (c == '"') str = true;
                else if (c == '{' || c == '[') depth++;
                else if (c == '}' || c == ']') { if (depth == 0) break; depth--; }
                else if (c == ',' && depth == 0) break;
                i++;
            }
            if (i >= t.Length) return null;
            s.Items.Add(new KeyValuePair<string, string>(key, t.Substring(vs, i - vs).Trim()));
        }
        return s;
    }

    public string Get(string key)
    {
        foreach (var kv in Items) if (kv.Key == key) return kv.Value;
        return null;
    }

    public void Set(string key, string raw)
    {
        for (int i = 0; i < Items.Count; i++)
            if (Items[i].Key == key) { Items[i] = new KeyValuePair<string, string>(key, raw); return; }
        Items.Add(new KeyValuePair<string, string>(key, raw));
    }

    public void Save(string path)
    {
        var sb = new StringBuilder("{");
        for (int i = 0; i < Items.Count; i++)
        {
            if (i > 0) sb.Append(',');
            sb.Append('"').Append(Items[i].Key).Append("\":").Append(Items[i].Value);
        }
        sb.Append('}');
        Directory.CreateDirectory(Path.GetDirectoryName(path));
        string tmp = path + ".tmp";
        File.WriteAllText(tmp, sb.ToString(), new UTF8Encoding(false));
        if (File.Exists(path)) File.Copy(path, path + ".bak", true);
        File.Copy(tmp, path, true);
        File.Delete(tmp);
    }
}

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        string target = null, icon = null, inst = null; bool un = false;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i].Equals("-Target", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) target = args[++i];
            else if (args[i].Equals("-Uninstall", StringComparison.OrdinalIgnoreCase)) un = true;
            else if (args[i].Equals("--install", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) inst = args[++i];
            else if (args[i].Equals("--make-icon", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) icon = args[++i];
        }
        if (icon != null) { Theme.MakeIcon(icon); return; }
        if (target != null)
        {
            var f = new MainForm();
            Environment.Exit(f.RunSilent(target, un));
        }
        MainForm.PendingInstall = inst;
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new MainForm());
    }
}

class MainForm : Form
{
    const string Version = "@VERSION@";
    public static string PendingInstall;
    const int HeroH = 170, SideW = 208, PageW = 752, WinW = 960, WinH = 680;
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, int w, int l);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr h, string app, string list);

    ComboBox folders = new ComboBox();
    PBtn btnSearch = new PBtn(), btnBrowse = new PBtn(), btnInstall = new PBtn(), btnRemove = new PBtn(),
        btnStart = new PBtn(), btnLog = new PBtn(), btnCheck = new PBtn();
    Chip chip = new Chip();
    PBar bar = new PBar();
    TextBox log = new TextBox();
    System.Windows.Forms.Timer anim = new System.Windows.Forms.Timer();
    Stopwatch clock = Stopwatch.StartNew();
    Font fSub, fLabel, fBtn, fBtnBig, fPill, fTitle, fNav;
    Image logo;
    DPanel[] pages = new DPanel[4];
    int page = 0, navHot = -1;
    static readonly string[] NavNames = { "Play", "Settings", "Controls", "Help & log" };

    // settings page
    struct Def { public string Key, Title, Desc; public bool On; }
    static readonly Def[] BoolDefs = new[] {
        new Def { Key = "show_hud", Title = "Show the patrol HUD", Desc = "Rank, XP and the call panel on screen.", On = true },
        new Def { Key = "callouts_enabled", Title = "Dispatch calls", Desc = "Random calls come in while you are on duty.", On = true },
        new Def { Key = "dispatch_voice", Title = "Dispatch and officer voices", Desc = "The radio and the officers speak.", On = true },
        new Def { Key = "radio_chatter", Title = "Radio chatter", Desc = "Short texts from other units now and then.", On = true },
        new Def { Key = "yield_traffic", Title = "Traffic makes room", Desc = "Other cars pull aside when your lights are on.", On = true },
        new Def { Key = "uniform_on_duty", Title = "Police uniform on duty", Desc = "You wear the uniform on duty, your own clothes off duty.", On = true },
        new Def { Key = "own_suspects", Title = "Dispatch makes its own suspects", Desc = "A call's suspect is created for the call.", On = true },
        new Def { Key = "show_station_icons", Title = "Station icons on screen", Desc = "A shield over each police station.", On = true },
        new Def { Key = "animal_filter", Title = "No animals while on duty", Desc = "Blocks new animal spawns on duty.", On = false },
    };
    static readonly string[] ScreenNames = { "Auto", "1920 x 1080", "2560 x 1440", "3840 x 2160" };
    static readonly string[] TickNames = { "144 Hz", "165 Hz", "240 Hz" };
    static readonly int[] TickVals = { 144, 165, 240 };
    SettingRow[] setRows = new SettingRow[BoolDefs.Length];
    SettingRow rowScreen = new SettingRow(), rowTick = new SettingRow(), rowSeriesS = new SettingRow();
    Label setNote = new Label(), keyNote = new Label();
    PBtn btnSetSave = new PBtn(), btnSetDef = new PBtn(), btnKeySave = new PBtn(), btnKeyDef = new PBtn();

    // controls page: name, title, default key, controller button
    static readonly string[][] KeyDefs = new[] {
        new[] { "duty", "Go on / off duty", "Alt+P", "LB + D-pad Down" },
        new[] { "accept", "Accept a call", "Alt+Y", "D-pad Right" },
        new[] { "stop", "Pull over / stop", "Alt+R", "D-pad Left" },
        new[] { "finish", "End the call", "Alt+X", "LB + D-pad Left" },
        new[] { "transport", "Prisoner transport", "Alt+T", "RB + D-pad Right" },
        new[] { "backup", "Request backup", "Alt+B", "Hold D-pad Up" },
        new[] { "command", "Command (gun pointed)", "Alt+G", "X" },
        new[] { "hud", "Show / hide the HUD", "Alt+H", "F4 menu" },
        new[] { "lights", "Light bar on / off", "Q", "L3, RB + D-pad Up" },
        new[] { "pattern", "Next light pattern", "Shift+Q", "-" },
    };
    KeyRow[] keyRows = new KeyRow[KeyDefs.Length];

    public MainForm()
    {
        Text = "Leonida Patrol Launcher";
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(WinW, WinH);
        BackColor = Theme.Bg;
        ForeColor = Theme.Text;
        DoubleBuffered = true;
        Font = new Font("Segoe UI", 9f);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        try
        {
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.jpg")) logo = new Bitmap(s);
        }
        catch { }
        using (var rp = Theme.Round(new RectangleF(0, 0, Width, Height), 16)) Region = new Region(rp);

        fSub = new Font("Segoe UI", 9f);
        fLabel = new Font("Segoe UI Semibold", 8.5f);
        fBtn = new Font("Segoe UI Semibold", 9.5f);
        fBtnBig = new Font("Segoe UI Semibold", 12f);
        fPill = new Font("Segoe UI Semibold", 9f);
        fTitle = new Font("Bahnschrift SemiBold", 22f);
        fNav = new Font("Segoe UI Semibold", 10.5f);

        for (int i = 0; i < pages.Length; i++)
        {
            pages[i] = new DPanel { Left = SideW, Top = 0, Width = PageW, Height = WinH, Visible = i == 0 };
            int pi = i;
            pages[i].MouseDown += (s, e) => { if (e.Button == MouseButtons.Left && (e.Y < 56 || (pi == 0 && e.Y < HeroH))) { ReleaseCapture(); SendMessage(Handle, 0xA1, 2, 0); } };
        }
        BuildPlay(pages[0]);
        BuildSettings(pages[1]);
        BuildControls(pages[2]);
        BuildHelp(pages[3]);
        Controls.AddRange(pages);

        anim.Interval = 33;
        anim.Tick += (s, e) => { if (page == 0 && WindowState != FormWindowState.Minimized) pages[0].Invalidate(new Rectangle(0, 0, PageW, HeroH)); };
        Shown += (s, e) =>
        {
            anim.Start();
            if (PendingInstall != null)
            {
                folders.Text = PendingInstall; PendingInstall = null;
                Say("Launcher updated to " + Version + ". Installing the new version ...");
                Install();
                return;
            }
            Say("Looking for your game runner (LarpCity, VODKA) and VISE on your drives ...");
            StartSearch();
            StartUpdateCheck();
        };
        UpdateState();
    }

    // minimise / close buttons: children of each page so they sit on top of what the page draws
    void AddChrome(Control host)
    {
        var mi = new PBtn { Kind = PBtn.K.Minimize }; mi.SetBounds(PageW - 84, 12, 34, 28);
        var cl = new PBtn { Kind = PBtn.K.Close }; cl.SetBounds(PageW - 46, 12, 34, 28);
        mi.Click += (s, e) => WindowState = FormWindowState.Minimized;
        cl.Click += (s, e) => Close();
        host.Controls.Add(mi); host.Controls.Add(cl);
    }

    void Heading(DPanel p, string title, string sub)
    {
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            using (var b = new SolidBrush(Theme.Text)) e.Graphics.DrawString(title, fTitle, b, 30, 14);
            using (var b = new SolidBrush(Theme.Muted)) e.Graphics.DrawString(sub, fSub, b, 33, 50);
        };
    }

    void BuildPlay(DPanel p)
    {
        p.Paint += PaintHero;
        var lbl = new Label { Text = "GAME FOLDER  (VISE IS ADDED IF IT IS MISSING)", Font = fLabel, ForeColor = Theme.Muted, AutoSize = true, Left = 34, Top = 186, BackColor = Theme.Bg };
        var holder = new Panel { Left = 32, Top = 208, Width = 504, Height = 38, BackColor = Theme.Panel };
        holder.Paint += (s, e) =>
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var gp = Theme.Round(new RectangleF(0, 0, holder.Width - 1, holder.Height - 1), 9)) using (var pen = new Pen(Theme.Border)) e.Graphics.DrawPath(pen, gp);
        };
        folders.FlatStyle = FlatStyle.Flat; folders.DropDownStyle = ComboBoxStyle.DropDown;
        folders.BackColor = Theme.Panel; folders.ForeColor = Theme.Text; folders.Font = new Font("Segoe UI", 10f);
        folders.SetBounds(10, 6, 484, 26);
        holder.Controls.Add(folders);

        btnBrowse.Text = "Browse"; btnBrowse.Font = fBtn; btnBrowse.SetBounds(548, 208, 84, 38);
        btnSearch.Text = "Search"; btnSearch.Font = fBtn; btnSearch.SetBounds(640, 208, 80, 38);

        chip.Font = fPill; chip.SetBounds(32, 258, 220, 26);
        btnLog.Text = "SHOW vise.log"; btnLog.Font = fBtn; btnLog.SetBounds(570, 254, 150, 34);
        btnCheck.Text = "CHECK FOR UPDATES"; btnCheck.Font = fBtn; btnCheck.SetBounds(374, 254, 186, 34);
        bar.SetBounds(32, 298, 688, 6);

        btnInstall.Kind = PBtn.K.Primary; btnInstall.Text = "INSTALL"; btnInstall.Font = fBtnBig; btnInstall.SetBounds(32, 316, 310, 54);
        btnRemove.Text = "REMOVE"; btnRemove.Font = fBtn; btnRemove.SetBounds(354, 316, 150, 54);
        btnStart.Kind = PBtn.K.Accent; btnStart.Text = "START GAME"; btnStart.Font = fBtnBig; btnStart.SetBounds(516, 316, 204, 54);

        var logBox = new Panel { Left = 32, Top = 432, Width = 688, Height = 216, BackColor = Color.FromArgb(9, 10, 20) };
        logBox.Paint += (s, e) =>
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var gp = Theme.Round(new RectangleF(0, 0, logBox.Width - 1, logBox.Height - 1), 9)) using (var pen = new Pen(Theme.Border)) e.Graphics.DrawPath(pen, gp);
        };
        log.Multiline = true; log.ReadOnly = true; log.ScrollBars = ScrollBars.Vertical; log.BorderStyle = BorderStyle.None;
        log.BackColor = Color.FromArgb(9, 10, 20); log.ForeColor = Color.FromArgb(178, 184, 214); log.Font = new Font("Consolas", 9f);
        log.SetBounds(10, 8, 668, 200);
        log.HandleCreated += (s, e) => { try { SetWindowTheme(log.Handle, "DarkMode_Explorer", null); } catch { } };
        logBox.Controls.Add(log);

        p.Controls.AddRange(new Control[] { lbl, holder, btnBrowse, btnSearch, chip, bar, btnInstall, btnRemove, btnStart, btnLog, btnCheck, logBox });
        AddChrome(p);
        btnSearch.Click += (s, e) => StartSearch();
        btnBrowse.Click += (s, e) => Browse();
        btnInstall.Click += (s, e) => { if (updTag != null) SelfUpdate(); else Install(); };
        btnRemove.Click += (s, e) => Remove();
        btnStart.Click += (s, e) => StartGame();
        rowSeriesS.Title = "Start as Series S"; rowSeriesS.Desc = "LarpCity only (VODKA has its own launcher). Off = Series X, slow on weaker PCs.";
        rowSeriesS.On = StartAsSeriesS; rowSeriesS.SetBounds(32, 380, 688, 42);
        rowSeriesS.Changed += (s, e) => CfgSet("series_s", rowSeriesS.On ? "1" : "0");
        p.Controls.Add(rowSeriesS);
        btnLog.Click += (s, e) => ShowLog();
        btnCheck.Click += (s, e) => StartUpdateCheck(true);
        folders.TextChanged += (s, e) => UpdateState();
    }

    void BuildSettings(DPanel p)
    {
        Heading(p, "Settings", "Saved for the next game start. Close the game before you save.");
        int y = 82;
        for (int i = 0; i < BoolDefs.Length; i++)
        {
            var r = new SettingRow { Title = BoolDefs[i].Title, Desc = BoolDefs[i].Desc, On = BoolDefs[i].On };
            r.SetBounds(32, y, 688, 42); y += 46; setRows[i] = r; p.Controls.Add(r);
        }
        rowScreen.Title = "Icon screen size"; rowScreen.Desc = "Change it if the station icons sit in the wrong place."; rowScreen.IsToggle = false;
        rowScreen.Choices = ScreenNames; rowScreen.SetBounds(32, y, 688, 42); y += 46; p.Controls.Add(rowScreen);
        rowTick.Title = "Script tick rate"; rowTick.Desc = "Match your screen's frame rate; lower values make icons flicker."; rowTick.IsToggle = false;
        rowTick.Choices = TickNames; rowTick.SetBounds(32, y, 688, 42); y += 46; p.Controls.Add(rowTick);

        btnSetSave.Kind = PBtn.K.Primary; btnSetSave.Text = "SAVE SETTINGS"; btnSetSave.Font = fBtn; btnSetSave.SetBounds(32, 606, 190, 44);
        btnSetDef.Text = "BACK TO DEFAULTS"; btnSetDef.Font = fBtn; btnSetDef.SetBounds(234, 606, 170, 44);
        setNote.AutoSize = false; setNote.SetBounds(420, 606, 300, 44); setNote.TextAlign = ContentAlignment.MiddleRight;
        setNote.ForeColor = Theme.Muted; setNote.Font = fSub; setNote.BackColor = Theme.Bg;
        p.Controls.AddRange(new Control[] { btnSetSave, btnSetDef, setNote });
        AddChrome(p);
        btnSetSave.Click += (s, e) => SaveSettings();
        btnSetDef.Click += (s, e) => { LoadSettings(true); setNote.ForeColor = Theme.Muted; setNote.Text = "Defaults shown. Press Save to keep them."; };
    }

    void BuildControls(DPanel p)
    {
        Heading(p, "Controls", "Click a key to change it, then press the new key. Right-click: back to default. Esc: cancel.");
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            using (var b = new SolidBrush(Theme.Muted))
            {
                e.Graphics.DrawString("ACTION", fLabel, b, 48, 84);
                e.Graphics.DrawString("KEYBOARD", fLabel, b, 340, 84);
                e.Graphics.DrawString("CONTROLLER (FIXED)", fLabel, b, 544, 84);
            }
        };
        int y = 106;
        for (int i = 0; i < KeyDefs.Length; i++)
        {
            var r = new KeyRow { Title = KeyDefs[i][1], Default = KeyDefs[i][2], Binding = KeyDefs[i][2], Pad = KeyDefs[i][3] };
            r.SetBounds(32, y, 688, 42); y += 46; keyRows[i] = r; p.Controls.Add(r);
            r.Changed += (s, e) => CheckConflicts();
        }
        keyNote.AutoSize = false; keyNote.SetBounds(32, 568, 688, 22); keyNote.ForeColor = Theme.Muted; keyNote.Font = fSub; keyNote.BackColor = Theme.Bg;
        keyNote.Text = "Siren: the game's own key G (controller: RB + D-pad Down). Tapping Alt alone also tries it.";
        btnKeySave.Kind = PBtn.K.Primary; btnKeySave.Text = "SAVE CONTROLS"; btnKeySave.Font = fBtn; btnKeySave.SetBounds(32, 606, 190, 44);
        btnKeyDef.Text = "BACK TO DEFAULTS"; btnKeyDef.Font = fBtn; btnKeyDef.SetBounds(234, 606, 170, 44);
        p.Controls.AddRange(new Control[] { keyNote, btnKeySave, btnKeyDef });
        AddChrome(p);
        btnKeySave.Click += (s, e) => SaveControls();
        btnKeyDef.Click += (s, e) => { foreach (var r in keyRows) r.Binding = r.Default; CheckConflicts(); foreach (var r in keyRows) r.Invalidate(); };
    }


    PBtn btnHelpLog = new PBtn(), btnHelpFolder = new PBtn(), btnHelpData = new PBtn();
    void BuildHelp(DPanel p)
    {
        Heading(p, "Help & log", "If something does not work, send the vise.log with your report.");
        btnHelpLog.Kind = PBtn.K.Primary; btnHelpLog.Text = "SHOW vise.log"; btnHelpLog.Font = fBtn; btnHelpLog.SetBounds(32, 96, 200, 46);
        btnHelpFolder.Text = "OPEN GAME FOLDER"; btnHelpFolder.Font = fBtn; btnHelpFolder.SetBounds(244, 96, 190, 46);
        btnHelpData.Text = "OPEN SAVED DATA"; btnHelpData.Font = fBtn; btnHelpData.SetBounds(446, 96, 180, 46);
        p.Controls.AddRange(new Control[] { btnHelpLog, btnHelpFolder, btnHelpData });
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            string[] lines = {
                "1.  Pick your game folder on the Play page and press INSTALL. VISE is added if it is missing.",
                "2.  Start the game with START GAME (or your usual way). Go to a police station and go on duty.",
                "3.  Change the settings and the keys here while the game is closed. They apply at the next start.",
                "",
                "Nothing happens in game?  Press SHOW vise.log, then look for 'leonida_patrol: loaded' in it.",
                "Your bug report is most useful with that file attached (play a little first, then close the game).",
                "",
                "Your progress is kept in the saved data folder; REMOVE on the Play page never deletes it.",
            };
            using (var b = new SolidBrush(Theme.Muted)) { float y = 170; foreach (var l in lines) { e.Graphics.DrawString(l, fSub, b, 33, y); y += 24; } }
        };
        var rowUpd = new SettingRow { Title = "Check for launcher updates", Desc = "Asks GitHub for the newest version when the launcher starts. Nothing else is sent.", On = CheckUpdates };
        rowUpd.SetBounds(32, 400, 688, 42);
        rowUpd.Changed += (s, e) => SetCheckUpdates(rowUpd.On);
        p.Controls.Add(rowUpd);
        AddChrome(p);
        btnHelpLog.Click += (s, e) => ShowLog();
        btnHelpFolder.Click += (s, e) => OpenPath(Target, false);
        btnHelpData.Click += (s, e) => OpenPath(Path.Combine(Target, "scripts", ".data"), true);
    }

    void OpenPath(string dir, bool create)
    {
        try
        {
            string d = Path.GetFullPath(dir);
            if (create && !Directory.Exists(d) && IsVise(Target)) Directory.CreateDirectory(d);
            if (!Directory.Exists(d)) { Say("That folder does not exist yet: " + d); return; }
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + d + "\"") { UseShellExecute = true });
        }
        catch (Exception ex) { Say("Could not open the folder: " + ex.Message); }
    }

    // ---- navigation + sidebar --------------------------------------------------------------------
    void ShowPage(int i)
    {
        if (i == page) return;
        page = i;
        for (int k = 0; k < pages.Length; k++) pages[k].Visible = k == i;
        if ((i == 1 || i == 2) && loadedFor != Target) LoadSettings(false);
        Invalidate(new Rectangle(0, 0, SideW, Height));
    }

    Rectangle NavRect(int i) { return new Rectangle(12, 108 + i * 46, SideW - 24, 40); }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left && e.X < SideW)
        {
            for (int i = 0; i < NavNames.Length; i++) if (NavRect(i).Contains(e.Location)) { ShowPage(i); return; }
            ReleaseCapture(); SendMessage(Handle, 0xA1, 2, 0);
        }
        base.OnMouseDown(e);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        int h = -1;
        if (e.X < SideW) for (int i = 0; i < NavNames.Length; i++) if (NavRect(i).Contains(e.Location)) h = i;
        if (h != navHot) { navHot = h; Cursor = h >= 0 ? Cursors.Hand : Cursors.Default; Invalidate(new Rectangle(0, 0, SideW, Height)); }
        base.OnMouseMove(e);
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        if (navHot != -1) { navHot = -1; Invalidate(new Rectangle(0, 0, SideW, Height)); }
        base.OnMouseLeave(e);
    }

    protected override void OnPaint(PaintEventArgs pe)
    {
        base.OnPaint(pe);
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        using (var b = new SolidBrush(Color.FromArgb(10, 11, 22))) g.FillRectangle(b, 0, 0, SideW, Height);
        using (var pen = new Pen(Theme.Border)) g.DrawLine(pen, SideW - 1, 0, SideW - 1, Height);
        using (var bmp = Theme.TileBitmap(44)) g.DrawImage(bmp, 20, 22, 44, 44);
        using (var f = new Font("Bahnschrift SemiBold", 13f))
        {
            using (var b = new SolidBrush(Theme.Text)) g.DrawString("LEONIDA", f, b, 72, 21);
            using (var b = new SolidBrush(Theme.Pink)) g.DrawString("PATROL", f, b, 72, 40);
        }
        for (int i = 0; i < NavNames.Length; i++)
        {
            var r = NavRect(i);
            bool sel = i == page;
            if (sel || i == navHot)
                using (var p = Theme.Round(r, 10))
                using (var b = new SolidBrush(sel ? Color.FromArgb(40, Theme.Pink) : Color.FromArgb(20, 255, 255, 255))) g.FillPath(b, p);
            if (sel) using (var b = new SolidBrush(Theme.Pink)) g.FillRectangle(b, r.X, r.Y + 8, 3, r.Height - 16);
            using (var b = new SolidBrush(sel ? Theme.Text : Theme.Muted)) g.DrawString(NavNames[i], fNav, b, r.X + 18, r.Y + 9);
        }
        using (var b = new SolidBrush(Theme.Muted))
        {
            g.DrawString("v" + Version, fPill, b, 22, Height - 62);
            g.DrawString("Powered by VISE " + BundledVise, fSub, b, 22, Height - 40);
        }
        using (var p = Theme.Round(new RectangleF(0.5f, 0.5f, Width - 2, Height - 2), 16)) using (var pen = new Pen(Theme.Border)) g.DrawPath(pen, p);
    }

    void PaintHero(object sender, PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        int W = PageW;
        var hero = new Rectangle(0, 0, W, HeroH);
        g.SetClip(hero);
        if (logo != null)
        {
            float want = (float)W / HeroH;
            float sh = logo.Width / want, sy = Math.Max(0, (logo.Height - sh) / 2f - logo.Height * 0.045f);
            g.DrawImage(logo, hero, new Rectangle(0, (int)sy, logo.Width, (int)sh), GraphicsUnit.Pixel);
        }
        else using (var b = new LinearGradientBrush(hero, Color.FromArgb(30, 24, 80), Theme.Bg, 90f)) g.FillRectangle(b, hero);

        double s = Math.Sin(clock.Elapsed.TotalSeconds * 4.4);
        float red = (float)Math.Pow(Math.Max(0, s), 0.8), blue = (float)Math.Pow(Math.Max(0, -s), 0.8);
        Action<float, Color, float> glow = (cx, col, a) =>
        {
            if (a < 0.01f) return;
            using (var gp = new GraphicsPath())
            {
                gp.AddEllipse(cx - 260, -150, 520, 300);
                using (var pb = new PathGradientBrush(gp))
                {
                    pb.CenterColor = Color.FromArgb((int)(a * 70), col);
                    pb.SurroundColors = new[] { Color.FromArgb(0, col) };
                    g.FillPath(pb, gp);
                }
            }
        };
        glow(30, Theme.Red, red);
        glow(W - 30, Theme.Blue, blue);
        using (var b = new SolidBrush(Color.FromArgb(50 + (int)(205 * red), 255, 60, 80))) g.FillRectangle(b, 0, 0, W / 2, 3);
        using (var b = new SolidBrush(Color.FromArgb(50 + (int)(205 * blue), 80, 140, 255))) g.FillRectangle(b, W / 2, 0, W - W / 2, 3);

        var fade = new Rectangle(0, HeroH - 46, W, 46);
        using (var b = new LinearGradientBrush(fade, Color.FromArgb(0, Theme.Bg), Theme.Bg, 90f)) g.FillRectangle(b, fade);
        using (var b = new SolidBrush(Theme.Muted)) g.DrawString("Police career mod for GTA VI  -  powered by VISE", fSub, b, 30, HeroH - 26);
        g.ResetClip();
    }

    public int RunSilent(string target, bool uninstall)
    {
        folders.Text = target;
        FixBuildFolder();
        if (!IsVise(Target) && !IsRunner(Target)) return 1;
        silent = true;
        if (uninstall) Remove(); else Install();
        try { File.WriteAllText(Path.Combine(Path.GetTempPath(), "leonida-installer.log"), log.Text); } catch { }
        return log.Text.Contains("failed: ") || log.Text.Contains("Pick ") ? 1 : 0;
    }

    void Say(string t) { log.AppendText(t + "\r\n"); }
    string Target { get { return folders.Text.Trim().Trim('"'); } }

    // Every install fetches the newest VISE release from GitHub. The bundle inside this exe (resource vise_bundle.zip) is
    // only the fallback without a connection; older than MinVise does not work with our plugin.
    const string BundledVise = "0.8.0", MinVise = "0.8.0";
    const string ViseLatest = "https://api.github.com/repos/letilav0/VISE/releases/latest";

    // Downloads the Runner Bundle of the newest VISE release into tmp and checks it against the release's SHA256SUMS.txt.
    // Returns null when "installed" is already that new; throws when the release cannot be fetched or does not match.
    string FetchNewestVise(string tmp, string installed, out string version)
    {
        string json = Path.Combine(tmp, "release.json"), sums = Path.Combine(tmp, "SHA256SUMS.release"), zip = Path.Combine(tmp, "bundle.zip");
        Download(ViseLatest, json, null);
        string body = File.ReadAllText(json);
        var tag = Regex.Match(body, "\"tag_name\"\\s*:\\s*\"v?([0-9]+\\.[0-9]+\\.[0-9]+)\"");
        var url = Regex.Match(body, "\"browser_download_url\"\\s*:\\s*\"(https://[^\"]+/(VISE-Runner-Bundle-[0-9.]+-windows-x64\\.zip))\"");
        var list = Regex.Match(body, "\"browser_download_url\"\\s*:\\s*\"(https://[^\"]+/SHA256SUMS\\.txt)\"");
        if (!tag.Success || !url.Success || !list.Success) throw new Exception("the release has no Windows bundle with checksums");
        version = tag.Groups[1].Value;
        if (installed != null && CompareVersion(installed, version) >= 0) return null;
        Say("Downloading VISE " + version + " ...");
        Download(list.Groups[1].Value, sums, null);
        Download(url.Groups[1].Value, zip, p => bar.Value = 0.05f + p * 0.4f);
        var want = Regex.Match(File.ReadAllText(sums), "([0-9a-fA-F]{64})\\s+\\*?" + Regex.Escape(url.Groups[2].Value));
        if (!want.Success || !Sha(zip).Equals(want.Groups[1].Value, StringComparison.OrdinalIgnoreCase))
            throw new Exception("the download does not match its checksum");
        return zip;
    }

    // a folder that holds a game runner (VISE goes here when it is missing)
    static bool IsRunner(string d)
    {
        try
        {
            if (d.Length == 0 || !Directory.Exists(d)) return false;
            foreach (var f in Directory.GetFiles(d, "*.exe"))
            {
                string n = Path.GetFileName(f).ToLowerInvariant();
                if (n.Contains("setup") || n.Contains("unins")) continue;
                foreach (var stem in new[] { "larp", "vodka", "minixs", "jaxe", "dilih", "sousa", "aura" })
                    if (n.StartsWith(stem)) return true;
            }
        }
        catch { }
        return false;
    }

    static string ViseVersion(string d)
    {
        try
        {
            var m = Regex.Match(File.ReadAllText(Path.Combine(d, "vise-bundle.json")), "\"version\"\\s*:\\s*\"([0-9.]+)\"");
            return m.Success ? m.Groups[1].Value : null;
        }
        catch { return null; }
    }

    static int CompareVersion(string a, string b)
    {
        var x = a.Split('.'); var y = b.Split('.');
        for (int i = 0; i < 3; i++)
        {
            int p = 0, q = 0;
            if (i < x.Length) int.TryParse(x[i], out p);
            if (i < y.Length) int.TryParse(y[i], out q);
            if (p != q) return p < q ? -1 : 1;
        }
        return 0;
    }

    // Makes sure the newest VISE is there: installs it with its own Install-VISE.cmd (non-interactive mode) when it is missing or older.
    bool EnsureVise(string target)
    {
        bool has = File.Exists(Path.Combine(target, "vise_core.dll"));
        string ver = has ? ViseVersion(target) : null;
        bool usable = has && ver != null && CompareVersion(ver, MinVise) >= 0;
        if (!IsRunner(target))
        {
            if (usable) { Say("VISE " + ver + " found."); return true; }
            Say("This folder has no game runner (larp.exe, vodka.exe ...), so VISE cannot be installed here. Pick the folder with your runner.");
            return false;
        }
        string tmp = Path.Combine(Path.GetTempPath(), "lp-vise-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        try
        {
            Directory.CreateDirectory(tmp);
            string root = Path.GetFullPath(tmp) + Path.DirectorySeparatorChar;
            string newest = BundledVise, downloaded = null;
            try
            {
                downloaded = FetchNewestVise(tmp, ver, out newest);
                if (downloaded == null) { Say("VISE " + ver + " found (newest)."); return true; }
            }
            catch (Exception ex)
            {
                newest = BundledVise;
                Say("Could not get the newest VISE: " + ex.Message);
                if (usable) { Say("Keeping VISE " + ver + "."); return true; }
            }
            Say("Installing VISE " + newest + " ...");
            using (var res = downloaded != null ? File.OpenRead(downloaded) : Assembly.GetExecutingAssembly().GetManifestResourceStream("vise_bundle.zip"))
            {
                if (res == null) { Say("This installer has no VISE bundle inside. Install VISE by hand (Install-VISE.cmd)."); return false; }
                using (var zip = new ZipArchive(res, ZipArchiveMode.Read))
                    foreach (var e in zip.Entries)
                    {
                        if (e.FullName.EndsWith("/")) continue;
                        string rel = e.FullName.Replace('/', '\\');
                        int cut = rel.IndexOf('\\'); // the zip has one top folder
                        if (cut >= 0) rel = rel.Substring(cut + 1);
                        string dest = Path.GetFullPath(Path.Combine(tmp, rel));
                        if (!dest.StartsWith(root, StringComparison.OrdinalIgnoreCase)) continue;
                        Directory.CreateDirectory(Path.GetDirectoryName(dest));
                        e.ExtractToFile(dest, true);
                    }
            }
            string cmd = Path.Combine(tmp, "Install-VISE.cmd");
            if (!File.Exists(cmd)) { Say("The VISE bundle in this installer is damaged (no Install-VISE.cmd)."); return false; }
            var psi = new ProcessStartInfo("cmd.exe", "/c \"\"" + cmd + "\" /install \"" + target + "\"\"")
                { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, WorkingDirectory = tmp };
            var output = new StringBuilder();
            using (var pr = Process.Start(psi))
            {
                pr.OutputDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
                pr.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
                pr.BeginOutputReadLine(); pr.BeginErrorReadLine();
                bool done = false;
                for (int i = 0; i < 1200 && !done; i++) { done = pr.WaitForExit(100); Application.DoEvents(); }
                if (!done) { try { pr.Kill(); } catch { } Say("The VISE installer took too long and was stopped."); return false; }
                pr.WaitForExit();
                string[] lines; lock (output) lines = output.ToString().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                foreach (var l in lines.Skip(Math.Max(0, lines.Length - 6))) Say("  " + l.Trim());
                if (pr.ExitCode != 0 || !File.Exists(Path.Combine(target, "vise_core.dll")))
                {
                    Say("VISE could not be installed (exit code " + pr.ExitCode + "). Install it by hand with Install-VISE.cmd from the VISE Runner Bundle.");
                    return false;
                }
            }
            Say("VISE " + newest + " installed.");
            return true;
        }
        catch (Exception ex) { Say("VISE install failed: " + ex.Message); return false; }
        finally { try { Directory.Delete(tmp, true); } catch { } }
    }

    static bool IsVise(string d)
    {
        try { return d.Length > 0 && Directory.Exists(d) && (File.Exists(Path.Combine(d, "vise_core.dll")) || File.Exists(Path.Combine(d, "vise.ini"))); }
        catch { return false; }
    }

    void SetChip(string text, Color tone) { chip.Text = text; chip.Tone = tone; chip.Invalidate(); }

    void UpdateState()
    {
        if (searching || busy) return;
        bool vise = IsVise(Target), runner = IsRunner(Target), ok = vise || runner;
        bool installed = vise && File.Exists(Path.Combine(Target, "scripts", "leonida_patrol.luau"));
        btnInstall.Enabled = btnRemove.Enabled = ok;
        btnLog.Enabled = vise;
        rowSeriesS.Enabled = ok && File.Exists(Path.Combine(Target, "launch.ps1")); rowSeriesS.Invalidate();
        btnStart.Enabled = ok && (File.Exists(Path.Combine(Target, "launch.ps1")) || File.Exists(Path.Combine(Target, "vodka-launcher.exe")));
        if (Target.Length == 0) SetChip("PICK YOUR GAME FOLDER", Theme.Muted);
        else if (!ok) SetChip("NO GAME RUNNER HERE", Theme.Red);
        else if (!vise) SetChip("VISE WILL BE INSTALLED", Theme.Blue);
        else if (installed) SetChip("MOD INSTALLED", Theme.Green);
        else SetChip("READY TO INSTALL", Theme.Pink);
        btnInstall.Text = installed ? "UPDATE" : "INSTALL";
        if (updTag != null)
        {
            btnInstall.Text = "UPDATE TO " + updTag; btnInstall.Enabled = true;
            if (ok) SetChip("NEW VERSION " + updTag + " AVAILABLE", Theme.Blue);
        }
        btnInstall.Invalidate();
    }

    // ---- search ----------------------------------------------------------------
    bool searching;
    void StartSearch()
    {
        if (searching) return;
        searching = true;
        btnSearch.Enabled = false;
        SetChip("SEARCHING ...", Theme.Blue);
        var t = new Thread(() =>
        {
            var found = new List<string>();
            foreach (var drv in DriveInfo.GetDrives())
            {
                try
                {
                    if (drv.DriveType != DriveType.Fixed || !drv.IsReady) continue;
                    Walk(drv.RootDirectory.FullName, 0, found);
                }
                catch { }
            }
            found.RemoveAll(d => File.Exists(Path.Combine(d, "Install-VISE.cmd")) || d.ToLowerInvariant().Contains("backup"));
            found.Sort((a, b) => File.Exists(Path.Combine(b, "vise.log")).CompareTo(File.Exists(Path.Combine(a, "vise.log"))));
            try
            {
                BeginInvoke((Action)(() =>
                {
                    searching = false;
                    btnSearch.Enabled = true;
                    folders.Items.Clear();
                    foreach (var f in found) folders.Items.Add(f);
                    if (found.Count > 0 && Target.Length == 0) folders.Text = found[0];
                    Say(found.Count == 0 ? "No game runner or VISE found. Use Browse." : "Found " + found.Count + " folder(s).");
                    UpdateState();
                }));
            }
            catch { }
        });
        t.IsBackground = true;
        t.Start();
    }

    static void Walk(string dir, int depth, List<string> found)
    {
        if (File.Exists(Path.Combine(dir, "vise_core.dll"))
            || File.Exists(Path.Combine(dir, "larp.exe")) || File.Exists(Path.Combine(dir, "vodka.exe"))) { found.Add(dir.TrimEnd('\\')); return; }
        if (depth >= 4) return;
        string[] subs;
        try { subs = Directory.GetDirectories(dir); } catch { return; }
        foreach (var s in subs)
        {
            string n = Path.GetFileName(s);
            if (n.Equals("Windows", StringComparison.OrdinalIgnoreCase) || n.StartsWith("$") || n.Equals("ProgramData", StringComparison.OrdinalIgnoreCase)
                || n.Equals("node_modules", StringComparison.OrdinalIgnoreCase) || n.Equals(".git", StringComparison.OrdinalIgnoreCase)) continue;
            Walk(s, depth + 1, found);
        }
    }

    void Browse()
    {
        using (var dlg = new FolderBrowserDialog())
        {
            dlg.Description = "Pick the folder of your game runner (larp.exe or vodka.exe, or where vise_core.dll is)";
            if (dlg.ShowDialog(this) == DialogResult.OK) folders.Text = dlg.SelectedPath;
        }
    }

    // ---- install / remove ---------------------------------------------------------
    static void DeleteModFiles(string scripts)
    {
        string f = Path.Combine(scripts, "leonida_patrol.luau");
        if (File.Exists(f)) File.Delete(f);
        string d = Path.Combine(scripts, "leonida_patrol");
        if (Directory.Exists(d)) Directory.Delete(d, true);
        string lib = Path.Combine(scripts, "lib");
        if (Directory.Exists(lib))
            foreach (var l in Directory.GetFiles(lib, "leonida_patrol_*.luau")) File.Delete(l);
    }

    // both plugins are tried, even when the first one did not change
    static bool SetPlugins(string target, bool install)
    {
        bool native = SetPlugin(target, install, "leonida_native"), rs = SetPlugin(target, install, "leonida_rs");
        return native || rs;
    }

    // The game keeps a loaded plugin locked: it can be renamed but not overwritten, so the old one moves to
    // plugins\.disabled and the new one loads at the next game start. Returns true when the file changed.
    static bool SetPlugin(string target, bool install, string name)
    {
        string dir = Path.Combine(target, "plugins"), file = Path.Combine(dir, name + ".asi");
        byte[] fresh = null;
        if (install)
            using (var res = Assembly.GetExecutingAssembly().GetManifestResourceStream(name + ".asi"))
            using (var ms = new MemoryStream()) { res.CopyTo(ms); fresh = ms.ToArray(); }
        if (File.Exists(file))
        {
            if (install && File.ReadAllBytes(file).SequenceEqual(fresh)) return false;
            string old = Path.Combine(dir, ".disabled");
            Directory.CreateDirectory(old);
            string bak = Path.Combine(old, name + ".asi.bak");
            if (File.Exists(bak))
            {
                try { File.Delete(bak); }
                catch (Exception) { bak = Path.Combine(old, name + "." + DateTime.Now.Ticks + ".asi.bak"); }
            }
            File.Move(file, bak);
        }
        if (!install) return true;
        Directory.CreateDirectory(dir);
        File.WriteAllBytes(file, fresh);
        return true;
    }

    // a Rust/VODKA build folder: the game starts from the folder above "deps", so that is where VISE belongs
    void FixBuildFolder()
    {
        try
        {
            string t = Target.TrimEnd('\\', '/');
            if (t.Length == 0) return;
            string name = Path.GetFileName(t).ToLowerInvariant();
            string parent = Path.GetDirectoryName(Path.GetFullPath(t));
            if ((name == "deps" || name == "incremental" || name == "build") && parent != null && IsRunner(parent))
            {
                Say("\"" + Path.GetFileName(t) + "\" holds build leftovers; the game starts from " + parent + ". Using that folder.");
                folders.Text = parent;
            }
        }
        catch { }
    }

    // false (with an explanation) when this is not a place the game can load VISE from
    bool CheckFolder()
    {
        FixBuildFolder();
        string t = Path.GetFullPath(Target);
        if (File.Exists(Path.Combine(t, "Install-VISE.cmd")) && !IsRunner(t))
        {
            Say("This is the VISE download folder, not your game. Pick the folder with your game runner (vodka.exe, larp.exe ...).");
            return false;
        }
        if (!IsRunner(t))
        {
            if (!IsVise(t)) { Say("No game runner (vodka.exe, larp.exe ...) and no VISE in this folder. Pick the folder you start the game from."); return false; }
            Say("Note: no known game runner found in this folder. If F4 shows no VISE menu in game, you picked the wrong folder: it must be the one with your game's exe.");
        }
        return true;
    }

    // VISE's own uninstaller (from the bundle inside this exe): deletes only what VISE installed
    void RemoveVise(string target)
    {
        string tmp = Path.Combine(Path.GetTempPath(), "lp-vise-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        try
        {
            Directory.CreateDirectory(tmp);
            string root = Path.GetFullPath(tmp) + Path.DirectorySeparatorChar;
            using (var res = Assembly.GetExecutingAssembly().GetManifestResourceStream("vise_bundle.zip"))
            {
                if (res == null) { Say("No VISE bundle inside this launcher; remove VISE by hand (Install-VISE.cmd /uninstall)."); return; }
                using (var zip = new ZipArchive(res, ZipArchiveMode.Read))
                    foreach (var e in zip.Entries)
                    {
                        if (e.FullName.EndsWith("/")) continue;
                        string rel = e.FullName.Replace('/', '\\');
                        int cut = rel.IndexOf('\\');
                        if (cut >= 0) rel = rel.Substring(cut + 1);
                        string dest = Path.GetFullPath(Path.Combine(tmp, rel));
                        if (!dest.StartsWith(root, StringComparison.OrdinalIgnoreCase)) continue;
                        Directory.CreateDirectory(Path.GetDirectoryName(dest));
                        e.ExtractToFile(dest, true);
                    }
            }
            string cmd = Path.Combine(tmp, "Install-VISE.cmd");
            var psi = new ProcessStartInfo("cmd.exe", "/c \"\"" + cmd + "\" /uninstall \"" + target + "\"\"")
                { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, WorkingDirectory = tmp };
            var output = new StringBuilder();
            using (var pr = Process.Start(psi))
            {
                pr.OutputDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
                pr.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
                pr.BeginOutputReadLine(); pr.BeginErrorReadLine();
                bool done = false;
                for (int i = 0; i < 600 && !done; i++) { done = pr.WaitForExit(100); Application.DoEvents(); }
                if (!done) { try { pr.Kill(); } catch { } Say("The VISE uninstaller took too long and was stopped."); return; }
                pr.WaitForExit();
                string[] lines; lock (output) lines = output.ToString().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                foreach (var l in lines.Skip(Math.Max(0, lines.Length - 5))) Say("  " + l.Trim());
                Say(pr.ExitCode == 0 ? "VISE removed from this folder." : "The VISE uninstaller reported exit code " + pr.ExitCode + ".");
            }
        }
        catch (Exception ex) { Say("VISE removal failed: " + ex.Message); }
        finally { try { Directory.Delete(tmp, true); } catch { } }
        UpdateState();
    }

    // ---- mod files: next to this exe, fetched from the repo when missing ---------------------------
    const string FilesUrl = "@FILESURL@"; // the repo at this version's tag
    static string ExeDir { get { return Path.GetDirectoryName(Application.ExecutablePath); } }
    bool busy; // Download() pumps window messages, so a second click must not start a second run

    static string Sha(string file)
    {
        using (var sh = SHA256.Create()) using (var fs = File.OpenRead(file)) return BitConverter.ToString(sh.ComputeHash(fs)).Replace("-", "");
    }

    void Download(string url, string file, Action<float> progress)
    {
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; // TLS 1.2
        bool done = false; Exception err = null;
        using (var wc = new WebClient())
        {
            wc.Headers["User-Agent"] = "LeonidaPatrolLauncher";
            if (progress != null) wc.DownloadProgressChanged += (s, e) => { progress(e.ProgressPercentage / 100f); };
            wc.DownloadFileCompleted += (s, e) => { err = e.Error; done = true; };
            wc.DownloadFileAsync(new Uri(url), file);
            while (!done)
            {
                Application.DoEvents(); Thread.Sleep(5);
                if (IsDisposed) Environment.Exit(1); // window closed: only .part files exist, the next start replaces them
            }
        }
        if (err != null) throw new Exception(err.InnerException != null ? err.Message + " " + err.InnerException.Message : err.Message);
    }

    // Returns the mod files (paths below scripts\) in the folder of this exe. Missing or changed ones are downloaded and
    // only moved into place when every checksum matches. files.txt (sha256|size|path) is written by build-installer.ps1.
    List<string> GetModFiles()
    {
        string dir = ExeDir, scripts = Path.Combine(dir, "scripts");
        // the developer's repo or a test package brings its own files: never overwrite them
        if (Directory.Exists(Path.Combine(dir, ".git")) || File.Exists(Path.Combine(dir, "local-files.txt")))
        {
            Say("Using the mod files in " + scripts);
            return Directory.GetFiles(scripts, "*", SearchOption.AllDirectories)
                .Where(f => !f.EndsWith("lengths.txt") && !f.Contains("__pycache__")).Select(f => f.Substring(scripts.Length + 1)).ToList();
        }
        string list;
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("files.txt"))
        using (var r = new StreamReader(s)) list = r.ReadToEnd();
        var rows = list.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).Select(l => l.Split('|')).ToList();
        Func<string[], string> local = r => Path.Combine(dir, r[2].Replace('/', '\\'));
        var todo = rows.Where(r => { var f = local(r); return !File.Exists(f) || new FileInfo(f).Length != long.Parse(r[1]) || Sha(f) != r[0]; }).ToList();
        if (todo.Count > 0) Say("Downloading " + todo.Count + " mod files to " + dir + " ...");
        try
        {
            for (int i = 0; i < todo.Count; i++)
            {
                string[] r = todo[i];
                string part = local(r) + ".part";
                Say("  " + (i + 1) + "/" + todo.Count + "  " + r[2]);
                try
                {
                    Directory.CreateDirectory(Path.GetDirectoryName(part));
                    Download(FilesUrl + r[2], part, null);
                }
                catch (Exception ex) { throw new Exception("could not download " + r[2] + " (no internet, or the folder is not writable?). " + ex.Message); }
                if (Sha(part) != r[0]) throw new Exception(r[2] + " does not match its checksum and is not used.");
                bar.Value = 0.02f + 0.5f * (i + 1) / todo.Count;
            }
            foreach (var r in todo)
            {
                string f = local(r);
                if (File.Exists(f)) File.Delete(f);
                File.Move(f + ".part", f);
            }
        }
        finally
        {
            foreach (var r in todo) { try { File.Delete(local(r) + ".part"); } catch { } }
        }
        return rows.Select(r => r[2].Substring("scripts/".Length).Replace('/', '\\')).ToList();
    }

    void Install()
    {
        if (busy) return;
        busy = true;
        btnInstall.Enabled = btnRemove.Enabled = false;
        try
        {
            bar.Value = 0.02f;
            if (!CheckFolder()) { bar.Value = 0; return; }
            string target = Path.GetFullPath(Target), scripts = Path.Combine(target, "scripts");
            var files = GetModFiles(); // before anything in the game folder changes
            if (!EnsureVise(target)) { bar.Value = 0; Say("Install failed: VISE is missing."); return; }
            bar.Value = 0.55f;
            Directory.CreateDirectory(scripts);
            if (!File.Exists(Path.Combine(scripts, "lib", "ui_kit.luau")))
                Say("Warning: scripts\\lib\\ui_kit.luau is missing. The mod needs VISE 0.4.0 or newer.");
            string source = Path.Combine(ExeDir, "scripts");
            // launcher inside the game folder: the files are already where they belong, deleting would destroy them
            if (string.Equals(Path.GetFullPath(source), Path.GetFullPath(scripts), StringComparison.OrdinalIgnoreCase))
                Say("The mod files are already in " + scripts);
            else
            {
                DeleteModFiles(scripts); // also clears modules of older versions
                int count = 0;
                foreach (var rel in files)
                {
                    string dest = Path.Combine(scripts, rel);
                    Directory.CreateDirectory(Path.GetDirectoryName(dest));
                    File.Copy(Path.Combine(source, rel), dest, true);
                    if (++count % 6 == 0) { bar.Value = 0.55f + 0.4f * count / files.Count; bar.Update(); }
                }
                Say("Installed " + count + " files in " + scripts);
            }
            if (SetPlugins(target, true))
                Say("Plugins installed. Restart the game if it is running.");
            SetIni(Path.Combine(target, "vise.ini"));
            bar.Value = 1f;
            Say("Done. Start the game (or keep it running: the script reloads itself).");
            Say("Look for 'leonida_patrol: loaded' in " + Path.Combine(target, "vise.log"));
        }
        catch (Exception ex) { bar.Value = 0; Say("Install failed: " + ex.Message); }
        finally { busy = false; UpdateState(); }
    }

    bool silent;
    void Remove()
    {
        if (busy) return;
        try
        {
            FixBuildFolder();
            string scripts = Path.Combine(Path.GetFullPath(Target), "scripts");
            DeleteModFiles(scripts);
            SetPlugins(Path.GetFullPath(Target), false);
            bar.Value = 0;
            Say("Leonida Patrol removed. Your saved data in scripts\\.data is kept.");
            if (!silent && File.Exists(Path.Combine(Path.GetFullPath(Target), "vise_core.dll"))
                && MessageBox.Show(this, "Also remove VISE from this folder?\r\n\r\nOnly do this if you put VISE here by mistake. Other mods that use VISE would stop working. VISE's own uninstaller is used: it deletes only what it installed.",
                    "Remove VISE too?", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes)
                RemoveVise(Path.GetFullPath(Target));
        }
        catch (Exception ex) { Say("Remove failed: " + ex.Message); }
        UpdateState();
    }

    // sets enable_overlay = true and raises max_source_bytes to at least 262144 in [vise]
    void SetIni(string ini)
    {
        var lines = new List<string>();
        if (File.Exists(ini))
        {
            lines.AddRange(File.ReadAllLines(ini));
            string bak = ini + ".leonida-backup";
            if (!File.Exists(bak)) File.Copy(ini, bak);
        }
        int head = lines.FindIndex(l => l.Trim().Equals("[vise]", StringComparison.OrdinalIgnoreCase));
        if (head < 0) { lines.Insert(0, "[vise]"); head = 0; }
        var changed = new List<string>();
        Action<string, string, bool> set = (key, want, numeric) =>
        {
            int i = lines.FindIndex(l => l.TrimStart().StartsWith(key, StringComparison.OrdinalIgnoreCase)
                && l.Substring(l.IndexOf(key, StringComparison.OrdinalIgnoreCase) + key.Length).TrimStart().StartsWith("="));
            if (i >= 0)
            {
                string have = lines[i].Substring(lines[i].IndexOf('=') + 1).Trim();
                int hn, wn = numeric ? int.Parse(want) : 0;
                bool keep = numeric ? (int.TryParse(have, out hn) && hn >= wn) : have.Equals(want, StringComparison.OrdinalIgnoreCase);
                if (!keep) { lines[i] = key + " = " + want; changed.Add(key + " = " + want); }
            }
            else { lines.Insert(head + 1, key + " = " + want); changed.Add(key + " = " + want); }
        };
        set("enable_overlay", "true", false);
        set("max_source_bytes", "262144", true);
        set("tick_hz", "144", true); // VISE default 60: on VODKA a third of the frames then had no tick and the UI flickered
        if (changed.Count > 0)
        {
            File.WriteAllLines(ini, lines.ToArray(), Encoding.ASCII);
            Say("vise.ini: " + string.Join(", ", changed.ToArray()));
        }
        else Say("vise.ini: already set");
    }

    // opens Explorer with vise.log selected (or the folder when the game has not run yet): players send this file with a bug report
    void ShowLog()
    {
        try
        {
            string dir = Path.GetFullPath(Target), file = Path.Combine(dir, "vise.log");
            if (File.Exists(file))
            {
                Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + file + "\"") { UseShellExecute = true });
                Say("vise.log: " + file);
                Say("Send this file with your bug report (start the game once and play a bit first).");
            }
            else
            {
                Process.Start(new ProcessStartInfo("explorer.exe", "\"" + dir + "\"") { UseShellExecute = true });
                Say("No vise.log in this folder yet. Start the game once, reach the world, close it, then press this button again.");
            }
        }
        catch (Exception ex) { Say("Could not open the folder: " + ex.Message); }
    }

    // ---- update from GitHub ------------------------------------------------------------------------
    const string Repo = "Zockernext/leonida-patrol";
    string updTag, updUrl, updSha;
    static string CfgDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "LeonidaPatrolLauncher"); } }
    // config.txt holds one key=value per line; writing one key keeps the others
    static string CfgGet(string key, string def)
    {
        try
        {
            string f = Path.Combine(CfgDir, "config.txt");
            if (!File.Exists(f)) return def;
            foreach (var l in File.ReadAllLines(f))
                if (l.StartsWith(key + "=")) return l.Substring(key.Length + 1).Trim();
        }
        catch { }
        return def;
    }
    static void CfgSet(string key, string val)
    {
        try
        {
            Directory.CreateDirectory(CfgDir);
            string f = Path.Combine(CfgDir, "config.txt");
            var lines = new List<string>();
            if (File.Exists(f)) foreach (var l in File.ReadAllLines(f)) if (l.Length > 0 && !l.StartsWith(key + "=")) lines.Add(l);
            lines.Add(key + "=" + val);
            File.WriteAllLines(f, lines.ToArray());
        }
        catch { }
    }
    static bool CheckUpdates { get { return CfgGet("check_updates", "1") != "0"; } }
    static void SetCheckUpdates(bool on) { CfgSet("check_updates", on ? "1" : "0"); }
    // LarpCity starts as a Series X unless launch.ps1 gets -SeriesS (what series-s.cmd does); a Series S PC needs this
    static bool StartAsSeriesS { get { return CfgGet("series_s", "0") == "1"; } }

    // asks GitHub for the latest release in the background; any failure is silent
    void StartUpdateCheck(bool manual = false)
    {
        if (!manual && !CheckUpdates) return;
        if (manual) { Say("Checking for updates ..."); btnCheck.Enabled = false; }
        var t = new Thread(() =>
        {
            try
            {
                ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; // TLS 1.2
                var req = (HttpWebRequest)WebRequest.Create("https://api.github.com/repos/" + Repo + "/releases/latest");
                req.UserAgent = "LeonidaPatrolLauncher"; req.Timeout = 8000;
                string body;
                using (var resp = req.GetResponse()) using (var rd = new StreamReader(resp.GetResponseStream())) body = rd.ReadToEnd();
                var tag = Regex.Match(body, "\"tag_name\"\\s*:\\s*\"v?([0-9]+\\.[0-9]+\\.[0-9]+)\"");
                var url = Regex.Match(body, "\"browser_download_url\"\\s*:\\s*\"(https://[^\"]+/LeonidaPatrolLauncher\\.exe)\"");
                var sha = Regex.Match(body, "SHA256[: ]+([0-9a-fA-F]{64})");
                if (!tag.Success || !url.Success || CompareVersion(tag.Groups[1].Value, Version) <= 0)
                {
                    if (manual) BeginInvoke(new Action(() => { Say("You have the newest version (" + Version + ")."); btnCheck.Enabled = true; }));
                    return;
                }
                string nt = tag.Groups[1].Value, nu = url.Groups[1].Value, ns = sha.Success ? sha.Groups[1].Value : null;
                BeginInvoke(new Action(() => { updTag = nt; updUrl = nu; updSha = ns; btnCheck.Enabled = true; Say("A newer version is available: " + nt + " (you have " + Version + "). Press UPDATE."); UpdateState(); }));
            }
            catch (Exception ex)
            {
                if (manual) BeginInvoke(new Action(() => { Say("Could not check for updates: " + ex.Message); btnCheck.Enabled = true; }));
            }
        });
        t.IsBackground = true; t.Start();
    }

    // downloads the new launcher, checks its SHA256 from the release text, swaps it in and starts it (it then installs the mod)
    void SelfUpdate()
    {
        if (busy) return;
        try
        {
            if (updSha == null) { Say("This release has no checksum, so the launcher will not install it by itself. Download it from the release page."); return; }
            string me = Application.ExecutablePath, dir = Path.GetDirectoryName(me);
            string probe = Path.Combine(dir, ".lp-write-test");
            try { File.WriteAllText(probe, "x"); File.Delete(probe); }
            catch { Say("The launcher cannot replace itself in " + dir + ". Move it to a normal folder (Desktop) or download the new one by hand."); return; }
            btnInstall.Enabled = false;
            Say("Downloading Leonida Patrol " + updTag + " ...");
            string tmp = Path.Combine(Path.GetTempPath(), "LeonidaPatrolLauncher-" + updTag + ".exe");
            Download(updUrl, tmp, p => bar.Value = p * 0.9f);
            string hex = Sha(tmp);
            if (!hex.Equals(updSha, StringComparison.OrdinalIgnoreCase))
            {
                try { File.Delete(tmp); } catch { }
                bar.Value = 0; Say("The download does not match the checksum of the release. Nothing was changed."); UpdateState(); return;
            }
            Say("Checksum ok. Restarting with the new launcher ...");
            bool ok = IsVise(Target) || IsRunner(Target);
            string args = ok ? " --install \"" + Path.GetFullPath(Target) + "\"" : "";
            string inner = "ping -n 4 127.0.0.1 >nul & move /y \"" + tmp + "\" \"" + me + "\" >nul & start \"\" \"" + me + "\"" + args;
            Process.Start(new ProcessStartInfo("cmd.exe", "/c \"" + inner + "\"") { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = dir });
            Environment.Exit(0);
        }
        catch (Exception ex) { bar.Value = 0; Say("Update failed: " + ex.Message); UpdateState(); }
    }

    // ---- settings + controls (saved data of the mod, vise.ini) --------------------------------------
    string loadedFor;
    string StorePath { get { return Path.Combine(Path.GetFullPath(Target), "scripts", ".data", "leonida_patrol.json"); } }

    static bool GameRunning(string target)
    {
        string full;
        try { full = Path.GetFullPath(target).TrimEnd('\\') + "\\"; } catch { return false; }
        int me = Process.GetCurrentProcess().Id;
        foreach (var p in Process.GetProcesses())
        {
            try
            {
                if (p.Id == me) continue;
                string n = p.ProcessName.ToLowerInvariant();
                if (n.Contains("launcher") || n.Contains("setup")) continue;
                string f = null;
                try { f = p.MainModule.FileName; } catch { }
                if (f != null && f.StartsWith(full, StringComparison.OrdinalIgnoreCase)) return true;
                if (f == null && (n.StartsWith("larp") || n.StartsWith("vodka"))) return true;
            }
            catch { }
            finally { p.Dispose(); }
        }
        return false;
    }

    static string IniGet(string ini, string key)
    {
        try
        {
            if (!File.Exists(ini)) return null;
            foreach (var l in File.ReadAllLines(ini))
            {
                var m = Regex.Match(l, "^\\s*" + key + "\\s*=\\s*(\\S+)", RegexOptions.IgnoreCase);
                if (m.Success) return m.Groups[1].Value;
            }
        }
        catch { }
        return null;
    }

    static void IniSetExact(string ini, string key, string val)
    {
        var lines = new List<string>();
        if (File.Exists(ini)) lines.AddRange(File.ReadAllLines(ini));
        int i = lines.FindIndex(l => Regex.IsMatch(l, "^\\s*" + key + "\\s*=", RegexOptions.IgnoreCase));
        if (i >= 0) lines[i] = key + " = " + val;
        else
        {
            int head = lines.FindIndex(l => l.Trim().Equals("[vise]", StringComparison.OrdinalIgnoreCase));
            if (head < 0) { lines.Insert(0, "[vise]"); head = 0; }
            lines.Insert(head + 1, key + " = " + val);
        }
        File.WriteAllLines(ini, lines.ToArray(), Encoding.ASCII);
    }

    void SetNote(Label l, string text, Color tone) { l.Text = text; l.ForeColor = tone; }

    void LoadSettings(bool defaults)
    {
        bool ok = IsVise(Target);
        StoreFile st = null;
        if (ok && !defaults) st = StoreFile.Load(StorePath);
        for (int i = 0; i < BoolDefs.Length; i++)
        {
            string raw = st != null ? st.Get(BoolDefs[i].Key) : null;
            setRows[i].On = raw == "true" ? true : raw == "false" ? false : BoolDefs[i].On;
            setRows[i].Enabled = ok; setRows[i].Invalidate();
        }
        int pre = 0;
        if (st != null) { int n; string raw = st.Get("icon_screen_preset"); if (raw != null && int.TryParse(raw, out n) && n >= 1 && n <= 4) pre = n - 1; }
        rowScreen.Idx = pre; rowScreen.Enabled = ok; rowScreen.Invalidate();
        int tick = 0;
        if (ok && !defaults)
        {
            int hz; string v = IniGet(Path.Combine(Path.GetFullPath(Target), "vise.ini"), "tick_hz");
            if (v != null && int.TryParse(v, out hz)) { tick = TickVals.Length - 1; for (int i = 0; i < TickVals.Length; i++) if (TickVals[i] >= hz) { tick = i; break; } }
        }
        rowTick.Idx = tick; rowTick.Enabled = ok; rowTick.Invalidate();
        string kb = st != null ? st.Get("keybinds") : null;
        for (int i = 0; i < keyRows.Length; i++)
        {
            string b = keyRows[i].Default;
            if (kb != null)
            {
                var m = Regex.Match(kb, "\"" + KeyDefs[i][0] + "\"\\s*:\\s*\"([^\"]+)\"");
                if (m.Success) b = m.Groups[1].Value;
            }
            keyRows[i].Binding = b; keyRows[i].Enabled = ok; keyRows[i].Invalidate();
        }
        btnSetSave.Enabled = ok;
        loadedFor = Target;
        CheckConflicts();
        if (!ok) { SetNote(setNote, "Pick your game folder on the Play page first.", Theme.Muted); SetNote(keyNote, "Pick your game folder on the Play page first.", Theme.Muted); }
        else SetNote(setNote, "", Theme.Muted);
    }

    void CheckConflicts()
    {
        bool any = false;
        foreach (var r in keyRows)
        {
            r.Conflict = false;
            foreach (var o in keyRows) if (o != r && string.Equals(o.Binding, r.Binding, StringComparison.OrdinalIgnoreCase)) r.Conflict = true;
            if (r.Conflict) any = true;
            r.Invalidate();
        }
        btnKeySave.Enabled = !any && IsVise(Target);
        if (any) SetNote(keyNote, "Two actions use the same key. Change one of them to save.", Theme.Red);
        else SetNote(keyNote, "Siren: the game's own key G (controller: RB + D-pad Down). Tapping Alt alone also tries it.", Theme.Muted);
    }

    void SaveSettings()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(setNote, "Pick your game folder first.", Theme.Red); return; }
            if (GameRunning(Target)) { SetNote(setNote, "Close the game first: it would overwrite this.", Theme.Red); return; }
            var st = StoreFile.Load(StorePath);
            if (st == null) { SetNote(setNote, "The saved data file cannot be read; nothing changed.", Theme.Red); return; }
            for (int i = 0; i < BoolDefs.Length; i++) st.Set(BoolDefs[i].Key, setRows[i].On ? "true" : "false");
            if (setRows[5].On && st.Get("morph_on_duty") == "true") st.Set("morph_on_duty", "false"); // uniform and officer takeover exclude each other
            st.Set("icon_screen_preset", (rowScreen.Idx + 1).ToString());
            st.Save(StorePath);
            string ini = Path.Combine(Path.GetFullPath(Target), "vise.ini");
            if (File.Exists(ini)) IniSetExact(ini, "tick_hz", TickVals[rowTick.Idx].ToString());
            SetNote(setNote, "Saved. Takes effect at the next game start.", Theme.Green);
            Say("Settings saved.");
        }
        catch (Exception ex) { SetNote(setNote, "Could not save: " + ex.Message, Theme.Red); }
    }

    void SaveControls()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(keyNote, "Pick your game folder first.", Theme.Red); return; }
            if (GameRunning(Target)) { SetNote(keyNote, "Close the game first: it would overwrite this.", Theme.Red); return; }
            var st = StoreFile.Load(StorePath);
            if (st == null) { SetNote(keyNote, "The saved data file cannot be read; nothing changed.", Theme.Red); return; }
            var sb = new StringBuilder("{");
            for (int i = 0; i < keyRows.Length; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append('"').Append(KeyDefs[i][0]).Append("\":\"").Append(keyRows[i].Binding).Append('"');
            }
            sb.Append('}');
            st.Set("keybinds", sb.ToString());
            st.Save(StorePath);
            SetNote(keyNote, "Saved. The new keys work from the next game start.", Theme.Green);
            Say("Controls saved.");
        }
        catch (Exception ex) { SetNote(keyNote, "Could not save: " + ex.Message, Theme.Red); }
    }

    void StartGame()
    {
        try
        {
            string launch = Path.Combine(Path.GetFullPath(Target), "launch.ps1");
            string vodka = Path.Combine(Path.GetFullPath(Target), "vodka-launcher.exe");
            if (!File.Exists(launch) && File.Exists(vodka))
            {
                Process.Start(new ProcessStartInfo(vodka) { WorkingDirectory = Path.GetDirectoryName(vodka), UseShellExecute = true });
                Say("VODKA launcher started.");
                return;
            }
            Process.Start(new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -File \"" + launch + "\"" + (StartAsSeriesS ? " -SeriesS" : ""))
                { WorkingDirectory = Path.GetDirectoryName(launch), UseShellExecute = true });
            Say("Game runner started as " + (StartAsSeriesS ? "Series S." : "Series X."));
        }
        catch (Exception ex) { Say("Could not start the game: " + ex.Message); }
    }
}
