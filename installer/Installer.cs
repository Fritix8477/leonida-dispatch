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
using System.Linq;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

[assembly: AssemblyTitle("Leonida Patrol FR - Fritix")]
[assembly: AssemblyDescription("Lanceur, installation et mises à jour de Leonida Patrol FR")]
[assembly: AssemblyCompany("Fritix")]
[assembly: AssemblyProduct("Leonida Patrol FR")]
[assembly: AssemblyInformationalVersion("@VERSION@")]

static class Theme
{
    public static readonly Color Bg = Color.FromArgb(13, 19, 30);
    public static readonly Color Panel = Color.FromArgb(22, 31, 45);
    public static readonly Color Border = Color.FromArgb(43, 56, 76);
    public static readonly Color Text = Color.FromArgb(239, 244, 250);
    public static readonly Color Muted = Color.FromArgb(163, 177, 197);
    public static readonly Color Blue = Color.FromArgb(65, 143, 255);
    public static readonly Color Pink = Color.FromArgb(83, 208, 229);
    public static readonly Color Red = Color.FromArgb(240, 70, 84);
    public static readonly Color Green = Color.FromArgb(61, 214, 140);
    public static readonly Color Amber = Color.FromArgb(250, 192, 97);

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
    public enum K { Primary, Secondary, Accent, Navigation, Minimize, Close }
    public K Kind = K.Secondary;
    public bool Selected;
    bool hot, down;

    public PBtn()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
            | ControlStyles.Selectable | ControlStyles.SupportsTransparentBackColor | ControlStyles.StandardClick, true);
        BackColor = Color.Transparent;
        Cursor = Cursors.Hand;
        TabStop = true;
        AccessibleRole = AccessibleRole.PushButton;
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
                Color fill = down ? Color.FromArgb(29, 86, 167) : hot ? Color.FromArgb(55, 134, 241) : Color.FromArgb(43, 115, 218);
                using (var b = new SolidBrush(fill)) g.FillPath(b, path);
                using (var p = new Pen(Color.FromArgb(100, 145, 210, 255))) g.DrawPath(p, path);
            }
            else if (Kind == K.Navigation)
            {
                if (Selected || hot)
                    using (var b = new SolidBrush(Selected ? Color.FromArgb(32, 54, 80) : Theme.Panel)) g.FillPath(b, path);
                if (Selected)
                    using (var b = new SolidBrush(Theme.Pink)) g.FillRectangle(b, 1, 8, 3, Height - 16);
                textCol = Selected ? Theme.Text : Theme.Muted;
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
                using (var sf = new StringFormat { Alignment = Kind == K.Navigation ? StringAlignment.Near : StringAlignment.Center, LineAlignment = StringAlignment.Center })
                using (var b = new SolidBrush(textCol)) g.DrawString(Text, Font, b, new RectangleF(Kind == K.Navigation ? 17 : 0, down ? 1 : 0, Width - (Kind == K.Navigation ? 17 : 0), Height), sf);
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
        if (key == Keys.F4) { Note = "F4 ouvre le menu VISE"; Invalidate(); return true; }
        string name = KeyName(key);
        if (name == null) { Note = "Lettre, chiffre ou touche F"; Invalidate(); return true; }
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
        string txt = Listening ? (Note.Length > 0 ? Note : "APPUYEZ SUR UNE TOUCHE") : Binding;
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

// GitHub is the public release channel. No account or token is needed.
public sealed class ReleaseAsset
{
    public string name { get; set; }
    public string browser_download_url { get; set; }
    public string digest { get; set; }
    public long size { get; set; }
}

public sealed class LauncherRelease
{
    public string tag_name { get; set; }
    public string name { get; set; }
    public string body { get; set; }
    public string html_url { get; set; }
    public ReleaseAsset[] assets { get; set; }

    public const string Repo = "https://github.com/Fritix8477/leonida-patrol-fr";
    const string Api = "https://api.github.com/repos/Fritix8477/leonida-patrol-fr/releases/latest";

    static int[] Parts(string version)
    {
        var m = Regex.Match(version ?? "", @"^v?(\d+\.\d+\.\d+)(?:-fr(?:\.(\d+(?:\.\d+)*))?)?$", RegexOptions.IgnoreCase);
        if (!m.Success) throw new FormatException("Version GitHub non reconnue.");
        return (m.Groups[1].Value + (m.Groups[2].Success ? "." + m.Groups[2].Value : "")).Split('.').Select(int.Parse).ToArray();
    }

    public static int Compare(string a, string b)
    {
        var x = Parts(a); var y = Parts(b);
        for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            int p = i < x.Length ? x[i] : 0, q = i < y.Length ? y[i] : 0;
            if (p != q) return p.CompareTo(q);
        }
        return 0;
    }

    static HttpWebRequest Request(string url)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var req = (HttpWebRequest)WebRequest.Create(url);
        req.UserAgent = "LeonidaPatrolFR-Fritix";
        req.Timeout = 12000; req.ReadWriteTimeout = 20000;
        return req;
    }

    public static LauncherRelease Fetch()
    {
        var req = Request(Api);
        req.Accept = "application/vnd.github+json";
        using (var response = req.GetResponse())
        using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8))
        {
            var release = new JavaScriptSerializer().Deserialize<LauncherRelease>(reader.ReadToEnd());
            Parts(release.tag_name);
            return release;
        }
    }

    public ReleaseAsset Installer()
    {
        var prefix = Repo + "/releases/download/" + tag_name + "/";
        return (assets ?? new ReleaseAsset[0]).FirstOrDefault(a => a.name != null && a.browser_download_url != null
            && a.name.StartsWith("LeonidaPatrolLauncher-", StringComparison.OrdinalIgnoreCase)
            && a.name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && a.size > 0
            && a.browser_download_url == prefix + Uri.EscapeDataString(a.name));
    }

    public static void Download(ReleaseAsset asset, string destination, Action<int> progress)
    {
        string tmp = destination + ".part-" + Guid.NewGuid().ToString("N");
        try
        {
            var req = Request(asset.browser_download_url);
            using (var response = req.GetResponse())
            using (var input = response.GetResponseStream())
            using (var output = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                var buffer = new byte[65536]; long total = 0; int previous = -1, n;
                while ((n = input.Read(buffer, 0, buffer.Length)) > 0)
                {
                    total += n;
                    if (total > asset.size) throw new IOException("La taille du fichier ne correspond pas à GitHub.");
                    output.Write(buffer, 0, n);
                    int pct = (int)(100 * total / asset.size);
                    if (pct != previous) { progress(pct); previous = pct; }
                }
                if (total != asset.size) throw new IOException("Téléchargement incomplet.");
            }
            if (!string.IsNullOrEmpty(asset.digest))
                using (var sha = SHA256.Create())
                using (var input = File.OpenRead(tmp))
                {
                    string digest = "sha256:" + BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "");
                    if (!digest.Equals(asset.digest, StringComparison.OrdinalIgnoreCase)) throw new IOException("Empreinte SHA-256 incorrecte.");
                }
            if (File.Exists(destination)) File.Replace(tmp, destination, null);
            else File.Move(tmp, destination);
        }
        finally { if (File.Exists(tmp)) File.Delete(tmp); }
    }
}

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        string target = null, icon = null; bool un = false;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i].Equals("-Target", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) target = args[++i];
            else if (args[i].Equals("-Uninstall", StringComparison.OrdinalIgnoreCase)) un = true;
            else if (args[i].Equals("--make-icon", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) icon = args[++i];
        }
        if (icon != null) { Theme.MakeIcon(icon); return; }
        if (target != null)
        {
            var f = new MainForm();
            Environment.Exit(f.RunSilent(target, un));
        }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new MainForm());
    }
}

