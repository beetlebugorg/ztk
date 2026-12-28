//! The window state of the Win32 backend (ztk#68): full screen, topmost,
//! and the setting of the system for less motion.
//!
//! - Full screen: the window takes the style `WS_POPUP` with no frame
//!   and the rect of its monitor (`MonitorFromWindow`). The style and the
//!   rect before it come back at the end, as other Windows programs do
//!   with F11. No call shows a hidden window.
//! - Topmost: `SetWindowPos` with `HWND_TOPMOST` or `HWND_NOTOPMOST`.
//! - Less motion: `SPI_GETCLIENTAREAANIMATION` gives false when the user
//!   turned the animation effects off (Settings, Accessibility, Visual
//!   effects).
//! - Accessibility (ztk#1226): high contrast (`SPI_GETHIGHCONTRAST`), the
//!   transparency effects (`EnableTransparency` of Personalize), and the
//!   text size (`TextScaleFactor` of Accessibility, 100 to 225).
//!
//! The constants and the structures follow `WinUser.h` of the Windows
//! SDK 10.0.26100.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");
const plat = @import("platform.zig");
const geom = @import("../base/geom.zig");

pub const GWL_STYLE: c_int = -16;
pub const GWL_EXSTYLE: c_int = -20;
pub const WS_EX_TOPMOST: u32 = 0x8;
const WS_CAPTION: u32 = 0x00C00000;
const WS_THICKFRAME: u32 = 0x00040000;
const WS_SYSMENU: u32 = 0x00080000;
const WS_MINIMIZEBOX: u32 = 0x00020000;
const WS_MAXIMIZEBOX: u32 = 0x00010000;
const frame_styles = WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX;

const SWP_NOSIZE: u32 = 0x0001;
const SWP_NOMOVE: u32 = 0x0002;
const SWP_NOZORDER: u32 = 0x0004;
const SWP_NOACTIVATE: u32 = 0x0010;
const SWP_FRAMECHANGED: u32 = 0x0020;
const SWP_NOOWNERZORDER: u32 = 0x0200;
const MONITOR_DEFAULTTONEAREST: u32 = 2;
const SPI_GETCLIENTAREAANIMATION: u32 = 0x1042;
const SPI_GETWHEELSCROLLLINES: u32 = 0x0068;
const SPI_GETHIGHCONTRAST: u32 = 0x0042;
const HCF_HIGHCONTRASTON: u32 = 0x1;

const HIGHCONTRASTW = extern struct {
    cbSize: u32 = @sizeOf(HIGHCONTRASTW),
    dwFlags: u32 = 0,
    lpszDefaultScheme: ?[*:0]u16 = null,
};

const MONITORINFO = extern struct {
    cbSize: u32 = @sizeOf(MONITORINFO),
    rcMonitor: w32.RECT = .{},
    rcWork: w32.RECT = .{},
    dwFlags: u32 = 0,
};

extern "user32" fn GetWindowRect(h: w32.HWND, r: *w32.RECT) callconv(.winapi) i32;
extern "user32" fn MonitorFromWindow(h: w32.HWND, flags: u32) callconv(.winapi) ?*anyopaque;
extern "user32" fn GetMonitorInfoW(m: *anyopaque, info: *MONITORINFO) callconv(.winapi) i32;
extern "user32" fn SystemParametersInfoW(action: u32, param: u32, out: ?*anyopaque, flags: u32) callconv(.winapi) i32;

/// HWND_TOPMOST is -1 and HWND_NOTOPMOST is -2.
fn after(topmost: bool) w32.HWND {
    const v: isize = if (topmost) -1 else -2;
    return @ptrFromInt(@as(usize, @bitCast(v)));
}

/// The style and the rect of a window before its full screen.
pub const Saved = struct { style: isize, rect: w32.RECT };

