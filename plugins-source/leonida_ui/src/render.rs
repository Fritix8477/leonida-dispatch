//! The window and the drawing. Coordinates are the game's UI kit's: 1080 lines, centred.
use crate::state::{self, Cmd, Colour, STATE, STOP};
use std::collections::HashMap;
use std::sync::atomic::Ordering::Relaxed;
use std::time::{Duration, Instant};
use windows::Win32::Foundation::*;
use windows::Win32::Graphics::Direct2D::Common::*;
use windows::Win32::Graphics::Direct2D::*;
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D11::*;
use windows::Win32::Graphics::DirectComposition::*;
use windows::Win32::Graphics::DirectWrite::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::*;
use windows::Win32::Graphics::Gdi::ClientToScreen;
use windows::Win32::Graphics::Imaging::*;
use windows::Win32::System::Com::*;
use windows::Win32::System::LibraryLoader::*;
use windows::Win32::System::Threading::GetCurrentProcessId;
use windows::Win32::UI::HiDpi::*;
use windows::Win32::UI::Shell::{QUNS_RUNNING_D3D_FULL_SCREEN, SHQueryUserNotificationState};
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::*;
use windows_numerics::{Matrix3x2, Vector2};

type Res<T> = std::result::Result<T, String>;

fn err<E: std::fmt::Display>(what: &str) -> impl FnOnce(E) -> String + '_ {
    move |e| format!("{what}: {e}")
}

fn d2d(c: Colour) -> D2D1_COLOR_F {
    D2D1_COLOR_F { r: c[0], g: c[1], b: c[2], a: c[3] }
}

struct Gfx {
    swap: IDXGISwapChain1,
    dc: ID2D1DeviceContext,
    brush: ID2D1SolidColorBrush,
    write: IDWriteFactory,
    wic: IWICImagingFactory,
    folder: std::path::PathBuf,
    /// by path under the scripts folder; `None` = could not be loaded (noted once)
    pictures: HashMap<String, Option<ID2D1Bitmap>>,
    size: (i32, i32),
    device: ID3D11Device,
    // kept alive: dropping them removes the picture from the window
    _comp: (IDCompositionDevice, IDCompositionTarget, IDCompositionVisual),
}

/// Part of the game's client area (pixels) that the list paints: the window covers only that. A layer over the whole
/// screen costs video memory (66 MB in 4K) and frame rate on small graphics cards.
fn bounds(cmds: &[Cmd], (w, h): (i32, i32)) -> (i32, i32, i32, i32) {
    let k = h as f32 / 1080.0;
    let (mut l, mut t, mut r, mut b) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
    for cmd in cmds {
        let [x, y, cw, ch] = match cmd {
            Cmd::Rect { at, .. } | Cmd::Image { at, .. } => *at,
            Cmd::Text { x, y, cap, align, wrap, gap, max_w, text, .. } => {
                let one = text.chars().count() as f32 * cap * 1.5; // wider than any of our letters
                let (width, lines) = if *wrap > 0.0 { (*wrap, (one / wrap).ceil() + 1.0) } else if *max_w > 0.0 { (*max_w, 1.0) } else { (one, 1.0) };
                let left = match align {
                    'c' => x - width / 2.0,
                    'r' => x - width,
                    _ => *x,
                };
                [left, y - cap * 0.5, width, lines * (cap * 1.6 + gap) + cap]
            }
        };
        (l, t, r, b) = (l.min(x), t.min(y), r.max(x + cw), b.max(y + ch));
    }
    // in steps of 32 pixels, so that a slightly longer text does not make new buffers
    let near = |v: f32, max: i32| ((v * k / 32.0).floor() as i32 * 32).clamp(0, max);
    let far = |v: f32, max: i32| ((v * k / 32.0).ceil() as i32 * 32).clamp(0, max);
    let (x, y) = (near(l - 4.0, w - 16), near(t - 4.0, h - 16));
    (x, y, (far(r + 4.0, w) - x).max(16), (far(b + 4.0, h) - y).max(16))
}

/// While a menu is open its window only grows: resizing at every changed line would flicker.
fn union(a: (i32, i32, i32, i32), b: (i32, i32, i32, i32)) -> (i32, i32, i32, i32) {
    let (x, y) = (a.0.min(b.0), a.1.min(b.1));
    (x, y, (a.0 + a.2).max(b.0 + b.2) - x, (a.1 + a.3).max(b.1 + b.3) - y)
}

