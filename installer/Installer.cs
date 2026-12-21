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

// Localized launcher text is independent from game settings and command IDs.
static class LauncherLocale
{
    public static readonly string[] Codes = LauncherLanguages.Codes;
    public static readonly string[] Names = LauncherLanguages.Names;
    public static readonly string Current = ReadLanguage();
    static readonly Dictionary<string, Dictionary<string, string>> Catalogs = ReadCatalogs();
    static string ReadLanguage()
    {
        try
        {
            string path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "LeonidaPatrolLauncher", "config.txt");
            if (File.Exists(path))
                foreach (string line in File.ReadAllLines(path))
                    if (line.StartsWith("language="))
                    {
                        string id = line.Substring("language=".Length).Trim();
                        if (Array.IndexOf(Codes, id) >= 0) return id;
                    }
        }
        catch { }
        return "fr";
    }
    static Dictionary<string, Dictionary<string, string>> ReadCatalogs()
    {
        try
        {
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("launcher_locales.json"))
            using (var reader = new StreamReader(stream, Encoding.UTF8))
            {
                var serializer = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
                return serializer.Deserialize<Dictionary<string, Dictionary<string, string>>>(reader.ReadToEnd());
            }
        }
        catch { return new Dictionary<string, Dictionary<string, string>>(); }
    }
    public static string T(string source)
    {
        Dictionary<string, string> catalog;
        string translated;
        return Catalogs.TryGetValue(Current, out catalog) && catalog.TryGetValue(source, out translated) ? translated : source;
    }
    public static string Font(string name) { return Current == "zh-CN" ? "Microsoft YaHei UI" : name; }
}
static class Theme
{
    public static readonly Color Bg = Color.FromArgb(12, 17, 26);
    public static readonly Color Panel = Color.FromArgb(22, 30, 43);
    public static readonly Color Border = Color.FromArgb(43, 56, 75);
    public static readonly Color Text = Color.FromArgb(244, 247, 252);
    public static readonly Color Muted = Color.FromArgb(166, 181, 202);
    public static readonly Color Blue = Color.FromArgb(88, 153, 255);
    public static readonly Color Pink = Color.FromArgb(81, 218, 228);
    public static readonly Color Red = Color.FromArgb(246, 94, 111);
    public static readonly Color Green = Color.FromArgb(81, 219, 152);
    public static readonly Color Amber = Color.FromArgb(250, 192, 97);

