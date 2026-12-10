//! The bar of `ztk::titlebar` on Windows (`Platform.titlebarArea`): the
//! client area replaces the caption, as in the custom frames of
//! DWM ("Custom Window Frame Using DWM" of the Microsoft documentation).
//!
//! `WM_NCCALCSIZE` gives the client area the top of the window, so the
//! frame keeps its borders at the left, the right, and the bottom. DWM
//! still draws the buttons minimize, maximize, and close in the frame
//! under the client area, and the core leaves their room clear
//! (`TitlebarSlots.clear`). `DwmDefWindowProc` comes first for each
//! message: it gives `HTMINBUTTON`, `HTMAXBUTTON`, and `HTCLOSE` over the
//! buttons, so the snap layouts of Windows 11 open over maximize, and it
//! draws their hover and press. `WM_NCHITTEST` gives `HTCAPTION` on the
//! bar outside the boxes of its widgets, so a press there moves the
//! window, a double click maximizes it, and a right click opens the
//! menu of the window, and `HTTOP` on the top border.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");
const geom = @import("../base/geom.zig");

pub const WM_NCCALCSIZE: w32.UINT = 0x0083;
pub const WM_NCHITTEST: w32.UINT = 0x0084;
pub const WM_WINDOWPOSCHANGED: w32.UINT = 0x0047;
pub const WM_NCLBUTTONDOWN: w32.UINT = 0x00A1;
pub const WM_CAPTURECHANGED: w32.UINT = 0x0215;
const WM_SYSCOMMAND: w32.UINT = 0x0112;
const SC_MINIMIZE: w32.WPARAM = 0xF020;
const SC_MAXIMIZE: w32.WPARAM = 0xF030;
const SC_CLOSE: w32.WPARAM = 0xF060;
const SC_RESTORE: w32.WPARAM = 0xF120;
pub const HTCAPTION: w32.LRESULT = 2;
pub const HTMINBUTTON: w32.LRESULT = 8;
pub const HTMAXBUTTON: w32.LRESULT = 9;
pub const HTTOP: w32.LRESULT = 12;
pub const HTCLOSE: w32.LRESULT = 20;
const SWP_NOMOVE: w32.UINT = 0x0002;
const SWP_NOZORDER: w32.UINT = 0x0004;
const SWP_NOACTIVATE: w32.UINT = 0x0010;
const SWP_FRAMECHANGED: w32.UINT = 0x0020;
const SM_CYCAPTION: c_int = 4;
const SM_CYSIZEFRAME: c_int = 33;
const SM_CXPADDEDBORDER: c_int = 92;
const DWMWA_CAPTION_BUTTON_BOUNDS: u32 = 5;

extern "user32" fn IsZoomed(hwnd: w32.HWND) callconv(.winapi) i32;
extern "user32" fn GetCursorPos(p: *w32.POINT) callconv(.winapi) w32.BOOL;
extern "dwmapi" fn DwmDefWindowProc(h: w32.HWND, msg: w32.UINT, wp: w32.WPARAM, lp: w32.LPARAM, result: *w32.LRESULT) callconv(.winapi) w32.BOOL;
extern "dwmapi" fn DwmGetWindowAttribute(h: w32.HWND, attr: u32, value: *anyopaque, size: u32) callconv(.winapi) i32;
const MARGINS = extern struct { left: i32, right: i32, top: i32, bottom: i32 };
extern "dwmapi" fn DwmExtendFrameIntoClientArea(h: w32.HWND, m: *const MARGINS) callconv(.winapi) i32;

/// The width of the three buttons of the caption of Windows 11, 46
/// logical pixels each, when DWM gives no bounds.
const buttons_default: f32 = 3 * 46;

/// The bar of a window, while it has one.
pub const Caption = struct {
    /// The height of the bar, in logical pixels.
    height: f32,
    /// The boxes of the widgets in the bar, in logical pixels.
    holes: std.ArrayListUnmanaged(geom.Rect) = .empty,
    /// The width of the buttons that the core got, in logical pixels.
    /// DWM gives other bounds before the window first shows.
    right: f32 = 0,
    /// The button of the caption under a press that DWM left to the
    /// window, until the release (`press`).
    press: w32.LRESULT = 0,

    pub fn deinit(c: *Caption, gpa: std.mem.Allocator) void {
        c.holes.deinit(gpa);
    }
};

fn metric(hwnd: w32.HWND, index: c_int) c_int {
    return w32.GetSystemMetricsForDpi(index, w32.GetDpiForWindow(hwnd));
}

/// The thickness of the frame at the top of a window, in pixels: the
/// band where a press resizes the window.
pub fn frameY(hwnd: w32.HWND) c_int {
    return metric(hwnd, SM_CYSIZEFRAME) + metric(hwnd, SM_CXPADDEDBORDER);
}

/// The height of the title bar of the system, in pixels: the caption
/// and the frame above it.
pub fn systemHeight(hwnd: w32.HWND) c_int {
    return metric(hwnd, SM_CYCAPTION) + frameY(hwnd);
}

/// The width of the buttons of the caption, in logical pixels.
pub fn buttonsWidth(hwnd: w32.HWND, scale: f32) f32 {
    var r: w32.RECT = .{};
    if (DwmGetWindowAttribute(hwnd, DWMWA_CAPTION_BUTTON_BOUNDS, &r, @sizeOf(w32.RECT)) >= 0 and r.right > r.left)
        return @as(f32, @floatFromInt(r.right - r.left)) / scale;
    return buttons_default;
}