fn rect(&[x, y, w, h]: &[f32; 4]) -> D2D_RECT_F {
    D2D_RECT_F { left: x, top: y, right: x + w, bottom: y + h }
}

impl Gfx {
    fn text(&self, cmd: &Cmd) -> Result<()> {
        let Cmd::Text { x, y, cap, face, align, wrap, gap, max_w, colour, text } = cmd else { return Ok(()) };
        let (family, weight, stretch) = match face {
            'c' => (w!("Bahnschrift"), DWRITE_FONT_WEIGHT_SEMI_BOLD, DWRITE_FONT_STRETCH_CONDENSED),
            'b' => (w!("Bahnschrift"), DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_SEMI_CONDENSED),
            _ => (w!("Segoe UI"), DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STRETCH_NORMAL),
        };
        unsafe {
            let wide: Vec<u16> = text.encode_utf16().collect();
            let mut cap = *cap;
            loop {
                // the capitals of both fonts are 0.70 of the em
                let format = self.write.CreateTextFormat(family, None, weight, DWRITE_FONT_STYLE_NORMAL, stretch, cap / 0.70, w!("en-us"))?;
                if *wrap <= 0.0 {
                    format.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP)?;
                } else {
                    format.SetLineSpacing(DWRITE_LINE_SPACING_METHOD_UNIFORM, cap * 1.45 + gap, cap * 1.1)?;
                }
                let layout = self.write.CreateTextLayout(&wide, &format, if *wrap > 0.0 { *wrap } else { 4000.0 }, 2000.0)?;
                let mut m = DWRITE_TEXT_METRICS::default();
                layout.GetMetrics(&mut m)?;
                if *max_w > 0.0 && m.width > *max_w && cap > 6.0 {
                    cap *= (*max_w / m.width).max(0.5);
                    continue;
                }
                let mut lines = vec![DWRITE_LINE_METRICS::default(); 32];
                let mut count = 0;
                layout.GetLineMetrics(Some(&mut lines), &mut count)?;
                // the layout box starts at the left edge: move it so that x is the asked-for point
                let box_w = if *wrap > 0.0 { *wrap } else { 4000.0 };
                let (alignment, left) = match align {
                    'c' => (DWRITE_TEXT_ALIGNMENT_CENTER, x - box_w / 2.0),
                    'r' => (DWRITE_TEXT_ALIGNMENT_TRAILING, x - box_w),
                    _ => (DWRITE_TEXT_ALIGNMENT_LEADING, *x),
                };
                layout.SetTextAlignment(alignment)?;
                self.brush.SetColor(&d2d(*colour));
                let origin = Vector2 { X: left, Y: y + cap - lines[0].baseline };
                self.dc.DrawTextLayout(origin, &layout, &self.brush, D2D1_DRAW_TEXT_OPTIONS_NONE);
                return Ok(());
            }
        }
    }

    /// White keeps the PNG's own colours; any other colour fills its shape (our icons are white silhouettes).
    fn picture(&mut self, path: &str, at: &[f32; 4], colour: Colour) {
        if !self.pictures.contains_key(path) {
            let file = self.folder.join(path);
            let loaded = load(&self.wic, &self.dc, &file)
                .map_err(|e| state::note(format!("leonida_ui: {} not loaded: {e}", file.display())))
                .ok();
            self.pictures.insert(path.into(), loaded);
        }
        let Some(Some(bitmap)) = self.pictures.get(path) else { return };
        let r = rect(at);
        unsafe {
            if colour[..3].iter().all(|&v| v >= 0.999) {
                self.dc.DrawBitmap(bitmap, Some(&r), colour[3], D2D1_INTERPOLATION_MODE_HIGH_QUALITY_CUBIC, None, None);
            } else {
                self.brush.SetColor(&d2d(colour));
                self.dc.SetAntialiasMode(D2D1_ANTIALIAS_MODE_ALIASED);
                self.dc.FillOpacityMask(bitmap, &self.brush, Some(&r), None);
                self.dc.SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
            }
        }
    }

    fn draw(&mut self, cmds: &[Cmd], origin: (i32, i32), game_h: i32) -> Result<()> {
        // 1080 lines, the same as the game's UI kit
        let k = game_h as f32 / 1080.0;
        unsafe {
            self.dc.SetTransform(&Matrix3x2 { M11: k, M12: 0.0, M21: 0.0, M22: k, M31: -origin.0 as f32, M32: -origin.1 as f32 });
        }
        for cmd in cmds {
            match cmd {
                Cmd::Rect { at, radius, colour } => unsafe {
                    self.brush.SetColor(&d2d(*colour));
                    let r = rect(at);
                    if *radius > 0.0 {
                        let rr = D2D1_ROUNDED_RECT { rect: r, radiusX: *radius, radiusY: *radius };
                        self.dc.FillRoundedRectangle(&rr, &self.brush);
                    } else {
                        self.dc.FillRectangle(&r, &self.brush);
                    }
                },
                Cmd::Text { .. } => self.text(cmd)?,
                Cmd::Image { at, colour, path } => self.picture(path, at, *colour),
            }
        }
        Ok(())
    }

    fn frame(&mut self, cmds: &[Cmd], origin: (i32, i32), size: (i32, i32), game_h: i32) -> Result<()> {
        unsafe {
            if size != self.size {
                self.device.GetImmediateContext()?.ClearState();
                self.swap.ResizeBuffers(0, size.0 as u32, size.1 as u32, DXGI_FORMAT_UNKNOWN, DXGI_SWAP_CHAIN_FLAG(0))?;
                self.size = size;
            }
            let surface: IDXGISurface = self.swap.GetBuffer(0)?;
            let props = D2D1_BITMAP_PROPERTIES1 {
                pixelFormat: D2D1_PIXEL_FORMAT { format: DXGI_FORMAT_B8G8R8A8_UNORM, alphaMode: D2D1_ALPHA_MODE_PREMULTIPLIED },
                dpiX: 96.0,
                dpiY: 96.0,
                bitmapOptions: D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
                ..Default::default()
            };
            let target = self.dc.CreateBitmapFromDxgiSurface(&surface, Some(&props))?;
            self.dc.SetTarget(&target);
            self.dc.BeginDraw();
            self.dc.Clear(Some(&d2d([0.0; 4])));
            let drawn = self.draw(cmds, origin, game_h);
            self.dc.EndDraw(None, None)?;
            self.dc.SetTarget(None);
            drawn?;
            self.swap.Present(1, DXGI_PRESENT(0)).ok()
        }
    }
}

