// Leonida Dispatch Launcher: one self-contained, custom-drawn window.
// The mod files and the logo are embedded. Finds the VISE folder, installs or
// removes the mod, sets the vise.ini values it needs and starts the game runner.
// Silent use: LeonidaDispatchLauncher.exe -Target "D:\Game" [-Uninstall | -Package <mod .zip>]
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

[assembly: AssemblyTitle("Leonida Dispatch - Fritix")]
[assembly: AssemblyDescription("Lanceur, installation et mises à jour de Leonida Dispatch")]
[assembly: AssemblyCompany("Fritix")]
[assembly: AssemblyProduct("Leonida Dispatch")]
[assembly: AssemblyInformationalVersion("@VERSION@")]

// config.txt holds one key=value per line. Versions before the change of name kept it in another folder:
// it is still read from there until this launcher writes its own.
static class LauncherConfig
{
    static readonly string Root = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
    public static readonly string WritePath = Path.Combine(Root, "LeonidaDispatchLauncher", "config.txt");
    static readonly string Former = Path.Combine(Root, "LeonidaPatrolLauncher", "config.txt");
    public static string ReadPath { get { return File.Exists(WritePath) || !File.Exists(Former) ? WritePath : Former; } }
    public static bool Interactive; // a window is shown (not -Target): the first-run choices may be applied
    public static string Get(string key, string def)
    {
        try
        {
            string f = ReadPath;
            if (!File.Exists(f)) return def;
            foreach (var l in File.ReadAllLines(f))
                if (l.StartsWith(key + "=")) return l.Substring(key.Length + 1).Trim();
        }
        catch { }
        return def;
    }
    public static void Set(string key, string val)
    {
        try
        {
            string f = ReadPath;
            var lines = new List<string>();
            if (File.Exists(f)) foreach (var l in File.ReadAllLines(f)) if (l.Length > 0 && !l.StartsWith(key + "=")) lines.Add(l);
            lines.Add(key + "=" + val);
            Directory.CreateDirectory(Path.GetDirectoryName(WritePath));
            File.WriteAllLines(WritePath, lines.ToArray());
        }
        catch { }
    }
}

// Localized launcher text is independent from game settings and command IDs.
static class LauncherLocale
{
    public static readonly string[] Codes = LauncherLanguages.Codes;
    public static readonly string[] Names = LauncherLanguages.Names;
    public static string Current = ReadLanguage(); // the first-run window changes it before the launcher is built
    static readonly Dictionary<string, Dictionary<string, string>> Catalogs = ReadCatalogs();
    static string ReadLanguage()
    {
        try
        {
            string path = LauncherConfig.ReadPath;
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
    // Capitals of the chosen language: Turkish has a dotted İ.
    public static string Upper(string text) { return text.ToUpper(System.Globalization.CultureInfo.GetCultureInfo(Current)); }
    public static string Font(string name) { return Current == "zh-CN" ? "Microsoft YaHei UI" : name; }
}
static class Theme
{
    // Colours of the Leonida Dispatch banner: asphalt at dusk, the blue of its lines, the red of the light bar.
    public static readonly Color Bg = Color.FromArgb(16, 17, 24);
    public static readonly Color Bar = Color.FromArgb(10, 11, 16);
    public static readonly Color Panel = Color.FromArgb(25, 27, 36);
    public static readonly Color Hover = Color.FromArgb(33, 36, 48);
    public static readonly Color Field = Color.FromArgb(37, 40, 53);
    public static readonly Color Border = Color.FromArgb(50, 54, 70);
    public static readonly Color Text = Color.FromArgb(248, 248, 252);
    public static readonly Color Muted = Color.FromArgb(168, 172, 190);
    public static readonly Color Blue = Color.FromArgb(24, 103, 255);
    public static readonly Color Sky = Color.FromArgb(128, 172, 255); // blue text on black
    public static readonly Color Red = Color.FromArgb(255, 92, 92);
    public static readonly Color Green = Color.FromArgb(76, 214, 134);
    public static readonly Color Amber = Color.FromArgb(255, 186, 73);

    public static GraphicsPath Round(RectangleF r, float radius)
    {
        var p = new GraphicsPath(); float d = radius * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }

    // Behind the window buttons, readable on the picture.
    public static void Plate(Graphics g, int x, int width)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var p = Round(new RectangleF(x, -12, width + 12, 47), 10)) using (var b = new SolidBrush(Color.FromArgb(150, Bar))) g.FillPath(b, p);
    }

    // The patrol car's light bar, blue on the left and red on the right: the lower edge of the banner.
    public static void LightBar(Graphics g, int width, int bottom, int fade)
    {
        using (var b = new LinearGradientBrush(new Rectangle(0, bottom - fade - 1, width, fade + 2), Color.FromArgb(0, Bg), Bg, 90f)) g.FillRectangle(b, 0, bottom - fade, width, fade);
        var line = new Rectangle(0, bottom - 3, width, 3);
        using (var b = new LinearGradientBrush(line, Blue, Red, 0f))
        {
            b.InterpolationColors = new ColorBlend { Positions = new[] { 0f, 0.42f, 0.58f, 1f }, Colors = new[] { Blue, Color.FromArgb(0, Blue), Color.FromArgb(0, Red), Red } };
            g.FillRectangle(b, line);
        }
    }

    // Slanted stripes that fade out to the left: right end of a page heading.
    public static void Stripes(Graphics g, int right, int height)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        for (int i = 0; i < 9; i++)
            using (var p = Slant(new RectangleF(right - 74 - i * 46, 0, 64, height), height * 0.42f))
            using (var b = new SolidBrush(i == 1 ? Color.FromArgb(150, Blue) : i == 0 ? Color.FromArgb(150, 226, 52, 60) : Color.FromArgb(Math.Max(0, 120 - i * 14), Field))) g.FillPath(b, p);
    }

    // Leaning shape, same slant as the letters of the banner.
    public static GraphicsPath Slant(RectangleF r, float lean)
    {
        var p = new GraphicsPath();
        p.AddPolygon(new[] { new PointF(r.X + lean, r.Y), new PointF(r.Right, r.Y), new PointF(r.Right - lean, r.Bottom), new PointF(r.X, r.Bottom) });
        return p;
    }

    // Panel with its top right corner cut off.
    public static GraphicsPath Cut(RectangleF r, float cut)
    {
        var p = new GraphicsPath();
        p.AddPolygon(new[] { new PointF(r.X, r.Y), new PointF(r.Right - cut, r.Y), new PointF(r.Right, r.Y + cut), new PointF(r.Right, r.Bottom), new PointF(r.X, r.Bottom) });
        return p;
    }

    public static Font Display(float size)
    {
        return LauncherLocale.Current == "zh-CN" ? new Font("Microsoft YaHei UI", size, FontStyle.Bold) : new Font("Segoe UI Black", size, FontStyle.Italic);
    }

    // App icon: blue tile, leaning white LD.
    public static Bitmap TileBitmap(int size)
    {
        var bmp = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            var r = new RectangleF(0, 0, size, size);
            using (var p = Cut(new RectangleF(size * 0.02f, size * 0.02f, size * 0.96f, size * 0.96f), size * 0.2f))
            using (var b = new LinearGradientBrush(r, Color.FromArgb(34, 120, 255), Color.FromArgb(0, 62, 190), 65f)) g.FillPath(b, p);
            using (var letters = new GraphicsPath())
            using (var family = new FontFamily("Segoe UI Black"))
            {
                letters.AddString("LD", family, (int)FontStyle.Italic, size, PointF.Empty, StringFormat.GenericTypographic);
                var box = letters.GetBounds();
                float scale = Math.Min(size * 0.76f / box.Width, size * 0.5f / box.Height);
                using (var m = new Matrix())
                {
                    m.Translate(size * 0.5f, size * 0.46f);
                    m.Scale(scale, scale);
                    m.Translate(-box.X - box.Width / 2f, -box.Y - box.Height / 2f);
                    letters.Transform(m);
                }
                using (var b = new SolidBrush(Color.White)) g.FillPath(b, letters);
            }
            using (var p = Slant(new RectangleF(size * 0.14f, size * 0.79f, size * 0.7f, Math.Max(1.5f, size * 0.07f)), size * 0.04f))
            using (var b = new SolidBrush(Color.FromArgb(11, 12, 14))) g.FillPath(b, p);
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
    public enum K { Primary, Secondary, Choice, Navigation, Minimize, Close }
    public K Kind = K.Secondary;
    public bool Selected, Badge; // Badge: an amber dot, something new on that page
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
    protected override void OnTextChanged(EventArgs e) { Invalidate(); base.OnTextChanged(e); }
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
        bool chrome = Kind == K.Minimize || Kind == K.Close, nav = Kind == K.Navigation;
        Color ink = Theme.Text;
        if (chrome)
        {
            if (hot) using (var b = new SolidBrush(Kind == K.Close ? (down ? Color.FromArgb(170, 30, 36) : Color.FromArgb(214, 44, 50)) : Color.FromArgb(down ? 60 : 90, 255, 255, 255))) g.FillRectangle(b, ClientRectangle);
            using (var pen = new Pen(Color.FromArgb(hot || Focused ? 255 : 190, 255, 255, 255), 1.6f))
            {
                float cx = Width / 2f, cy = Height / 2f;
                if (Kind == K.Close) { g.DrawLine(pen, cx - 5, cy - 5, cx + 5, cy + 5); g.DrawLine(pen, cx - 5, cy + 5, cx + 5, cy - 5); }
                else g.DrawLine(pen, cx - 5, cy + 3, cx + 5, cy + 3);
            }
            return;
        }
        var r = nav ? new RectangleF(1, 10, Width - 3, Height - 20) : new RectangleF(1, 1, Width - 3, Height - 3);
        float lean = Math.Min(14f, r.Height * 0.26f);
        using (var path = Theme.Slant(r, lean))
        {
            Color fill, edge;
            if (nav)
            {
                ink = Selected || hot ? Theme.Text : Theme.Muted;
                fill = Selected ? Theme.Blue : hot ? Theme.Field : Color.Transparent; edge = Color.Transparent;
            }
            else if (!Enabled) { fill = Color.FromArgb(28, 30, 40); edge = Color.FromArgb(38, 41, 53); ink = Color.FromArgb(112, 116, 134); }
            else if (Kind == K.Primary) { fill = down ? Color.FromArgb(12, 76, 200) : hot ? Color.FromArgb(62, 130, 255) : Theme.Blue; edge = fill; }
            else if (Kind == K.Choice && Selected) { fill = Color.FromArgb(24, 46, 98); edge = Theme.Blue; }
            else { fill = down ? Theme.Panel : hot ? Color.FromArgb(50, 54, 71) : Theme.Field; edge = hot ? Color.FromArgb(104, 110, 136) : Theme.Border; }
            // lit from above, like the plates of a car
            using (var b = new LinearGradientBrush(new RectangleF(r.X, r.Y - 1, r.Width, r.Height + 2), fill.A == 0 ? fill : ControlPaint.Light(fill, 0.22f), fill, 90f)) g.FillPath(b, path);
            using (var p = new Pen(edge, Kind == K.Choice && Selected ? 2f : 1f)) g.DrawPath(p, path);
            if (Kind == K.Secondary && hot && Enabled)
                using (var p = Theme.Slant(new RectangleF(r.X, r.Bottom - 3, r.Width - lean, 3), 1)) using (var b = new SolidBrush(Theme.Blue)) g.FillPath(b, p);
            if (Focused && Enabled && ShowFocusCues)
                using (var fp = new Pen(Color.FromArgb(220, ink), 1.5f) { DashStyle = DashStyle.Dot })
                using (var fpath = Theme.Slant(new RectangleF(r.X + 5, r.Y + 4, r.Width - 10, r.Height - 8), lean * 0.8f)) g.DrawPath(fp, fpath);
        }
        if (Badge) using (var b = new SolidBrush(Theme.Amber)) g.FillEllipse(b, Width - 15, 6, 9, 9);

        int icon = Glyph.Length == 0 ? 0 : (int)(Font.Size * 2.5f);
        int textWidth = TextRenderer.MeasureText(g, Text, Font, Size.Empty, TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix).Width + 3;
        int x = Math.Max((int)lean + 1, (Width - textWidth - icon) / 2);
        if (icon > 0)
        {
            using (var iconFont = new Font("Segoe MDL2 Assets", Font.Size * 1.08f))
                TextRenderer.DrawText(g, Glyph, iconFont, new Rectangle(x, 0, icon - 3, Height), ink,
                    TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.NoPadding);
            x += icon;
        }
        TextRenderer.DrawText(g, Text, Font, new Rectangle(x, down && !nav ? 1 : 0, Width - x - 4, Height), ink,
            TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix);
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
    // Status: a leaning mark in the colour of the state, then the text.
    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var p = Theme.Slant(new RectangleF(0, Height / 2f - 8, 10, 16), 4)) using (var b = new SolidBrush(Tone)) g.FillPath(b, p);
        using (var p = Theme.Slant(new RectangleF(9, Height / 2f - 8, 7, 16), 4)) using (var b = new SolidBrush(Color.FromArgb(90, Tone))) g.FillPath(b, p);
        TextRenderer.DrawText(g, Text, Font, new Rectangle(24, 0, Width - 24, Height), Theme.Text,
            TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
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
        if (val <= 0.001f) return;
        using (var b = new SolidBrush(Theme.Field)) pe.Graphics.FillRectangle(b, 0, 0, Width, Height);
        using (var b = new LinearGradientBrush(new Rectangle(0, 0, Width, Height), Theme.Blue, Theme.Sky, 0f)) pe.Graphics.FillRectangle(b, 0, 0, Width * val, Height);
    }
}