/// Makes the system compute the frame again, after the bar starts or
/// ends. A window with no swapchain of DirectComposition gets the frame
/// of DWM under its bar, with a height of `top` pixels (0 at the end);
/// a window with one has the frame under its whole client area.
pub fn frameChanged(hwnd: w32.HWND, composition: bool, top: c_int) void {
    if (!composition) {
        const m: MARGINS = .{ .left = 0, .right = 0, .top = top, .bottom = 0 };
        _ = DwmExtendFrameIntoClientArea(hwnd, &m);
    }
    _ = w32.SetWindowPos(hwnd, null, 0, 0, 0, 0, SWP_NOMOVE | w32.SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

/// The message to DWM first: true with the result when DWM handled it,
/// such as a hit or a press on a button of the caption.
pub fn dwmFirst(hwnd: w32.HWND, msg: w32.UINT, wp: w32.WPARAM, lp: w32.LPARAM, result: *w32.LRESULT) bool {
    return DwmDefWindowProc(hwnd, msg, wp, lp, result) != 0;
}

/// `WM_NCCALCSIZE` with `wp` true: the client area of the system with
/// the top of the window. A maximized window reaches past the screen by
/// the frame, so its client area starts below that part.
pub fn calcSize(hwnd: w32.HWND, wp: w32.WPARAM, lp: w32.LPARAM) w32.LRESULT {
    const r: *w32.RECT = @ptrFromInt(@as(usize, @bitCast(lp)));
    const top = r.top;
    const res = w32.DefWindowProcW(hwnd, WM_NCCALCSIZE, wp, lp);
    r.top = top;
    if (IsZoomed(hwnd) != 0) r.top += frameY(hwnd);
    return res;
}

/// The part of a window under a point of the screen (`WM_NCHITTEST`).
/// The borders of the system come first, then the band at the top, then
/// the boxes of the widgets in the bar, which are client area.
pub fn hitTest(hwnd: w32.HWND, c: *const Caption, scale: f32, lp: w32.LPARAM) w32.LRESULT {
    const def = w32.DefWindowProcW(hwnd, WM_NCHITTEST, 0, lp);
    if (def != w32.HTCLIENT) return def;
    var p: w32.POINT = .{ .x = w32.loword(lp), .y = w32.hiword(lp) };
    if (buttonAt(hwnd, p.x, p.y)) |hit| return hit;
    _ = w32.ScreenToClient(hwnd, &p);
    return hitClient(c, scale, p.x, p.y, if (IsZoomed(hwnd) != 0) 0 else frameY(hwnd));
}

/// The button of the caption under a point of the screen, from the
/// bounds of DWM: minimize, maximize, and close, of one width each. DWM
/// answers for its buttons itself, except in a maximized window.
pub fn buttonAt(hwnd: w32.HWND, sx: c_int, sy: c_int) ?w32.LRESULT {
    var b: w32.RECT = .{};
    if (DwmGetWindowAttribute(hwnd, DWMWA_CAPTION_BUTTON_BOUNDS, &b, @sizeOf(w32.RECT)) < 0 or b.right <= b.left) return null;
    var wr: w32.RECT = .{};
    _ = w32.GetWindowRect(hwnd, &wr);
    const x = sx - wr.left;
    const y = sy - wr.top;
    if (x < b.left or x >= b.right or y < b.top or y >= b.bottom) return null;
    const hits = [3]w32.LRESULT{ HTMINBUTTON, HTMAXBUTTON, HTCLOSE };
    return hits[@intCast(@divTrunc((x - b.left) * 3, b.right - b.left))];
}

/// `WM_NCLBUTTONDOWN` that DWM left to the window on a button of the
/// caption: the window captures the mouse, and the button acts at the
/// release over it (`release`). False for another part.
pub fn press(hwnd: w32.HWND, c: *Caption, hit: w32.LRESULT) bool {
    if (hit != HTMINBUTTON and hit != HTMAXBUTTON and hit != HTCLOSE) return false;
    c.press = hit;
    _ = w32.SetCapture(hwnd);
    return true;
}

/// The release after `press`: the command of the button of the system,
/// when the pointer is still over it.
pub fn release(hwnd: w32.HWND, c: *Caption) void {
    const hit = c.press;
    c.press = 0;
    _ = w32.ReleaseCapture();
    var p: w32.POINT = .{};
    _ = GetCursorPos(&p);
    if (buttonAt(hwnd, p.x, p.y) != hit) return;
    const cmd: w32.WPARAM = switch (hit) {
        HTMINBUTTON => SC_MINIMIZE,
        HTMAXBUTTON => if (IsZoomed(hwnd) != 0) SC_RESTORE else SC_MAXIMIZE,
        else => SC_CLOSE,
    };
    _ = w32.PostMessageW(hwnd, WM_SYSCOMMAND, cmd, 0);
}

/// `hitTest` at a point of the client area, in pixels, with a band of
/// `band` pixels at the top for a resize.
pub fn hitClient(c: *const Caption, scale: f32, px: c_int, py: c_int, band: c_int) w32.LRESULT {
    if (py < band) return HTTOP;
    const x = @as(f32, @floatFromInt(px)) / scale;
    const y = @as(f32, @floatFromInt(py)) / scale;
    if (y >= c.height) return w32.HTCLIENT;
    for (c.holes.items) |r| {
        const rx: f32 = @floatFromInt(r.x);
        const ry: f32 = @floatFromInt(r.y);
        if (x >= rx and x < rx + @as(f32, @floatFromInt(r.w)) and y >= ry and y < ry + @as(f32, @floatFromInt(r.h))) return w32.HTCLIENT;
    }
    return HTCAPTION;
}