/// Puts the window into full screen or back. `saved` keeps the style and
/// the rect of the window in between.
pub fn setFullscreen(hwnd: w32.HWND, on: bool, saved: *?Saved) void {
    const flags = SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_NOZORDER;
    if (on) {
        if (saved.* != null) return;
        var r: w32.RECT = .{};
        if (GetWindowRect(hwnd, &r) == 0) return;
        const style = w32.GetWindowLongPtrW(hwnd, GWL_STYLE);
        const m = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST) orelse return;
        var info: MONITORINFO = .{};
        if (GetMonitorInfoW(m, &info) == 0) return;
        saved.* = .{ .style = style, .rect = r };
        const bits: usize = @bitCast(style);
        const popup = (bits & ~@as(usize, frame_styles)) | w32.WS_POPUP;
        _ = w32.SetWindowLongPtrW(hwnd, GWL_STYLE, @bitCast(popup));
        const mr = info.rcMonitor;
        _ = w32.SetWindowPos(hwnd, null, mr.left, mr.top, mr.right - mr.left, mr.bottom - mr.top, flags);
    } else {
        const s = saved.* orelse return;
        saved.* = null;
        _ = w32.SetWindowLongPtrW(hwnd, GWL_STYLE, s.style);
        const r = s.rect;
        _ = w32.SetWindowPos(hwnd, null, r.left, r.top, r.right - r.left, r.bottom - r.top, flags);
    }
}

const WS_EX_TOOLWINDOW: usize = 0x80;

/// `wm overrideredirect`: a window with no frame of the system and no
/// button on the taskbar, as in Tk. The client area keeps its place and
/// its size.
pub fn setOverride(hwnd: w32.HWND, on: bool) void {
    const style: usize = @bitCast(w32.GetWindowLongPtrW(hwnd, GWL_STYLE));
    const framed = style & WS_CAPTION != 0;
    if (framed != on) return;
    var c: w32.RECT = .{};
    if (w32.GetClientRect(hwnd, &c) == 0) return;
    var at: w32.POINT = .{};
    if (w32.ClientToScreen(hwnd, &at) == 0) return;
    const new_style: usize = if (on) (style & ~@as(usize, frame_styles)) | w32.WS_POPUP else (style & ~@as(usize, w32.WS_POPUP)) | w32.WS_OVERLAPPEDWINDOW;
    const ex: usize = @bitCast(w32.GetWindowLongPtrW(hwnd, GWL_EXSTYLE));
    const new_ex: usize = if (on) ex | WS_EX_TOOLWINDOW else ex & ~WS_EX_TOOLWINDOW;
    _ = w32.SetWindowLongPtrW(hwnd, GWL_STYLE, @bitCast(new_style));
    _ = w32.SetWindowLongPtrW(hwnd, GWL_EXSTYLE, @bitCast(new_ex));
    var r: w32.RECT = .{ .left = at.x, .top = at.y, .right = at.x + c.right, .bottom = at.y + c.bottom };
    _ = w32.AdjustWindowRectExForDpi(&r, @truncate(new_style), @intFromBool(w32.GetMenu(hwnd) != null), @truncate(new_ex), w32.GetDpiForWindow(hwnd));
    _ = w32.SetWindowPos(hwnd, null, r.left, r.top, r.right - r.left, r.bottom - r.top, SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_NOZORDER);
}

const WINDOWPLACEMENT = extern struct {
    length: u32 = @sizeOf(WINDOWPLACEMENT),
    flags: u32 = 0,
    showCmd: u32 = 0,
    min: w32.POINT = .{},
    max: w32.POINT = .{},
    normal: w32.RECT = .{},
};
extern "user32" fn GetWindowPlacement(h: w32.HWND, p: *WINDOWPLACEMENT) callconv(.winapi) i32;
extern "user32" fn SetWindowPlacement(h: w32.HWND, p: *const WINDOWPLACEMENT) callconv(.winapi) i32;

/// The offset of the coordinates of the work area of the monitor of a
/// window from those of the screen: a placement is in the coordinates of
/// the work area, unless the window is a tool window.
fn workOffset(hwnd: w32.HWND) w32.POINT {
    const ex: usize = @bitCast(w32.GetWindowLongPtrW(hwnd, GWL_EXSTYLE));
    if (ex & WS_EX_TOOLWINDOW != 0) return .{};
    const m = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST) orelse return .{};
    var info: MONITORINFO = .{};
    if (GetMonitorInfoW(m, &info) == 0) return .{};
    return .{ .x = info.rcWork.left - info.rcMonitor.left, .y = info.rcWork.top - info.rcMonitor.top };
}