// Drop-down without the white Windows frame. The fixed list paints its closed state itself; the editable one keeps
// the Windows text field and gets its frame and arrow drawn on top.
class DarkCombo : ComboBox
{
    readonly bool fixedList;
    public DarkCombo(bool list)
    {
        fixedList = list;
        DropDownStyle = list ? ComboBoxStyle.DropDownList : ComboBoxStyle.DropDown;
        FlatStyle = FlatStyle.Flat; DrawMode = DrawMode.OwnerDrawFixed;
        BackColor = Theme.Field; ForeColor = Theme.Text;
        if (list) SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
    }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
    protected override void OnSelectedIndexChanged(EventArgs e) { base.OnSelectedIndexChanged(e); Invalidate(); }
    void DrawText(Graphics g, string text, Rectangle r)
    {
        TextRenderer.DrawText(g, text, Font, new Rectangle(r.X + 4, r.Y, r.Width - 4, r.Height), Enabled ? Theme.Text : Theme.Muted,
            TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix);
    }
    protected override void OnDrawItem(DrawItemEventArgs e)
    {
        if (fixedList && (e.State & DrawItemState.ComboBoxEdit) != 0) { Invalidate(); return; }
        using (var b = new SolidBrush((e.State & DrawItemState.Selected) != 0 ? Theme.Blue : Theme.Field)) e.Graphics.FillRectangle(b, e.Bounds);
        if (e.Index >= 0) DrawText(e.Graphics, GetItemText(Items[e.Index]), e.Bounds);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(Theme.Field);
        DrawText(e.Graphics, Text, new Rectangle(4, 0, Width - 30, Height));
        DrawFrame(e.Graphics);
    }
    void DrawFrame(Graphics g)
    {
        using (var b = new SolidBrush(Theme.Field)) g.FillRectangle(b, Width - 24, 1, 23, Height - 2);
        using (var pen = new Pen(Theme.Field, 2)) g.DrawRectangle(pen, 2, 2, Width - 4, Height - 4);
        using (var pen = new Pen(Focused ? Theme.Blue : Theme.Border)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (var pen = new Pen(Enabled ? Theme.Text : Theme.Muted, 1.6f)) g.DrawLines(pen, new[] { new PointF(Width - 17, Height / 2f - 2), new PointF(Width - 12.5f, Height / 2f + 2.5f), new PointF(Width - 8, Height / 2f - 2) });
    }
    protected override void WndProc(ref Message m)
    {
        base.WndProc(ref m);
        if (!fixedList && m.Msg == 0x000F) using (var g = Graphics.FromHwnd(Handle)) DrawFrame(g); // WM_PAINT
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
    public bool IsToggle = true, On, Line; // Line: another row follows in the card
    public string[] Choices;
    public int Idx;
    public event EventHandler Changed;
    bool hot;
    public SettingRow()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable, true);
        Cursor = Cursors.Hand; TabStop = true; BackColor = Theme.Panel;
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
        g.Clear(hot && Enabled ? Theme.Hover : Theme.Panel);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        if (Focused && ShowFocusCues) using (var pen = new Pen(Theme.Blue)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        if (Line) using (var pen = new Pen(Theme.Border)) g.DrawLine(pen, 18, Height - 1, Width - 18, Height - 1);
        int reserve = IsToggle ? 84 : 142;
        int top = Math.Max(4, (Height - 45) / 2);
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 11f))
            TextRenderer.DrawText(g, Title, f, new Rectangle(18, top, Width - reserve - 18, 23), Enabled ? Theme.Text : Theme.Muted,
                TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
        using (var f = new Font(LauncherLocale.Font("Segoe UI"), 9f))
            TextRenderer.DrawText(g, Desc, f, new Rectangle(18, top + 24, Width - reserve - 18, Math.Max(18, Height - top - 26)), Theme.Muted,
                TextFormatFlags.WordBreak | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
        if (IsToggle)
        {
            var t = new RectangleF(Width - 64, (Height - 24) / 2f, 46, 24);
            using (var p = Theme.Slant(t, 7)) using (var b = new SolidBrush(On && Enabled ? Theme.Blue : Color.FromArgb(62, 66, 84))) g.FillPath(b, p);
            using (var p = Theme.Slant(new RectangleF(On ? t.Right - 26 : t.X + 4, t.Y + 4, 22, 16), 5)) using (var b = new SolidBrush(Enabled ? Color.White : Theme.Muted)) g.FillPath(b, p);
        }
        else
        {
            string txt = Choices != null && Choices.Length > 0 ? Choices[Idx] : "";
            var cap = new RectangleF(Width - 140, (Height - 30) / 2f, 122, 30);
            using (var p = Theme.Slant(cap, 8))
            {
                using (var b = new SolidBrush(Theme.Field)) g.FillPath(b, p);
                using (var pen = new Pen(hot && Enabled ? Theme.Blue : Theme.Border)) g.DrawPath(pen, p);
            }
            using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f))
                TextRenderer.DrawText(g, txt, f, Rectangle.Round(cap), Enabled ? Theme.Text : Theme.Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
        }
    }
}

