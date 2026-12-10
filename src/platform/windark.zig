//! The dark menus of Windows: the menu bar of a window and the popup
//! menus (`TrackPopupMenu`, class `#32768`) in the scheme of the app.
//!
//! Win32 has no public call for the colors of a menu. Windows 10 1903
//! and later have three exports of `uxtheme.dll` by ordinal only, which
//! Explorer uses: `SetPreferredAppMode` (135) with ForceDark (2) or
//! ForceLight (3) gives each popup menu of the process the dark or the
//! light look, `AllowDarkModeForWindow` (133) lets the menus of a
//! window follow it, and `FlushMenuThemes` (136) drops the menu themes
//! that the process holds, so the next menu takes the new mode. Before
//! build 18362 the ordinals have other meanings, so `setAppDark` does
//! nothing there.
//!
//! The menu bar has no dark theme even then. The default window
//! procedure asks the window to draw it with two messages that are not
//! documented: `WM_UAHDRAWMENU` (0x91) for the background of the bar,
//! with a `UAHMENU` (the menu, the DC, flags) in lParam, and
//! `WM_UAHDRAWMENUITEM` (0x92) for each item, with a `UAHDRAWMENUITEM`
//! (a `DRAWITEMSTRUCT`, the `UAHMENU`, and the position of the item).
//! In the dark scheme `handle` fills the bar and draws each item: the
//! text in the menu font of the DC, centered, its `&` letter underlined
//! only when the keyboard shows the accelerators, on a lighter fill when
//! the pointer is over it or its menu is open. The default procedure
//! then draws a light line between the bar and the client area at each
//! paint of the frame, so after `WM_NCPAINT` and `WM_NCACTIVATE`
//! `handle` covers it with the color of the bar.
//!
//! The colors are those of the menus of Windows 11 in dark mode.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const w32 = @import("win32.zig");

const WM_UAHDRAWMENU: u32 = 0x0091;
const WM_UAHDRAWMENUITEM: u32 = 0x0092;
const WM_NCPAINT: u32 = 0x0085;
const WM_NCACTIVATE: u32 = 0x0086;

const bar_bg: u32 = rgb(0x20, 0x20, 0x20);
const hot_bg: u32 = rgb(0x2d, 0x2d, 0x2d);
const open_bg: u32 = rgb(0x38, 0x38, 0x38);
const text_fg: u32 = rgb(0xff, 0xff, 0xff);
const off_fg: u32 = rgb(0x78, 0x78, 0x78);

/// A COLORREF: 0x00bbggrr.
fn rgb(r: u8, g: u8, b: u8) u32 {
    return @as(u32, r) | (@as(u32, g) << 8) | (@as(u32, b) << 16);
}

const UAHMENU = extern struct { hmenu: ?w32.HMENU, hdc: ?w32.HDC, flags: u32 };
const DRAWITEMSTRUCT = extern struct {
    ctl_type: u32,
    ctl_id: u32,
    item_id: u32,
    item_action: u32,
    item_state: u32,
    hwnd_item: ?*anyopaque,
    hdc: ?w32.HDC,
    rc: w32.RECT,
    item_data: usize,
};
const UAHMENUITEM = extern struct { position: i32, metrics: [8]u32, popup: [5]u32 };
const UAHDRAWMENUITEM = extern struct { dis: DRAWITEMSTRUCT, um: UAHMENU, umi: UAHMENUITEM };
const MENUBARINFO = extern struct { size: u32 = @sizeOf(MENUBARINFO), bar: w32.RECT = .{}, menu: ?w32.HMENU = null, wnd: ?w32.HWND = null, flags: u32 = 0 };

const ODS_SELECTED: u32 = 0x0001;
const ODS_GRAYED: u32 = 0x0002;
const ODS_DISABLED: u32 = 0x0004;
const ODS_HOTLIGHT: u32 = 0x0040;
const ODS_INACTIVE: u32 = 0x0080;
const ODS_NOACCEL: u32 = 0x0100;
const DT_CENTER: u32 = 0x1;
const DT_VCENTER: u32 = 0x4;
const DT_SINGLELINE: u32 = 0x20;
const DT_HIDEPREFIX: u32 = 0x100000;
const OBJID_MENU: i32 = -3;