/// `<game>\scripts`, found from where this .asi lies (`<game>\plugins`).
fn picture_folder() -> Res<std::path::PathBuf> {
    unsafe {
        let mut module = HMODULE::default();
        let here = picture_folder as *const () as *const u16;
        GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            PCWSTR(here),
            &mut module,
        )
        .map_err(err("module"))?;
        let mut buf = [0u16; 1024];
        let n = GetModuleFileNameW(Some(module), &mut buf) as usize;
        let path = std::path::PathBuf::from(String::from_utf16_lossy(&buf[..n]));
        let game = path.parent().and_then(|p| p.parent()).ok_or("no game folder")?;
        Ok(game.join("scripts"))
    }
}

fn load(wic: &IWICImagingFactory, dc: &ID2D1DeviceContext, path: &std::path::Path) -> Result<ID2D1Bitmap> {
    unsafe {
        let file = HSTRING::from(path.as_os_str());
        let decoder = wic.CreateDecoderFromFilename(&file, None, GENERIC_READ, WICDecodeMetadataCacheOnLoad)?;
        let frame = decoder.GetFrame(0)?;
        let conv = wic.CreateFormatConverter()?;
        conv.Initialize(&frame, &GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, None, 0.0, WICBitmapPaletteTypeCustom)?;
        Ok(dc.CreateBitmapFromWicBitmap(&conv, None)?.into())
    }
}