class MainForm : Form
{
    const string Version = "@VERSION@";
    const int HeroH = 168, SideW = 220, PageW = 800, WinW = 1020, WinH = 744, ContentW = 736;
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, int w, int l);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr h, string app, string list);

    ComboBox folders = new ComboBox();
    PBtn btnSearch = new PBtn(), btnBrowse = new PBtn(), btnInstall = new PBtn(), btnRemove = new PBtn(),
        btnStart = new PBtn(), btnLog = new PBtn();
    Chip chip = new Chip();
    PBar bar = new PBar();
    TextBox log = new TextBox();
    Font fSub, fLabel, fBtn, fBtnBig, fPill, fTitle, fNav;
    Image logo;
    DPanel[] pages = new DPanel[5];
    PBtn[] navButtons = new PBtn[5];
    int page = 0;
    static readonly string[] NavNames = { "Accueil", "Paramètres", "Commandes", "Mises à jour", "Aide et journal" };
    Label homeUpdate = new Label(), gameInfo = new Label(), updateTitle = new Label(), updateDetail = new Label(), downloadDetail = new Label();
    PBtn btnHomeUpdate = new PBtn(), btnCheck = new PBtn(), btnDownload = new PBtn(), btnRelease = new PBtn();
    PBar downloadBar = new PBar();
    TextBox releaseNotes = new TextBox();
    LauncherRelease latestRelease;
    bool checkingUpdate, downloading, installing, operationFailed, silent;
    string downloadedPath;

    // settings page
    struct Def { public string Key, Title, Desc; public bool On; }
    static readonly Def[] BoolDefs = new[] {
        new Def { Key = "show_hud", Title = "Interface de patrouille", Desc = "Grade, expérience et appels à l'écran.", On = true },
        new Def { Key = "callouts_enabled", Title = "Appels du central", Desc = "Recevez des interventions aléatoires pendant votre service.", On = true },
        new Def { Key = "dispatch_voice", Title = "Voix radio", Desc = "Active les voix du central et des agents.", On = true },
        new Def { Key = "radio_chatter", Title = "Trafic radio", Desc = "Messages des autres unités pendant la patrouille.", On = true },
        new Def { Key = "yield_traffic", Title = "Priorité de passage", Desc = "Les véhicules se rangent lorsque vos gyrophares sont allumés.", On = true },
        new Def { Key = "uniform_on_duty", Title = "Uniforme de police", Desc = "Équipe automatiquement la tenue de service.", On = true },
        new Def { Key = "own_suspects", Title = "Générer les suspects", Desc = "Crée des suspects dédiés aux interventions.", On = true },
        new Def { Key = "show_station_icons", Title = "Icônes des commissariats", Desc = "Affiche un repère au-dessus de chaque commissariat.", On = true },
        new Def { Key = "animal_filter", Title = "Filtrer les animaux", Desc = "Empêche les nouvelles apparitions d'animaux en service.", On = false },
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
        new[] { "duty", "Service au commissariat", "Alt+P", "LB + croix bas" },
        new[] { "accept", "Accepter un appel", "Alt+Y", "Croix droite" },
        new[] { "stop", "Faire ranger / interagir", "Alt+R", "Croix gauche" },
        new[] { "finish", "Terminer l'intervention", "Alt+X", "LB + croix gauche" },
        new[] { "transport", "Transport de détenus", "Alt+T", "RB + croix droite" },
        new[] { "backup", "Renforts en patrouille", "Alt+B", "LB + croix bas" },
        new[] { "command", "Donner un ordre en visant", "Alt+G", "X" },
        new[] { "hud", "Afficher / masquer le HUD", "Alt+H", "Menu F4" },
        new[] { "lights", "Gyrophares", "Q", "L3 / RB + croix haut" },
        new[] { "pattern", "Changer le mode lumineux", "Shift+Q", "-" },
    };
    KeyRow[] keyRows = new KeyRow[KeyDefs.Length];

    public MainForm()
    {
        Text = "Leonida Patrol FR — Fritix";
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
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.jpg"))
            using (var original = new Bitmap(s)) logo = new Bitmap(original);
        }
        catch { }
        using (var rp = Theme.Round(new RectangleF(0, 0, Width, Height), 16)) Region = new Region(rp);

        fSub = new Font("Segoe UI", 9f);
        fLabel = new Font("Segoe UI Semibold", 8.5f);
        fBtn = new Font("Segoe UI Semibold", 9.5f);
        fBtnBig = new Font("Segoe UI Semibold", 12f);
        fPill = new Font("Segoe UI Semibold", 9f);
        fTitle = new Font("Segoe UI Semibold", 21f);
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
        BuildUpdates(pages[3]);
        BuildHelp(pages[4]);
        Controls.AddRange(pages);
        for (int i = 0; i < navButtons.Length; i++)
        {
            int index = i;
            var button = new PBtn { Text = NavNames[i], Font = fNav, Kind = PBtn.K.Navigation, Selected = i == 0 };
            button.SetBounds(14, 122 + i * 48, SideW - 28, 42);
            button.Click += (s, e) => ShowPage(index);
            navButtons[i] = button; Controls.Add(button);
        }
        string remembered = CfgGet("game_folder", "");
        if (IsVise(remembered) || IsRunner(remembered)) folders.Text = remembered;
        Shown += (s, e) =>
        {
            Say("Bienvenue dans Leonida Patrol FR par Fritix.");
            if (Target.Length == 0) StartSearch();
            else Say("Dossier précédent retrouvé.");
            CheckForUpdates();
        };
        FormClosing += (s, e) => { if (installing || downloading) e.Cancel = true; };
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

    Label PlaceLabel(Control host, string text, Font font, Color ink, int x, int y, int w, int h, Label label = null)
    {
        label = label ?? new Label();
        label.Text = text; label.Font = font; label.ForeColor = ink; label.BackColor = host.BackColor;
        label.SetBounds(x, y, w, h); host.Controls.Add(label);
        return label;
    }

    DPanel Card(Control host, int x, int y, int width, int height)
    {
        var card = new DPanel { BackColor = Theme.Panel };
        card.SetBounds(x, y, width, height);
        card.Paint += (s, e) => { using (var pen = new Pen(Theme.Border)) e.Graphics.DrawRectangle(pen, 0, 0, card.Width - 1, card.Height - 1); };
        host.Controls.Add(card);
        return card;
    }

    void BuildPlay(DPanel p)
    {
        p.Paint += PaintHero;
        PlaceLabel(p, "Installation et lancement", fTitle, Theme.Text, 30, 176, 550, 40);
        PlaceLabel(p, "Installez le mod dans votre dossier GTA VI, puis lancez votre jeu.", fSub, Theme.Muted, 33, 217, 720, 22);
        var author = PlaceLabel(p, "FRITIX  /  ÉDITION FR", fPill, Theme.Pink, 550, 184, 218, 26);
        author.TextAlign = ContentAlignment.MiddleRight;

        var updateCard = Card(p, 32, 247, ContentW, 64);
        PlaceLabel(updateCard, "Version du lanceur  ·  " + Version, fLabel, Theme.Muted, 16, 8, 460, 20);
        PlaceLabel(updateCard, "Vérification des mises à jour…", fBtn, Theme.Blue, 16, 30, 500, 24, homeUpdate);
        btnHomeUpdate.Text = "Mises à jour"; btnHomeUpdate.Font = fBtn; btnHomeUpdate.Kind = PBtn.K.Accent;
        btnHomeUpdate.SetBounds(536, 13, 184, 38); updateCard.Controls.Add(btnHomeUpdate);
        btnHomeUpdate.Click += (s, e) => ShowPage(3);

        var gameCard = Card(p, 32, 323, ContentW, 200);
        PlaceLabel(gameCard, "Dossier du jeu", fBtnBig, Theme.Text, 16, 10, 350, 28);
        folders.FlatStyle = FlatStyle.Flat; folders.DropDownStyle = ComboBoxStyle.DropDown;
        folders.BackColor = Theme.Bg; folders.ForeColor = Theme.Text; folders.Font = new Font("Segoe UI", 10.5f);
        folders.SetBounds(16, 48, 474, 30);
        folders.AccessibleName = "Dossier du runner GTA VI";
        btnBrowse.Text = "Parcourir"; btnBrowse.Font = fBtn; btnBrowse.SetBounds(500, 43, 106, 38);
        btnSearch.Text = "Rechercher"; btnSearch.Font = fBtn; btnSearch.SetBounds(612, 43, 108, 38);

        chip.Font = fPill; chip.SetBounds(16, 91, 220, 26); chip.BackColor = Theme.Panel;
        PlaceLabel(gameCard, "Sélectionnez un dossier compatible.", fSub, Theme.Muted, 248, 91, 472, 27, gameInfo);
        bar.SetBounds(16, 126, 704, 6);
        btnInstall.Kind = PBtn.K.Primary; btnInstall.Text = "Installer le mod"; btnInstall.Font = fBtnBig; btnInstall.SetBounds(16, 144, 272, 42);
        btnStart.Kind = PBtn.K.Accent; btnStart.Text = "Lancer le jeu"; btnStart.Font = fBtnBig; btnStart.SetBounds(298, 144, 254, 42);
        btnRemove.Text = "Désinstaller"; btnRemove.Font = fBtn; btnRemove.SetBounds(562, 144, 158, 42);
        gameCard.Controls.AddRange(new Control[] { folders, btnBrowse, btnSearch, chip, bar, btnInstall, btnStart, btnRemove });

        rowSeriesS.Title = "Mode Series S"; rowSeriesS.Desc = "Pour les runners utilisant launch.ps1. Désactivé = Series X.";
        rowSeriesS.On = StartAsSeriesS; rowSeriesS.SetBounds(32, 535, ContentW, 42);
        rowSeriesS.Changed += (s, e) => CfgSet("series_s", rowSeriesS.On ? "1" : "0");
        p.Controls.Add(rowSeriesS);

        var logBox = Card(p, 32, 589, ContentW, 126);
        PlaceLabel(logBox, "Journal des opérations", fBtn, Theme.Text, 16, 8, 380, 26);
        btnLog.Text = "Ouvrir vise.log"; btnLog.Font = fLabel; btnLog.SetBounds(574, 7, 146, 30);
        log.Multiline = true; log.ReadOnly = true; log.ScrollBars = ScrollBars.Vertical; log.BorderStyle = BorderStyle.None;
        log.BackColor = Theme.Panel; log.ForeColor = Theme.Muted; log.Font = new Font("Consolas", 9f);
        log.SetBounds(16, 42, 704, 74);
        log.HandleCreated += (s, e) => { try { SetWindowTheme(log.Handle, "DarkMode_Explorer", null); } catch { } };
        logBox.Controls.AddRange(new Control[] { log, btnLog });
        AddChrome(p);
        btnSearch.Click += (s, e) => StartSearch();
        btnBrowse.Click += (s, e) => Browse();
        btnInstall.Click += (s, e) => Install();
        btnRemove.Click += (s, e) => { if (MessageBox.Show(this, "Désinstaller Leonida Patrol FR de ce dossier ? Vos données de carrière seront conservées.", "Désinstallation", MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes) Remove(); };
        btnStart.Click += (s, e) => StartGame();
        btnLog.Click += (s, e) => ShowLog();
        folders.TextChanged += (s, e) => UpdateState();
        folders.SelectionChangeCommitted += (s, e) => { if (IsRunner(Target) || IsVise(Target)) CfgSet("game_folder", Target); };
    }

    void BuildSettings(DPanel p)
    {
        Heading(p, "Paramètres", "Fermez le jeu avant de modifier les options. Elles s'appliquent au prochain lancement.");
        int y = 82;
        for (int i = 0; i < BoolDefs.Length; i++)
        {
            var r = new SettingRow { Title = BoolDefs[i].Title, Desc = BoolDefs[i].Desc, On = BoolDefs[i].On };
            r.SetBounds(32, y, ContentW, 42); y += 46; setRows[i] = r; p.Controls.Add(r);
        }
        rowScreen.Title = "Résolution des icônes"; rowScreen.Desc = "Ajustez si les repères des commissariats sont mal placés."; rowScreen.IsToggle = false;
        rowScreen.Choices = ScreenNames; rowScreen.SetBounds(32, y, ContentW, 42); y += 46; p.Controls.Add(rowScreen);
        rowTick.Title = "Fréquence du script"; rowTick.Desc = "Adaptez la fréquence à votre écran."; rowTick.IsToggle = false;
        rowTick.Choices = TickNames; rowTick.SetBounds(32, y, ContentW, 42); y += 46; p.Controls.Add(rowTick);

        btnSetSave.Kind = PBtn.K.Primary; btnSetSave.Text = "Enregistrer"; btnSetSave.Font = fBtn; btnSetSave.SetBounds(32, 646, 190, 46);
        btnSetDef.Text = "Réinitialiser"; btnSetDef.Font = fBtn; btnSetDef.SetBounds(234, 646, 170, 46);
        setNote.AutoSize = false; setNote.SetBounds(420, 646, 348, 46); setNote.TextAlign = ContentAlignment.MiddleRight;
        setNote.ForeColor = Theme.Muted; setNote.Font = fSub; setNote.BackColor = Theme.Bg;
        p.Controls.AddRange(new Control[] { btnSetSave, btnSetDef, setNote });
        AddChrome(p);
        btnSetSave.Click += (s, e) => SaveSettings();
        btnSetDef.Click += (s, e) => { LoadSettings(true); setNote.ForeColor = Theme.Muted; setNote.Text = "Valeurs par défaut. Enregistrez pour les appliquer."; };
    }

    void BuildControls(DPanel p)
    {
        Heading(p, "Commandes", "Cliquez sur une touche pour la modifier. Clic droit pour réinitialiser, Échap pour annuler.");
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            using (var b = new SolidBrush(Theme.Muted))
            {
                e.Graphics.DrawString("ACTION", fLabel, b, 48, 84);
                e.Graphics.DrawString("CLAVIER", fLabel, b, 340, 84);
                e.Graphics.DrawString("MANETTE", fLabel, b, 544, 84);
            }
        };
        int y = 106;
        for (int i = 0; i < KeyDefs.Length; i++)
        {
            var r = new KeyRow { Title = KeyDefs[i][1], Default = KeyDefs[i][2], Binding = KeyDefs[i][2], Pad = KeyDefs[i][3] };
            r.SetBounds(32, y, ContentW, 42); y += 46; keyRows[i] = r; p.Controls.Add(r);
            r.Changed += (s, e) => CheckConflicts();
        }
        keyNote.AutoSize = false; keyNote.SetBounds(32, 580, ContentW, 40); keyNote.ForeColor = Theme.Muted; keyNote.Font = fSub; keyNote.BackColor = Theme.Bg;
        keyNote.Text = "LB + croix bas : service au commissariat, renforts en patrouille. Sirène : G ou RB + croix bas.";
        btnKeySave.Kind = PBtn.K.Primary; btnKeySave.Text = "Enregistrer"; btnKeySave.Font = fBtn; btnKeySave.SetBounds(32, 646, 190, 46);
        btnKeyDef.Text = "Réinitialiser"; btnKeyDef.Font = fBtn; btnKeyDef.SetBounds(234, 646, 170, 46);
        p.Controls.AddRange(new Control[] { keyNote, btnKeySave, btnKeyDef });
        AddChrome(p);
        btnKeySave.Click += (s, e) => SaveControls();
        btnKeyDef.Click += (s, e) => { foreach (var r in keyRows) r.Binding = r.Default; CheckConflicts(); foreach (var r in keyRows) r.Invalidate(); };
    }

    void BuildUpdates(DPanel p)
    {
        Heading(p, "Mises à jour", "Vérifiez les versions publiées sur le dépôt GitHub de Fritix.");
        var card = Card(p, 32, 90, ContentW, 174);
        PlaceLabel(card, "Lanceur installé  ·  v" + Version, fLabel, Theme.Muted, 18, 12, 700, 22);
        PlaceLabel(card, "Vérification en attente", fTitle, Theme.Text, 16, 38, 704, 40, updateTitle);
        PlaceLabel(card, "Recherche de la dernière version publique…", fSub, Theme.Muted, 18, 86, 700, 38, updateDetail);
        btnCheck.Text = "Vérifier maintenant"; btnCheck.Font = fBtn; btnCheck.Kind = PBtn.K.Accent; btnCheck.SetBounds(18, 126, 202, 36);
        btnDownload.Text = "Télécharger la mise à jour"; btnDownload.Font = fBtn; btnDownload.Kind = PBtn.K.Primary; btnDownload.Enabled = false; btnDownload.SetBounds(230, 126, 246, 36);
        btnRelease.Text = "Voir la release"; btnRelease.Font = fBtn; btnRelease.SetBounds(486, 126, 230, 36);
        card.Controls.AddRange(new Control[] { btnCheck, btnDownload, btnRelease });
        btnCheck.Click += (s, e) => CheckForUpdates();
        btnDownload.Click += (s, e) => DownloadUpdate();
        btnRelease.Click += (s, e) => OpenLink(latestRelease != null ? LauncherRelease.Repo + "/releases/tag/" + latestRelease.tag_name : LauncherRelease.Repo + "/releases/latest");
        downloadBar.SetBounds(32, 278, ContentW, 7); p.Controls.Add(downloadBar);
        PlaceLabel(p, "", fSub, Theme.Muted, 32, 293, ContentW, 34, downloadDetail);
        var notes = Card(p, 32, 337, ContentW, 375);
        PlaceLabel(notes, "Notes de version", fBtnBig, Theme.Text, 16, 12, 700, 30);
        releaseNotes.Multiline = true; releaseNotes.ReadOnly = true; releaseNotes.ScrollBars = ScrollBars.Vertical;
        releaseNotes.BorderStyle = BorderStyle.None; releaseNotes.BackColor = Theme.Panel; releaseNotes.ForeColor = Theme.Muted;
        releaseNotes.Font = new Font("Segoe UI", 10f); releaseNotes.SetBounds(16, 50, 704, 308);
        releaseNotes.Text = "Les notes apparaîtront après la vérification des mises à jour.";
        notes.Controls.Add(releaseNotes);
        AddChrome(p);
    }

    void UpdateMessage(string title, string detail, Color tone)
    {
        updateTitle.Text = title; updateTitle.ForeColor = tone;
        updateDetail.Text = detail; homeUpdate.Text = title; homeUpdate.ForeColor = tone;
    }

    void RunOnUi(Action action)
    {
        try { if (!IsDisposed && IsHandleCreated) BeginInvoke(action); } catch (InvalidOperationException) { }
    }

    static string PlainNotes(string markdown)
    {
        string text = Regex.Replace(markdown ?? "Aucune note de version.", @"\[([^\]]+)\]\([^\)]+\)", "$1");
        text = Regex.Replace(text, @"(?m)^#{1,6}\s+", "");
        return text.Replace("**", "").Replace("`", "").Replace("\r\n", "\n").Replace("\n", "\r\n");
    }

    void CheckForUpdates()
    {
        if (checkingUpdate || downloading) return;
        checkingUpdate = true; btnCheck.Enabled = false; btnDownload.Enabled = false;
        downloadedPath = null; downloadBar.Value = 0; downloadDetail.Text = "";
        btnHomeUpdate.Text = "Mises à jour"; btnDownload.Text = "Télécharger la mise à jour";
        UpdateMessage("Recherche des mises à jour…", "Connexion au dépôt Fritix8477/leonida-patrol-fr.", Theme.Blue);
        var worker = new Thread(() =>
        {
            try
            {
                var release = LauncherRelease.Fetch();
                int comparison = LauncherRelease.Compare(release.tag_name, Version);
                RunOnUi(() =>
                {
                    latestRelease = release;
                    releaseNotes.Text = PlainNotes(release.body);
                    if (comparison > 0)
                    {
                        UpdateMessage("Votre lanceur n'est pas à jour", "Version " + release.tag_name + " disponible sur GitHub.", Theme.Amber);
                        btnDownload.Text = "Télécharger la mise à jour";
                        btnDownload.Enabled = release.Installer() != null;
                        if (!btnDownload.Enabled) downloadDetail.Text = "Consultez la release pour récupérer le nouvel installateur.";
                    }
                    else if (comparison == 0)
                        UpdateMessage("Votre lanceur est à jour", "Dernière version publique : " + release.tag_name + ".", Theme.Green);
                    else
                        UpdateMessage("Votre lanceur est à jour", "Ce lanceur est plus récent que la version publique " + release.tag_name + ".", Theme.Green);
                    btnHomeUpdate.Text = comparison > 0 ? "Mise à jour disponible" : "Mises à jour";
                    checkingUpdate = false; btnCheck.Enabled = true;
                    Say("GitHub : dernière version " + release.tag_name + ".");
                });
            }
            catch (Exception ex)
            {
                RunOnUi(() =>
                {
                    UpdateMessage("Vérification indisponible", "Connexion impossible ou réponse GitHub invalide. Réessayez plus tard.", Theme.Amber);
                    checkingUpdate = false; btnCheck.Enabled = true; btnDownload.Enabled = false;
                    Say("Mises à jour : " + ex.Message);
                });
            }
        });
        worker.IsBackground = true; worker.Start();
    }

    void DownloadUpdate()
    {
        if (downloadedPath != null)
        {
            try { Process.Start(new ProcessStartInfo(downloadedPath) { UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(downloadedPath) }); Close(); }
            catch (Exception ex) { downloadDetail.Text = "Impossible d'ouvrir le fichier : " + ex.Message; }
            return;
        }
        if (downloading || checkingUpdate || latestRelease == null) return;
        var asset = latestRelease.Installer();
        if (asset == null) return;
        string destination;
        using (var dialog = new SaveFileDialog { Title = "Enregistrer le nouveau lanceur", FileName = asset.name,
            Filter = "Application Windows (*.exe)|*.exe", OverwritePrompt = true })
        {
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            destination = dialog.FileName;
        }
        if (destination.Equals(Application.ExecutablePath, StringComparison.OrdinalIgnoreCase))
        { downloadDetail.Text = "Choisissez un nouveau nom ou un autre dossier."; return; }
        downloading = true; btnCheck.Enabled = false; btnDownload.Enabled = false; downloadBar.Value = 0;
        downloadDetail.ForeColor = Theme.Blue; downloadDetail.Text = "Téléchargement en cours…";
        var worker = new Thread(() =>
        {
            try
            {
                LauncherRelease.Download(asset, destination, pct => RunOnUi(() =>
                { downloadBar.Value = pct / 100f; downloadDetail.Text = "Téléchargement : " + pct + " %"; }));
                RunOnUi(() =>
                {
                    downloadedPath = destination; downloadBar.Value = 1;
                    downloadDetail.ForeColor = Theme.Green; downloadDetail.Text = "Téléchargement vérifié. Ouvrez le nouveau lanceur pour continuer.";
                    btnDownload.Text = "Ouvrir le nouveau lanceur"; downloading = false; btnDownload.Enabled = true; btnCheck.Enabled = true;
                });
            }
            catch (Exception ex)
            {
                RunOnUi(() =>
                {
                    downloadDetail.ForeColor = Theme.Red; downloadDetail.Text = "Échec du téléchargement. Réessayez.";
                    Say(ex.Message); downloadBar.Value = 0; downloading = false; btnDownload.Enabled = true; btnCheck.Enabled = true;
                });
            }
        });
        worker.IsBackground = true; worker.Start();
    }

    void OpenLink(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception ex) { Say("Impossible d'ouvrir le lien : " + ex.Message); }
    }

    PBtn btnHelpLog = new PBtn(), btnHelpFolder = new PBtn(), btnHelpData = new PBtn();
    void BuildHelp(DPanel p)
    {
        Heading(p, "Aide et journal", "Retrouvez le guide d'installation, les fichiers de diagnostic et le dépôt de Fritix.");
        btnHelpLog.Kind = PBtn.K.Primary; btnHelpLog.Text = "Ouvrir vise.log"; btnHelpLog.Font = fBtn; btnHelpLog.SetBounds(32, 96, 200, 46);
        btnHelpFolder.Text = "Dossier du jeu"; btnHelpFolder.Font = fBtn; btnHelpFolder.SetBounds(244, 96, 190, 46);
        btnHelpData.Text = "Données de carrière"; btnHelpData.Font = fBtn; btnHelpData.SetBounds(446, 96, 180, 46);
        p.Controls.AddRange(new Control[] { btnHelpLog, btnHelpFolder, btnHelpData });
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            string[] lines = {
                "1.  Choisissez le dossier du jeu sur l'accueil et installez Leonida Patrol FR.",
                "      VISE est installé automatiquement si nécessaire pour les runners reconnus.",
                "2.  Lancez GTA VI, rejoignez un commissariat et prenez votre service.",
                "      Choisissez la patrouille classique ou le service SWAT.",
                "3.  Configurez vos options et vos raccourcis depuis les onglets dédiés.",
                "",
                "Le mod ne démarre pas ? Ouvrez vise.log et recherchez 'leonida_patrol: loaded'.",
                "Joignez ce journal et le nom de votre runner à votre signalement GitHub.",
                "",
                "Vos données de carrière sont conservées lors des mises à jour et de la désinstallation.",
                "Édition française par FRITIX — basée sur Leonida Patrol de Zockernext.",
            };
            using (var b = new SolidBrush(Theme.Muted)) { float y = 170; foreach (var l in lines) { e.Graphics.DrawString(l, fSub, b, 33, y); y += 24; } }
        };
        AddChrome(p);
        btnHelpLog.Click += (s, e) => ShowLog();
        btnHelpFolder.Click += (s, e) => OpenPath(Target, false);
        btnHelpData.Click += (s, e) => OpenPath(Path.Combine(Target, "scripts", ".data"), true);
        var repo = new PBtn { Text = "Guide sur GitHub", Font = fBtn, Kind = PBtn.K.Accent };
        repo.SetBounds(32, 460, 200, 44); repo.Click += (s, e) => OpenLink(LauncherRelease.Repo);
        var issues = new PBtn { Text = "Signaler un problème", Font = fBtn };
        issues.SetBounds(244, 460, 200, 44); issues.Click += (s, e) => OpenLink(LauncherRelease.Repo + "/issues");
        p.Controls.AddRange(new Control[] { repo, issues });
    }

    void OpenPath(string dir, bool create)
    {
        try
        {
            if (Target.Length == 0) { Say("Sélectionnez d'abord le dossier du jeu."); return; }
            string d = Path.GetFullPath(dir);
            if (create && !Directory.Exists(d) && IsVise(Target)) Directory.CreateDirectory(d);
            if (!Directory.Exists(d)) { Say("Ce dossier n’existe pas encore : " + d); return; }
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + d + "\"") { UseShellExecute = true });
        }
        catch (Exception ex) { Say("Impossible d’ouvrir le dossier : " + ex.Message); }
    }

    // ---- navigation + sidebar --------------------------------------------------------------------
    void ShowPage(int i)
    {
        if (i == page) return;
        page = i;
        for (int k = 0; k < pages.Length; k++) pages[k].Visible = k == i;
        foreach (var b in navButtons) if (b != null) { b.Selected = b == navButtons[i]; b.Invalidate(); }
        if ((i == 1 || i == 2) && loadedFor != Target) LoadSettings(false);
        Invalidate(new Rectangle(0, 0, SideW, Height));
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left && e.X < SideW)
        {
            ReleaseCapture(); SendMessage(Handle, 0xA1, 2, 0);
        }
        base.OnMouseDown(e);
    }

    protected override void OnPaint(PaintEventArgs pe)
    {
        base.OnPaint(pe);
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        using (var b = new SolidBrush(Color.FromArgb(14, 23, 36))) g.FillRectangle(b, 0, 0, SideW, Height);
        using (var pen = new Pen(Theme.Border)) g.DrawLine(pen, SideW - 1, 0, SideW - 1, Height);
        using (var bmp = Theme.TileBitmap(44)) g.DrawImage(bmp, 20, 22, 44, 44);
        using (var f = new Font("Bahnschrift SemiBold", 13f))
        {
            using (var b = new SolidBrush(Theme.Text)) g.DrawString("LEONIDA", f, b, 72, 21);
            using (var b = new SolidBrush(Theme.Pink)) g.DrawString("PATROL FR", f, b, 72, 40);
        }
        using (var b = new SolidBrush(Theme.Muted)) g.DrawString("ÉDITION FRANÇAISE", fLabel, b, 21, 78);
        using (var b = new SolidBrush(Theme.Pink)) g.DrawString("PAR FRITIX", fPill, b, 21, 96);
        using (var b = new SolidBrush(Theme.Muted))
        {
            g.DrawString("v" + Version, fPill, b, 22, Height - 62);
            g.DrawString("GTA VI · VISE " + BundledVise, fSub, b, 22, Height - 40);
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

        var fade = new Rectangle(0, HeroH - 30, W, 30);
        using (var b = new LinearGradientBrush(fade, Color.FromArgb(0, Theme.Bg), Theme.Bg, 90f)) g.FillRectangle(b, fade);
        g.ResetClip();
    }

    public int RunSilent(string target, bool uninstall)
    {
        silent = true;
        folders.Text = target;
        if (!IsVise(Target) && !IsRunner(Target)) return 1;
        if (uninstall) Remove(); else Install();
        try { File.WriteAllText(Path.Combine(Path.GetTempPath(), "leonida-installer.log"), log.Text); } catch { }
        return operationFailed ? 1 : 0;
    }

    void Say(string t) { log.AppendText(t + "\r\n"); }
    string Target { get { return folders.Text.Trim().Trim('"'); } }

    // The VISE bundle inside this exe (resource vise_bundle.zip). The mod is tested with this version; older than MinVise is updated.
    const string BundledVise = "0.8.0", MinVise = "0.8.0";

    // a folder that holds a game runner (VISE goes here when it is missing)
    static string RunnerExecutable(string d)
    {
        try
        {
            if (d.Length == 0 || !Directory.Exists(d)) return null;
            var files = Directory.GetFiles(d, "*.exe");
            foreach (var f in files.OrderBy(f => Path.GetFileName(f).IndexOf("launcher", StringComparison.OrdinalIgnoreCase) >= 0 ? 0 : 1))
            {
                string n = Path.GetFileName(f).ToLowerInvariant();
                if (n.Contains("setup") || n.Contains("unins") || n.Contains("installer")) continue;
                foreach (var stem in new[] { "larp", "vodka", "minixs", "jaxe", "dilih", "sousa", "aura" })
                    if (n.StartsWith(stem)) return f;
            }
        }
        catch { }
        return null;
    }
    static bool IsRunner(string d) { return RunnerExecutable(d) != null; }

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

    // Makes sure VISE is there: installs the bundled one with its own Install-VISE.cmd (non-interactive mode) when it is missing or older than MinVise.
    bool EnsureVise(string target)
    {
        bool has = File.Exists(Path.Combine(target, "vise_core.dll"));
        string ver = has ? ViseVersion(target) : null;
        if (has && ver != null && CompareVersion(ver, MinVise) >= 0) { Say("VISE " + ver + " found."); return true; }
        if (!IsRunner(target))
        {
            Say("Aucun runner reconnu dans ce dossier. Sélectionnez le dossier de GTA VI pour installer VISE.");
            return false;
        }
        Say(has ? "VISE " + (ver ?? "(version inconnue)") + " est trop ancien. Mise à jour vers " + BundledVise + " ..." : "VISE absent. Installation de VISE " + BundledVise + " ...");
        string tmp = Path.Combine(Path.GetTempPath(), "lp-vise-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        try
        {
            Directory.CreateDirectory(tmp);
            string root = Path.GetFullPath(tmp) + Path.DirectorySeparatorChar;
            using (var res = Assembly.GetExecutingAssembly().GetManifestResourceStream("vise_bundle.zip"))
            {
                if (res == null) { Say("L’archive VISE intégrée est absente. Installez VISE avec Install-VISE.cmd."); return false; }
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
            if (!File.Exists(cmd)) { Say("L’archive VISE est incomplète (Install-VISE.cmd absent)."); return false; }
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
                if (!done) { try { pr.Kill(); } catch { } Say("L’installation de VISE a dépassé le délai prévu."); return false; }
                pr.WaitForExit();
                string[] lines; lock (output) lines = output.ToString().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                foreach (var l in lines.Skip(Math.Max(0, lines.Length - 6))) Say("  " + l.Trim());
                if (pr.ExitCode != 0 || !File.Exists(Path.Combine(target, "vise_core.dll")))
                {
                    Say("Installation de VISE impossible (code " + pr.ExitCode + "). Installez-le avec Install-VISE.cmd du VISE Runner Bundle.");
                    return false;
                }
            }
            Say("VISE " + BundledVise + " installé.");
            return true;
        }
        catch (Exception ex) { Say("Échec de l’installation de VISE : " + ex.Message); return false; }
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
        if (searching) return;
        bool vise = IsVise(Target), runner = IsRunner(Target), ok = vise || runner;
        bool installed = vise && File.Exists(Path.Combine(Target, "scripts", "leonida_patrol.luau"));
        btnInstall.Enabled = ok && !installing;
        btnRemove.Enabled = installed && !installing;
        btnBrowse.Enabled = btnSearch.Enabled = folders.Enabled = !installing;
        btnLog.Enabled = btnHelpLog.Enabled = vise;
        btnHelpFolder.Enabled = ok;
        btnHelpData.Enabled = vise;
        rowSeriesS.Enabled = ok && File.Exists(Path.Combine(Target, "launch.ps1")); rowSeriesS.Invalidate();
        btnStart.Enabled = !installing && ok && (runner || File.Exists(Path.Combine(Target, "launch.ps1")));
        string version = installed ? InstalledVersion(Target) : null;
        if (Target.Length == 0) { SetChip("Dossier à sélectionner", Theme.Muted); gameInfo.Text = "Parcourez ou recherchez votre installation de GTA VI."; }
        else if (!ok) { SetChip("Dossier non reconnu", Theme.Red); gameInfo.Text = "Sélectionnez le dossier contenant le runner GTA VI."; }
        else if (!File.Exists(Path.Combine(Target, "vise_core.dll"))) { SetChip("VISE à installer", Theme.Blue); gameInfo.Text = "VISE et le mod seront installés automatiquement."; }
        else if (installed) { SetChip("Mod installé", Theme.Green); gameInfo.Text = "VISE " + (ViseVersion(Target) ?? "détecté") + "  ·  Mod " + (version ?? "version non identifiée"); }
        else { SetChip("Prêt à installer", Theme.Pink); gameInfo.Text = "VISE " + (ViseVersion(Target) ?? "détecté") + "  ·  Mod absent"; }
        btnInstall.Text = installed ? (version == Version ? "Réinstaller le mod" : "Mettre à jour le mod") : "Installer le mod";
        btnInstall.Kind = installed ? PBtn.K.Accent : PBtn.K.Primary;
        btnStart.Kind = installed ? PBtn.K.Primary : PBtn.K.Secondary;
        btnInstall.Invalidate(); btnStart.Invalidate();
    }

    static string VersionMarker(string target) { return Path.Combine(target, "scripts", "leonida_patrol", "fritix-version.txt"); }
    static string InstalledVersion(string target)
    {
        try { return File.Exists(VersionMarker(target)) ? File.ReadAllText(VersionMarker(target)).Trim() : null; }
        catch { return null; }
    }

    // ---- search ----------------------------------------------------------------
    bool searching;
    void StartSearch()
    {
        if (searching) return;
        searching = true;
        btnSearch.Enabled = btnInstall.Enabled = btnRemove.Enabled = false;
        SetChip("Recherche en cours…", Theme.Blue);
        Say("Recherche des dossiers de GTA VI en cours…");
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
                    Say(found.Count == 0 ? "Aucun dossier trouvé. Utilisez Parcourir." : found.Count + " dossier(s) détecté(s).");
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
        if (File.Exists(Path.Combine(dir, "vise_core.dll")) || IsRunner(dir)) { found.Add(dir.TrimEnd('\\')); return; }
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
            dlg.Description = "Choisissez le dossier contenant votre runner GTA VI ou vise_core.dll.";
            if (dlg.ShowDialog(this) == DialogResult.OK)
            {
                folders.Text = dlg.SelectedPath;
                if (IsRunner(Target) || IsVise(Target)) CfgSet("game_folder", Target);
            }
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

    // The game keeps a loaded plugin locked: it can be renamed but not overwritten, so the old one moves to
    // plugins\.disabled and the new one loads at the next game start. Returns true when the file changed.
    static bool SetPlugin(string target, bool install)
    {
        bool official = SetPluginFile(target, install, "leonida_native.asi");
        bool swat = SetPluginFile(target, install, "leonida_fr_swat.asi");
        return official || swat;
    }

    static bool SetPluginFile(string target, bool install, string name)
    {
        string dir = Path.Combine(target, "plugins"), file = Path.Combine(dir, name);
        byte[] fresh = null;
        if (install)
            using (var res = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
            using (var ms = new MemoryStream()) { res.CopyTo(ms); fresh = ms.ToArray(); }
        if (File.Exists(file))
        {
            if (install && File.ReadAllBytes(file).SequenceEqual(fresh)) return false;
            string old = Path.Combine(dir, ".disabled");
            Directory.CreateDirectory(old);
            string bak = Path.Combine(old, name + ".bak");
            if (File.Exists(bak))
            {
                try { File.Delete(bak); }
                catch (Exception) { bak = Path.Combine(old, name + "." + DateTime.Now.Ticks + ".bak"); }
            }
            File.Move(file, bak);
        }
        if (!install) return true;
        Directory.CreateDirectory(dir);
        File.WriteAllBytes(file, fresh);
        return true;
    }

    void Install()
    {
        if (installing) return;
        operationFailed = false;
        if (GameRunning(Target)) { operationFailed = true; Say("Fermez le jeu avant d'installer ou de mettre à jour le mod."); return; }
        installing = true; UpdateState();
        try
        {
            bar.Value = 0.02f;
            string target = Path.GetFullPath(Target), scripts = Path.Combine(target, "scripts");
            if (!EnsureVise(target)) { bar.Value = 0; operationFailed = true; Say("Échec de l'installation : VISE est indisponible."); return; }
            SetChip("Installation en cours…", Theme.Blue);
            bar.Value = 0.1f;
            Directory.CreateDirectory(scripts);
            if (!File.Exists(Path.Combine(scripts, "lib", "ui_kit.luau")))
                Say("Attention : scripts\\lib\\ui_kit.luau est absent. Vérifiez VISE.");
            DeleteModFiles(scripts); // also clears modules of older versions
            int count = 0;
            using (var res = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
            using (var zip = new ZipArchive(res, ZipArchiveMode.Read))
            {
                string root = Path.GetFullPath(scripts) + Path.DirectorySeparatorChar;
                int total = zip.Entries.Count;
                foreach (var e in zip.Entries)
                {
                    if (e.FullName.EndsWith("/")) continue;
                    string dest = Path.GetFullPath(Path.Combine(scripts, e.FullName.Replace('/', '\\')));
                    if (!dest.StartsWith(root, StringComparison.OrdinalIgnoreCase)) continue;
                    Directory.CreateDirectory(Path.GetDirectoryName(dest));
                    e.ExtractToFile(dest, true);
                    count++;
                    if (count % 6 == 0) { bar.Value = 0.05f + 0.85f * count / Math.Max(1, total); bar.Update(); }
                }
            }
            Say(count + " fichiers installés dans " + scripts);
            if (SetPlugin(target, true))
                Say("Plugin leonida_native installé.");
            SetIni(Path.Combine(target, "vise.ini"));
            File.WriteAllText(VersionMarker(target), Version, new UTF8Encoding(false));
            if (!silent) CfgSet("game_folder", target);
            bar.Value = 1f;
            Say("Leonida Patrol FR est prêt. Vous pouvez lancer le jeu.");
        }
        catch (Exception ex) { operationFailed = true; bar.Value = 0; Say("Échec de l'installation : " + ex.Message); }
        finally { installing = false; UpdateState(); }
    }

    void Remove()
    {
        if (installing) return;
        operationFailed = false;
        if (GameRunning(Target)) { operationFailed = true; Say("Fermez le jeu avant de désinstaller le mod."); return; }
        installing = true; UpdateState();
        try
        {
            string scripts = Path.Combine(Path.GetFullPath(Target), "scripts");
            DeleteModFiles(scripts);
            SetPlugin(Path.GetFullPath(Target), false);
            bar.Value = 0;
            Say("Leonida Patrol FR désinstallé. Vos données de carrière sont conservées.");
        }
        catch (Exception ex) { operationFailed = true; Say("Échec de la désinstallation : " + ex.Message); }
        finally { installing = false; UpdateState(); }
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
        else Say("vise.ini : déjà configuré");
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
                Say("Joignez ce fichier à votre signalement après avoir reproduit le problème.");
            }
            else
            {
                Process.Start(new ProcessStartInfo("explorer.exe", "\"" + dir + "\"") { UseShellExecute = true });
                Say("Aucun vise.log. Lancez le jeu une première fois et rejoignez le monde.");
            }
        }
        catch (Exception ex) { Say("Impossible d’ouvrir le dossier : " + ex.Message); }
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
        if (!ok) { SetNote(setNote, "Sélectionnez le dossier du jeu dans l’accueil.", Theme.Muted); SetNote(keyNote, "Sélectionnez le dossier du jeu dans l’accueil.", Theme.Muted); }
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
        if (any) SetNote(keyNote, "Deux actions utilisent le même raccourci. Modifiez l’une d’elles.", Theme.Red);
        else SetNote(keyNote, "LB + croix bas : service au commissariat, renforts en patrouille. Sirène : G ou RB + croix bas.", Theme.Muted);
    }

    void SaveSettings()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(setNote, "Sélectionnez d’abord le dossier du jeu.", Theme.Red); return; }
            if (GameRunning(Target)) { SetNote(setNote, "Fermez le jeu avant d’enregistrer.", Theme.Red); return; }
            var st = StoreFile.Load(StorePath);
            if (st == null) { SetNote(setNote, "Impossible de lire les données enregistrées.", Theme.Red); return; }
            for (int i = 0; i < BoolDefs.Length; i++) st.Set(BoolDefs[i].Key, setRows[i].On ? "true" : "false");
            if (setRows[5].On && st.Get("morph_on_duty") == "true") st.Set("morph_on_duty", "false"); // uniform and officer takeover exclude each other
            st.Set("icon_screen_preset", (rowScreen.Idx + 1).ToString());
            st.Save(StorePath);
            string ini = Path.Combine(Path.GetFullPath(Target), "vise.ini");
            if (File.Exists(ini)) IniSetExact(ini, "tick_hz", TickVals[rowTick.Idx].ToString());
            SetNote(setNote, "Enregistré. Actif au prochain lancement.", Theme.Green);
            Say("Paramètres enregistrés.");
        }
        catch (Exception ex) { SetNote(setNote, "Impossible d’enregistrer : " + ex.Message, Theme.Red); }
    }

    void SaveControls()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(keyNote, "Sélectionnez d’abord le dossier du jeu.", Theme.Red); return; }
            if (GameRunning(Target)) { SetNote(keyNote, "Fermez le jeu avant d’enregistrer.", Theme.Red); return; }
            var st = StoreFile.Load(StorePath);
            if (st == null) { SetNote(keyNote, "Impossible de lire les données enregistrées.", Theme.Red); return; }
            var sb = new StringBuilder("{");
            for (int i = 0; i < keyRows.Length; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append('"').Append(KeyDefs[i][0]).Append("\":\"").Append(keyRows[i].Binding).Append('"');
            }
            sb.Append('}');
            st.Set("keybinds", sb.ToString());
            st.Save(StorePath);
            SetNote(keyNote, "Commandes enregistrées. Actives au prochain lancement.", Theme.Green);
            Say("Commandes enregistrées.");
        }
        catch (Exception ex) { SetNote(keyNote, "Impossible d’enregistrer : " + ex.Message, Theme.Red); }
    }

    // config.txt (in %APPDATA%\LeonidaPatrolLauncher) holds one key=value per line; writing one key keeps the others
    static string CfgDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "LeonidaPatrolLauncher"); } }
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
    // LarpCity starts as a Series X unless launch.ps1 gets -SeriesS (what series-s.cmd does)
    static bool StartAsSeriesS { get { return CfgGet("series_s", "0") == "1"; } }

    void StartGame()
    {
        try
        {
            if (GameRunning(Target)) { Say("Votre jeu est déjà lancé."); return; }
            string launch = Path.Combine(Path.GetFullPath(Target), "launch.ps1");
            if (!File.Exists(launch))
            {
                string runner = RunnerExecutable(Target);
                if (runner == null) { Say("Aucun exécutable de runner détecté dans ce dossier."); return; }
                Process.Start(new ProcessStartInfo(runner) { WorkingDirectory = Path.GetDirectoryName(runner), UseShellExecute = true });
                Say("Runner lancé : " + Path.GetFileName(runner));
                CfgSet("game_folder", Target);
                return;
            }
            Process.Start(new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -File \"" + launch + "\"" + (StartAsSeriesS ? " -SeriesS" : ""))
                { WorkingDirectory = Path.GetDirectoryName(launch), UseShellExecute = true });
            CfgSet("game_folder", Target);
            Say("Runner lancé en mode " + (StartAsSeriesS ? "Series S." : "Series X."));
        }
        catch (Exception ex) { Say("Impossible de lancer le jeu : " + ex.Message); }
    }
}