extern "user32" fn GetMenuBarInfo(hwnd: w32.HWND, obj: i32, item: i32, info: *MENUBARINFO) callconv(.winapi) w32.BOOL;
extern "user32" fn GetWindowRect(hwnd: w32.HWND, r: *w32.RECT) callconv(.winapi) w32.BOOL;
extern "user32" fn GetWindowDC(hwnd: ?w32.HWND) callconv(.winapi) ?w32.HDC;
extern "user32" fn FillRect(dc: w32.HDC, r: *const w32.RECT, brush: *anyopaque) callconv(.winapi) c_int;
extern "user32" fn MapWindowPoints(from: ?w32.HWND, to: ?w32.HWND, pts: *w32.RECT, n: u32) callconv(.winapi) c_int;
extern "user32" fn GetMenuStringW(menu: w32.HMENU, item: u32, buf: [*]u16, max: c_int, flags: u32) callconv(.winapi) c_int;
extern "user32" fn DrawTextW(dc: w32.HDC, text: [*]const u16, n: c_int, r: *w32.RECT, flags: u32) callconv(.winapi) c_int;
extern "gdi32" fn CreateSolidBrush(color: u32) callconv(.winapi) ?*anyopaque;
extern "gdi32" fn SetTextColor(dc: w32.HDC, color: u32) callconv(.winapi) u32;
extern "gdi32" fn SetBkMode(dc: w32.HDC, mode: c_int) callconv(.winapi) c_int;
extern "kernel32" fn LoadLibraryExW(name: [*:0]const u16, file: ?*anyopaque, flags: u32) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn GetProcAddress(module: *anyopaque, name: usize) callconv(.winapi) ?*const anyopaque;
extern "ntdll" fn RtlGetVersion(info: *OsVersion) callconv(.winapi) i32;

const OsVersion = extern struct { size: u32 = @sizeOf(OsVersion), major: u32 = 0, minor: u32 = 0, build: u32 = 0, platform: u32 = 0, csd: [128]u16 = @splat(0) };

const Api = struct {
    set_mode: *const fn (mode: c_int) callconv(.winapi) c_int,
    allow_window: *const fn (hwnd: w32.HWND, allow: w32.BOOL) callconv(.winapi) w32.BOOL,
    flush: *const fn () callconv(.winapi) void,
};

var api_state: enum { unknown, none, ready } = .unknown;
var api: Api = undefined;

/// The three exports of uxtheme.dll on Windows 10 1903 and later, or null.
fn load() ?*const Api {
    switch (api_state) {
        .ready => return &api,
        .none => return null,
        .unknown => {},
    }
    api_state = .none;
    var v: OsVersion = .{};
    if (RtlGetVersion(&v) != 0 or v.major < 10 or v.build < 18362) return null;
    // LOAD_LIBRARY_SEARCH_SYSTEM32
    const lib = LoadLibraryExW(std.unicode.utf8ToUtf16LeStringLiteral("uxtheme.dll"), null, 0x800) orelse return null;
    const m = GetProcAddress(lib, 135) orelse return null;
    const a = GetProcAddress(lib, 133) orelse return null;
    const f = GetProcAddress(lib, 136) orelse return null;
    api = .{ .set_mode = @ptrCast(@alignCast(m)), .allow_window = @ptrCast(@alignCast(a)), .flush = @ptrCast(@alignCast(f)) };
    api_state = .ready;
    return &api;
}

/// Gives the popup menus of the process the dark or the light look, and
/// lets the menus of `hwnd` follow it. The next menu takes the new mode.
pub fn setAppDark(hwnd: w32.HWND, dark: bool) void {
    const x = load() orelse return;
    _ = x.set_mode(if (dark) 2 else 3);
    _ = x.allow_window(hwnd, @intFromBool(dark));
    x.flush();
}

/// The dark menu bar: returns the result of a message that it handles,
/// or null for the default procedure.
pub fn handle(hwnd: w32.HWND, dark: bool, msg: u32, wp: w32.WPARAM, lp: w32.LPARAM) ?w32.LRESULT {
    if (!dark) return null;
    switch (msg) {
        WM_UAHDRAWMENU => {
            const um: *const UAHMENU = @ptrFromInt(@as(usize, @bitCast(lp)));
            const dc = um.hdc orelse return null;
            var r = barRect(hwnd) orelse return null;
            fill(dc, &r, bar_bg);
            return 0;
        },
        WM_UAHDRAWMENUITEM => {
            const item: *const UAHDRAWMENUITEM = @ptrFromInt(@as(usize, @bitCast(lp)));
            drawItem(item);
            return 0;
        },
        WM_NCPAINT, WM_NCACTIVATE => {
            const r = w32.DefWindowProcW(hwnd, msg, wp, lp);
            coverLine(hwnd);
            return r;
        },
        else => return null,
    }
}