fn graphics(hwnd: HWND, size: (i32, i32)) -> Res<Gfx> {
    unsafe {
        let mut d3d = None;
        D3D11CreateDevice(
            None,
            D3D_DRIVER_TYPE_HARDWARE,
            HMODULE::default(),
            D3D11_CREATE_DEVICE_BGRA_SUPPORT,
            None,
            D3D11_SDK_VERSION,
            Some(&mut d3d),
            None,
            None,
        )
        .map_err(err("D3D11"))?;
        let device: ID3D11Device = d3d.ok_or("no device")?;
        let dxgi: IDXGIDevice = device.cast().map_err(err("DXGI"))?;
        let factory: IDXGIFactory2 = dxgi.GetAdapter().and_then(|a| a.GetParent()).map_err(err("factory"))?;
        let desc = DXGI_SWAP_CHAIN_DESC1 {
            Width: size.0 as u32,
            Height: size.1 as u32,
            Format: DXGI_FORMAT_B8G8R8A8_UNORM,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT,
            BufferCount: 2,
            SwapEffect: DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL,
            AlphaMode: DXGI_ALPHA_MODE_PREMULTIPLIED,
            ..Default::default()
        };
        let swap = factory.CreateSwapChainForComposition(&dxgi, &desc, None).map_err(err("swap chain"))?;
        let factory2d: ID2D1Factory1 = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, None).map_err(err("D2D"))?;
        let dc = factory2d
            .CreateDevice(&dxgi)
            .and_then(|d| d.CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE))
            .map_err(err("D2D context"))?;
        dc.SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        let brush = dc.CreateSolidColorBrush(&d2d([1.0; 4]), None).map_err(err("brush"))?;
        let write: IDWriteFactory = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED).map_err(err("DirectWrite"))?;
        let comp: IDCompositionDevice = DCompositionCreateDevice(&dxgi).map_err(err("composition"))?;
        let target = comp.CreateTargetForHwnd(hwnd, true).map_err(err("composition target"))?;
        let visual = comp.CreateVisual().map_err(err("visual"))?;
        visual.SetContent(&swap).map_err(err("content"))?;
        target.SetRoot(&visual).map_err(err("root"))?;
        comp.Commit().map_err(err("commit"))?;
        let wic: IWICImagingFactory = CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER).map_err(err("WIC"))?;
        let folder = picture_folder()?;
        Ok(Gfx { swap, dc, brush, write, wic, folder, pictures: HashMap::new(), size, device, _comp: (comp, target, visual) })
    }
}

unsafe extern "system" fn largest(hwnd: HWND, out: LPARAM) -> BOOL {
    unsafe {
        let (mut pid, mut r) = (0u32, RECT::default());
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        let ours = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOOLWINDOW.0 != 0;
        if pid == GetCurrentProcessId() && !ours && IsWindowVisible(hwnd).as_bool() && GetClientRect(hwnd, &mut r).is_ok() {
            let best = &mut *(out.0 as *mut (HWND, i64));
            let area = i64::from(r.right) * i64::from(r.bottom);
            if area > best.1 {
                *best = (hwnd, area);
            }
        }
    }
    true.into()
}

/// The game window and its client area on screen, unless it is minimised. Not "only while in front": a screenshot
/// tool takes the focus before it takes the picture.
fn game_area(game: HWND) -> Option<(i32, i32, i32, i32)> {
    unsafe {
        if game.is_invalid() || IsIconic(game).as_bool() {
            return None;
        }
        let (mut r, mut p) = (RECT::default(), POINT::default());
        GetClientRect(game, &mut r).ok()?;
        ClientToScreen(game, &mut p).ok().ok()?;
        (r.right >= 320 && r.bottom >= 200).then_some((p.x, p.y, r.right, r.bottom))
    }
}

fn game_window() -> HWND {
    let mut best = (HWND::default(), 0i64);
    let _ = unsafe { EnumWindows(Some(largest), LPARAM(&raw mut best as isize)) };
    best.0
}