// One row of the controls page: the action, a key cap you click to re-map, and the (fixed) controller button.
class KeyRow : Control
{
    public string Title = "", Pad = "", Default = "", Binding = "", Note = "";
    public bool Listening, Conflict, Line;
    public event EventHandler Changed;
    bool hot;
    public KeyRow()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable, true);
        Cursor = Cursors.Hand; TabStop = true; BackColor = Theme.Panel;
    }
    public static string KeyName(Keys k)
    {
        if (k >= Keys.A && k <= Keys.Z) return k.ToString();
        if (k >= Keys.D0 && k <= Keys.D9) return ((char)('0' + (k - Keys.D0))).ToString();
        if (k >= Keys.F1 && k <= Keys.F12) return k.ToString();
        if (k >= Keys.NumPad0 && k <= Keys.NumPad9) return "NUMPAD" + (k - Keys.NumPad0);
        return null;
    }
    // the controller buttons of this action, when there is a choice
    public string[] PadChoices; public int PadIdx;
    void NextPad() { PadIdx = (PadIdx + 1) % PadChoices.Length; Invalidate(); }
    void SetBinding(string b) { Binding = b; Listening = false; Note = ""; Invalidate(); if (Changed != null) Changed(this, EventArgs.Empty); }
    public void ResetToDefault() { SetBinding(Default); }
    protected override void OnMouseEnter(EventArgs e) { hot = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hot = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseUp(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left && PadChoices != null && e.X >= PadX) NextPad();
        else if (e.Button == MouseButtons.Left) { Listening = true; Note = ""; Focus(); Invalidate(); }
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
            if (keyData == Keys.Right && PadChoices != null) { NextPad(); return true; }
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
    public const int CapX = 500, CapW = 230, PadX = 790;
    protected override void OnPaint(PaintEventArgs pe)
    {
        var g = pe.Graphics;
        g.Clear(hot ? Theme.Hover : Theme.Panel);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        if (Focused && ShowFocusCues) using (var pen = new Pen(Theme.Blue)) g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
        using (var pen = new Pen(Theme.Border)) if (Line) g.DrawLine(pen, 18, Height - 1, Width - 18, Height - 1);
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), 10.5f))
            TextRenderer.DrawText(g, Title, f, new Rectangle(18, 0, CapX - 30, Height), Theme.Text, TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
        var cap = new RectangleF(CapX, 4, CapW, Height - 9);
        using (var p = Theme.Slant(cap, 8))
        {
            using (var b = new SolidBrush(Listening ? Theme.Blue : Theme.Field)) g.FillPath(b, p);
            using (var pen = new Pen(Conflict ? Theme.Red : Listening ? Theme.Blue : Theme.Border)) g.DrawPath(pen, p);
        }
        string txt = Listening ? (Note.Length > 0 ? Note : LauncherLocale.T("APPUYEZ SUR UNE TOUCHE")) : Binding;
        using (var f = new Font(LauncherLocale.Font("Segoe UI Semibold"), Listening ? 8.5f : 10f))
            TextRenderer.DrawText(g, txt, f, Rectangle.Round(cap), Conflict && !Listening ? Theme.Red : Theme.Text, TextFormatFlags.VerticalCenter | TextFormatFlags.HorizontalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
        if (PadChoices != null)
            using (var p = Theme.Slant(new RectangleF(PadX - 14, 4, CapW, Height - 9), 8))
            using (var b = new SolidBrush(Theme.Field))
            using (var pen = new Pen(Theme.Border)) { g.FillPath(b, p); g.DrawPath(pen, p); }
        using (var f = new Font(LauncherLocale.Font("Segoe UI"), 10f))
            TextRenderer.DrawText(g, PadChoices != null ? PadChoices[PadIdx] : Pad, f, new Rectangle(PadX, 0, Width - PadX - 14, Height), PadChoices != null ? Theme.Text : Theme.Muted, TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding);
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
    public bool estimated; // size only good for a progress bar
}

public sealed class LauncherRelease
{
    public string tag_name { get; set; }
    public string name { get; set; }
    public string body { get; set; }
    public string html_url { get; set; }
    public ReleaseAsset[] assets { get; set; }

    public const string Repo = "https://github.com/Fritix8477/leonida-dispatch";
    const string Api = "https://api.github.com/repos/Fritix8477/leonida-dispatch/releases";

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

    public static bool Older(string a, string b) { try { return Compare(a, b) < 0; } catch (FormatException) { return false; } }

    static HttpWebRequest Request(string url)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var req = (HttpWebRequest)WebRequest.Create(url);
        req.UserAgent = "LeonidaDispatch-Fritix";
        req.Timeout = 12000; req.ReadWriteTimeout = 20000;
        return req;
    }

    static T Read<T>(string url)
    {
        var req = Request(url);
        req.Accept = "application/vnd.github+json";
        using (var response = req.GetResponse())
        using (var reader = new StreamReader(response.GetResponseStream(), Encoding.UTF8))
            return new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.Deserialize<T>(reader.ReadToEnd());
    }

    public static LauncherRelease Fetch()
    {
        var release = Read<LauncherRelease>(Api + "/latest");
        Parts(release.tag_name);
        return release;
    }

    // Published versions the player can go back to, newest first. Up to FR.3.36 the mod had another name and other folders.
    // shortcut: the last 100 releases, read the next page when there are more
    public static LauncherRelease[] FetchOlder(string than)
    {
        return Read<LauncherRelease[]>(Api + "?per_page=100")
            .Where(r => Older("1.1.12-fr.3.36", r.tag_name) && Older(r.tag_name, than) && r.Installer() != null)
            .OrderByDescending(r => r, Comparer<LauncherRelease>.Create((a, b) => Compare(a.tag_name, b.tag_name))).ToArray();
    }

    public static string Label(string version) { return LauncherLocale.T("Version ") + version.Substring(version.IndexOf('-') + 1).ToUpperInvariant(); }
    public override string ToString() { return Label(tag_name); }

    public ReleaseAsset Installer()
    {
        var prefix = Repo + "/releases/download/" + tag_name + "/";
        return (assets ?? new ReleaseAsset[0]).FirstOrDefault(a => a.name != null && a.browser_download_url != null
            && a.name.StartsWith("LeonidaDispatchLauncher-", StringComparison.OrdinalIgnoreCase)
            && a.name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && a.size > 0
            && a.browser_download_url == prefix + Uri.EscapeDataString(a.name));
    }

    // The mod alone: this launcher installs it. A release without it, or in a form this launcher does not know, needs the new launcher.
    public ReleaseAsset Mod()
    {
        string name = "LeonidaDispatch-Mod-" + (tag_name ?? "").TrimStart('v') + ".zip";
        return (assets ?? new ReleaseAsset[0]).FirstOrDefault(a => a.name == name && a.size > 0 && !string.IsNullOrEmpty(a.digest)
            && a.browser_download_url == Repo + "/releases/download/" + tag_name + "/" + name);
    }

    // The files of this version as GitHub zips them, plugins included: same content as the ones in its launcher, for every release.
    // GitHub makes it on demand and gives neither size nor digest: the ZIP is checked when it is opened and unpacked.
    public ReleaseAsset Files()
    {
        return new ReleaseAsset { browser_download_url = Repo + "/archive/refs/tags/" + tag_name + ".zip", size = Installer().size * 7 / 10, estimated = true };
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
                    if (total > asset.size && !asset.estimated) throw new IOException(LauncherLocale.T("La taille du fichier ne correspond pas à GitHub."));
                    output.Write(buffer, 0, n);
                    int pct = (int)Math.Min(100, 100 * total / asset.size);
                    if (pct != previous) { progress(pct); previous = pct; }
                }
                if (total != asset.size && !asset.estimated) throw new IOException(LauncherLocale.T("Téléchargement incomplet."));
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

// The mod files: the ones inside this exe, or a newer LeonidaDispatch-Mod ZIP (scripts and plugins folders) downloaded or picked by the player.
static class ModPackage
{
    public static string Cache = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LeonidaDispatchLauncher", "mod.zip");
    static string file, version;

    // The ZIP to install (null: the files of this exe) and its version.
    public static string File { get { Find(); return file; } }
    public static string Version { get { Find(); return version; } }
    public static void Reset() { file = version = null; }
    static void Find()
    {
        if (version != null) return;
        version = MainForm.Version; file = null;
        try { string cached = System.IO.File.Exists(Cache) ? Check(Cache) : null; if (cached != null && LauncherRelease.Compare(cached, version) > 0) { version = cached; file = Cache; } }
        catch { } // damaged: the files of this exe are used
    }

    // For this installation only, even when it is older; a newer one is also kept for the next times.
    public static void Pick(string zip)
    {
        string picked = Check(zip);
        if (LauncherRelease.Compare(picked, Version) > 0) { Directory.CreateDirectory(Path.GetDirectoryName(Cache)); System.IO.File.Copy(zip, Cache, true); }
        file = zip; version = picked;
    }

    // Version of a mod ZIP. Throws when it is something else, or not complete.
    public static string Check(string zip)
    {
        using (var archive = ZipFile.OpenRead(zip))
        {
            string root = Root(archive);
            var mark = root == null ? null : Entry(archive, root + "scripts/leonida_dispatch/fritix-version.txt");
            if (mark == null || MainForm.Plugins.Any(p => Entry(archive, root + "plugins/" + p + ".asi") == null))
                throw new IOException(LauncherLocale.T("Ce ZIP ne contient pas Leonida Dispatch."));
            using (var reader = new StreamReader(mark.Open(), Encoding.UTF8))
            {
                string found = reader.ReadToEnd().Trim();
                LauncherRelease.Compare(found, found);
                return found;
            }
        }
    }

    static string Name(ZipArchiveEntry e) { return e.FullName.Replace('\\', '/'); }
    static ZipArchiveEntry Entry(ZipArchive archive, string name) { return archive.Entries.FirstOrDefault(e => Name(e).Equals(name, StringComparison.OrdinalIgnoreCase)); }
    static string Root(ZipArchive archive) // the ZIP may hold everything in one folder
    {
        const string main = "scripts/leonida_dispatch.luau";
        string found = archive.Entries.Select(Name).FirstOrDefault(n => n.Equals(main, StringComparison.OrdinalIgnoreCase) || n.EndsWith("/" + main, StringComparison.OrdinalIgnoreCase));
        return found == null ? null : found.Substring(0, found.Length - main.Length);
    }

    // Unpacks what belongs in the scripts folder, without the version file: it is written last.
    public static int Extract(string folder, Action<float> progress)
    {
        using (var stream = File == null ? Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip") : System.IO.File.OpenRead(File))
        using (var zip = new ZipArchive(stream, ZipArchiveMode.Read))
        {
            string root = Path.GetFullPath(folder) + Path.DirectorySeparatorChar, start = File == null ? "" : Root(zip) + "scripts/";
            int count = 0, total = Math.Max(1, zip.Entries.Count);
            foreach (var e in zip.Entries)
            {
                string name = Name(e);
                if (name.EndsWith("/") || !name.StartsWith(start, StringComparison.OrdinalIgnoreCase) || name.EndsWith("/fritix-version.txt")) continue;
                string dest = Path.GetFullPath(Path.Combine(folder, name.Substring(start.Length).Replace('/', '\\')));
                if (!dest.StartsWith(root, StringComparison.OrdinalIgnoreCase)) continue;
                Directory.CreateDirectory(Path.GetDirectoryName(dest));
                e.ExtractToFile(dest, true);
                if (++count % 6 == 0) progress((float)count / total);
            }
            return count;
        }
    }

    public static byte[] Plugin(string name)
    {
        using (var copy = new MemoryStream())
        {
            if (File == null) using (var res = Assembly.GetExecutingAssembly().GetManifestResourceStream(name + ".asi")) res.CopyTo(copy);
            else using (var zip = ZipFile.OpenRead(File)) using (var s = Entry(zip, Root(zip) + "plugins/" + name + ".asi").Open()) s.CopyTo(copy);
            return copy.ToArray();
        }
    }
}

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        string target = null, icon = null, package = null; bool un = false;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i].Equals("-Target", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) target = args[++i];
            else if (args[i].Equals("-Uninstall", StringComparison.OrdinalIgnoreCase)) un = true;
            else if (args[i].Equals("-Package", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) package = args[++i];
            else if (args[i].Equals("--make-icon", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) icon = args[++i];
        }
        if (icon != null) { Theme.MakeIcon(icon); return; }
        if (target != null)
        {
            var f = new MainForm();
            Environment.Exit(f.RunSilent(target, un, package));
        }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        LauncherConfig.Interactive = true;
        // At the first start and after every update.
        string done = LauncherConfig.Get("setup_done", "");
        if (done != MainForm.Version)
            using (var setup = new SetupForm()) { Application.Run(setup); if (setup.DialogResult != DialogResult.OK && done.Length == 0) return; }
        RunLauncher();
    }

    // apart: MainForm's translated tables must not be built before the language is chosen
    [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
    static void RunLauncher() { Application.Run(new MainForm()); }
}

// The language and keyboard chosen in the first-run window, written into the mod's own saved data.
static class GamePreferences
{
    // Languages without recordings speak English, as in the game (C.VOICE_AS).
    public static string VoiceOf(string language) { return Array.IndexOf(LauncherLanguages.Voices, language) >= 0 ? language : "en"; }

    // The player's choice: the game's own data, except while a newer choice waits to be written there.
    public static string Read(string key)
    {
        string chosen = LauncherConfig.Get(key, ""), folder = LauncherConfig.Get("game_folder", "");
        if (chosen.Length > 0 && LauncherConfig.Get("setup_pending", "") == "1") return chosen;
        try
        {
            if (folder.Length > 0)
                foreach (string name in new[] { "leonida_dispatch.json", "leonida_patrol.json" })
                {
                    string path = Path.Combine(folder, "scripts", ".data", name);
                    var st = File.Exists(path) ? StoreFile.Load(path) : null;
                    if (st != null && st.Get(key) != null) return st.Get(key).Trim('"');
                }
        }
        catch { }
        return chosen;
    }
    public static string Voice(string language)
    {
        string voice = Read("voice_language");
        return Array.IndexOf(LauncherLanguages.Voices, voice) >= 0 ? voice : VoiceOf(language);
    }

    public static bool Apply(string storePath, string language, string voice, bool azerty)
    {
        var st = StoreFile.Load(storePath);
        if (st == null) return false;
        st.Set("language", "\"" + language + "\"");
        st.Set("voice_language", "\"" + voice + "\"");
        st.Set("keyboard_layout", azerty ? "\"azerty\"" : "\"qwerty\"");
        st.Set("layout_checked", "true");
        string keys = st.Get("keybinds");
        if (keys != null) st.Set("keybinds", Keys(keys, azerty));
        st.Save(storePath);
        return true;
    }

    // Moves the light bar from the other layout's default key. A key the player picked, or one in use, stays.
    public static string Keys(string keys, bool azerty)
    {
        string from = azerty ? "Q" : "A", to = azerty ? "A" : "Q";
        foreach (var row in new[] { new[] { "lights", from, to }, new[] { "pattern", "Shift+" + from, "Shift+" + to } })
        {
            if (Regex.IsMatch(keys, ":\\s*\"" + Regex.Escape(row[2]) + "\"")) continue;
            keys = Regex.Replace(keys, "(\"" + row[0] + "\"\\s*:\\s*\")" + Regex.Escape(row[1]) + "\"", "${1}" + row[2] + "\"");
        }
        return keys;
    }
}

// First start, update, or on demand: language of the texts, language of the voices and keyboard, for the launcher and the game.
class SetupForm : Form
{
    const int W = 760, HeroH = 210, H = 712, Edge = 36, Gap = 10;
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, int w, int l);
    readonly PBtn[] languages = new PBtn[LauncherLocale.Codes.Length], voices = new PBtn[LauncherLanguages.Voices.Length], keyboards = new PBtn[2];
    readonly Label title = new Label(), sub = new Label(), languageHead = new Label(), voiceHead = new Label(), voiceNote = new Label(), keyboardHead = new Label(), later = new Label();
    readonly PBtn next = new PBtn { Kind = PBtn.K.Primary }, close = new PBtn { Kind = PBtn.K.Close };
    readonly string before = LauncherLocale.Current;
    readonly bool update = LauncherConfig.Get("setup_done", "").Length > 0 && LauncherConfig.Get("setup_done", "") != MainForm.Version;
    string voice;
    Image logo;
    bool azerty = KeyboardLayout.Azerty;

    public SetupForm()
    {
        FormBorderStyle = FormBorderStyle.None; StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(W, H); BackColor = Theme.Bg; ForeColor = Theme.Text; DoubleBuffered = true;
        Text = "Leonida Dispatch — Fritix";
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        try { using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("logo.jpg")) if (s != null) logo = new Bitmap(s); } catch { }
        LauncherLocale.Current = Suggested();
        voice = GamePreferences.Voice(LauncherLocale.Current);

        title.SetBounds(Edge - 4, 220, W - 2 * Edge, 40); sub.SetBounds(Edge, 262, W - 2 * Edge, 24);
        languageHead.SetBounds(Edge, 304, W - 2 * Edge, 20);
        Row(languages, 4, 328, 44, LauncherLocale.Codes, code =>
        {
            bool follow = voice == GamePreferences.VoiceOf(LauncherLocale.Current); // no voice of its own: it follows the texts
            LauncherLocale.Current = code;
            if (follow) voice = GamePreferences.VoiceOf(code);
        });
        voiceHead.SetBounds(Edge, 446, 250, 20); voiceNote.SetBounds(Edge + 250, 446, W - 2 * Edge - 250, 20); voiceNote.TextAlign = ContentAlignment.TopRight;
        Row(voices, 5, 470, 44, LauncherLanguages.Voices, code => voice = code);
        keyboardHead.SetBounds(Edge, 534, W - 2 * Edge, 20);
        Row(keyboards, 2, 558, 44, new[] { "azerty", "qwerty" }, code => azerty = code == "azerty");
        later.SetBounds(Edge, H - 74, 420, 48); later.TextAlign = ContentAlignment.MiddleLeft;
        next.SetBounds(W - Edge - 220, H - 74, 220, 48); next.Click += (s, e) => Finish();
        close.SetBounds(W - 47, 1, 46, 34); close.Click += (s, e) => Close();
        foreach (var l in new[] { title, sub, languageHead, voiceHead, voiceNote, keyboardHead, later })
        {
            l.AutoSize = false; l.BackColor = Theme.Bg; l.ForeColor = l == title ? Theme.Text : l == languageHead || l == voiceHead || l == keyboardHead ? Theme.Sky : Theme.Muted;
        }
        Controls.AddRange(new Control[] { title, sub, languageHead, voiceHead, voiceNote, keyboardHead, later, next, close });
        Relabel();
        Shown += (s, e) => { next.Focus(); Activate(); };
        FormClosing += (s, e) => { if (DialogResult != DialogResult.OK) LauncherLocale.Current = before; };
    }

    void Row(PBtn[] buttons, int perRow, int y, int height, string[] codes, Action<string> pick)
    {
        int width = (W - 2 * Edge - Gap * (perRow - 1)) / perRow;
        for (int i = 0; i < buttons.Length; i++)
        {
            string code = codes[i];
            int known = Array.IndexOf(LauncherLocale.Codes, code);
            buttons[i] = new PBtn { Kind = PBtn.K.Choice, Text = known >= 0 ? LauncherLocale.Names[known] : "", AccessibleRole = AccessibleRole.RadioButton };
            buttons[i].SetBounds(Edge + i % perRow * (width + Gap), y + i / perRow * (height + Gap), width, height);
            buttons[i].Click += (s, e) => { pick(code); Relabel(); };
            Controls.Add(buttons[i]);
        }
    }

    // the language already used in the game, else in the launcher, else Windows' own
    static string Suggested()
    {
        string id = GamePreferences.Read("language");
        if (Array.IndexOf(LauncherLocale.Codes, id) >= 0) return id;
        string windows = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
        return windows == "zh" ? "zh-CN" : Array.IndexOf(LauncherLocale.Codes, windows) >= 0 ? windows : "en";
    }

    void Relabel()
    {
        var text = new Font(LauncherLocale.Font("Segoe UI"), 10f);
        var head = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f);
        var button = new Font(LauncherLocale.Font("Segoe UI Semibold"), 11f);
        title.Font = Theme.Display(20f); sub.Font = later.Font = text; languageHead.Font = voiceHead.Font = keyboardHead.Font = head;
        voiceNote.Font = new Font(LauncherLocale.Font("Segoe UI"), 9f);
        title.Text = LauncherLocale.Upper(LauncherLocale.T(update ? "Nouvelle version" : "Bienvenue"));
        sub.Text = LauncherLocale.T(update ? "Vérifiez la langue des textes, celle des voix et votre clavier." : "Choisissez la langue des textes, celle des voix et votre clavier.");
        languageHead.Text = LauncherLocale.T("LANGUE DES TEXTES"); voiceHead.Text = LauncherLocale.T("LANGUE DES VOIX"); keyboardHead.Text = LauncherLocale.T("CLAVIER");
        voiceNote.Text = LauncherLocale.T("Voix enregistrées dans ces langues seulement.");
        later.Text = LauncherLocale.T("Modifiable plus tard avec le bouton « Langue et clavier ».");
        next.Text = LauncherLocale.T("Continuer"); next.Font = button;
        close.AccessibleName = LauncherLocale.T("Fermer");
        keyboards[0].Text = "AZERTY  ·  " + LauncherLocale.T("Gyrophares : ") + "A"; keyboards[1].Text = "QWERTY / QWERTZ  ·  " + LauncherLocale.T("Gyrophares : ") + "Q";
        for (int i = 0; i < languages.Length; i++) Mark(languages[i], LauncherLocale.Codes[i] == LauncherLocale.Current, button);
        for (int i = 0; i < voices.Length; i++) Mark(voices[i], LauncherLanguages.Voices[i] == voice, button);
        Mark(keyboards[0], azerty, button); Mark(keyboards[1], !azerty, button);
    }
    static void Mark(PBtn b, bool on, Font font) { b.Selected = on; b.Font = font; b.AccessibleDescription = on ? "✓" : ""; b.Invalidate(); }

    void Finish()
    {
        LauncherConfig.Set("language", LauncherLocale.Current);
        LauncherConfig.Set("voice_language", voice == GamePreferences.VoiceOf(LauncherLocale.Current) ? "auto" : voice);
        LauncherConfig.Set("keyboard", azerty ? "azerty" : "qwerty");
        LauncherConfig.Set("setup_pending", "1"); // written into the game's data at the next chance (game closed, mod there)
        LauncherConfig.Set("setup_done", MainForm.Version);
        DialogResult = DialogResult.OK;
        Close();
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left) { ReleaseCapture(); SendMessage(Handle, 0xA1, 2, 0); }
        base.OnMouseDown(e);
    }

    protected override void OnPaint(PaintEventArgs pe)
    {
        base.OnPaint(pe);
        var g = pe.Graphics;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        if (logo != null)
        {
            float source = HeroH * (float)logo.Width / W;
            g.DrawImage(logo, new Rectangle(0, 0, W, HeroH), new RectangleF(0, Math.Max(0, (logo.Height - source) * 0.52f), logo.Width, source), GraphicsUnit.Pixel);
        }
        Theme.LightBar(g, W, HeroH, 24);
        Theme.Plate(g, W - 50, 50);
        using (var pen = new Pen(Theme.Border)) g.DrawRectangle(pen, 0, 0, W - 1, Height - 1);
    }
}