/// The height of the menu bar of a window in device pixels, with each of
/// its rows: a bar wraps to more rows when its window is narrow. Null
/// with no bar.
pub fn barHeight(hwnd: w32.HWND) ?c_int {
    var mbi: MENUBARINFO = .{};
    if (GetMenuBarInfo(hwnd, OBJID_MENU, 0, &mbi) == 0) return null;
    return mbi.bar.bottom - mbi.bar.top;
}

/// The rect of the menu bar in the coordinates of the window.
fn barRect(hwnd: w32.HWND) ?w32.RECT {
    var mbi: MENUBARINFO = .{};
    if (GetMenuBarInfo(hwnd, OBJID_MENU, 0, &mbi) == 0) return null;
    var wr: w32.RECT = .{};
    if (GetWindowRect(hwnd, &wr) == 0) return null;
    var r = mbi.bar;
    r.left -= wr.left;
    r.right -= wr.left;
    r.top -= wr.top;
    r.bottom -= wr.top;
    return r;
}

fn fill(dc: w32.HDC, r: *const w32.RECT, color: u32) void {
    const brush = CreateSolidBrush(color) orelse return;
    defer _ = w32.DeleteObject(brush);
    _ = FillRect(dc, r, brush);
}

fn drawItem(item: *const UAHDRAWMENUITEM) void {
    const dc = item.um.hdc orelse return;
    const menu = item.um.hmenu orelse return;
    const state = item.dis.item_state;
    var r = item.dis.rc;
    const bg = if (state & ODS_SELECTED != 0) open_bg else if (state & ODS_HOTLIGHT != 0) hot_bg else bar_bg;
    fill(dc, &r, bg);
    var buf: [256]u16 = undefined;
    // MF_BYPOSITION
    const n = GetMenuStringW(menu, @intCast(@max(item.umi.position, 0)), &buf, buf.len, 0x400);
    if (n <= 0) return;
    const off = state & (ODS_GRAYED | ODS_DISABLED | ODS_INACTIVE) != 0;
    _ = SetTextColor(dc, if (off) off_fg else text_fg);
    // TRANSPARENT
    _ = SetBkMode(dc, 1);
    var flags = DT_CENTER | DT_VCENTER | DT_SINGLELINE;
    if (state & ODS_NOACCEL != 0) flags |= DT_HIDEPREFIX;
    _ = DrawTextW(dc, &buf, n, &r, flags);
}

/// Covers the light line that the default procedure draws under the bar.
fn coverLine(hwnd: w32.HWND) void {
    var mbi: MENUBARINFO = .{};
    if (GetMenuBarInfo(hwnd, OBJID_MENU, 0, &mbi) == 0) return;
    var cr: w32.RECT = .{};
    if (w32.GetClientRect(hwnd, &cr) == 0) return;
    _ = MapWindowPoints(hwnd, null, &cr, 2);
    var wr: w32.RECT = .{};
    if (GetWindowRect(hwnd, &wr) == 0) return;
    var line: w32.RECT = .{ .left = cr.left - wr.left, .top = cr.top - wr.top - 1, .right = cr.right - wr.left, .bottom = cr.top - wr.top };
    const dc = GetWindowDC(hwnd) orelse return;
    defer _ = w32.ReleaseDC(hwnd, dc);
    fill(dc, &line, bar_bg);
}

test "windark: the structures have the sizes of the messages of Windows" {
    // DRAWITEMSTRUCT is 64 bytes on x64, UAHMENU 24, and UAHMENUITEM 56.
    if (@sizeOf(usize) != 8) return error.SkipZigTest;
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(DRAWITEMSTRUCT));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(UAHMENU));
    try std.testing.expectEqual(@as(usize, 56), @sizeOf(UAHMENUITEM));
    try std.testing.expectEqual(@as(usize, 144), @sizeOf(UAHDRAWMENUITEM));
    try std.testing.expectEqual(@as(u32, 0x00332211), rgb(0x11, 0x22, 0x33));
}