/// The frame of a minimized window when it comes back, in the
/// coordinates of the screen, or null when the window is not minimized.
/// Tk gives this place for `wm geometry` of an iconic window.
pub fn restoredRect(hwnd: w32.HWND) ?w32.RECT {
    if (IsIconic(hwnd) == 0) return null;
    var p: WINDOWPLACEMENT = .{};
    if (GetWindowPlacement(hwnd, &p) == 0) return null;
    const o = workOffset(hwnd);
    const r = p.normal;
    return .{ .left = r.left + o.x, .top = r.top + o.y, .right = r.right + o.x, .bottom = r.bottom + o.y };
}

/// Sets the frame that a minimized window gets when it comes back, in the
/// coordinates of the screen. False when the window is not minimized: the
/// caller moves the window itself.
pub fn setRestoredRect(hwnd: w32.HWND, r: w32.RECT) bool {
    if (IsIconic(hwnd) == 0) return false;
    var p: WINDOWPLACEMENT = .{};
    if (GetWindowPlacement(hwnd, &p) == 0) return false;
    const o = workOffset(hwnd);
    p.normal = .{ .left = r.left - o.x, .top = r.top - o.y, .right = r.right - o.x, .bottom = r.bottom - o.y };
    return SetWindowPlacement(hwnd, &p) != 0;
}

extern "user32" fn IsZoomed(hwnd: w32.HWND) callconv(.winapi) i32;
extern "user32" fn IsWindowVisible(hwnd: w32.HWND) callconv(.winapi) i32;
const SW_MAXIMIZE: c_int = 3;
const SW_RESTORE: c_int = 9;

/// True when the window is maximized. A hidden window gives `wanted`,
/// the state that `setZoomed` kept for it.
pub fn zoomed(hwnd: w32.HWND, wanted: bool) bool {
    if (IsWindowVisible(hwnd) == 0) return wanted;
    return IsZoomed(hwnd) != 0;
}

/// Maximizes a window that shows, or puts it back. `ShowWindow` with
/// SW_MAXIMIZE shows a hidden window, so a hidden window only keeps the
/// state in `wanted`.
pub fn setZoomed(hwnd: w32.HWND, on: bool, wanted: *bool) void {
    wanted.* = on;
    if (IsWindowVisible(hwnd) == 0) return;
    if ((IsZoomed(hwnd) != 0) == on) return;
    _ = w32.ShowWindow(hwnd, if (on) SW_MAXIMIZE else SW_RESTORE);
}

extern "user32" fn IsIconic(hwnd: w32.HWND) callconv(.winapi) i32;
const SW_MINIMIZE: c_int = 6;

/// True when the window is minimized. A hidden window gives `wanted`,
/// the state that `setIconic` kept for it.
pub fn iconic(hwnd: w32.HWND, wanted: bool) bool {
    if (IsWindowVisible(hwnd) == 0) return wanted;
    return IsIconic(hwnd) != 0;
}

/// Minimizes a window that shows, or puts it back: to its maximized or
/// its normal place, as before. `ShowWindow` shows a hidden window, so a
/// hidden window only keeps the state in `wanted`.
pub fn setIconic(hwnd: w32.HWND, on: bool, wanted: *bool) void {
    wanted.* = on;
    if (IsWindowVisible(hwnd) == 0) return;
    if ((IsIconic(hwnd) != 0) == on) return;
    _ = w32.ShowWindow(hwnd, if (on) SW_MINIMIZE else SW_RESTORE);
}

pub fn setTopmost(hwnd: w32.HWND, on: bool) void {
    _ = w32.SetWindowPos(hwnd, after(on), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
}

/// True when the user asked for less motion: the animations of the client
/// area are off.
pub fn reducedMotion() bool {
    var on: i32 = 1;
    if (SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &on, 0) == 0) return false;
    return on == 0;
}