    public static GraphicsPath Round(RectangleF r, float rad)
    {
        rad = Math.Min(rad, Math.Min(r.Width, r.Height) / 2f);
        float d = Math.Max(0.1f, rad * 2);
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
    public string Glyph = "";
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
        float rad = chrome ? 7 : 9;
        using (var path = Theme.Round(r, rad))
        {
            Color textCol = Theme.Text;
            if (!Enabled)
            {
                using (var b = new SolidBrush(Color.FromArgb(29, 38, 51))) g.FillPath(b, path);
                using (var p = new Pen(Theme.Border)) g.DrawPath(p, path);
                textCol = Color.FromArgb(115, 130, 151);
            }
            else if (Kind == K.Primary)
            {
                Color fill = down ? Color.FromArgb(29, 76, 182) : hot ? Color.FromArgb(55, 116, 244) : Color.FromArgb(43, 97, 225);
                using (var b = new LinearGradientBrush(r, fill, Color.FromArgb(30, 75, 186), 35f)) g.FillPath(b, path);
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
                textCol = Color.FromArgb(173, 208, 255);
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
                using (var b = new SolidBrush(down ? Color.FromArgb(27, 38, 54) : hot ? Color.FromArgb(36, 49, 68) : Color.FromArgb(29, 39, 54))) g.FillPath(b, path);
                using (var p = new Pen(hot ? Theme.Blue : Theme.Border)) g.DrawPath(p, path);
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
                bool nav = Kind == K.Navigation;
                int iconWidth = Glyph.Length == 0 ? 0 : 25;
                int textWidth = TextRenderer.MeasureText(g, Text, Font, Size.Empty, TextFormatFlags.NoPadding).Width;
                int x = nav ? 18 : Math.Max(5, (Width - textWidth - iconWidth) / 2);
                if (iconWidth > 0)
                {
                    using (var iconFont = new Font("Segoe MDL2 Assets", nav ? 12f : 11f))
                        TextRenderer.DrawText(g, Glyph, iconFont, new Rectangle(x, 0, iconWidth - 3, Height), nav && Selected ? Theme.Pink : textCol,
                            TextFormatFlags.VerticalCenter | TextFormatFlags.HorizontalCenter | TextFormatFlags.NoPadding);
                    x += iconWidth;
                }
                TextRenderer.DrawText(g, Text, Font, new Rectangle(x, down ? 1 : 0, Width - x - 5, Height), textCol,
                    TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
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
        using (var p = Theme.Round(r, Height / 2f)) using (var b = new SolidBrush(Color.FromArgb(36, 47, 64))) g.FillPath(b, p);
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
        var r = new RectangleF(0.5f, 0.5f, Width - 2, Height - 2);
        using (var p = Theme.Round(r, 10))
        {
            using (var b = new SolidBrush(hot && Enabled ? Color.FromArgb(29, 42, 59) : Theme.Panel)) g.FillPath(b, p);
            using (var pen = new Pen(Focused && ShowFocusCues ? Theme.Blue : Theme.Border)) g.DrawPath(pen, p);
        }
        int reserve = IsToggle ? 75 : 125;
        int top = Height > 55 ? 11 : 5;
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 11f))
            TextRenderer.DrawText(g, Title, f, new Rectangle(14, top, Width - reserve - 14, 23), Enabled ? Theme.Text : Theme.Muted,
                TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
        using (var f = new Font(LauncherLocale.Font("Segoe UI"), 9f))
            TextRenderer.DrawText(g, Desc, f, new Rectangle(14, top + 24, Width - reserve - 14, Math.Max(15, Height - top - 26)), Theme.Muted,
                TextFormatFlags.WordBreak | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
        if (IsToggle)
        {
            var t = new RectangleF(Width - 62, (Height - 26) / 2f, 46, 26);
            using (var p = Theme.Round(t, 13))
            using (var b = new SolidBrush(On && Enabled ? Color.FromArgb(39, 110, 211) : Color.FromArgb(46, 59, 78))) g.FillPath(b, p);
            float kx = On ? t.Right - 22 : t.X + 4;
            using (var b = new SolidBrush(Enabled ? Color.White : Theme.Muted)) g.FillEllipse(b, kx, t.Y + 4, 18, 18);
        }
        else
        {
            string txt = Choices != null && Choices.Length > 0 ? Choices[Idx] : "";
            var cap = new RectangleF(Width - 124, (Height - 30) / 2f, 108, 30);
            using (var p = Theme.Round(cap, 7))
            {
                using (var b = new SolidBrush(Color.FromArgb(37, Theme.Blue))) g.FillPath(b, p);
                using (var pen = new Pen(Color.FromArgb(150, Theme.Blue))) g.DrawPath(pen, p);
            }
            using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f))
                TextRenderer.DrawText(g, txt, f, Rectangle.Round(cap), Theme.Text, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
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
        if (key == Keys.F4) { Note = LauncherLocale.T("F4 ouvre le menu VISE"); Invalidate(); return true; }
        string name = KeyName(key);
        if (name == null) { Note = LauncherLocale.T("Lettre, chiffre ou touche F"); Invalidate(); return true; }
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
            using (var b = new SolidBrush(hot ? Color.FromArgb(29, 42, 59) : Theme.Panel)) g.FillPath(b, p);
            using (var pen = new Pen(Focused && ShowFocusCues ? Theme.Blue : Theme.Border)) g.DrawPath(pen, p);
        }
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 10.5f)) using (var b = new SolidBrush(Theme.Text)) g.DrawString(Title, f, b, 16, 11);
        var cap = new RectangleF(332, 7, 212, 29);
        Color tone = Listening ? Theme.Pink : Conflict ? Theme.Red : Theme.Blue;
        using (var p = Theme.Round(cap, 8))
        {
            using (var b = new SolidBrush(Color.FromArgb(Listening ? 50 : 30, tone))) g.FillPath(b, p);
            using (var pen = new Pen(Color.FromArgb(Listening || Conflict ? 255 : 150, tone), Listening ? 1.6f : 1f)) g.DrawPath(pen, p);
        }
        string txt = Listening ? (Note.Length > 0 ? Note : LauncherLocale.T("APPUYEZ SUR UNE TOUCHE")) : Binding;
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), Listening && Note.Length > 0 ? 8f : 10f))
        using (var b = new SolidBrush(Listening ? Color.FromArgb(255, 150, 205) : Conflict ? Color.FromArgb(255, 150, 160) : Color.FromArgb(200, 218, 255)))
        {
            var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
            g.DrawString(txt, f, b, cap, sf);
        }
        var pad = new RectangleF(560, 7, Width - 576, 29);
        using (var p = Theme.Round(pad, 7))
        using (var b = new SolidBrush(Color.FromArgb(34, 45, 59))) g.FillPath(b, p);
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f))
            TextRenderer.DrawText(g, Pad, f, Rectangle.Round(pad), Theme.Muted, TextFormatFlags.VerticalCenter | TextFormatFlags.HorizontalCenter | TextFormatFlags.SingleLine);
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
        if (!m.Success) throw new FormatException(LauncherLocale.T("Version GitHub non reconnue."));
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
                    if (total > asset.size) throw new IOException(LauncherLocale.T("La taille du fichier ne correspond pas à GitHub."));
                    output.Write(buffer, 0, n);
                    int pct = (int)(100 * total / asset.size);
                    if (pct != previous) { progress(pct); previous = pct; }
                }
                if (total != asset.size) throw new IOException(LauncherLocale.T("Téléchargement incomplet."));
            }
            if (!string.IsNullOrEmpty(asset.digest))
                using (var sha = SHA256.Create())
                using (var input = File.OpenRead(tmp))
                {
                    string digest = "sha256:" + BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "");
                    if (!digest.Equals(asset.digest, StringComparison.OrdinalIgnoreCase)) throw new IOException(LauncherLocale.T("Empreinte SHA-256 incorrecte."));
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
    const int HeroH = 214, SideW = 224, PageW = 916, WinW = 1140, WinH = 744, ContentW = 852;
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
    static readonly string[] NavNames = { LauncherLocale.T("Accueil"), LauncherLocale.T("Paramètres"), LauncherLocale.T("Commandes"), LauncherLocale.T("Mises à jour"), LauncherLocale.T("Aide et journal") };
    Label homeUpdate = new Label(), homeLatest = new Label(), gameInfo = new Label(), updateTitle = new Label(), updateDetail = new Label(), downloadDetail = new Label(), latestVersion = new Label();
    PBtn btnHomeUpdate = new PBtn(), btnCheck = new PBtn(), btnDownload = new PBtn(), btnRelease = new PBtn();
    PBar downloadBar = new PBar();
    RichTextBox releaseNotes = new RichTextBox();
    LauncherRelease latestRelease;
    bool checkingUpdate, downloading, installing, operationFailed, silent;
    string downloadedPath;

    // settings page
    struct Def { public string Key, Title, Desc; public bool On; }
    static readonly Def[] BoolDefs = new[] {
        new Def { Key = "show_hud", Title = LauncherLocale.T("Interface de patrouille"), Desc = LauncherLocale.T("Grade, expérience et appels à l'écran."), On = true },
        new Def { Key = "callouts_enabled", Title = LauncherLocale.T("Appels du central"), Desc = LauncherLocale.T("Recevez des interventions aléatoires pendant votre service."), On = true },
        new Def { Key = "dispatch_voice", Title = LauncherLocale.T("Voix radio"), Desc = LauncherLocale.T("Active les voix du central et des agents."), On = true },
        new Def { Key = "radio_chatter", Title = LauncherLocale.T("Trafic radio"), Desc = LauncherLocale.T("Messages des autres unités pendant la patrouille."), On = true },
        new Def { Key = "yield_traffic", Title = LauncherLocale.T("Priorité de passage"), Desc = LauncherLocale.T("Les véhicules se rangent lorsque vos gyrophares sont allumés."), On = true },
        new Def { Key = "uniform_on_duty", Title = LauncherLocale.T("Uniforme de police"), Desc = LauncherLocale.T("Équipe automatiquement la tenue de service."), On = true },
        new Def { Key = "own_suspects", Title = LauncherLocale.T("Générer les suspects"), Desc = LauncherLocale.T("Crée des suspects dédiés aux interventions."), On = true },
        new Def { Key = "show_station_icons", Title = LauncherLocale.T("Icônes des commissariats"), Desc = LauncherLocale.T("Affiche un repère au-dessus de chaque commissariat."), On = true },
        new Def { Key = "animal_filter", Title = LauncherLocale.T("Filtrer les animaux"), Desc = LauncherLocale.T("Empêche les nouvelles apparitions d'animaux en service."), On = false },
        new Def { Key = "measure_performance", Title = LauncherLocale.T("Journal de performances"), Desc = LauncherLocale.T("Mesure les ralentissements pendant une session de diagnostic."), On = false },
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
        new[] { "radio", LauncherLocale.T("Radio de patrouille"), "F6", LauncherLocale.T("LB + croix bas") },
        new[] { "duty", LauncherLocale.T("Service au commissariat"), "Alt+P", LauncherLocale.T("Radio → Service") },
        new[] { "accept", LauncherLocale.T("Accepter un appel"), "Alt+Y", LauncherLocale.T("Croix droite") },
        new[] { "decline", LauncherLocale.T("Refuser un appel"), "Alt+N", LauncherLocale.T("LB + croix gauche") },
        new[] { "stop", LauncherLocale.T("Faire ranger / interagir"), "Alt+R", LauncherLocale.T("Croix gauche") + " / Y" },
        new[] { "finish", LauncherLocale.T("Terminer l'intervention"), "Alt+X", LauncherLocale.T("LB + croix gauche") },
        new[] { "transport", LauncherLocale.T("Transport de détenus"), "Alt+T", LauncherLocale.T("RB + croix droite") },
        new[] { "backup", LauncherLocale.T("Renforts en patrouille"), "Alt+B", LauncherLocale.T("Radio → Renforts") },
        new[] { "command", LauncherLocale.T("Donner un ordre en visant"), "Alt+G", "X" },
        new[] { "hud", LauncherLocale.T("Afficher / masquer le HUD"), "Alt+H", LauncherLocale.T("Menu F4") },
        new[] { "lights", LauncherLocale.T("Gyrophares"), "A", LauncherLocale.T("L3 / RB + croix haut") },
        new[] { "pattern", LauncherLocale.T("Changer le mode lumineux"), "Shift+A", LauncherLocale.T("Radio → Véhicule") },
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
        Font = new Font(LauncherLocale.Font("Segoe UI"), 9f);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        try
        {
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.jpg"))
            using (var original = new Bitmap(s)) logo = new Bitmap(original);
        }
        catch { }
        using (var rp = Theme.Round(new RectangleF(0, 0, Width, Height), 16)) Region = new Region(rp);

        fSub = new Font(LauncherLocale.Font("Segoe UI"), 10f);
        fLabel = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f);
        fBtn = new Font(LauncherLocale.Font("Segoe UI Semibold"), 10f);
        fBtnBig = new Font(LauncherLocale.Font("Segoe UI Semibold"), 12f);
        fPill = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f);
        fTitle = new Font(LauncherLocale.Font("Segoe UI Semibold"), 25f);
        fNav = new Font(LauncherLocale.Font("Segoe UI Semibold"), 10.5f);

        for (int i = 0; i < pages.Length; i++)
        {
            pages[i] = new DPanel { Left = SideW, Top = 0, Width = PageW, Height = WinH, Visible = i == 0 };
            int pi = i;
            pages[i].MouseDown += (s, e) => { if (e.Button == MouseButtons.Left && (e.Y < 76 || (pi == 0 && e.Y < 84))) { ReleaseCapture(); SendMessage(Handle, 0xA1, 2, 0); } };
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
            var button = new PBtn { Text = NavNames[i], Font = fNav, Kind = PBtn.K.Navigation, Selected = i == 0,
                Glyph = new[] { "\uE80F", "\uE713", "\uE765", "\uE895", "\uE897" }[i] };
            button.SetBounds(14, 150 + i * 54, SideW - 28, 46);
            button.Click += (s, e) => ShowPage(index);
            navButtons[i] = button; Controls.Add(button);
        }
        var languageLabel = new Label { Text = LauncherLocale.T("Langue du mod"), ForeColor = Theme.Muted, BackColor = Theme.Bg, Font = fLabel, AutoSize = false };
        languageLabel.SetBounds(18, 455, SideW - 36, 24);
        Controls.Add(languageLabel);
        var languageChoice = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Font = fSub, ForeColor = Theme.Text, BackColor = Theme.Panel, FlatStyle = FlatStyle.Flat };
        languageChoice.SetBounds(18, 484, SideW - 36, 34);
        languageChoice.Items.AddRange(LauncherLocale.Names);
        languageChoice.SelectedIndex = Math.Max(0, Array.IndexOf(LauncherLocale.Codes, LauncherLocale.Current));
        languageChoice.SelectionChangeCommitted += (sender, args) =>
        {
            if (installing || downloading) { languageChoice.SelectedIndex = Array.IndexOf(LauncherLocale.Codes, LauncherLocale.Current); return; }
            string id = LauncherLocale.Codes[languageChoice.SelectedIndex];
            if (IsVise(Target) && GameRunning(Target))
            {
                Say(LauncherLocale.T("Fermez le jeu pour appliquer la langue."));
                languageChoice.SelectedIndex = Array.IndexOf(LauncherLocale.Codes, LauncherLocale.Current);
                return;
            }
            if (IsVise(Target))
            {
                try
                {
                    var store = StoreFile.Load(StorePath);
                    if (store == null) throw new InvalidDataException(LauncherLocale.T("Impossible de lire les données enregistrées."));
                    store.Set("language", new JavaScriptSerializer().Serialize(id));
                    store.Save(StorePath);
                }
                catch (Exception ex) { Say(ex.Message); languageChoice.SelectedIndex = Array.IndexOf(LauncherLocale.Codes, LauncherLocale.Current); return; }
            }
            CfgSet("language", id);
            if (IsRunner(Target) || IsVise(Target)) CfgSet("game_folder", Target);
            Application.Restart();
        };
        Controls.Add(languageChoice);
        string remembered = CfgGet("game_folder", "");
        if (IsVise(remembered) || IsRunner(remembered)) folders.Text = remembered;
        if (IsVise(Target))
        {
            var stored = StoreFile.Load(StorePath);
            string rawLanguage = stored == null ? null : stored.Get("language");
            if (rawLanguage != null)
            {
                int selected = Array.IndexOf(LauncherLocale.Codes, rawLanguage.Trim('"'));
                if (selected >= 0) languageChoice.SelectedIndex = selected;
            }
        }
        Shown += (s, e) =>
        {
            navButtons[0].Focus();
            Say(LauncherLocale.T("Bienvenue dans Leonida Patrol FR par Fritix."));
            if (Target.Length == 0) StartSearch();
            else Say(LauncherLocale.T("Dossier précédent retrouvé."));
            CheckForUpdates();
        };
        FormClosing += (s, e) => { if (installing || downloading) e.Cancel = true; };
        UpdateState();
    }

    // minimise / close buttons: children of each page so they sit on top of what the page draws
    void AddChrome(Control host)
    {
        var mi = new PBtn { Kind = PBtn.K.Minimize, AccessibleName = LauncherLocale.T("Réduire") }; mi.SetBounds(PageW - 89, 15, 34, 30);
        var cl = new PBtn { Kind = PBtn.K.Close, AccessibleName = LauncherLocale.T("Fermer") }; cl.SetBounds(PageW - 49, 15, 34, 30);
        mi.Click += (s, e) => WindowState = FormWindowState.Minimized;
        cl.Click += (s, e) => Close();
        host.Controls.Add(mi); host.Controls.Add(cl);
    }

    void Heading(DPanel p, string title, string sub)
    {
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            using (var b = new SolidBrush(Theme.Text)) e.Graphics.DrawString(title, fTitle, b, 28, 12);
            using (var b = new SolidBrush(Theme.Muted)) e.Graphics.DrawString(sub, fSub, b, 32, 56);
        };
    }

    Label PlaceLabel(Control host, string text, Font font, Color ink, int x, int y, int w, int h, Label label = null)
    {
        label = label ?? new Label();
        label.Text = text; label.Font = font; label.ForeColor = ink; label.BackColor = host.BackColor;
        label.AutoSize = false;
        label.SetBounds(x, y, w, h); host.Controls.Add(label);
        return label;
    }

    DPanel Card(Control host, int x, int y, int width, int height)
    {
        var card = new DPanel { BackColor = Theme.Panel };
        card.SetBounds(x, y, width, height);
        using (var outline = Theme.Round(new RectangleF(0, 0, width, height), 12)) card.Region = new Region(outline);
        card.Paint += (s, e) =>
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            using (var contour = Theme.Round(new RectangleF(0.5f, 0.5f, card.Width - 2, card.Height - 2), 12))
            using (var pen = new Pen(Theme.Border)) e.Graphics.DrawPath(pen, contour);
        };
        host.Controls.Add(card);
        return card;
    }

    void BuildPlay(DPanel p)
    {
        Heading(p, LauncherLocale.T("Accueil"), LauncherLocale.T("Votre centre de contrôle pour Leonida Patrol FR."));
        var hero = Card(p, 32, 88, ContentW, HeroH);
        hero.Paint += PaintHero;

        var gameCard = Card(p, 32, 316, 548, 230);
        PlaceLabel(gameCard, LauncherLocale.T("Installation du mod"), fBtnBig, Theme.Text, 16, 13, 270, 30);
        chip.Font = fPill; chip.SetBounds(298, 13, 234, 28); chip.BackColor = Theme.Panel;
        PlaceLabel(gameCard, LauncherLocale.T("Dossier du jeu"), fLabel, Theme.Muted, 16, 49, 510, 19);
        folders.FlatStyle = FlatStyle.Flat; folders.DropDownStyle = ComboBoxStyle.DropDown;
        folders.BackColor = Theme.Bg; folders.ForeColor = Theme.Text; folders.Font = new Font(LauncherLocale.Font("Segoe UI"), 11f);
        folders.SetBounds(16, 72, 516, 33);
        folders.AccessibleName = LauncherLocale.T("Dossier du runner GTA VI");
        btnBrowse.Text = LauncherLocale.T("Parcourir"); btnBrowse.Glyph = "\uE838"; btnBrowse.Font = fBtn; btnBrowse.SetBounds(16, 111, 160, 34);
        btnSearch.Text = LauncherLocale.T("Détecter"); btnSearch.Glyph = "\uE721"; btnSearch.Font = fBtn; btnSearch.SetBounds(185, 111, 160, 34);
        btnRemove.Text = LauncherLocale.T("Désinstaller"); btnRemove.Glyph = "\uE74D"; btnRemove.Font = fBtn; btnRemove.SetBounds(354, 111, 178, 34);
        PlaceLabel(gameCard, LauncherLocale.T("Sélectionnez un dossier compatible."), fSub, Theme.Muted, 16, 151, 516, 22, gameInfo);
        bar.SetBounds(16, 177, 516, 5);
        btnInstall.Kind = PBtn.K.Primary; btnInstall.Text = LauncherLocale.T("Installer le mod"); btnInstall.Glyph = "\uE896"; btnInstall.Font = fBtn; btnInstall.SetBounds(16, 187, 256, 34);
        btnStart.Kind = PBtn.K.Accent; btnStart.Text = LauncherLocale.T("Lancer le jeu"); btnStart.Glyph = "\uE768"; btnStart.Font = fBtnBig; btnStart.SetBounds(281, 187, 251, 34);
        gameCard.Controls.AddRange(new Control[] { folders, btnBrowse, btnSearch, chip, bar, btnInstall, btnStart, btnRemove });

        var updateCard = Card(p, 594, 316, 290, 230);
        PlaceLabel(updateCard, LauncherLocale.T("Mises à jour"), fBtnBig, Theme.Text, 16, 13, 258, 30);
        PlaceLabel(updateCard, LauncherLocale.T("Votre version"), fLabel, Theme.Muted, 16, 48, 258, 20);
        PlaceLabel(updateCard, "v" + Version, fBtnBig, Theme.Text, 16, 68, 258, 27);
        PlaceLabel(updateCard, LauncherLocale.T("Vérification en cours…"), fSub, Theme.Muted, 16, 105, 258, 22, homeLatest);
        PlaceLabel(updateCard, LauncherLocale.T("Vérification des mises à jour…"), fBtn, Theme.Blue, 16, 132, 258, 45, homeUpdate);
        btnHomeUpdate.Text = LauncherLocale.T("Mises à jour"); btnHomeUpdate.Glyph = "\uE895"; btnHomeUpdate.Font = fBtn; btnHomeUpdate.Kind = PBtn.K.Accent;
        btnHomeUpdate.SetBounds(16, 187, 258, 34); updateCard.Controls.Add(btnHomeUpdate);
        btnHomeUpdate.Click += (s, e) => ShowPage(3);

        rowSeriesS.Title = LauncherLocale.T("Mode Series S"); rowSeriesS.Desc = LauncherLocale.T("Pour les runners utilisant launch.ps1. Désactivé = Series X.");
        rowSeriesS.On = StartAsSeriesS; rowSeriesS.SetBounds(32, 558, ContentW, 49);
        rowSeriesS.Changed += (s, e) => CfgSet("series_s", rowSeriesS.On ? "1" : "0");
        p.Controls.Add(rowSeriesS);

        var logBox = Card(p, 32, 619, ContentW, 105);
        PlaceLabel(logBox, LauncherLocale.T("Activité du lanceur"), fBtn, Theme.Text, 16, 8, 460, 28);
        btnLog.Text = "Ouvrir vise.log"; btnLog.Glyph = "\uE8A5"; btnLog.Font = fLabel; btnLog.SetBounds(670, 8, 166, 30);
        log.Multiline = true; log.ReadOnly = true; log.ScrollBars = ScrollBars.Vertical; log.BorderStyle = BorderStyle.None;
        log.BackColor = Theme.Panel; log.ForeColor = Theme.Muted; log.Font = new Font(LauncherLocale.Font("Consolas"), 9f);
        log.SetBounds(16, 44, 820, 52);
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
        Heading(p, LauncherLocale.T("Paramètres"), LauncherLocale.T("Personnalisez votre patrouille. Les modifications s'appliquent au prochain lancement."));
        PlaceLabel(p, LauncherLocale.T("PATROUILLE ET IMMERSION"), fLabel, Theme.Pink, 32, 92, 418, 24);
        PlaceLabel(p, LauncherLocale.T("MONDE, AFFICHAGE ET DIAGNOSTIC"), fLabel, Theme.Pink, 466, 92, 418, 24);
        for (int i = 0; i < BoolDefs.Length; i++)
        {
            var r = new SettingRow { Title = BoolDefs[i].Title, Desc = BoolDefs[i].Desc, On = BoolDefs[i].On };
            int col = i < 6 ? 0 : 1;
            int row = col == 0 ? i : i - 6;
            r.SetBounds(32 + col * 434, 120 + row * 84, 418, 76);
            r.AccessibleName = r.Title; r.AccessibleDescription = r.Desc;
            setRows[i] = r; p.Controls.Add(r);
        }
        rowScreen.Title = LauncherLocale.T("Résolution des icônes"); rowScreen.Desc = LauncherLocale.T("Corrigez la position des repères sur la carte."); rowScreen.IsToggle = false;
        rowScreen.Choices = ScreenNames; rowScreen.SetBounds(466, 456, 418, 76); p.Controls.Add(rowScreen);
        rowTick.Title = LauncherLocale.T("Fréquence du script"); rowTick.Desc = LauncherLocale.T("Adaptez la fréquence à votre écran."); rowTick.IsToggle = false;
        rowTick.Choices = TickNames; rowTick.SetBounds(466, 540, 418, 76); p.Controls.Add(rowTick);

        btnSetSave.Kind = PBtn.K.Primary; btnSetSave.Text = LauncherLocale.T("Enregistrer"); btnSetSave.Glyph = "\uE74E"; btnSetSave.Font = fBtn; btnSetSave.SetBounds(32, 660, 200, 46);
        btnSetDef.Text = LauncherLocale.T("Réinitialiser"); btnSetDef.Font = fBtn; btnSetDef.SetBounds(244, 660, 174, 46);
        setNote.AutoSize = false; setNote.SetBounds(432, 660, 452, 46); setNote.TextAlign = ContentAlignment.MiddleRight;
        setNote.ForeColor = Theme.Muted; setNote.Font = fSub; setNote.BackColor = Theme.Bg;
        p.Controls.AddRange(new Control[] { btnSetSave, btnSetDef, setNote });
        AddChrome(p);
        btnSetSave.Click += (s, e) => SaveSettings();
        btnSetDef.Click += (s, e) => { LoadSettings(true); setNote.ForeColor = Theme.Muted; setNote.Text = LauncherLocale.T("Valeurs par défaut. Enregistrez pour les appliquer."); };
    }

    void BuildControls(DPanel p)
    {
        Heading(p, LauncherLocale.T("Commandes"), LauncherLocale.T("Cliquez sur une touche pour la modifier. Clic droit pour réinitialiser, Échap pour annuler."));
        p.Paint += (s, e) =>
        {
            e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
            using (var b = new SolidBrush(Theme.Muted))
            {
                e.Graphics.DrawString(LauncherLocale.T("ACTION"), fLabel, b, 48, 88);
                e.Graphics.DrawString(LauncherLocale.T("CLAVIER"), fLabel, b, 366, 88);
                e.Graphics.DrawString(LauncherLocale.T("MANETTE"), fLabel, b, 594, 88);
            }
        };
        int y = 106;
        for (int i = 0; i < KeyDefs.Length; i++)
        {
            var r = new KeyRow { Title = KeyDefs[i][1], Default = KeyDefs[i][2], Binding = KeyDefs[i][2], Pad = KeyDefs[i][3] };
            r.SetBounds(32, y, ContentW, 36); y += 40; r.AccessibleName = r.Title; keyRows[i] = r; p.Controls.Add(r);
            r.Changed += (s, e) => CheckConflicts();
        }
        keyNote.AutoSize = false; keyNote.SetBounds(32, 602, ContentW, 42); keyNote.ForeColor = Theme.Muted; keyNote.Font = fSub; keyNote.BackColor = Theme.Bg;
        keyNote.Text = LauncherLocale.T("F6 ou LB + croix bas ouvre la radio. Les touches et le profil AZERTY / QWERTY se règlent aussi en jeu.");
        btnKeySave.Kind = PBtn.K.Primary; btnKeySave.Text = LauncherLocale.T("Enregistrer"); btnKeySave.Font = fBtn; btnKeySave.Glyph = "\uE74E"; btnKeySave.SetBounds(32, 660, 200, 46);
        btnKeyDef.Text = LauncherLocale.T("Réinitialiser"); btnKeyDef.Font = fBtn; btnKeyDef.SetBounds(244, 660, 174, 46);
        p.Controls.AddRange(new Control[] { keyNote, btnKeySave, btnKeyDef });
        AddChrome(p);
        btnKeySave.Click += (s, e) => SaveControls();
        btnKeyDef.Click += (s, e) => { foreach (var r in keyRows) r.Binding = r.Default; CheckConflicts(); foreach (var r in keyRows) r.Invalidate(); };
    }

    void BuildUpdates(DPanel p)
    {
        Heading(p, LauncherLocale.T("Mises à jour"), LauncherLocale.T("Dernières versions publiques de Leonida Patrol FR sur GitHub."));
        var card = Card(p, 32, 90, ContentW, 202);
        PlaceLabel(card, LauncherLocale.T("VERSION INSTALLÉE DU LANCEUR"), fLabel, Theme.Muted, 18, 13, 390, 22);
        PlaceLabel(card, "v" + Version, fBtnBig, Theme.Text, 18, 37, 390, 30);
        PlaceLabel(card, LauncherLocale.T("DERNIÈRE VERSION PUBLIQUE"), fLabel, Theme.Muted, 435, 13, 394, 22);
        PlaceLabel(card, LauncherLocale.T("En attente"), fBtnBig, Theme.Text, 435, 37, 394, 30, latestVersion);
        PlaceLabel(card, LauncherLocale.T("Vérification en attente"), fTitle, Theme.Text, 16, 76, 816, 45, updateTitle);
        PlaceLabel(card, LauncherLocale.T("Recherche de la dernière version publique…"), fSub, Theme.Muted, 18, 124, 816, 28, updateDetail);
        btnCheck.Text = LauncherLocale.T("Vérifier maintenant"); btnCheck.Glyph = "\uE72C"; btnCheck.Font = fBtn; btnCheck.Kind = PBtn.K.Accent; btnCheck.SetBounds(18, 157, 235, 34);
        btnDownload.Text = LauncherLocale.T("Télécharger la mise à jour"); btnDownload.Glyph = "\uE896"; btnDownload.Font = fBtn; btnDownload.Kind = PBtn.K.Primary; btnDownload.Enabled = false; btnDownload.SetBounds(263, 157, 300, 34);
        btnRelease.Text = LauncherLocale.T("Voir la release"); btnRelease.Glyph = "\uE8A7"; btnRelease.Font = fBtn; btnRelease.SetBounds(573, 157, 261, 34);
        card.Controls.AddRange(new Control[] { btnCheck, btnDownload, btnRelease });
        btnCheck.Click += (s, e) => CheckForUpdates();
        btnDownload.Click += (s, e) => DownloadUpdate();
        btnRelease.Click += (s, e) => OpenLink(latestRelease != null ? LauncherRelease.Repo + "/releases/tag/" + latestRelease.tag_name : LauncherRelease.Repo + "/releases/latest");
        downloadBar.SetBounds(32, 302, ContentW, 6); p.Controls.Add(downloadBar);
        PlaceLabel(p, "", fSub, Theme.Muted, 32, 314, ContentW, 26, downloadDetail);
        var notes = Card(p, 32, 346, ContentW, 378);
        PlaceLabel(notes, LauncherLocale.T("Notes de version"), fBtnBig, Theme.Text, 18, 13, 816, 30);
        releaseNotes.ReadOnly = true; releaseNotes.ScrollBars = RichTextBoxScrollBars.Vertical; releaseNotes.DetectUrls = false;
        releaseNotes.BorderStyle = BorderStyle.None; releaseNotes.BackColor = Theme.Panel; releaseNotes.ForeColor = Theme.Muted;
        releaseNotes.Font = new Font(LauncherLocale.Font("Segoe UI"), 10f); releaseNotes.SetBounds(18, 54, 816, 307);
        releaseNotes.HandleCreated += (s, e) => { try { SetWindowTheme(releaseNotes.Handle, "DarkMode_Explorer", null); } catch { } };
        releaseNotes.Text = LauncherLocale.T("Les notes apparaîtront après la vérification des mises à jour.");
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

    void RenderNotes(string markdown)
    {
        releaseNotes.Clear();
        string text = Regex.Replace(markdown ?? LauncherLocale.T("Aucune note de version."), @"\[([^\]]+)\]\([^\)]+\)", "$1");
        using (var header = new Font(LauncherLocale.Font("Segoe UI Semibold"), 11f))
        using (var normal = new Font(LauncherLocale.Font("Segoe UI"), 10f))
        {
            foreach (string line in text.Replace("\r\n", "\n").Split('\n'))
            {
                bool heading = Regex.IsMatch(line, @"^#{1,6}\s+");
                string content = Regex.Replace(line, @"^#{1,6}\s+", "").Replace("**", "").Replace("`", "");
                content = Regex.Replace(content, @"^[-*]\s+", "•  ");
                releaseNotes.SelectionFont = heading ? header : normal;
                releaseNotes.SelectionColor = heading ? Theme.Pink : Theme.Text;
                releaseNotes.AppendText(content + Environment.NewLine);
            }
        }
        releaseNotes.SelectionStart = 0;
        releaseNotes.ScrollToCaret();
    }

    void CheckForUpdates()
    {
        if (checkingUpdate || downloading) return;
        checkingUpdate = true; btnCheck.Enabled = false; btnDownload.Enabled = false;
        downloadedPath = null; downloadBar.Value = 0; downloadDetail.Text = "";
        btnHomeUpdate.Text = LauncherLocale.T("Mises à jour"); btnDownload.Text = LauncherLocale.T("Télécharger la mise à jour");
        homeLatest.Text = LauncherLocale.T("Recherche en cours…"); latestVersion.Text = LauncherLocale.T("Recherche en cours…");
        UpdateMessage(LauncherLocale.T("Recherche des mises à jour…"), LauncherLocale.T("Connexion au dépôt Fritix8477/leonida-patrol-fr."), Theme.Blue);
        var worker = new Thread(() =>
        {
            try
            {
                var release = LauncherRelease.Fetch();
                int comparison = LauncherRelease.Compare(release.tag_name, Version);
                RunOnUi(() =>
                {
                    latestRelease = release;
                    RenderNotes(release.body);
                    latestVersion.Text = release.tag_name;
                    homeLatest.Text = LauncherLocale.T("Publiée : ") + release.tag_name;
                    if (comparison > 0)
                    {
                        UpdateMessage(LauncherLocale.T("Votre lanceur n'est pas à jour"), LauncherLocale.T("Version ") + release.tag_name + LauncherLocale.T(" disponible sur GitHub."), Theme.Amber);
                        btnDownload.Text = LauncherLocale.T("Télécharger la mise à jour");
                        btnDownload.Enabled = release.Installer() != null;
                        if (!btnDownload.Enabled) downloadDetail.Text = LauncherLocale.T("Consultez la release pour récupérer le nouvel installateur.");
                    }
                    else if (comparison == 0)
                        UpdateMessage(LauncherLocale.T("Votre lanceur est à jour"), LauncherLocale.T("Dernière version publique : ") + release.tag_name + ".", Theme.Green);
                    else
                        UpdateMessage(LauncherLocale.T("Votre lanceur est à jour"), LauncherLocale.T("Ce lanceur est plus récent que la version publique ") + release.tag_name + ".", Theme.Green);
                    btnHomeUpdate.Text = comparison > 0 ? LauncherLocale.T("Mise à jour disponible") : LauncherLocale.T("Mises à jour");
                    checkingUpdate = false; btnCheck.Enabled = true;
                    Say(LauncherLocale.T("GitHub : dernière version ") + release.tag_name + ".");
                });
            }
            catch (Exception ex)
            {
                RunOnUi(() =>
                {
                    UpdateMessage(LauncherLocale.T("Vérification indisponible"), LauncherLocale.T("Connexion impossible ou réponse GitHub invalide. Réessayez plus tard."), Theme.Amber);
                    latestVersion.Text = LauncherLocale.T("Indisponible"); homeLatest.Text = LauncherLocale.T("GitHub indisponible");
                    checkingUpdate = false; btnCheck.Enabled = true; btnDownload.Enabled = false;
                    Say(LauncherLocale.T("Mises à jour : ") + ex.Message);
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
            catch (Exception ex) { downloadDetail.Text = LauncherLocale.T("Impossible d'ouvrir le fichier : ") + ex.Message; }
            return;
        }
        if (downloading || checkingUpdate || latestRelease == null) return;
        var asset = latestRelease.Installer();
        if (asset == null) return;
        string destination;
        using (var dialog = new SaveFileDialog { Title = LauncherLocale.T("Enregistrer le nouveau lanceur"), FileName = asset.name,
            Filter = "Application Windows (*.exe)|*.exe", OverwritePrompt = true })
        {
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            destination = dialog.FileName;
        }
        if (destination.Equals(Application.ExecutablePath, StringComparison.OrdinalIgnoreCase))
        { downloadDetail.Text = LauncherLocale.T("Choisissez un nouveau nom ou un autre dossier."); return; }
        downloading = true; btnCheck.Enabled = false; btnDownload.Enabled = false; downloadBar.Value = 0;
        downloadDetail.ForeColor = Theme.Blue; downloadDetail.Text = LauncherLocale.T("Téléchargement en cours…");
        var worker = new Thread(() =>
        {
            try
            {
                LauncherRelease.Download(asset, destination, pct => RunOnUi(() =>
                { downloadBar.Value = pct / 100f; downloadDetail.Text = LauncherLocale.T("Téléchargement : ") + pct + " %"; }));
                RunOnUi(() =>
                {
                    downloadedPath = destination; downloadBar.Value = 1;
                    downloadDetail.ForeColor = Theme.Green; downloadDetail.Text = LauncherLocale.T("Téléchargement vérifié. Ouvrez le nouveau lanceur pour continuer.");
                    btnDownload.Text = LauncherLocale.T("Ouvrir le nouveau lanceur"); downloading = false; btnDownload.Enabled = true; btnCheck.Enabled = true;
                });
            }
            catch (Exception ex)
            {
                RunOnUi(() =>
                {
                    downloadDetail.ForeColor = Theme.Red; downloadDetail.Text = LauncherLocale.T("Échec du téléchargement. Réessayez.");
                    Say(ex.Message); downloadBar.Value = 0; downloading = false; btnDownload.Enabled = true; btnCheck.Enabled = true;
                });
            }
        });
        worker.IsBackground = true; worker.Start();
    }

    void OpenLink(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception ex) { Say(LauncherLocale.T("Impossible d'ouvrir le lien : ") + ex.Message); }
    }

    PBtn btnHelpLog = new PBtn(), btnHelpFolder = new PBtn(), btnHelpData = new PBtn();
    void BuildHelp(DPanel p)
    {
        Heading(p, LauncherLocale.T("Aide et journal"), LauncherLocale.T("Retrouvez le guide d'installation, les fichiers de diagnostic et le dépôt de Fritix."));
        var guide = Card(p, 32, 90, 852, 250);
        PlaceLabel(guide, LauncherLocale.T("Démarrer une patrouille"), fBtnBig, Theme.Text, 19, 15, 814, 30);
        string[] titles = { "1. Installer le mod", "2. Prendre son service", "3. Personnaliser la patrouille" };
        string[] details = {
            LauncherLocale.T("Sélectionnez le dossier GTA VI depuis l'accueil. VISE est installé automatiquement si nécessaire."),
            LauncherLocale.T("Lancez GTA VI, rejoignez un commissariat et choisissez la patrouille classique ou SWAT."),
            LauncherLocale.T("Réglez votre expérience de jeu dans Paramètres et vos raccourcis dans Commandes.")
        };
        for (int i = 0; i < titles.Length; i++)
        {
            PlaceLabel(guide, titles[i], fBtn, Theme.Pink, 20, 57 + 60 * i, 808, 25);
            PlaceLabel(guide, details[i], fSub, Theme.Muted, 20, 82 + 60 * i, 808, 30);
        }
        var diagnostics = Card(p, 32, 354, 852, 176);
        PlaceLabel(diagnostics, LauncherLocale.T("Diagnostic du jeu"), fBtnBig, Theme.Text, 18, 12, 816, 28);
        PlaceLabel(diagnostics, LauncherLocale.T("Pour un signalement, joignez vise.log et le nom de votre runner. Les mesures (préfixe measure:) apparaissent dans vise.log après activation dans Paramètres."), fSub, Theme.Muted, 18, 48, 816, 38);
        btnHelpLog.Kind = PBtn.K.Primary; btnHelpLog.Text = "Ouvrir vise.log"; btnHelpLog.Glyph = "\uE8A5"; btnHelpLog.Font = fBtn; btnHelpLog.SetBounds(18, 100, 198, 44);
        btnHelpFolder.Text = LauncherLocale.T("Dossier du jeu"); btnHelpFolder.Glyph = "\uE838"; btnHelpFolder.Font = fBtn; btnHelpFolder.SetBounds(225, 100, 194, 44);
        btnHelpData.Text = LauncherLocale.T("Données de carrière"); btnHelpData.Font = fBtn; btnHelpData.SetBounds(428, 100, 194, 44);
        var measure = new PBtn { Text = LauncherLocale.T("Performances"), Glyph = "\uE9D9", Font = fBtn };
        measure.SetBounds(631, 100, 203, 44);
        measure.Click += (s, e) => OpenMeasurementLog();
        diagnostics.Controls.AddRange(new Control[] { btnHelpLog, btnHelpFolder, btnHelpData, measure });
        btnHelpLog.Click += (s, e) => ShowLog();
        btnHelpFolder.Click += (s, e) => OpenPath(Target, false);
        btnHelpData.Click += (s, e) => OpenPath(Path.Combine(Target, "scripts", ".data"), true);

        var community = Card(p, 32, 544, 852, 180);
        PlaceLabel(community, LauncherLocale.T("Leonida Patrol FR par Fritix"), fBtnBig, Theme.Text, 18, 13, 816, 30);
        PlaceLabel(community, LauncherLocale.T("Projet communautaire développé et maintenu par Fritix. Vos données de carrière sont conservées lors des mises à jour."), fSub, Theme.Muted, 18, 49, 816, 44);
        var repo = new PBtn { Text = LauncherLocale.T("Guide sur GitHub"), Glyph = "\uE8A7", Font = fBtn, Kind = PBtn.K.Accent };
        repo.SetBounds(18, 112, 220, 44); repo.Click += (s, e) => OpenLink(LauncherRelease.Repo);
        var issues = new PBtn { Text = LauncherLocale.T("Signaler un problème"), Font = fBtn };
        issues.SetBounds(250, 112, 230, 44); issues.Click += (s, e) => OpenLink(LauncherRelease.Repo + "/issues");
        var credits = new PBtn { Text = LauncherLocale.T("Crédits"), Font = fBtn };
        credits.SetBounds(492, 112, 175, 44); credits.Click += (s, e) => OpenLink("https://fritix8477.github.io/leonida-patrol-fr/credits/");
        community.Controls.AddRange(new Control[] { repo, issues, credits });
        AddChrome(p);
    }

    void OpenMeasurementLog()
    {
        string file = Path.Combine(Target, "vise.log");
        if (Target.Length == 0 || !File.Exists(file))
        {
            MessageBox.Show(this, LauncherLocale.T("Activez le journal de performances dans Paramètres, puis lancez une patrouille. Les mesures figurent dans vise.log avec le préfixe measure:."), LauncherLocale.T("Journal de performances"), MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        try { Process.Start(new ProcessStartInfo(file) { UseShellExecute = true }); }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, LauncherLocale.T("Journal de performances")); }
    }

    void OpenPath(string dir, bool create)
    {
        try
        {
            if (Target.Length == 0) { Say(LauncherLocale.T("Sélectionnez d'abord le dossier du jeu.")); return; }
            string d = Path.GetFullPath(dir);
            if (create && !Directory.Exists(d) && IsVise(Target)) Directory.CreateDirectory(d);
            if (!Directory.Exists(d)) { Say(LauncherLocale.T("Ce dossier n’existe pas encore : ") + d); return; }
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + d + "\"") { UseShellExecute = true });
        }
        catch (Exception ex) { Say(LauncherLocale.T("Impossible d’ouvrir le dossier : ") + ex.Message); }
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
        var sidebar = new Rectangle(0, 0, SideW, Height);
        using (var b = new LinearGradientBrush(sidebar, Color.FromArgb(16, 28, 43), Color.FromArgb(12, 18, 28), 90f)) g.FillRectangle(b, sidebar);
        using (var pen = new Pen(Theme.Border)) g.DrawLine(pen, SideW - 1, 0, SideW - 1, Height);
        using (var b = new LinearGradientBrush(new Rectangle(0, 0, SideW, 3), Theme.Pink, Theme.Blue, 0f)) g.FillRectangle(b, 0, 0, SideW, 3);
        using (var bmp = Theme.TileBitmap(48)) g.DrawImage(bmp, 19, 24, 48, 48);
        using (var f = new Font(LauncherLocale.Font("Bahnschrift SemiBold"), 15f))
        {
            using (var b = new SolidBrush(Theme.Text)) g.DrawString("LEONIDA", f, b, 76, 22);
            using (var b = new SolidBrush(Theme.Pink)) g.DrawString("PATROL FR", f, b, 76, 43);
        }
        using (var b = new SolidBrush(Theme.Muted)) g.DrawString(LauncherLocale.T("ÉDITION FRANÇAISE"), fLabel, b, 20, 89);
        using (var f = new Font(LauncherLocale.Font("Bahnschrift SemiBold"), 16f))
        using (var b = new SolidBrush(Theme.Text)) g.DrawString("FRITIX", f, b, 18, 106);
        using (var pen = new Pen(Theme.Border)) g.DrawLine(pen, 18, Height - 100, SideW - 18, Height - 100);
        using (var b = new SolidBrush(Theme.Muted))
        {
            g.DrawString(LauncherLocale.T("VERSION DU LANCEUR"), fLabel, b, 19, Height - 87);
            g.DrawString("GTA VI  ·  VISE " + BundledVise, fSub, b, 19, Height - 34);
        }
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 11f))
        using (var b = new SolidBrush(Theme.Text)) g.DrawString("v" + Version, f, b, 18, Height - 65);
        using (var p = Theme.Round(new RectangleF(0.5f, 0.5f, Width - 2, Height - 2), 16)) using (var pen = new Pen(Theme.Border)) g.DrawPath(pen, p);
    }

    void PaintHero(object sender, PaintEventArgs pe)
    {
        var host = (Control)sender;
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        var hero = new Rectangle(0, 0, host.Width, host.Height);
        using (var background = new LinearGradientBrush(hero, Color.FromArgb(10, 18, 34), Color.FromArgb(18, 24, 40), 15f)) g.FillRectangle(background, hero);
        if (logo != null)
        {
            float scale = Math.Max((float)hero.Width / logo.Width, (float)hero.Height / logo.Height);
            float sourceWidth = hero.Width / scale, sourceHeight = hero.Height / scale;
            g.DrawImage(logo, hero, new RectangleF((logo.Width - sourceWidth) / 2f, (logo.Height - sourceHeight) / 2f, sourceWidth, sourceHeight), GraphicsUnit.Pixel);
            using (var darken = new LinearGradientBrush(hero, Color.FromArgb(25, Theme.Bg), Color.FromArgb(38, Theme.Bg), 90f)) g.FillRectangle(darken, hero);
        }
        using (var line = new LinearGradientBrush(new Rectangle(0, hero.Height - 3, hero.Width, 3), Theme.Blue, Theme.Red, 0f)) g.FillRectangle(line, 0, hero.Height - 3, hero.Width, 3);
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

    // Every install fetches the newest VISE release from GitHub. The bundle inside this exe (resource vise_bundle.zip) is
    // only the fallback without a connection; older than MinVise does not work with our plugin.
    const string BundledVise = "0.9.0", MinVise = "0.8.0";
    const string ViseLatest = "https://api.github.com/repos/letilav0/VISE/releases/latest";

    static string Sha(string file)
    {
        using (var sha = SHA256.Create())
        using (var input = File.OpenRead(file)) return BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "");
    }

    void Download(string url, string file, Action<float> progress)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var req = (HttpWebRequest)WebRequest.Create(url);
        req.UserAgent = "LeonidaPatrolFR-Fritix";
        req.Timeout = 15000; req.ReadWriteTimeout = 30000;
        using (var response = req.GetResponse())
        using (var input = response.GetResponseStream())
        using (var output = File.Create(file))
        {
            var bytes = new byte[65536]; long total = 0; int size;
            while ((size = input.Read(bytes, 0, bytes.Length)) > 0)
            {
                output.Write(bytes, 0, size); total += size;
                if (progress != null && response.ContentLength > 0) progress(Math.Min(1f, (float)total / response.ContentLength));
                Application.DoEvents();
            }
        }
    }

    // Downloads the Runner Bundle of the newest VISE release into tmp and checks it against the release's SHA256SUMS.txt.
    // Returns null when "installed" is already that new; throws when the release cannot be fetched or does not match.
    string FetchNewestVise(string tmp, string installed, out string version)
    {
        string json = Path.Combine(tmp, "release.json"), sums = Path.Combine(tmp, "SHA256SUMS.release"), zip = Path.Combine(tmp, "bundle.zip");
        Download(ViseLatest, json, null);
        string body = File.ReadAllText(json);
        var tag = Regex.Match(body, "\"tag_name\"\\s*:\\s*\"v?([0-9]+\\.[0-9]+\\.[0-9]+)\"");
        var url = Regex.Match(body, "\"browser_download_url\"\\s*:\\s*\"(https://github.com/letilav0/VISE/releases/download/[^\"]+/(VISE-Runner-Bundle-[0-9.]+-windows-x64\\.zip))\"");
        var list = Regex.Match(body, "\"browser_download_url\"\\s*:\\s*\"(https://[^\"]+/SHA256SUMS\\.txt)\"");
        if (!tag.Success || !url.Success || !list.Success) throw new Exception(LauncherLocale.T("La release ne contient pas de bundle Windows avec somme de contrôle."));
        version = tag.Groups[1].Value;
        if (CompareVersion(version, MinVise) < 0) throw new Exception(LauncherLocale.T("Version de VISE incompatible."));
        if (installed != null && CompareVersion(installed, version) >= 0) return null;
        Say(LauncherLocale.T("Téléchargement de VISE ") + version + " ...");
        Download(list.Groups[1].Value, sums, null);
        Download(url.Groups[1].Value, zip, p => bar.Value = 0.05f + p * 0.4f);
        var want = Regex.Match(File.ReadAllText(sums), "([0-9a-fA-F]{64})\\s+\\*?" + Regex.Escape(url.Groups[2].Value));
        if (!want.Success || !Sha(zip).Equals(want.Groups[1].Value, StringComparison.OrdinalIgnoreCase))
            throw new Exception(LauncherLocale.T("Empreinte du téléchargement incorrecte."));
        return zip;
    }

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

    // Makes sure the newest VISE is there: installs it with its own Install-VISE.cmd (non-interactive mode) when it is missing or older.
    bool EnsureVise(string target)
    {
        bool has = File.Exists(Path.Combine(target, "vise_core.dll"));
        string ver = has ? ViseVersion(target) : null;
        bool usable = has && ver != null && CompareVersion(ver, MinVise) >= 0;
        if (!IsRunner(target))
        {
            if (usable) { Say("VISE " + ver + LauncherLocale.T(" détecté.")); return true; }
            Say(LauncherLocale.T("Aucun runner reconnu dans ce dossier. Sélectionnez le dossier de GTA VI pour installer VISE."));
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
                if (downloaded == null) { Say("VISE " + ver + LauncherLocale.T(" détecté (à jour).")); return true; }
            }
            catch (Exception ex)
            {
                newest = BundledVise;
                Say(LauncherLocale.T("Impossible de récupérer la dernière version de VISE : ") + ex.Message);
                if (usable) { Say(LauncherLocale.T("Conservation de VISE ") + ver + "."); return true; }
            }
            Say(LauncherLocale.T("Installation de VISE ") + newest + " ...");
            using (var res = downloaded != null ? File.OpenRead(downloaded) : Assembly.GetExecutingAssembly().GetManifestResourceStream("vise_bundle.zip"))
            {
                if (res == null) { Say(LauncherLocale.T("L’archive VISE intégrée est absente. Installez VISE avec Install-VISE.cmd.")); return false; }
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
            if (!File.Exists(cmd)) { Say(LauncherLocale.T("L’archive VISE est incomplète (Install-VISE.cmd absent).")); return false; }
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
                if (!done) { try { pr.Kill(); } catch { } Say(LauncherLocale.T("L’installation de VISE a dépassé le délai prévu.")); return false; }
                pr.WaitForExit();
                string[] lines; lock (output) lines = output.ToString().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
                foreach (var l in lines.Skip(Math.Max(0, lines.Length - 6))) Say("  " + l.Trim());
                if (pr.ExitCode != 0 || !File.Exists(Path.Combine(target, "vise_core.dll")))
                {
                    Say(LauncherLocale.T("Installation de VISE impossible (code ") + pr.ExitCode + LauncherLocale.T("). Installez-le avec Install-VISE.cmd du VISE Runner Bundle."));
                    return false;
                }
            }
            Say("VISE " + newest + LauncherLocale.T(" installé."));
            return true;
        }
        catch (Exception ex) { Say(LauncherLocale.T("Échec de l’installation de VISE : ") + ex.Message); return false; }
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
        if (Target.Length == 0) { SetChip(LauncherLocale.T("Dossier à sélectionner"), Theme.Muted); gameInfo.Text = LauncherLocale.T("Parcourez ou détectez votre installation de GTA VI."); }
        else if (!ok) { SetChip(LauncherLocale.T("Dossier non reconnu"), Theme.Red); gameInfo.Text = LauncherLocale.T("Sélectionnez le dossier contenant le runner GTA VI."); }
        else if (!File.Exists(Path.Combine(Target, "vise_core.dll"))) { SetChip(LauncherLocale.T("VISE à installer"), Theme.Blue); gameInfo.Text = LauncherLocale.T("VISE et le mod seront installés automatiquement."); }
        else if (installed) { SetChip(version == Version ? LauncherLocale.T("Mod prêt à jouer") : LauncherLocale.T("Mod à mettre à jour"), version == Version ? Theme.Green : Theme.Amber); gameInfo.Text = "VISE " + (ViseVersion(Target) ?? LauncherLocale.T("détecté")) + LauncherLocale.T("  ·  Mod ") + (version ?? LauncherLocale.T("version non identifiée")); }
        else { SetChip(LauncherLocale.T("Prêt à installer"), Theme.Pink); gameInfo.Text = "VISE " + (ViseVersion(Target) ?? LauncherLocale.T("détecté")) + LauncherLocale.T("  ·  Mod absent"); }
        btnInstall.Text = installed ? (version == Version ? LauncherLocale.T("Réinstaller le mod") : LauncherLocale.T("Mettre à jour le mod")) : LauncherLocale.T("Installer le mod");
        bool ready = installed && version == Version;
        btnInstall.Kind = ready ? PBtn.K.Accent : PBtn.K.Primary;
        btnStart.Kind = ready ? PBtn.K.Primary : PBtn.K.Secondary;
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
        SetChip(LauncherLocale.T("Recherche en cours…"), Theme.Blue);
        Say(LauncherLocale.T("Recherche des dossiers de GTA VI en cours…"));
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
                    Say(found.Count == 0 ? LauncherLocale.T("Aucun dossier trouvé. Utilisez Parcourir.") : found.Count + LauncherLocale.T(" dossier(s) détecté(s)."));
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
            dlg.Description = LauncherLocale.T("Choisissez le dossier contenant votre runner GTA VI ou vise_core.dll.");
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

    // Install or remove each plugin independently.
    static bool SetPlugins(string target, bool install)
    {
        bool native = SetPlugin(target, install, "leonida_native"), rs = SetPlugin(target, install, "leonida_rs");
        bool swat = SetPlugin(target, install, "leonida_fr_swat");
        bool ui = SetPlugin(target, install, "leonida_ui");
        return native || rs || swat || ui;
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

    void Install()
    {
        if (installing) return;
        operationFailed = false;
        if (GameRunning(Target)) { operationFailed = true; Say(LauncherLocale.T("Fermez le jeu avant d'installer ou de mettre à jour le mod.")); return; }
        installing = true; UpdateState();
        try
        {
            bar.Value = 0.02f;
            string target = Path.GetFullPath(Target), scripts = Path.Combine(target, "scripts");
            if (!EnsureVise(target)) { bar.Value = 0; operationFailed = true; Say(LauncherLocale.T("Échec de l'installation : VISE est indisponible.")); return; }
            SetChip(LauncherLocale.T("Installation en cours…"), Theme.Blue);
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
            Say(count + LauncherLocale.T(" fichiers installés dans ") + scripts);
            if (SetPlugins(target, true))
                Say(LauncherLocale.T("Plugins installés. Redémarrez GTA VI si nécessaire."));
            SetIni(Path.Combine(target, "vise.ini"));
            File.WriteAllText(VersionMarker(target), Version, new UTF8Encoding(false));
            if (!silent)
            {
                CfgSet("game_folder", target);
                // Existing saves keep their selected game language during updates.
                if (LauncherLocale.Current != "fr")
                {
                    string dataPath = Path.Combine(target, "scripts", ".data", "leonida_patrol.json");
                    var store = StoreFile.Load(dataPath);
                    if (store != null && store.Get("language") == null)
                    {
                        store.Set("language", new JavaScriptSerializer().Serialize(LauncherLocale.Current));
                        store.Save(dataPath);
                    }
                }
            }
            bar.Value = 1f;
            Say(LauncherLocale.T("Leonida Patrol FR est prêt. Vous pouvez lancer le jeu."));
        }
        catch (Exception ex) { operationFailed = true; bar.Value = 0; Say(LauncherLocale.T("Échec de l'installation : ") + ex.Message); }
        finally { installing = false; UpdateState(); }
    }

    void Remove()
    {
        if (installing) return;
        operationFailed = false;
        if (GameRunning(Target)) { operationFailed = true; Say(LauncherLocale.T("Fermez le jeu avant de désinstaller le mod.")); return; }
        installing = true; UpdateState();
        try
        {
            string scripts = Path.Combine(Path.GetFullPath(Target), "scripts");
            DeleteModFiles(scripts);
            SetPlugins(Path.GetFullPath(Target), false);
            bar.Value = 0;
            Say(LauncherLocale.T("Leonida Patrol FR désinstallé. Vos données de carrière sont conservées."));
        }
        catch (Exception ex) { operationFailed = true; Say(LauncherLocale.T("Échec de la désinstallation : ") + ex.Message); }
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
            Say(LauncherLocale.T("vise.ini: ") + string.Join(", ", changed.ToArray()));
        }
        else Say(LauncherLocale.T("vise.ini : déjà configuré"));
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
                Say(LauncherLocale.T("vise.log: ") + file);
                Say(LauncherLocale.T("Joignez ce fichier à votre signalement après avoir reproduit le problème."));
            }
            else
            {
                Process.Start(new ProcessStartInfo("explorer.exe", "\"" + dir + "\"") { UseShellExecute = true });
                Say(LauncherLocale.T("Aucun vise.log. Lancez le jeu une première fois et rejoignez le monde."));
            }
        }
        catch (Exception ex) { Say(LauncherLocale.T("Impossible d’ouvrir le dossier : ") + ex.Message); }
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
        if (!ok) { SetNote(setNote, LauncherLocale.T("Sélectionnez le dossier du jeu dans l’accueil."), Theme.Muted); SetNote(keyNote, LauncherLocale.T("Sélectionnez le dossier du jeu dans l’accueil."), Theme.Muted); }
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
        if (any) SetNote(keyNote, LauncherLocale.T("Deux actions utilisent le même raccourci. Modifiez l’une d’elles."), Theme.Red);
        else SetNote(keyNote, LauncherLocale.T("LB + croix bas : service au commissariat, renforts en patrouille. Sirène : G ou RB + croix bas."), Theme.Muted);
    }

    void SaveSettings()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(setNote, LauncherLocale.T("Sélectionnez d’abord le dossier du jeu."), Theme.Red); return; }
            if (GameRunning(Target)) { SetNote(setNote, LauncherLocale.T("Fermez le jeu avant d’enregistrer."), Theme.Red); return; }
            var st = StoreFile.Load(StorePath);
            if (st == null) { SetNote(setNote, LauncherLocale.T("Impossible de lire les données enregistrées."), Theme.Red); return; }
            for (int i = 0; i < BoolDefs.Length; i++) st.Set(BoolDefs[i].Key, setRows[i].On ? "true" : "false");
            if (setRows[5].On && st.Get("morph_on_duty") == "true") st.Set("morph_on_duty", "false"); // uniform and officer takeover exclude each other
            st.Set("icon_screen_preset", (rowScreen.Idx + 1).ToString());
            st.Save(StorePath);
            string ini = Path.Combine(Path.GetFullPath(Target), "vise.ini");
            if (File.Exists(ini)) IniSetExact(ini, "tick_hz", TickVals[rowTick.Idx].ToString());
            SetNote(setNote, LauncherLocale.T("Enregistré. Actif au prochain lancement."), Theme.Green);
            Say(LauncherLocale.T("Paramètres enregistrés."));
        }
        catch (Exception ex) { SetNote(setNote, LauncherLocale.T("Impossible d’enregistrer : ") + ex.Message, Theme.Red); }
    }

    void SaveControls()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(keyNote, LauncherLocale.T("Sélectionnez d’abord le dossier du jeu."), Theme.Red); return; }
            if (GameRunning(Target)) { SetNote(keyNote, LauncherLocale.T("Fermez le jeu avant d’enregistrer."), Theme.Red); return; }
            var st = StoreFile.Load(StorePath);
            if (st == null) { SetNote(keyNote, LauncherLocale.T("Impossible de lire les données enregistrées."), Theme.Red); return; }
            var sb = new StringBuilder("{");
            for (int i = 0; i < keyRows.Length; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append('"').Append(KeyDefs[i][0]).Append("\":\"").Append(keyRows[i].Binding).Append('"');
            }
            sb.Append('}');
            st.Set("keybinds", sb.ToString());
            st.Save(StorePath);
            SetNote(keyNote, LauncherLocale.T("Commandes enregistrées. Actives au prochain lancement."), Theme.Green);
            Say(LauncherLocale.T("Commandes enregistrées."));
        }
        catch (Exception ex) { SetNote(keyNote, LauncherLocale.T("Impossible d’enregistrer : ") + ex.Message, Theme.Red); }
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
            if (GameRunning(Target)) { Say(LauncherLocale.T("Votre jeu est déjà lancé.")); return; }
            string launch = Path.Combine(Path.GetFullPath(Target), "launch.ps1");
            if (!File.Exists(launch))
            {
                string runner = RunnerExecutable(Target);
                if (runner == null) { Say(LauncherLocale.T("Aucun exécutable de runner détecté dans ce dossier.")); return; }
                Process.Start(new ProcessStartInfo(runner) { WorkingDirectory = Path.GetDirectoryName(runner), UseShellExecute = true });
                Say(LauncherLocale.T("Runner lancé : ") + Path.GetFileName(runner));
                CfgSet("game_folder", Target);
                return;
            }
            Process.Start(new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -File \"" + launch + "\"" + (StartAsSeriesS ? LauncherLocale.T(" -SeriesS") : ""))
                { WorkingDirectory = Path.GetDirectoryName(launch), UseShellExecute = true });
            CfgSet("game_folder", Target);
            Say(LauncherLocale.T("Runner lancé en mode ") + (StartAsSeriesS ? LauncherLocale.T("Series S.") : LauncherLocale.T("Series X.")));
        }
        catch (Exception ex) { Say(LauncherLocale.T("Impossible de lancer le jeu : ") + ex.Message); }
    }
}