// Which letter sits right of Tab: A on AZERTY keyboards, Q on the others (QWERTY, QWERTZ).
static class KeyboardLayout
{
    [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
    [DllImport("user32.dll")] static extern uint MapVirtualKeyEx(uint code, uint type, IntPtr layout);
    // the player's choice in the first-run window, else what Windows says
    public static bool Azerty
    {
        get
        {
            string chosen = LauncherConfig.Get("keyboard", "");
            return chosen == "azerty" || (chosen != "qwerty" && Detect());
        }
    }
    static bool Detect()
    {
        try { return MapVirtualKeyEx(0x10, 1, GetKeyboardLayout(0)) == 'A'; } // scan code 0x10 to a virtual key
        catch { return LauncherLocale.Current == "fr"; }
    }
}

class MainForm : Form
{
    internal const string Version = "@VERSION@";
    const int WinW = 1240, TopH = 62, PageH = 602, FootY = TopH + PageH, WinH = FootY + 76, HeroH = 352, Pad = 28, ContentW = WinW - 2 * Pad, Half = (ContentW - 16) / 2, Col2 = Pad + Half + 16;
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, int w, int l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, string l);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr h, string app, string list);

    DarkCombo folders = new DarkCombo(false), versions = new DarkCombo(true);
    PBtn btnSearch = new PBtn(), btnBrowse = new PBtn(), btnInstall = new PBtn(), btnZip = new PBtn(), btnRemove = new PBtn(),
        btnStart = new PBtn();
    Chip chip = new Chip();
    PBar bar = new PBar();
    TextBox log = new TextBox();
    Font fSub, fLabel, fBtn, fBtnBig, fTitle, fNav, fStart;
    Image logo, mark;
    Label activity = new Label(), languagesInUse = new Label();
    DPanel hero = new DPanel();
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
        new Def { Key = "light_mode", Title = LauncherLocale.T("Mode petit PC"), Desc = LauncherLocale.T("Moins de suspects et de renforts à la fois, pour garder un jeu fluide."), On = false },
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
        new[] { "lights", LauncherLocale.T("Gyrophares"), KeyboardLayout.Azerty ? "A" : "Q", LauncherLocale.T("L3 / RB + croix haut") },
        new[] { "siren", LauncherLocale.T("Sirène"), "G", LauncherLocale.T("RB + croix bas") },
        new[] { "pattern", LauncherLocale.T("Changer le mode lumineux"), KeyboardLayout.Azerty ? "Shift+A" : "Shift+Q", LauncherLocale.T("Radio → Véhicule") },
        new[] { "back", LauncherLocale.T("Retour dans les menus"), "BACKSPACE", "B" },
    };
    KeyRow[] keyRows = new KeyRow[KeyDefs.Length];
    // C.RADIO_PADS in commandes/controls.luau, same order
    static readonly string[] RadioPads = { "down", "r3", "view" };

    public MainForm()
    {
        Text = "Leonida Dispatch — Fritix";
        FormBorderStyle = FormBorderStyle.None;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(WinW, WinH);
        BackColor = Theme.Bar;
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

        fSub = new Font(LauncherLocale.Font("Segoe UI"), 10f);
        fLabel = new Font(LauncherLocale.Font("Segoe UI Semibold"), 9f);
        fBtn = new Font(LauncherLocale.Font("Segoe UI Semibold"), 10f);
        fBtnBig = new Font(LauncherLocale.Font("Segoe UI Semibold"), 12f);
        fTitle = Theme.Display(24f);
        fNav = Theme.Display(10f);
        fStart = Theme.Display(17f);
        mark = Theme.TileBitmap(40);

        for (int i = 0; i < pages.Length; i++)
            pages[i] = new DPanel { Left = 0, Top = TopH, Width = WinW, Height = PageH, Visible = i == 0 };
        BuildPlay(pages[0]);
        BuildSettings(pages[1]);
        BuildControls(pages[2]);
        BuildUpdates(pages[3]);
        BuildHelp(pages[4]);

        // top bar: leaning tabs, then minimise and close
        var tabs = NavNames.Select(LauncherLocale.Upper).ToArray();
        const int tabsLeft = 292, tabsRight = WinW - 104;
        Func<string, int> tabWidth = s => TextRenderer.MeasureText(s, fNav, Size.Empty, TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix).Width + 40;
        while (tabs.Sum(tabWidth) - 4 * 6 > tabsRight - tabsLeft && fNav.Size > 7f) fNav = Theme.Display(fNav.Size - 0.5f);
        int tabX = tabsLeft;
        for (int i = 0; i < navButtons.Length; i++)
        {
            int index = i;
            var button = new PBtn { Text = tabs[i], Font = fNav, Kind = PBtn.K.Navigation, Selected = i == 0, BackColor = Theme.Bar };
            button.SetBounds(tabX, 1, tabWidth(tabs[i]), TopH - 4); tabX += button.Width - 6;
            button.Click += (s, e) => ShowPage(index);
            navButtons[i] = button; Controls.Add(button);
        }
        var minimize = new PBtn { Kind = PBtn.K.Minimize, AccessibleName = LauncherLocale.T("Réduire"), BackColor = Theme.Bar }; minimize.SetBounds(WinW - 93, 1, 46, 34);
        var close = new PBtn { Kind = PBtn.K.Close, AccessibleName = LauncherLocale.T("Fermer"), BackColor = Theme.Bar }; close.SetBounds(WinW - 47, 1, 46, 34);
        minimize.Click += (s, e) => WindowState = FormWindowState.Minimized;
        close.Click += (s, e) => Close();
        Controls.Add(minimize); Controls.Add(close);
        foreach (var p in pages) p.MouseDown += (s, e) => DragWindow(e);
        Controls.AddRange(pages);

        // bottom bar, the same on every page: play, state of the mod, last activity, languages
        bar.SetBounds(0, FootY, WinW, 3); bar.BackColor = Theme.Border;
        btnStart.Text = LauncherLocale.Upper(LauncherLocale.T("Lancer le jeu")); btnStart.Glyph = "\uE768"; btnStart.Font = fStart; btnStart.BackColor = Theme.Bar;
        btnStart.SetBounds(Pad, FootY + 12, 330, 54);
        btnStart.Click += (s, e) => StartGame();
        chip.Font = new Font(LauncherLocale.Font("Segoe UI Semibold"), 12f); chip.SetBounds(380, FootY + 12, 420, 28); chip.BackColor = Theme.Bar;
        PlaceLabel(this, "", fSub, Theme.Muted, 402, FootY + 41, 400, 22, activity);
        activity.AutoEllipsis = true;
        PlaceLabel(this, "", fSub, Theme.Muted, 816, FootY + 19, 176, 42, languagesInUse);
        languagesInUse.TextAlign = ContentAlignment.TopRight;
        var languageButton = new PBtn { Text = LauncherLocale.T("Langue et clavier"), Glyph = "\uE774", Font = fLabel, BackColor = Theme.Bar };
        languageButton.SetBounds(WinW - Pad - 208, FootY + 18, 208, 42);
        languageButton.Click += (s, e) => ChooseLanguages();
        Controls.AddRange(new Control[] { bar, btnStart, chip, languageButton });

        string remembered = CfgGet("game_folder", "");
        remembered = GameFolder.Resolve(remembered);
        if (IsVise(remembered) || IsRunner(remembered)) folders.Text = remembered;
        bool applied = ApplySetup(false);
        ShowLanguages();
        Shown += (s, e) =>
        {
            navButtons[0].Focus();
            Say(LauncherLocale.T("Bienvenue dans Leonida Dispatch par Fritix."));
            if (Target.Length == 0) StartSearch();
            else Say(LauncherLocale.T("Dossier précédent retrouvé."));
            if (applied) Say(LauncherLocale.T("Langue et clavier enregistrés pour le jeu."));
            else if (CfgGet("setup_pending", "") == "1" && IsVise(Target) && GameRunning(Target)) Say(LauncherLocale.T("Fermez le jeu pour appliquer la langue."));
            CheckForUpdates();
        };
        FormClosing += (s, e) => { if (installing || downloading) e.Cancel = true; };
        UpdateState();
    }

    void ChooseLanguages()
    {
        if (installing || downloading) return;
        using (var form = new SetupForm())
        {
            if (form.ShowDialog(this) != DialogResult.OK) return;
            if (IsRunner(Target) || IsVise(Target)) CfgSet("game_folder", Target);
            Application.Restart();
        }
    }

    void ShowLanguages()
    {
        string text = GamePreferences.Read("language");
        if (Array.IndexOf(LauncherLocale.Codes, text) < 0) text = LauncherLocale.Current;
        Func<string, string> name = id => LauncherLocale.Names[Array.IndexOf(LauncherLocale.Codes, id)];
        languagesInUse.Text = LauncherLocale.T("Textes : ") + name(text) + "\n" + LauncherLocale.T("Voix : ") + name(GamePreferences.Voice(text));
    }

    // First-run choices into the game's data: at start when the mod is there and the game closed, else at the installation.
    bool ApplySetup(bool create)
    {
        if (!LauncherConfig.Interactive || CfgGet("setup_pending", "") != "1") return false;
        try
        {
            if (!IsVise(Target) || (!create && !File.Exists(StorePath)) || GameRunning(Target)) return false;
            if (!GamePreferences.Apply(StorePath, LauncherLocale.Current, CfgGet("voice_language", "auto"), KeyboardLayout.Azerty)) return false;
            CfgSet("setup_pending", "0");
            return true;
        }
        catch { return false; } // tried again at the next start
    }

    void Heading(DPanel p, string title, string sub)
    {
        p.Paint += (s, e) =>
        {
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            Theme.Stripes(g, WinW, 78);
            using (var mark = Theme.Slant(new RectangleF(Pad, 19, 16, 30), 8)) using (var b = new SolidBrush(Theme.Blue)) g.FillPath(b, mark);
            using (var b = new SolidBrush(Theme.Text)) g.DrawString(LauncherLocale.Upper(title), fTitle, b, Pad + 20, 9);
            using (var b = new SolidBrush(Theme.Muted)) g.DrawString(sub, fSub, b, Pad - 2, 54);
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
        card.Paint += (s, e) =>
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            e.Graphics.Clear(host.BackColor);
            using (var path = Theme.Cut(new RectangleF(0.5f, 0.5f, width - 1.5f, height - 1.5f), 20))
            using (var fill = new SolidBrush(Theme.Panel)) using (var pen = new Pen(Theme.Border)) { e.Graphics.FillPath(fill, path); e.Graphics.DrawPath(pen, path); }
            // blue and red, the two lamps of the light bar
            using (var path = Theme.Slant(new RectangleF(0, 0, 58, 4), 2)) using (var b = new SolidBrush(Theme.Blue)) e.Graphics.FillPath(b, path);
            using (var path = Theme.Slant(new RectangleF(60, 0, 18, 4), 2)) using (var b = new SolidBrush(Color.FromArgb(226, 52, 60))) e.Graphics.FillPath(b, path);
        };
        host.Controls.Add(card);
        return card;
    }

    void BuildPlay(DPanel p)
    {
        hero.SetBounds(0, 0, WinW, HeroH); hero.Paint += PaintHero;
        hero.MouseDown += (s, e) => DragWindow(e);
        p.Controls.Add(hero);

        var gameCard = Card(p, Pad, HeroH + 10, ContentW, 150);
        PlaceLabel(gameCard, LauncherLocale.T("Dossier de votre build"), fBtnBig, Theme.Text, 22, 12, 330, 26);
        PlaceLabel(gameCard, LauncherLocale.T("Celui de LARP, Vodka… et non celui du jeu GTA VI."), fSub, Theme.Muted, 356, 15, ContentW - 356 - 36, 22, gameInfo);
        gameInfo.TextAlign = ContentAlignment.TopRight; gameInfo.AutoEllipsis = true;
        folders.Font = new Font(LauncherLocale.Font("Segoe UI"), 11f);
        folders.SetBounds(22, 49, 740, 30);
        folders.AccessibleName = LauncherLocale.T("Dossier de votre build");
        folders.HandleCreated += (s, e) => SendMessage(folders.Handle, 0x1703, IntPtr.Zero, LauncherLocale.T("Exemple : D:\\Jeux\\LARP ou D:\\Jeux\\VODKA")); // CB_SETCUEBANNER: shown while empty
        btnBrowse.Text = LauncherLocale.T("Parcourir"); btnBrowse.Glyph = "\uE838"; btnBrowse.Font = fBtn; btnBrowse.SetBounds(774, 45, 190, 38);
        btnSearch.Text = LauncherLocale.T("Détecter"); btnSearch.Glyph = "\uE721"; btnSearch.Font = fBtn; btnSearch.SetBounds(972, 45, 190, 38);
        btnInstall.Text = LauncherLocale.T("Installer le mod"); btnInstall.Glyph = "\uE896"; btnInstall.Font = fBtnBig; btnInstall.SetBounds(274, 92, 490, 44);
        versions.Font = fBtn; versions.ItemHeight = 38; versions.SetBounds(22, 92, 240, 44); versions.AccessibleName = LauncherLocale.T("Version du mod à installer");
        ListVersions(new LauncherRelease[0]);
        btnZip.Text = LauncherLocale.T("Depuis un ZIP"); btnZip.Glyph = "\uE8B7"; btnZip.Font = fBtn; btnZip.SetBounds(774, 92, 190, 44);
        btnRemove.Text = LauncherLocale.T("Désinstaller"); btnRemove.Glyph = "\uE74D"; btnRemove.Font = fBtn; btnRemove.SetBounds(972, 92, 190, 44);
        gameCard.Controls.AddRange(new Control[] { folders, btnBrowse, btnSearch, versions, btnInstall, btnZip, btnRemove });

        var modeCard = Card(p, Pad, HeroH + 170, Half, 72);
        rowSeriesS.Title = LauncherLocale.T("Mode Series S"); rowSeriesS.Desc = LauncherLocale.T("Pour les runners utilisant launch.ps1. Désactivé = Series X.");
        rowSeriesS.On = StartAsSeriesS; rowSeriesS.SetBounds(4, 8, Half - 24, 58); modeCard.Controls.Add(rowSeriesS);
        rowSeriesS.Changed += (s, e) => CfgSet("series_s", rowSeriesS.On ? "1" : "0");
        var updateCard = Card(p, Col2, HeroH + 170, Half, 72);
        PlaceLabel(updateCard, LauncherLocale.T("Vérification des mises à jour…"), fBtn, Theme.Sky, 22, 15, 320, 22, homeUpdate);
        PlaceLabel(updateCard, LauncherLocale.T("Vérification en cours…"), fSub, Theme.Muted, 22, 38, 320, 22, homeLatest);
        homeUpdate.AutoEllipsis = homeLatest.AutoEllipsis = true;
        btnHomeUpdate.Text = LauncherLocale.T("Mises à jour"); btnHomeUpdate.Font = fLabel;
        btnHomeUpdate.SetBounds(Half - 224, 17, 196, 40);
        updateCard.Controls.Add(btnHomeUpdate);
        btnHomeUpdate.Click += (s, e) => ShowPage(3);

        btnSearch.Click += (s, e) => StartSearch();
        btnBrowse.Click += (s, e) => Browse();
        btnInstall.Click += (s, e) => { if (Chosen == null) Install(); else InstallVersion(Chosen); };
        versions.SelectedIndexChanged += (s, e) => UpdateState();
        btnZip.Click += (s, e) => BrowseZip();
        btnRemove.Click += (s, e) => { if (MessageBox.Show(this, LauncherLocale.T("Désinstaller Leonida Dispatch de ce dossier ? Vos données de carrière seront conservées."), LauncherLocale.T("Désinstallation"), MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes) Remove(); };
        folders.TextChanged += (s, e) => UpdateState();
        folders.SelectionChangeCommitted += (s, e) => { if (IsRunner(Target) || IsVise(Target)) CfgSet("game_folder", Target); };
    }

    void BuildSettings(DPanel p)
    {
        Heading(p, LauncherLocale.T("Paramètres"), LauncherLocale.T("Personnalisez votre patrouille. Les modifications s'appliquent au prochain lancement."));
        PlaceLabel(p, LauncherLocale.T("PATROUILLE ET IMMERSION"), fLabel, Theme.Sky, Pad, 86, Half, 18);
        PlaceLabel(p, LauncherLocale.T("MONDE, AFFICHAGE ET DIAGNOSTIC"), fLabel, Theme.Sky, Col2, 86, Half, 18);
        const int rowH = 60, left = 7;
        var columns = new[] { Card(p, Pad, 108, Half, left * rowH + 14), Card(p, Col2, 108, Half, left * rowH + 14) };
        for (int i = 0; i < BoolDefs.Length; i++)
        {
            var r = new SettingRow { Title = BoolDefs[i].Title, Desc = BoolDefs[i].Desc, On = BoolDefs[i].On };
            int col = i < left ? 0 : 1;
            int row = col == 0 ? i : i - left;
            r.SetBounds(6, 8 + row * rowH, Half - 26, rowH); r.Line = row < left - 1;
            r.AccessibleName = r.Title; r.AccessibleDescription = r.Desc;
            setRows[i] = r; columns[col].Controls.Add(r);
        }
        rowScreen.Title = LauncherLocale.T("Résolution des icônes"); rowScreen.Desc = LauncherLocale.T("Corrigez la position des repères sur la carte."); rowScreen.IsToggle = false;
        rowScreen.Choices = ScreenNames; rowScreen.SetBounds(6, 8 + (BoolDefs.Length - left) * rowH, Half - 26, rowH); rowScreen.Line = true; columns[1].Controls.Add(rowScreen);
        rowTick.Title = LauncherLocale.T("Fréquence du script"); rowTick.Desc = LauncherLocale.T("Adaptez la fréquence à votre écran."); rowTick.IsToggle = false;
        rowTick.Choices = TickNames; rowTick.SetBounds(6, 8 + (BoolDefs.Length - left + 1) * rowH, Half - 26, rowH); columns[1].Controls.Add(rowTick);

        btnSetSave.Kind = PBtn.K.Primary; btnSetSave.Text = LauncherLocale.T("Enregistrer"); btnSetSave.Glyph = "\uE74E"; btnSetSave.Font = fBtn; btnSetSave.SetBounds(Pad, 550, 230, 42);
        btnSetDef.Text = LauncherLocale.T("Réinitialiser"); btnSetDef.Font = fBtn; btnSetDef.SetBounds(262, 550, 200, 42);
        setNote.AutoSize = false; setNote.SetBounds(Col2, 550, Half, 42); setNote.TextAlign = ContentAlignment.MiddleRight;
        setNote.ForeColor = Theme.Muted; setNote.Font = fSub; setNote.BackColor = Theme.Bg;
        p.Controls.AddRange(new Control[] { btnSetSave, btnSetDef, setNote });
        btnSetSave.Click += (s, e) => SaveSettings();
        btnSetDef.Click += (s, e) => { LoadSettings(true); setNote.ForeColor = Theme.Muted; setNote.Text = LauncherLocale.T("Valeurs par défaut. Enregistrez pour les appliquer."); };
    }

    void BuildControls(DPanel p)
    {
        Heading(p, LauncherLocale.T("Commandes"), LauncherLocale.T("Cliquez sur une touche pour la modifier. Clic droit pour réinitialiser, Échap pour annuler."));
        PlaceLabel(p, LauncherLocale.T("ACTION"), fLabel, Theme.Sky, Pad + 24, 86, 300, 18);
        PlaceLabel(p, LauncherLocale.T("CLAVIER"), fLabel, Theme.Sky, Pad + 6 + KeyRow.CapX, 86, KeyRow.CapW, 18);
        PlaceLabel(p, LauncherLocale.T("MANETTE"), fLabel, Theme.Sky, Pad + 6 + KeyRow.PadX, 86, 270, 18);
        var table = Card(p, Pad, 108, ContentW, KeyDefs.Length * 30 + 14);
        for (int i = 0; i < KeyDefs.Length; i++)
        {
            var r = new KeyRow { Title = KeyDefs[i][1], Default = KeyDefs[i][2], Binding = KeyDefs[i][2], Pad = KeyDefs[i][3] };
            r.SetBounds(6, 8 + i * 30, ContentW - (i == 0 ? 26 : 12), 30); r.Line = i < KeyDefs.Length - 1; r.AccessibleName = r.Title; keyRows[i] = r; table.Controls.Add(r);
            if (KeyDefs[i][0] == "radio") r.PadChoices = new[] { KeyDefs[i][3], "LB + R3", "LB + View" };
            r.Changed += (s, e) => CheckConflicts();
        }
        keyNote.AutoSize = false; keyNote.SetBounds(480, 550, WinW - 480 - Pad, 42); keyNote.ForeColor = Theme.Muted; keyNote.Font = fSub; keyNote.BackColor = Theme.Bg;
        keyNote.TextAlign = ContentAlignment.MiddleRight;
        keyNote.Text = LauncherLocale.T("F6 ou LB + croix bas ouvre la radio. Les touches et le profil AZERTY / QWERTY se règlent aussi en jeu.");
        btnKeySave.Kind = PBtn.K.Primary; btnKeySave.Text = LauncherLocale.T("Enregistrer"); btnKeySave.Font = fBtn; btnKeySave.Glyph = "\uE74E"; btnKeySave.SetBounds(Pad, 550, 230, 42);
        btnKeyDef.Text = LauncherLocale.T("Réinitialiser"); btnKeyDef.Font = fBtn; btnKeyDef.SetBounds(262, 550, 200, 42);
        p.Controls.AddRange(new Control[] { keyNote, btnKeySave, btnKeyDef });
        btnKeySave.Click += (s, e) => SaveControls();
        btnKeyDef.Click += (s, e) => { foreach (var r in keyRows) { r.Binding = r.Default; r.PadIdx = 0; } CheckConflicts(); foreach (var r in keyRows) r.Invalidate(); };
    }

    void BuildUpdates(DPanel p)
    {
        Heading(p, LauncherLocale.T("Mises à jour"), LauncherLocale.T("Dernières versions publiques de Leonida Dispatch sur GitHub."));
        var card = Card(p, Pad, 92, 400, 498);
        PlaceLabel(card, LauncherLocale.T("VERSION INSTALLÉE DU LANCEUR"), fLabel, Theme.Muted, 22, 20, 356, 20);
        PlaceLabel(card, "v" + Version, fBtnBig, Theme.Text, 22, 40, 356, 28);
        PlaceLabel(card, LauncherLocale.T("DERNIÈRE VERSION PUBLIQUE"), fLabel, Theme.Muted, 22, 76, 356, 20);
        PlaceLabel(card, LauncherLocale.T("En attente"), fBtnBig, Theme.Text, 22, 96, 356, 28, latestVersion);
        PlaceLabel(card, LauncherLocale.T("Vérification en attente"), new Font(LauncherLocale.Font("Segoe UI Semibold"), 15f), Theme.Text, 22, 138, 356, 58, updateTitle);
        PlaceLabel(card, LauncherLocale.T("Recherche de la dernière version publique…"), fSub, Theme.Muted, 22, 198, 356, 46, updateDetail);
        btnDownload.Text = LauncherLocale.T("Télécharger la mise à jour"); btnDownload.Glyph = "\uE896"; btnDownload.Font = fBtn; btnDownload.Kind = PBtn.K.Primary; btnDownload.Enabled = false; btnDownload.SetBounds(22, 252, 356, 46);
        btnCheck.Text = LauncherLocale.T("Vérifier maintenant"); btnCheck.Glyph = "\uE72C"; btnCheck.Font = fBtn; btnCheck.SetBounds(22, 306, 356, 42);
        btnRelease.Text = LauncherLocale.T("Voir la release"); btnRelease.Glyph = "\uE8A7"; btnRelease.Font = fBtn; btnRelease.SetBounds(22, 356, 356, 42);
        card.Controls.AddRange(new Control[] { btnCheck, btnDownload, btnRelease });
        btnCheck.Click += (s, e) => CheckForUpdates();
        btnDownload.Click += (s, e) => DownloadUpdate();
        btnRelease.Click += (s, e) => OpenLink(latestRelease != null ? LauncherRelease.Repo + "/releases/tag/" + latestRelease.tag_name : LauncherRelease.Repo + "/releases/latest");
        PlaceLabel(card, "", fSub, Theme.Muted, 22, 408, 356, 66, downloadDetail);
        downloadBar.SetBounds(22, 482, 356, 4); downloadBar.BackColor = Theme.Panel; card.Controls.Add(downloadBar);
        var notes = Card(p, 444, 92, WinW - 444 - Pad, 498);
        PlaceLabel(notes, LauncherLocale.T("Notes de version"), fBtnBig, Theme.Text, 22, 18, 640, 28);
        releaseNotes.ReadOnly = true; releaseNotes.ScrollBars = RichTextBoxScrollBars.Vertical; releaseNotes.DetectUrls = false;
        releaseNotes.BorderStyle = BorderStyle.None; releaseNotes.BackColor = Theme.Panel; releaseNotes.ForeColor = Theme.Muted;
        releaseNotes.Font = new Font(LauncherLocale.Font("Segoe UI"), 10f); releaseNotes.SetBounds(22, 54, WinW - 444 - Pad - 36, 430);
        releaseNotes.HandleCreated += (s, e) => { try { SetWindowTheme(releaseNotes.Handle, "DarkMode_Explorer", null); } catch { } };
        releaseNotes.Text = LauncherLocale.T("Les notes apparaîtront après la vérification des mises à jour.");
        notes.Controls.Add(releaseNotes);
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
                releaseNotes.SelectionColor = heading ? Theme.Sky : Theme.Text;
                releaseNotes.AppendText(content + Environment.NewLine);
            }
        }
        releaseNotes.SelectionStart = 0;
        releaseNotes.ScrollToCaret();
    }

    LauncherRelease Chosen { get { return versions.SelectedItem as LauncherRelease; } } // null: the recommended one, already here

    void ListVersions(LauncherRelease[] older)
    {
        string kept = Chosen == null ? null : Chosen.tag_name;
        versions.Items.Clear();
        versions.Items.Add(LauncherRelease.Label(ModPackage.Version) + LauncherLocale.T(" (conseillée)"));
        versions.Items.AddRange(older);
        versions.SelectedIndex = 1 + Array.FindIndex(older, r => r.tag_name == kept);
    }

    void CheckForUpdates()
    {
        if (checkingUpdate || downloading) return;
        checkingUpdate = true; btnCheck.Enabled = false; btnDownload.Enabled = false;
        downloadedPath = null; downloadBar.Value = 0; downloadDetail.Text = "";
        btnHomeUpdate.Text = LauncherLocale.T("Mises à jour"); btnDownload.Text = LauncherLocale.T("Télécharger la mise à jour");
        homeLatest.Text = LauncherLocale.T("Recherche en cours…"); latestVersion.Text = LauncherLocale.T("Recherche en cours…");
        UpdateMessage(LauncherLocale.T("Recherche des mises à jour…"), LauncherLocale.T("Connexion au dépôt Fritix8477/leonida-dispatch."), Theme.Sky);
        var worker = new Thread(() =>
        {
            try
            {
                var release = LauncherRelease.Fetch();
                int comparison = LauncherRelease.Compare(release.tag_name, ModPackage.Version);
                var older = new LauncherRelease[0];
                try { older = LauncherRelease.FetchOlder(ModPackage.Version); } catch { } // the update matters more than this list
                RunOnUi(() =>
                {
                    if (!installing) ListVersions(older);
                    latestRelease = release;
                    RenderNotes(release.body);
                    latestVersion.Text = release.tag_name;
                    homeLatest.Text = LauncherLocale.T("Publiée : ") + release.tag_name;
                    if (comparison > 0 && release.Mod() != null)
                    {
                        UpdateMessage(LauncherLocale.T("Mise à jour du mod disponible"), LauncherLocale.T("Version ") + release.tag_name + LauncherLocale.T(" disponible sur GitHub."), Theme.Amber);
                        btnDownload.Text = LauncherLocale.T("Mettre à jour le mod"); btnDownload.Enabled = true;
                    }
                    else if (comparison > 0)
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
                    navButtons[3].Badge = comparison > 0; navButtons[3].Invalidate();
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

    void DownloadMod(ReleaseAsset asset, string tag)
    {
        downloading = true; btnCheck.Enabled = false; btnDownload.Enabled = false; downloadBar.Value = 0;
        downloadDetail.ForeColor = Theme.Sky; downloadDetail.Text = LauncherLocale.T("Téléchargement en cours…");
        var worker = new Thread(() =>
        {
            Exception failure = null;
            string fresh = ModPackage.Cache + ".new";
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(ModPackage.Cache));
                LauncherRelease.Download(asset, fresh, pct => RunOnUi(() =>
                { downloadBar.Value = pct / 100f; downloadDetail.Text = LauncherLocale.T("Téléchargement : ") + pct + " %"; }));
                if (LauncherRelease.Compare(ModPackage.Check(fresh), tag) != 0) throw new IOException(LauncherLocale.T("Ce ZIP ne contient pas Leonida Dispatch."));
                if (File.Exists(ModPackage.Cache)) File.Delete(ModPackage.Cache);
                File.Move(fresh, ModPackage.Cache);
            }
            catch (Exception ex) { failure = ex; }
            RunOnUi(() =>
            {
                downloading = false; btnCheck.Enabled = true;
                if (failure != null)
                {
                    downloadDetail.ForeColor = Theme.Red; downloadDetail.Text = LauncherLocale.T("Échec du téléchargement. Réessayez.");
                    Say(failure.Message); downloadBar.Value = 0; btnDownload.Enabled = true;
                    return;
                }
                ModPackage.Reset(); UpdateState(); CheckForUpdates();
                if (btnInstall.Enabled) Install();
                downloadDetail.ForeColor = operationFailed ? Theme.Red : Theme.Green;
                downloadDetail.Text = btnInstall.Enabled ? activity.Text : LauncherLocale.T("Sélectionnez d’abord le dossier de votre build.");
            });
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
        if (downloading || installing || checkingUpdate || latestRelease == null) return;
        var asset = latestRelease.Installer();
        if (latestRelease.Mod() != null) { DownloadMod(latestRelease.Mod(), latestRelease.tag_name); return; }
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
        downloadDetail.ForeColor = Theme.Sky; downloadDetail.Text = LauncherLocale.T("Téléchargement en cours…");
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
        var guide = Card(p, Pad, 92, Half, 262);
        PlaceLabel(guide, LauncherLocale.T("Démarrer une patrouille"), fBtnBig, Theme.Text, 20, 15, Half - 40, 28);
        string[] titles = { LauncherLocale.T("1. Installer le mod"), LauncherLocale.T("2. Prendre son service"), LauncherLocale.T("3. Personnaliser la patrouille") };
        string[] details = {
            LauncherLocale.T("Dans l'accueil, choisissez le dossier de votre build (LARP, Vodka…), pas celui du jeu. VISE est installé automatiquement si nécessaire."),
            LauncherLocale.T("Lancez GTA VI, rejoignez un commissariat et choisissez la patrouille classique ou SWAT."),
            LauncherLocale.T("Réglez votre expérience de jeu dans Paramètres et vos raccourcis dans Commandes.")
        };
        for (int i = 0; i < titles.Length; i++)
        {
            PlaceLabel(guide, titles[i], fBtn, Theme.Sky, 20, 50 + 68 * i, Half - 40, 21);
            PlaceLabel(guide, details[i], fSub, Theme.Muted, 20, 72 + 68 * i, Half - 40, 40);
        }
        var diagnostics = Card(p, Col2, 92, Half, 262);
        PlaceLabel(diagnostics, LauncherLocale.T("Diagnostic du jeu"), fBtnBig, Theme.Text, 20, 15, Half - 40, 28);
        PlaceLabel(diagnostics, LauncherLocale.T("Pour un signalement, joignez vise.log et le nom de votre runner. Les mesures (préfixe measure:) apparaissent dans vise.log après activation dans Paramètres."), fSub, Theme.Muted, 20, 49, Half - 40, 80);
        btnHelpLog.Kind = PBtn.K.Primary; btnHelpLog.Text = LauncherLocale.T("Ouvrir vise.log"); btnHelpLog.Glyph = "\uE8A5"; btnHelpLog.Font = fBtn; btnHelpLog.SetBounds(20, 150, Half / 2 - 25, 44);
        btnHelpFolder.Text = LauncherLocale.T("Dossier du build"); btnHelpFolder.Glyph = "\uE838"; btnHelpFolder.Font = fBtn; btnHelpFolder.SetBounds(Half / 2 + 5, 150, Half / 2 - 25, 44);
        btnHelpData.Text = LauncherLocale.T("Données de carrière"); btnHelpData.Font = fBtn; btnHelpData.SetBounds(20, 204, Half / 2 - 25, 44);
        var measure = new PBtn { Text = LauncherLocale.T("Performances"), Glyph = "\uE9D9", Font = fBtn };
        measure.SetBounds(Half / 2 + 5, 204, Half / 2 - 25, 44);
        measure.Click += (s, e) => OpenMeasurementLog();
        diagnostics.Controls.AddRange(new Control[] { btnHelpLog, btnHelpFolder, btnHelpData, measure });
        btnHelpLog.Click += (s, e) => ShowLog();
        btnHelpFolder.Click += (s, e) => OpenPath(Target, false);
        btnHelpData.Click += (s, e) => OpenPath(Path.Combine(Target, "scripts", ".data"), true);

        var logBox = Card(p, Pad, 366, Half, 224);
        PlaceLabel(logBox, LauncherLocale.T("Activité du lanceur"), fBtnBig, Theme.Text, 20, 15, Half - 40, 28);
        log.Multiline = true; log.ReadOnly = true; log.ScrollBars = ScrollBars.Vertical; log.BorderStyle = BorderStyle.None;
        log.BackColor = Theme.Panel; log.ForeColor = Theme.Muted; log.Font = new Font(LauncherLocale.Font("Consolas"), 9f);
        log.SetBounds(20, 48, Half - 36, 162);
        log.HandleCreated += (s, e) => { try { SetWindowTheme(log.Handle, "DarkMode_Explorer", null); } catch { } };
        logBox.Controls.Add(log);

        var community = Card(p, Col2, 366, Half, 224);
        PlaceLabel(community, LauncherLocale.T("Leonida Dispatch par Fritix"), fBtnBig, Theme.Text, 20, 15, Half - 40, 28);
        PlaceLabel(community, LauncherLocale.T("Projet communautaire développé et maintenu par Fritix. Vos données de carrière sont conservées lors des mises à jour."), fSub, Theme.Muted, 20, 46, Half - 40, 60);
        var repo = new PBtn { Text = LauncherLocale.T("Guide sur GitHub"), Glyph = "\uE8A7", Font = fBtn };
        repo.SetBounds(20, 112, Half / 2 - 25, 44); repo.Click += (s, e) => OpenLink(LauncherRelease.Repo);
        var issues = new PBtn { Text = LauncherLocale.T("Signaler un problème"), Font = fBtn };
        issues.SetBounds(Half / 2 + 5, 112, Half / 2 - 25, 44); issues.Click += (s, e) => OpenLink(LauncherRelease.Repo + "/issues");
        var credits = new PBtn { Text = LauncherLocale.T("Crédits"), Font = fBtn };
        credits.SetBounds(20, 164, Half / 2 - 25, 44); credits.Click += (s, e) => OpenLink("https://fritix8477.github.io/leonida-dispatch/credits/");
        community.Controls.AddRange(new Control[] { repo, issues, credits });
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
            if (Target.Length == 0) { Say(LauncherLocale.T("Sélectionnez d’abord le dossier de votre build.")); return; }
            string d = Path.GetFullPath(dir);
            if (create && !Directory.Exists(d) && IsVise(Target)) Directory.CreateDirectory(d);
            if (!Directory.Exists(d)) { Say(LauncherLocale.T("Ce dossier n’existe pas encore : ") + d); return; }
            Process.Start(new ProcessStartInfo("explorer.exe", "\"" + d + "\"") { UseShellExecute = true });
        }
        catch (Exception ex) { Say(LauncherLocale.T("Impossible d’ouvrir le dossier : ") + ex.Message); }
    }

    // ---- navigation + window frame ----------------------------------------------------------------
    void ShowPage(int i)
    {
        if (i == page) return;
        page = i;
        for (int k = 0; k < pages.Length; k++) pages[k].Visible = k == i;
        foreach (var b in navButtons) if (b != null) { b.Selected = b == navButtons[i]; b.Invalidate(); }
        if ((i == 1 || i == 2) && loadedFor != Target) LoadSettings(false);
    }

    void DragWindow(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Left) { ReleaseCapture(); SendMessage(Handle, 0xA1, 2, 0); }
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        DragWindow(e);
        base.OnMouseDown(e);
    }

    protected override void OnPaint(PaintEventArgs pe)
    {
        base.OnPaint(pe);
        var g = pe.Graphics;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.DrawImage(mark, 18, 9, 42, 42);
        using (var f = Theme.Display(13f)) using (var b = new SolidBrush(Theme.Text)) g.DrawString("LEONIDA DISPATCH", f, b, 66, 8);
        using (var b = new SolidBrush(Theme.Muted)) g.DrawString("v" + Version + "  ·  VISE " + BundledVise, fLabel, b, 69, 33);
        Theme.LightBar(g, WinW, TopH, 0);
        using (var pen = new Pen(Theme.Border)) { g.DrawLine(pen, 1006, FootY + 20, 1000, FootY + 58); g.DrawRectangle(pen, 0, 0, Width - 1, Height - 1); }
    }

    void PaintHero(object sender, PaintEventArgs pe)
    {
        var host = (Control)sender;
        var g = pe.Graphics;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        if (logo != null)
        {
            float scale = (float)host.Width / logo.Width, source = host.Height / scale;
            g.DrawImage(logo, host.ClientRectangle, new RectangleF(0, Math.Max(0, (logo.Height - source) * 0.74f), logo.Width, source), GraphicsUnit.Pixel);
        }
        Theme.LightBar(g, host.Width, host.Height, 22);
    }

    public int RunSilent(string target, bool uninstall, string package)
    {
        silent = true;
        folders.Text = target;
        if (!IsVise(Target) && !IsRunner(Target)) { operationFailed = true; Say(GameFolder.Problem(Target)); }
        else if (uninstall) Remove(); else if (package != null) InstallZip(package); else Install();
        try { File.WriteAllText(Path.Combine(Path.GetTempPath(), "leonida-installer.log"), log.Text); } catch { }
        return operationFailed ? 1 : 0;
    }

    void Say(string t) { log.AppendText(t + "\r\n"); activity.Text = t.Trim(); }

    // read many times per change: the answer is kept for a second
    string resolvedFrom, resolved; int resolvedAt;
    string Target
    {
        get
        {
            if (resolvedFrom != folders.Text || Environment.TickCount - resolvedAt > 1000 || Environment.TickCount < resolvedAt)
            { resolvedFrom = folders.Text; resolved = GameFolder.Resolve(resolvedFrom); resolvedAt = Environment.TickCount; }
            return resolved;
        }
    }

    // Every install fetches the newest VISE release from GitHub. The bundle inside this exe (resource vise_bundle.zip) is
    // only the fallback without a connection; older than MinVise does not work with our plugin.
    const string BundledVise = "1.2.1", MinVise = "0.8.0";
    const string ViseReleases = "https://github.com/letilav0/VISE/releases/";

    static string Sha(string file)
    {
        using (var sha = SHA256.Create())
        using (var input = File.OpenRead(file)) return BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "");
    }

    // Three tries: a refused connection, or a file the antivirus is still reading, used to end the whole installation.
    void Download(string url, string file, Action<float> progress) { Retry(() => DownloadOnce(url, file, progress)); }

    static void Retry(Action action)
    {
        for (int left = 2; ; left--)
        {
            try { action(); return; }
            catch (Exception ex)
            {
                // an answer (404) or 15 s of silence will not change: the copy inside the launcher is quicker
                var web = ex as WebException;
                if (left == 0 || !(web != null || ex is IOException || ex is UnauthorizedAccessException) || (web != null && (web.Response != null || web.Status == WebExceptionStatus.Timeout))) throw;
                for (int i = 0; i < 15; i++) { Thread.Sleep(100); Application.DoEvents(); }
            }
        }
    }

    // The public page redirects to the newest tag. GitHub's API gives the same but refuses after 60 calls an hour from one address.
    static string NewestViseTag()
    {
        string where = null;
        Retry(() =>
        {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            var req = (HttpWebRequest)WebRequest.Create(ViseReleases + "latest");
            req.UserAgent = "LeonidaDispatch-Fritix"; req.Timeout = 15000; req.AllowAutoRedirect = false;
            using (var response = req.GetResponse()) where = response.Headers["Location"];
        });
        var tag = Regex.Match(where ?? "", "/releases/tag/v([0-9]+\\.[0-9]+\\.[0-9]+)$");
        if (!tag.Success) throw new Exception(LauncherLocale.T("La release ne contient pas de bundle Windows avec somme de contrôle."));
        return tag.Groups[1].Value;
    }

    void DownloadOnce(string url, string file, Action<float> progress)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var req = (HttpWebRequest)WebRequest.Create(url);
        req.UserAgent = "LeonidaDispatch-Fritix";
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
            if (response.ContentLength > 0 && total != response.ContentLength) throw new IOException(LauncherLocale.T("Téléchargement incomplet."));
        }
    }

    // Downloads the Runner Bundle of the newest VISE release into tmp and checks it against the release's SHA256SUMS.txt.
    // Returns null when "installed" is already that new; throws when the release cannot be fetched or does not match.
    string FetchNewestVise(string tmp, string installed, out string version)
    {
        string sums = Path.Combine(tmp, "SHA256SUMS.release"), zip = Path.Combine(tmp, "bundle.zip");
        version = NewestViseTag();
        string name = "VISE-Runner-Bundle-" + version + "-windows-x64.zip", from = ViseReleases + "download/v" + version + "/";
        if (CompareVersion(version, MinVise) < 0) throw new Exception(LauncherLocale.T("Version de VISE incompatible."));
        if (installed != null && CompareVersion(installed, version) >= 0) return null;
        Say(LauncherLocale.T("Téléchargement de VISE ") + version + " ...");
        Download(from + "SHA256SUMS.txt", sums, null);
        Download(from + name, zip, p => bar.Value = 0.05f + p * 0.4f);
        var want = Regex.Match(File.ReadAllText(sums), "([0-9a-fA-F]{64})\\s+\\*?" + Regex.Escape(name));
        if (!want.Success || !Sha(zip).Equals(want.Groups[1].Value, StringComparison.OrdinalIgnoreCase))
            throw new Exception(LauncherLocale.T("Empreinte du téléchargement incorrecte."));
        return zip;
    }

    // a folder that holds a game runner (VISE goes here when it is missing)
    static bool IsRunner(string d) { return GameFolder.Runtime(d) != null; }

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
    // A new release that does not install must not block the mod: the bundle inside this exe comes next, then the VISE already there.
    // VISE has the last word on the folder: when it chose another one, target follows it.
    // Its installer is a PowerShell script, which some computers block: its files are then copied without it.
    bool EnsureVise(ref string target)
    {
        WakeVise(target);
        bool has = GameFolder.ViseReady(target);
        string[] missing = has && IsRunner(target) ? GameFolder.MissingLib(target) : new string[0];
        if (missing.Length > 0) { has = false; Say(LauncherLocale.T("Fichiers de VISE manquants, réinstallation : ") + string.Join(", ", missing)); }
        string ver = has ? ViseVersion(target) : null; // no version file: put there by hand or by another tool, and still working
        bool usable = has && (ver == null || CompareVersion(ver, MinVise) >= 0);
        if (!IsRunner(target))
        {
            if (usable) { Say("VISE " + ver + LauncherLocale.T(" détecté.")); return true; }
            Say(GameFolder.ViseProblem(target) ?? GameFolder.Problem(target));
            return false;
        }
        string tmp = Path.Combine(Path.GetTempPath(), "lp-vise-" + Guid.NewGuid().ToString("N").Substring(0, 8));
        try
        {
            Directory.CreateDirectory(tmp);
            try
            {
                string newest, downloaded = FetchNewestVise(tmp, ver, out newest);
                if (downloaded == null) { Say("VISE " + ver + LauncherLocale.T(" détecté (à jour).")); return true; }
                if (InstallVise(File.OpenRead(downloaded), Path.Combine(tmp, "a"), newest, ref target)) return true;
            }
            catch (Exception ex) { Say(LauncherLocale.T("Impossible de récupérer la dernière version de VISE : ") + ex.Message); }
            if (!usable || (ver != null && CompareVersion(ver, BundledVise) < 0))
                try { if (InstallVise(Assembly.GetExecutingAssembly().GetManifestResourceStream("vise_bundle.zip"), Path.Combine(tmp, "b"), BundledVise, ref target)) return true; }
                catch (Exception ex) { Say(LauncherLocale.T("Échec de l’installation de VISE : ") + ex.Message); }
            if (usable && GameFolder.ViseReady(target)) { Say(LauncherLocale.T("Conservation de VISE ") + ver + "."); return true; }
            if (viseRefused || !Directory.Exists(Path.Combine(tmp, "b"))) return false;
            Say(LauncherLocale.T("L'installateur de VISE est bloqué sur ce PC : copie directe de ses fichiers…"));
            CopyVise(Path.Combine(tmp, "b"), target);
            WakeVise(target);
            string still = GameFolder.ViseProblem(target);
            Say(still ?? "VISE " + BundledVise + LauncherLocale.T(" installé."));
            return still == null;
        }
        catch (Exception ex) { Say(LauncherLocale.T("Échec de l’installation de VISE : ") + ex.Message); return false; }
        finally { try { Directory.Delete(tmp, true); } catch { } }
    }

    void WakeVise(string target)
    {
        var on = GameFolder.Wake(target);
        if (on.Count > 0) Say(LauncherLocale.T("Rallumé pour le mod : ") + string.Join(", ", on));
    }

    // What VISE's installer puts in place: the player's settings stay, a different file is kept as .pre-vise.bak.
    static void CopyVise(string bundle, string target)
    {
        var keep = new[] { "vise.ini", @"plugins\vise-menu-settings.json", @"plugins\vise-mnk.ini" };
        var files = new[] { "profiles", "plugins", "scripts" }.SelectMany(d => Directory.GetFiles(Path.Combine(bundle, d), "*", SearchOption.AllDirectories))
            .Select(f => f.Substring(bundle.Length + 1)) // the loader last: VISE is complete or does not start
            .Concat(new[] { "vise.ini", "ViceHook.dll", "vise_core.dll", "vise-bundle.json", "xinput1_4.dll" });
        foreach (string rel in files)
        {
            string from = Path.Combine(bundle, rel), to = Path.Combine(target, rel);
            // a plugin the player turned on or off stays that way, like with VISE's installer
            string moved = rel.StartsWith(@"plugins\.disabled\") ? Path.Combine(target, "plugins", Path.GetFileName(rel)) : GameFolder.Parked(to).FirstOrDefault();
            if (moved != null && !File.Exists(to) && File.Exists(moved)) to = moved;
            if (File.Exists(to))
            {
                if (keep.Contains(rel, StringComparer.OrdinalIgnoreCase) || Sha(from) == Sha(to)) continue;
                if (!File.Exists(to + ".pre-vise.bak")) File.Copy(to, to + ".pre-vise.bak");
                // another mod's loader: VISE calls it under this name
                string next = Path.Combine(target, "xinput1_4_orig.dll");
                if (rel == "xinput1_4.dll" && !GameFolder.IsViseLoader(to) && !File.Exists(next)) File.Copy(to, next);
            }
            Directory.CreateDirectory(Path.GetDirectoryName(to));
            Retry(() => File.Copy(from, to, true));
        }
        string hook = Path.Combine(target, "ViceHook.ini"); // leaves Insert to VISE's menu
        if (!File.Exists(hook)) File.WriteAllText(hook, "[keys]\r\nreload_key=145\r\n");
    }

    bool viseRefused; // its installer ran and said no, with a reason
    bool InstallVise(Stream bundle, string tmp, string version, ref string target)
    {
        viseRefused = false;
        Say(LauncherLocale.T("Installation de VISE ") + version + " ...");
        string root = Path.GetFullPath(tmp) + Path.DirectorySeparatorChar;
        using (bundle)
        using (var zip = new ZipArchive(bundle, ZipArchiveMode.Read))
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
        string cmd = Path.Combine(tmp, "Install-VISE.cmd");
        if (!File.Exists(cmd)) { Say(LauncherLocale.T("L’archive VISE est incomplète (Install-VISE.cmd absent).")); return false; }
        var oem = Encoding.GetEncoding(System.Globalization.CultureInfo.CurrentCulture.TextInfo.OEMCodePage); // a console writes accents in it
        var psi = new ProcessStartInfo("cmd.exe", "/c \"\"" + cmd + "\" /install \"" + target + "\"\"")
            { UseShellExecute = false, CreateNoWindow = true, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true, WorkingDirectory = tmp,
              StandardOutputEncoding = oem, StandardErrorEncoding = oem };
        // Since 1.2.1 VISE's installer is a .ps1 file, and Windows refuses those by default. For this process only.
        psi.EnvironmentVariables["PSExecutionPolicyPreference"] = "RemoteSigned";
        var output = new StringBuilder();
        using (var pr = Process.Start(psi))
        {
            pr.StandardInput.Close(); // its "pause" would wait forever
            pr.OutputDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
            pr.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (output) output.AppendLine(e.Data); };
            pr.BeginOutputReadLine(); pr.BeginErrorReadLine();
            bool done = false;
            for (int i = 0; i < 3000 && !done; i++) { done = pr.WaitForExit(100); Application.DoEvents(); }
            if (!done)
            {
                // the whole tree: cmd alone would leave VISE's installer writing behind our back
                try { using (var kill = Process.Start(new ProcessStartInfo("taskkill.exe", "/f /t /pid " + pr.Id) { UseShellExecute = false, CreateNoWindow = true })) kill.WaitForExit(5000); } catch { }
                Say(LauncherLocale.T("L’installation de VISE a dépassé le délai prévu.")); return false;
            }
            pr.WaitForExit();
            string[] lines; lock (output) lines = output.ToString().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            foreach (var l in lines.Skip(Math.Max(0, lines.Length - 6))) Say("  " + l.Trim());
            viseRefused = lines.Any(l => l.Contains("[ERROR]")) && File.Exists(Path.Combine(tmp, "Install-VISE.ps1")); // gone: the antivirus
            var chosen = Regex.Match(string.Join("\n", lines), @"(?:Runner|Native runtime) verified\b.*? in (\S.*)");
            if (pr.ExitCode == 0 && !File.Exists(Path.Combine(target, "vise_core.dll")) && chosen.Success
                && File.Exists(Path.Combine(chosen.Groups[1].Value.Trim(), "vise_core.dll"))) target = chosen.Groups[1].Value.Trim();
            if (pr.ExitCode != 0 || !File.Exists(Path.Combine(target, "vise_core.dll")))
            {
                Say(LauncherLocale.T("Installation de VISE impossible (code ") + pr.ExitCode + LauncherLocale.T("). Installez-le avec Install-VISE.cmd du VISE Runner Bundle."));
                return false;
            }
        }
        WakeVise(target);
        string still = GameFolder.ViseProblem(target); // the antivirus may take the file back at once
        if (still != null) { Say(still); return false; }
        Say("VISE " + version + LauncherLocale.T(" installé."));
        return true;
    }

    static bool IsVise(string d) { try { return GameFolder.HasVise(d); } catch { return false; } }

    void SetChip(string text, Color tone) { chip.Text = text; chip.Tone = tone; chip.Invalidate(); }

    void UpdateState()
    {
        if (searching) return;
        bool vise = IsVise(Target), runner = IsRunner(Target), ok = vise || runner;
        bool installed = vise && (File.Exists(Path.Combine(Target, "scripts", "leonida_dispatch.luau")) || File.Exists(Path.Combine(Target, "scripts", OldName + ".luau")));
        btnInstall.Enabled = ok && !installing;
        btnRemove.Enabled = installed && !installing;
        btnZip.Enabled = versions.Enabled = btnInstall.Enabled;
        btnBrowse.Enabled = btnSearch.Enabled = folders.Enabled = !installing;
        btnHelpLog.Enabled = vise;
        btnHelpFolder.Enabled = ok;
        btnHelpData.Enabled = vise;
        rowSeriesS.Enabled = ok && GameFolder.LaunchScript(Target) != null; rowSeriesS.Invalidate();
        btnStart.Enabled = !installing && ok && (GameFolder.Starter(Target) != null || GameFolder.LaunchScript(Target) != null);
        string version = installed ? InstalledVersion(Target) : null;
        bool latest = version == ModPackage.Version, current = Chosen == null ? latest : version == Chosen.tag_name.TrimStart('v');
        bool good = latest || current; // an older version the player chose is not one to update
        gameInfo.ForeColor = Target.Length == 0 ? Theme.Amber : !ok ? Theme.Red : Theme.Muted;
        if (Target.Length == 0) { SetChip(LauncherLocale.T("Dossier à sélectionner"), Theme.Muted); gameInfo.Text = GameFolder.Problem(Target); }
        else if (!ok) { SetChip(LauncherLocale.T("Dossier non reconnu"), Theme.Red); gameInfo.Text = GameFolder.Problem(Target); }
        else if (GameFolder.ViseProblem(Target) != null) { SetChip(LauncherLocale.T("VISE à installer"), Theme.Amber); gameInfo.Text = GameFolder.ViseProblem(Target); }
        else if (!File.Exists(Path.Combine(Target, "vise_core.dll"))) { SetChip(LauncherLocale.T("VISE à installer"), Theme.Sky); gameInfo.Text = LauncherLocale.T("VISE et le mod seront installés automatiquement."); }
        else if (installed) { SetChip(good ? LauncherLocale.T("Mod prêt à jouer") : LauncherLocale.T("Mod à mettre à jour"), good ? Theme.Green : Theme.Amber); gameInfo.Text = "VISE " + (ViseVersion(Target) ?? LauncherLocale.T("détecté")) + LauncherLocale.T("  ·  Mod ") + (version ?? LauncherLocale.T("version non identifiée")); }
        else { SetChip(LauncherLocale.T("Prêt à installer"), Theme.Sky); gameInfo.Text = "VISE " + (ViseVersion(Target) ?? LauncherLocale.T("détecté")) + LauncherLocale.T("  ·  Mod absent"); }
        if (installed && GameFolder.NeedsSuspect(Target)) gameInfo.Text = LauncherLocale.T("Lancez le jeu depuis le launcher de Suspect.");
        btnInstall.Text = installed && current ? LauncherLocale.T("Réinstaller le mod") : Chosen != null ? LauncherLocale.T("Installer cette version")
            : installed ? LauncherLocale.T("Mettre à jour le mod") : LauncherLocale.T("Installer le mod");
        bool ready = installed && current && GameFolder.ViseReady(Target);
        btnInstall.Kind = ready ? PBtn.K.Secondary : PBtn.K.Primary;
        btnStart.Kind = ready ? PBtn.K.Primary : PBtn.K.Secondary;
        btnInstall.Invalidate(); btnStart.Invalidate();
    }

    const string OldName = "leonida_patrol"; // name of the script, its folder and its saved data up to FR.3.36
    static string VersionMarker(string target) { return Path.Combine(target, "scripts", "leonida_dispatch", "fritix-version.txt"); }
    static string InstalledVersion(string target)
    {
        try
        {
            string marker = VersionMarker(target);
            if (!File.Exists(marker)) marker = Path.Combine(target, "scripts", OldName, "fritix-version.txt");
            return File.Exists(marker) ? File.ReadAllText(marker).Trim() : null;
        }
        catch { return null; }
    }

    // ---- search ----------------------------------------------------------------
    bool searching;
    void StartSearch()
    {
        if (searching) return;
        searching = true;
        btnSearch.Enabled = btnInstall.Enabled = btnZip.Enabled = btnRemove.Enabled = false;
        SetChip(LauncherLocale.T("Recherche en cours…"), Theme.Sky);
        Say(LauncherLocale.T("Recherche de votre build en cours…"));
        var t = new Thread(() =>
        {
            var found = GameFolder.Americas(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AmericasLauncher", "config.json"));
            foreach (var drv in DriveInfo.GetDrives())
            {
                try
                {
                    if (drv.DriveType != DriveType.Fixed || !drv.IsReady) continue;
                    Walk(drv.RootDirectory.FullName, 0, found);
                }
                catch { }
            }
            // Suspect keeps its engines in the player's hidden data, deeper than the walk above goes
            foreach (string home in new[] { "Suspect", "VIctorySuspect" })
                Walk(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), home), 1, found);
            found = found.Distinct(StringComparer.OrdinalIgnoreCase).ToList();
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
                    Say(found.Count == 0 ? LauncherLocale.T("Aucun build trouvé. Utilisez Parcourir.") : found.Count + LauncherLocale.T(" dossier(s) détecté(s)."));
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
        if (File.Exists(Path.Combine(dir, "vise_core.dll")) || GameFolder.IsLarp(dir) || GameFolder.Runtime(dir, true) != null) { found.Add(GameFolder.Resolve(dir).TrimEnd('\\')); return; }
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
            dlg.Description = LauncherLocale.T("Choisissez le dossier de votre build (LARP, Vodka…), pas celui du jeu GTA VI. Il contient larp-launcher.exe, larp.exe, vodka.exe…");
            if (dlg.ShowDialog(this) == DialogResult.OK)
            {
                folders.Text = GameFolder.Resolve(dlg.SelectedPath);
                if (IsRunner(Target) || IsVise(Target)) CfgSet("game_folder", Target);
                else MessageBox.Show(this, dlg.SelectedPath + "\n\n" + GameFolder.Problem(Target), LauncherLocale.T("Dossier non reconnu"), MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }
    }

    // ---- install / remove ---------------------------------------------------------
    // Thousands of small files take seconds: the window keeps answering meanwhile.
    static void Unfrozen(Action action)
    {
        Exception failure = null;
        var work = new Thread(() => { try { action(); } catch (Exception ex) { failure = ex; } });
        work.Start();
        while (!work.Join(30)) Application.DoEvents();
        if (failure != null) throw failure;
    }

    static void DeleteModFiles(string scripts, bool formerOnly = false)
    {
        foreach (string name in formerOnly ? new[] { OldName } : new[] { "leonida_dispatch", OldName }) // both would run side by side
        {
            string f = Path.Combine(scripts, name + ".luau"), d = Path.Combine(scripts, name);
            if (File.Exists(f)) File.Delete(f);
            if (Directory.Exists(d)) Directory.Delete(d, true);
        }
        foreach (string name in new[] { "leonida_dispatch", OldName }) // turned off by a mod manager: a second copy next to the new one
            foreach (string off in GameFolder.Parked(Path.Combine(scripts, name + ".luau")).ToArray()) File.Delete(off);
        string lib = Path.Combine(scripts, "lib");
        if (Directory.Exists(lib))
            foreach (var l in Directory.GetFiles(lib, OldName + "_*.luau")) File.Delete(l); // up to FR.3.36, one flat folder
        string modules = Path.Combine(lib, "leonida_dispatch");
        if (!formerOnly && Directory.Exists(modules)) Directory.Delete(modules, true);
    }

    // The new files, already complete in "fresh", take the place of the old ones by renaming. Can be run again after a failure.
    static void SwapModFiles(string fresh, string scripts)
    {
        foreach (string name in new[] { "leonida_dispatch", @"lib\leonida_dispatch", "leonida_dispatch.luau" }) // the version file leaves first
        {
            string from = Path.Combine(fresh, name), to = Path.Combine(scripts, name);
            if (!Directory.Exists(from) && !File.Exists(from)) continue;
            if (Directory.Exists(to) || File.Exists(to)) Directory.Move(to, Path.Combine(fresh, Guid.NewGuid().ToString("N")));
            Directory.CreateDirectory(Path.GetDirectoryName(to));
            Directory.Move(from, to); // moves a file too
        }
    }

    // Career and settings: VISE names the file after the script. An existing new file always wins.
    // The untouched original stays beside it, so a problem can never cost the career.
    static void MoveStore(string target)
    {
        string dir = Path.Combine(target, "scripts", ".data"), now = Path.Combine(dir, "leonida_dispatch.json"), old = Path.Combine(dir, OldName + ".json");
        if (File.Exists(now) || !File.Exists(old)) return;
        string keep = now + ".avant-renommage";
        File.Copy(old, keep, true);
        File.Copy(old, now);
        if (!File.ReadAllBytes(now).SequenceEqual(File.ReadAllBytes(old))) { File.Delete(now); throw new IOException(old); }
        File.Delete(old);
        if (File.Exists(old + ".bak") && !File.Exists(now + ".bak")) File.Move(old + ".bak", now + ".bak");
    }

    internal static readonly string[] Plugins = { "leonida_native", "leonida_rs", "leonida_fr_swat", "leonida_ui" };

    // Install or remove each plugin independently.
    static bool SetPlugins(string target, bool install)
    {
        bool changed = false;
        foreach (string name in Plugins) changed |= SetPlugin(target, install, name);
        return changed;
    }

    // The game keeps a loaded plugin locked: it can be renamed but not overwritten, so the old one moves to
    // plugins\.disabled and the new one loads at the next game start. Returns true when the file changed.
    static bool SetPlugin(string target, bool install, string name)
    {
        string dir = Path.Combine(target, "plugins"), file = Path.Combine(dir, name + ".asi");
        byte[] fresh = install ? ModPackage.Plugin(name) : null;
        foreach (string off in GameFolder.Parked(file).ToArray()) File.Delete(off);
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

    void InstallVersion(LauncherRelease release)
    {
        if (installing || downloading) return;
        operationFailed = false;
        if (GameRunning(Target)) { operationFailed = true; Say(LauncherLocale.T("Fermez le jeu avant d'installer ou de mettre à jour le mod.")); return; }
        string zip = Path.Combine(Path.GetTempPath(), "ld-version-" + Guid.NewGuid().ToString("N") + ".zip");
        try
        {
            installing = true; UpdateState();
            Say(LauncherLocale.T("Téléchargement en cours…"));
            try { Unfrozen(() => LauncherRelease.Download(release.Files(), zip, pct => RunOnUi(() => bar.Value = pct / 100f))); }
            finally { installing = false; }
            InstallZip(zip);
        }
        catch (Exception ex) { operationFailed = true; bar.Value = 0; Say(LauncherLocale.T("Échec du téléchargement. Réessayez.") + " " + ex.Message); }
        finally { try { File.Delete(zip); } catch { } UpdateState(); }
    }

    void InstallZip(string zip)
    {
        if (installing) return;
        try { ModPackage.Pick(zip); }
        catch (Exception ex) { ModPackage.Reset(); operationFailed = true; Say(LauncherLocale.T("Échec de l'installation : ") + ex.Message); return; }
        try { Install(); }
        finally { ModPackage.Reset(); UpdateState(); }
    }

    void BrowseZip()
    {
        using (var dialog = new OpenFileDialog { Title = LauncherLocale.T("Choisir le ZIP du mod"), Filter = "LeonidaDispatch-Mod (*.zip)|*.zip" })
            if (dialog.ShowDialog(this) == DialogResult.OK) InstallZip(dialog.FileName);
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
            string target = Path.GetFullPath(Target);
            if (!EnsureVise(ref target)) { bar.Value = 0; operationFailed = true; Say(LauncherLocale.T("Échec de l'installation : VISE est indisponible.")); return; }
            if (!target.Equals(folders.Text, StringComparison.OrdinalIgnoreCase)) folders.Text = target;
            string scripts = Path.Combine(target, "scripts");
            SetChip(LauncherLocale.T("Installation en cours…"), Theme.Sky);
            bar.Value = 0.1f;
            Directory.CreateDirectory(scripts);
            if (!File.Exists(Path.Combine(scripts, "lib", "ui_kit.luau")))
                Say(LauncherLocale.T("Attention : scripts\\lib\\ui_kit.luau est absent. Vérifiez VISE."));
            // LARP 0.9 moved the game from bin to the root: the career follows
            string data = Path.Combine(scripts, ".data"), before = Path.Combine(target, "bin", "scripts", ".data");
            string career = new[] { "leonida_dispatch.json", OldName + ".json" }.FirstOrDefault(n => File.Exists(Path.Combine(before, n)));
            if (career != null)
            {
                if (File.Exists(Path.Combine(data, "leonida_dispatch.json")) || File.Exists(Path.Combine(data, OldName + ".json")))
                    Say(LauncherLocale.T("Une ancienne carrière reste dans ") + Path.Combine(before, career));
                else { Directory.CreateDirectory(data); File.Copy(Path.Combine(before, career), Path.Combine(data, career)); }
            }
            MoveStore(target);
            // Going back to an older version: it may not know everything in the career file, so the current one is kept beside it.
            string had = InstalledVersion(target), saved = Path.Combine(data, "leonida_dispatch.json");
            if (had != null && LauncherRelease.Older(ModPackage.Version, had) && File.Exists(saved))
            {
                File.Copy(saved, saved + "." + had, true);
                Say(LauncherLocale.T("Copie de votre carrière : ") + saved + "." + had);
            }
            // Beside the installed mod first: a launcher closed during the copy leaves the previous version whole.
            string fresh = Path.Combine(scripts, ".leonida-dispatch");
            if (Directory.Exists(fresh)) Unfrozen(() => Directory.Delete(fresh, true));
            int count = ModPackage.Extract(fresh, part => { bar.Value = 0.05f + 0.85f * part; Application.DoEvents(); }); // a frozen window looks like a crash
            Retry(() => SwapModFiles(fresh, scripts));
            Unfrozen(() => DeleteModFiles(scripts, true));
            Say(count + LauncherLocale.T(" fichiers installés dans ") + scripts);
            if (SetPlugins(target, true))
                Say(LauncherLocale.T("Plugins installés. Redémarrez GTA VI si nécessaire."));
            SetIni(Path.Combine(target, "vise.ini"));
            File.WriteAllText(VersionMarker(target), ModPackage.Version, new UTF8Encoding(false));
            try { Unfrozen(() => Directory.Delete(fresh, true)); } catch { } // the previous files; the next installation tries again
            if (!silent)
            {
                CfgSet("game_folder", target);
                ApplySetup(true);
                // Existing saves keep their selected game language during updates.
                if (LauncherLocale.Current != "fr")
                {
                    string dataPath = Path.Combine(target, "scripts", ".data", "leonida_dispatch.json");
                    var store = StoreFile.Load(dataPath);
                    if (store != null && store.Get("language") == null)
                    {
                        store.Set("language", new JavaScriptSerializer().Serialize(LauncherLocale.Current));
                        store.Save(dataPath);
                    }
                }
            }
            // The light bar key follows the keyboard; keys the player chose are not touched.
            string keysPath = Path.Combine(target, "scripts", ".data", "leonida_dispatch.json");
            var keys = StoreFile.Load(keysPath);
            if (keys != null && keys.Get("keyboard_layout") == null)
            {
                keys.Set("keyboard_layout", KeyboardLayout.Azerty ? "\"azerty\"" : "\"qwerty\"");
                keys.Save(keysPath);
            }
            bar.Value = 1f;
            Say(LauncherLocale.T("Leonida Dispatch est prêt. Vous pouvez lancer le jeu."));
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
            Unfrozen(() => DeleteModFiles(scripts));
            SetPlugins(Path.GetFullPath(Target), false);
            bar.Value = 0;
            Say(LauncherLocale.T("Leonida Dispatch désinstallé. Vos données de carrière sont conservées."));
        }
        catch (Exception ex) { operationFailed = true; Say(LauncherLocale.T("Échec de la désinstallation : ") + ex.Message); }
        finally { installing = false; UpdateState(); }
    }

    // sets enable_overlay and enable_luau_watch (off: VISE loads no script at all) = true and raises the size and memory limits of a script in [vise]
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
        set("enable_luau_watch", "true", false);
        set("max_source_bytes", "262144", true);
        set("max_memory_bytes", "33554432", true); // VISE stops a script at 16 MB by default: long patrols came close, and the screens then failed first
        // F4 opens ViceMenu and VISE's menu together, and since 1.1.0 VISE's holds the player still while it is open
        if (GameFolder.HasViceMenu(Path.GetDirectoryName(ini)) && !lines.Any(l => l.TrimStart().StartsWith("lock_game_input", StringComparison.OrdinalIgnoreCase)))
            set("lock_game_input", "false", false);
        set("tick_hz", "144", true); // VISE default 60: on VODKA a third of the frames then had no tick and the UI flickered
        if (changed.Count > 0)
        {
            File.WriteAllLines(ini, lines.ToArray(), new UTF8Encoding(false));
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
    // before the update of an older version, its settings are still in the old file
    string StorePath
    {
        get
        {
            string dir = Path.Combine(Path.GetFullPath(Target), "scripts", ".data"), now = Path.Combine(dir, "leonida_dispatch.json"), old = Path.Combine(dir, OldName + ".json");
            return !File.Exists(now) && File.Exists(old) ? old : now;
        }
    }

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
        File.WriteAllLines(ini, lines.ToArray(), new UTF8Encoding(false));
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
        if (!defaults) LoadKeys(st, ok); // "Réinitialiser" des paramètres ne touche pas aux raccourcis
        btnSetSave.Enabled = ok;
        loadedFor = Target;
        CheckConflicts();
        if (!ok) { SetNote(setNote, LauncherLocale.T("Sélectionnez le dossier de votre build dans l’accueil."), Theme.Muted); SetNote(keyNote, LauncherLocale.T("Sélectionnez le dossier de votre build dans l’accueil."), Theme.Muted); }
        else SetNote(setNote, "", Theme.Muted);
    }

    void LoadKeys(StoreFile st, bool ok)
    {
        string kb = st != null ? st.Get("keybinds") : null;
        string rp = st != null ? st.Get("radio_pad") : null;
        keyRows[0].PadIdx = rp == null ? 0 : Math.Max(0, Array.IndexOf(RadioPads, rp.Trim('"')));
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
        else SetNote(keyNote, LauncherLocale.T("Cliquez sur la manette de la radio pour changer ses boutons."), Theme.Muted);
    }

    void SaveSettings()
    {
        try
        {
            if (!IsVise(Target)) { SetNote(setNote, LauncherLocale.T("Sélectionnez d’abord le dossier de votre build."), Theme.Red); return; }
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
            if (!IsVise(Target)) { SetNote(keyNote, LauncherLocale.T("Sélectionnez d’abord le dossier de votre build."), Theme.Red); return; }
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
            st.Set("radio_pad", "\"" + RadioPads[keyRows[0].PadIdx] + "\"");
            st.Set("layout_checked", "true"); // these keys were chosen here: the mod leaves them alone
            st.Save(StorePath);
            SetNote(keyNote, LauncherLocale.T("Commandes enregistrées. Actives au prochain lancement."), Theme.Green);
            Say(LauncherLocale.T("Commandes enregistrées."));
        }
        catch (Exception ex) { SetNote(keyNote, LauncherLocale.T("Impossible d’enregistrer : ") + ex.Message, Theme.Red); }
    }

    static string CfgGet(string key, string def) { return LauncherConfig.Get(key, def); }
    static void CfgSet(string key, string val) { LauncherConfig.Set(key, val); }
    // LarpCity starts as a Series X unless launch.ps1 gets -SeriesS (what series-s.cmd does)
    static bool StartAsSeriesS { get { return CfgGet("series_s", "0") == "1"; } }

    void StartGame()
    {
        try
        {
            if (GameRunning(Target)) { Say(LauncherLocale.T("Votre jeu est déjà lancé.")); return; }
            ApplySetup(false); // a choice made while the game was open
            string launch = GameFolder.LaunchScript(Path.GetFullPath(Target));
            if (launch == null)
            {
                string runner = GameFolder.Starter(Target);
                if (runner == null) { Say(LauncherLocale.T("Aucun exécutable de runner détecté dans ce dossier.")); return; }
                Process.Start(new ProcessStartInfo(runner) { WorkingDirectory = Path.GetDirectoryName(runner), UseShellExecute = true });
                Say(LauncherLocale.T("Runner lancé : ") + Path.GetFileName(runner));
                CfgSet("game_folder", Target);
                return;
            }
            Process.Start(new ProcessStartInfo("powershell.exe",
                "-NoProfile -ExecutionPolicy Bypass -File \"" + launch + "\"" + (StartAsSeriesS ? " -SeriesS" : ""))
                { WorkingDirectory = Path.GetDirectoryName(launch), UseShellExecute = true });
            CfgSet("game_folder", Target);
            Say(LauncherLocale.T("Runner lancé en mode ") + (StartAsSeriesS ? LauncherLocale.T("Series S.") : LauncherLocale.T("Series X.")));
        }
        catch (Exception ex) { Say(LauncherLocale.T("Impossible de lancer le jeu : ") + ex.Message); }
    }
}