/// Keeps our window directly above the game's: what covers the game also covers us.
fn stack_above(hwnd: HWND, game: HWND) {
    unsafe {
        let topmost = |w: HWND| GetWindowLongW(w, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0 != 0;
        let above = GetWindow(game, GW_HWNDPREV).unwrap_or_default();
        if above == hwnd {
            return;
        }
        // behind a topmost window we would turn topmost ourselves
        let after = if above.is_invalid() || (topmost(above) && !topmost(game)) {
            if topmost(game) { HWND_TOPMOST } else { HWND_TOP }
        } else {
            above
        };
        let _ = SetWindowPos(hwnd, Some(after), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
}

/// In exclusive full screen Windows composes no other window: ours would stay invisible above the game.
fn exclusive_full_screen() -> bool {
    unsafe { SHQueryUserNotificationState() }.is_ok_and(|s| s == QUNS_RUNNING_D3D_FULL_SCREEN)
}

/// Whether to report the menu as hidden; `since` = how long it has been asked for without reaching the screen.
fn hidden(was: bool, asked: bool, can_show: bool, since: Duration) -> bool {
    if can_show { false } else { was || (asked && since >= Duration::from_millis(300)) }
}

unsafe extern "system" fn window_proc(hwnd: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    unsafe { DefWindowProcW(hwnd, msg, w, l) }
}

pub fn run() -> Res<()> {
    unsafe {
        SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().map_err(err("COM"))?;
        let instance: HINSTANCE = GetModuleHandleW(None).map_err(err("instance"))?.into();
        let class = w!("LeonidaUiOverlay");
        let wc = WNDCLASSW { lpfnWndProc: Some(window_proc), hInstance: instance, lpszClassName: class, ..Default::default() };
        if RegisterClassW(&wc) == 0 {
            return Err("window class".into());
        }
        // click-through, never focused, not in the taskbar
        let hwnd = CreateWindowExW(
            WS_EX_TRANSPARENT | WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_NOREDIRECTIONBITMAP,
            class,
            w!("Leonida UI"),
            WS_POPUP,
            0,
            0,
            16,
            16,
            None,
            None,
            Some(instance),
            None,
        )
        .map_err(err("window"))?;
        SetLayeredWindowAttributes(hwnd, COLORREF(0), 255, LWA_ALPHA).map_err(err("layered"))?;
        let result = serve(hwnd);
        let _ = DestroyWindow(hwnd);
        let _ = UnregisterClassW(class, Some(instance));
        result
    }
}

fn serve(hwnd: HWND) -> Res<()> {
    let mut gfx: Option<Gfx> = None;
    let mut shown: Option<(Vec<Cmd>, (i32, i32, i32, i32))> = None;
    let (mut frames, mut spent) = (0u32, Duration::ZERO);
    let (mut looked, mut missing) = (Instant::now(), Instant::now());
    let mut game = HWND::default();
    let mut covered: Option<((i32, i32, i32, i32), (i32, i32))> = None; // part of the game shown, size of the game
    while !STOP.load(Relaxed) {
        if looked.elapsed() >= Duration::from_millis(100) {
            looked = Instant::now();
            let asked = state::lock(&STATE).as_ref().is_some_and(|(at, _)| at.elapsed() < Duration::from_millis(500));
            let was = state::HIDDEN.load(Relaxed);
            if asked || was {
                game = game_window(); // walks every window of the system: ten times a second, not at every look
                let can_show = game_area(game).is_some() && !exclusive_full_screen();
                if can_show {
                    missing = Instant::now();
                }
                state::HIDDEN.store(hidden(was, asked, can_show, missing.elapsed()), Relaxed);
            } else {
                missing = Instant::now();
            }
        }
        unsafe {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                DispatchMessageW(&msg);
            }
        }
        let wanted = state::lock(&STATE)
            .as_ref()
            .filter(|(at, _)| at.elapsed() < Duration::from_millis(500))
            .map(|(_, b)| b.clone())
            .and_then(|b| game_area(game).map(|area| (b, area)));
        if wanted == shown {
            // the z-order changes without the picture changing (the game is clicked, another window comes up)
            if shown.is_some() {
                stack_above(hwnd, game);
            }
            std::thread::sleep(Duration::from_millis(if shown.is_some() { 4 } else { 15 }));
            continue;
        }
        match &wanted {
            None => unsafe {
                covered = None;
                let _ = ShowWindow(hwnd, SW_HIDE);
                if frames > 0 {
                    state::note(format!("leonida_ui: {frames} frames, {:.1} ms each", spent.as_secs_f64() * 1000.0 / f64::from(frames)));
                    (frames, spent) = (0, Duration::ZERO);
                }
            },
            Some((b, (x, y, w, h))) => {
                let mut part = bounds(b, (*w, *h));
                if let Some((old, _)) = covered.filter(|(_, game)| *game == (*w, *h)) {
                    part = union(old, part);
                }
                covered = Some((part, (*w, *h)));
                let (left, top, width, height) = part;
                if gfx.is_none() {
                    gfx = Some(graphics(hwnd, (width, height))?);
                }
                let start = Instant::now();
                if let Some(g) = &mut gfx {
                    g.frame(b, (left, top), (width, height), *h).map_err(err("frame"))?;
                }
                frames += 1;
                spent += start.elapsed();
                unsafe {
                    SetWindowPos(hwnd, None, x + left, y + top, width, height, SWP_NOACTIVATE | SWP_NOZORDER | SWP_SHOWWINDOW)
                        .map_err(err("place"))?;
                }
                stack_above(hwnd, game);
            }
        }
        shown = wanted;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reports_a_menu_nobody_sees() {
        let ms = Duration::from_millis;
        assert!(!hidden(false, true, true, ms(0))); // on screen
        assert!(!hidden(false, true, false, ms(200))); // a short gap
        assert!(hidden(false, true, false, ms(300)));
        assert!(hidden(true, false, false, ms(0))); // Lua stopped sending: still hidden
        assert!(!hidden(true, false, true, ms(900))); // back
    }

    #[test]
    fn covers_only_what_is_painted() {
        let b = crate::state::parse("R|1500|300|364|506|0|1,1,1,1~T|1520|320|17|c|l|0|0|305|255,255,255,1|LEONIDA");
        let (x, y, w, h) = bounds(&b, (3840, 2160));
        assert!(x <= 3000 && y <= 600 && x + w >= 3728 && y + h >= 1612, "{x} {y} {w} {h}");
        assert!(w * h < 3840 * 2160 / 6, "{w} {h}");
        assert_eq!(union((100, 100, 50, 50), (120, 60, 100, 20)), (100, 60, 120, 90));
        let off = crate::state::parse("R|-500|-500|9000|9000|0|1,1,1,1");
        assert_eq!(bounds(&off, (1280, 720)), (0, 0, 1280, 720));
    }

    /// `UI_SHOT=<file.bmp> UI_FRAME=<draw list> cargo test -- --ignored` (pictures from target/*/scripts), on a dark grey ground.
    #[test]
    #[ignore]
    fn shot() {
        let out = std::env::var("UI_SHOT").expect("UI_SHOT");
        unsafe {
            CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().unwrap();
            let hwnd = CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP, w!("STATIC"), w!("shot"), WS_POPUP, 0, 0, 16, 16, None, None, None, None).unwrap();
            let (w, h) = (2560, 1440);
            let mut g = graphics(hwnd, (w, h)).unwrap();
            let b = crate::state::parse(&std::env::var("UI_FRAME").expect("UI_FRAME"));
            assert!(!b.is_empty());
            let (x, y, bw, bh) = bounds(&b, (w, h));
            for (origin, size) in [((x, y), (bw, bh)), ((0, 0), (640, 400)), ((0, 0), (w, h)), ((0, 0), (w, h))] {
                g.frame(&b, origin, size, h).unwrap(); // the window follows the menu: the buffers change size
            }
            assert!(state::lock(&state::LOG).is_empty(), "{:?}", state::lock(&state::LOG));
            let buffer: ID3D11Texture2D = g.swap.GetBuffer(0).unwrap();
            let device = buffer.GetDevice().unwrap();
            let ctx = device.GetImmediateContext().unwrap();
            let mut desc = D3D11_TEXTURE2D_DESC::default();
            buffer.GetDesc(&mut desc);
            (desc.Usage, desc.BindFlags, desc.CPUAccessFlags, desc.MiscFlags) =
                (D3D11_USAGE_STAGING, 0, D3D11_CPU_ACCESS_READ.0 as u32, 0);
            let mut staging = None;
            device.CreateTexture2D(&desc, None, Some(&mut staging)).unwrap();
            let staging = staging.unwrap();
            ctx.CopyResource(&staging, &buffer);
            let mut map = D3D11_MAPPED_SUBRESOURCE::default();
            ctx.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut map)).unwrap();
            let mut bmp = Vec::new();
            bmp.extend_from_slice(b"BM");
            for v in [54 + w * h * 4, 0, 54, 40, w, -h, 1 | (32 << 16), 0, w * h * 4, 0, 0, 0, 0] {
                bmp.extend_from_slice(&v.to_le_bytes());
            }
            for row in 0..h as usize {
                let line = std::slice::from_raw_parts((map.pData as *const u8).add(row * map.RowPitch as usize), w as usize * 4);
                for p in line.chunks(4) {
                    let under = 60 * (255 - p[3] as u32) / 255;
                    bmp.extend([p[0], p[1], p[2], 255]);
                    let at = bmp.len() - 4;
                    for c in &mut bmp[at..at + 3] {
                        *c = (*c as u32 + under).min(255) as u8;
                    }
                }
            }
            std::fs::write(out, bmp).unwrap();
        }
    }
}