/// The lines of one notch of the wheel (`SPI_GETWHEELSCROLLLINES`), or
/// null when the call fails. The setting "a screen at a time" gives
/// WHEEL_PAGESCROLL; a notch then moves 20 lines.
pub fn wheelLines() ?f32 {
    var n: u32 = 3;
    if (SystemParametersInfoW(SPI_GETWHEELSCROLLLINES, 0, &n, 0) == 0) return null;
    if (n == 0xffff_ffff) return 20;
    return @floatFromInt(@min(n, 100));
}

/// True when a high contrast theme of the system is on.
pub fn highContrast() bool {
    var hc: HIGHCONTRASTW = .{};
    if (SystemParametersInfoW(SPI_GETHIGHCONTRAST, @sizeOf(HIGHCONTRASTW), &hc, 0) == 0) return false;
    return hc.dwFlags & HCF_HIGHCONTRASTON != 0;
}

extern "user32" fn GetSysColor(index: c_int) callconv(.winapi) u32;
const COLOR_WINDOW: c_int = 5;

/// A COLORREF (0x00BBGGRR) as a color.
pub fn fromColorref(v: u32) geom.Color {
    return .{ .r = @truncate(v), .g = @truncate(v >> 8), .b = @truncate(v >> 16) };
}

/// The color of the system for an index of GetSysColor, such as 15 for
/// COLOR_BTNFACE. A contrast theme changes them.
pub fn sysColor(index: u8) geom.Color {
    return fromColorref(GetSysColor(index));
}

/// The colors of the high contrast theme: GetSysColor gives them while
/// the theme is on.
pub fn contrastColors() plat.Appearance.ContrastColors {
    const of = struct {
        fn c(index: c_int) geom.Color {
            return fromColorref(GetSysColor(index));
        }
    }.c;
    // COLOR_WINDOWTEXT 8, COLOR_HIGHLIGHT 13, COLOR_HIGHLIGHTTEXT 14,
    // COLOR_HOTLIGHT 26, COLOR_GRAYTEXT 17, COLOR_BTNFACE 15, COLOR_BTNTEXT 18
    return .{
        .canvas = of(COLOR_WINDOW),
        .canvas_text = of(8),
        .highlight = of(13),
        .highlight_text = of(14),
        .link_text = of(26),
        .gray_text = of(17),
        .button_face = of(15),
        .button_text = of(18),
    };
}

/// True when the window color of the high contrast theme is dark, as in
/// "Night sky" and "Aquatic".
pub fn contrastDark() bool {
    const c = GetSysColor(COLOR_WINDOW); // 0x00BBGGRR
    const r: u32 = c & 0xff;
    const g: u32 = (c >> 8) & 0xff;
    const b: u32 = (c >> 16) & 0xff;
    return r * 299 + g * 587 + b * 114 < 128 * 1000;
}

fn userDword(path: [:0]const u16, name: [:0]const u16) ?u32 {
    var v: u32 = 0;
    var size: u32 = @sizeOf(u32);
    if (w32.RegGetValueW(w32.HKEY_CURRENT_USER, path, name, w32.RRF_RT_REG_DWORD, null, &v, &size) != 0) return null;
    return v;
}

/// True when the user turned the transparency effects off (Settings,
/// Accessibility, Visual effects). A missing value is on.
pub fn lessTransparency() bool {
    const path = std.unicode.utf8ToUtf16LeStringLiteral("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize");
    const v = userDword(path, std.unicode.utf8ToUtf16LeStringLiteral("EnableTransparency")) orelse return false;
    return v == 0;
}

/// The text size of the system as a factor, 1 to 2.25 (Settings,
/// Accessibility, Text size). A missing value is 1.
pub fn textScale() f32 {
    const path = std.unicode.utf8ToUtf16LeStringLiteral("Software\\Microsoft\\Accessibility");
    const v = userDword(path, std.unicode.utf8ToUtf16LeStringLiteral("TextScaleFactor")) orelse return 1;
    return @as(f32, @floatFromInt(std.math.clamp(v, 100, 225))) / 100;
}

extern "dwmapi" fn DwmSetWindowAttribute(h: w32.HWND, attr: u32, value: *const anyopaque, size: u32) callconv(.winapi) i32;

/// DWMWA_SYSTEMBACKDROP_TYPE, from Windows 11 22H2. False on a system
/// with no such attribute.
pub fn setBackdrop(hwnd: w32.HWND, kind: plat.Backdrop) bool {
    const v: u32 = @backingInt(kind);
    return DwmSetWindowAttribute(hwnd, 38, &v, 4) >= 0;
}

/// DWMWA_USE_IMMERSIVE_DARK_MODE (20, from Windows 10 20H1): the title
/// bar and the frame of the system in the dark or the light scheme. False
/// on a system with no such attribute.
pub fn setDark(hwnd: w32.HWND, dark: bool) bool {
    const v: i32 = @intFromBool(dark);
    return DwmSetWindowAttribute(hwnd, 20, &v, 4) >= 0;
}

/// DWMWA_WINDOW_CORNER_PREFERENCE (33, Windows 11): the round corners
/// of a popup, which also give it the shadow of the system (#2414).
pub fn setRoundCorners(hwnd: w32.HWND) bool {
    const v: u32 = 2; // DWMWCP_ROUND
    return DwmSetWindowAttribute(hwnd, 33, &v, 4) >= 0;
}

extern "dwmapi" fn DwmGetWindowAttribute(h: w32.HWND, attr: u32, value: *anyopaque, size: u32) callconv(.winapi) i32;

/// The DWMWA_SYSTEMBACKDROP_TYPE of a window, for the tests, or null.
pub fn backdropOf(hwnd: w32.HWND) ?u32 {
    var v: u32 = 0;
    if (DwmGetWindowAttribute(hwnd, 38, &v, 4) < 0) return null;
    return v;
}

/// The dark scheme of the title bar of a window, for the tests, or null.
pub fn isDark(hwnd: w32.HWND) ?bool {
    var v: i32 = 0;
    if (DwmGetWindowAttribute(hwnd, 20, &v, 4) < 0) return null;
    return v != 0;
}

const MARGINS = extern struct { left: i32, right: i32, top: i32, bottom: i32 };
extern "dwmapi" fn DwmExtendFrameIntoClientArea(h: w32.HWND, m: *const MARGINS) callconv(.winapi) i32;

/// The frame of DWM under the whole client area of a window that keeps
/// its redirection bitmap and shows a swapchain of DirectComposition. A
/// pixel of the bitmap with alpha 0 then shows the frame and the system
/// backdrop, so a clear pixel of a frame shows Mica, and GDI still draws
/// the menu bar of the window in its own surface.
pub fn extendFrame(hwnd: w32.HWND) bool {
    const m: MARGINS = .{ .left = -1, .right = -1, .top = -1, .bottom = -1 };
    return DwmExtendFrameIntoClientArea(hwnd, &m) >= 0;
}

const PAINTSTRUCT = extern struct {
    hdc: ?w32.HDC,
    fErase: w32.BOOL,
    rcPaint: w32.RECT,
    fRestore: w32.BOOL,
    fIncUpdate: w32.BOOL,
    rgbReserved: [32]u8,
};
extern "user32" fn BeginPaint(h: w32.HWND, ps: *PAINTSTRUCT) callconv(.winapi) ?w32.HDC;
extern "user32" fn EndPaint(h: w32.HWND, ps: *const PAINTSTRUCT) callconv(.winapi) w32.BOOL;
extern "user32" fn FillRect(dc: w32.HDC, r: *const w32.RECT, brush: *anyopaque) callconv(.winapi) c_int;
extern "gdi32" fn GetStockObject(i: c_int) callconv(.winapi) ?*anyopaque;

/// Paints the invalid part of the client area black with GDI, which
/// gives alpha 0: the redirection bitmap under the swapchain stays clear.
pub fn paintClear(hwnd: w32.HWND) void {
    var ps: PAINTSTRUCT = undefined;
    const dc = BeginPaint(hwnd, &ps) orelse return;
    if (GetStockObject(4)) |black| _ = FillRect(dc, &ps.rcPaint, black); // BLACK_BRUSH
    _ = EndPaint(hwnd, &ps);
}

test "winstate: PAINTSTRUCT has the size of the C header" {
    try std.testing.expectEqual(@as(usize, 72), @sizeOf(PAINTSTRUCT));
}
