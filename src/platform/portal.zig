//! The file dialogs of the desktop portal (`org.freedesktop.portal.FileChooser`)
//! over the D-Bus client of `dbus.zig`. A dialog is a `Request` object:
//! the client adds a match for its `Response` signal at the path that
//! the portal gives for the token of the call, calls `OpenFile` or
//! `SaveFile`, and waits for the signal. The response 0 has the chosen
//! files as `file://` URIs in `uris`, and the name of the chosen filter in
//! `current_filter`. A folder dialog is `OpenFile` with `directory`. The
//! interface comes from the XML of the portal (docs/references/dbus.md).
//!
//! The settings come from `org.freedesktop.portal.Settings`: `ReadOne`,
//! or `Read` of version 1, which wraps the value in a second variant. The
//! less-motion keys of GNOME and KDE, the keys `color-scheme`,
//! `accent-color`, and `contrast` of `org.freedesktop.appearance`, and the
//! `text-scaling-factor` of GNOME become values of the backend. The
//! title bar keys of `org.gnome.desktop.wm.preferences` and the double
//! click time of the mouse become `plat.TitlebarPrefs`. A `SettingChanged` signal gives the new value of one key.
//! The font keys of GNOME (`font-antialiasing`, `font-hinting`, and
//! `font-rgba-order` of `org.gnome.desktop.interface`) give the font render
//! settings (ztk#2170).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");
const geom = @import("../base/geom.zig");
const fr = @import("../text/fontrender.zig");

const dest = "org.freedesktop.portal.Desktop";
const obj = "/org/freedesktop/portal/desktop";
const iface = "org.freedesktop.portal.FileChooser";

var token_counter: u32 = 0;

/// The path of the `Request` object of a call: the unique name with no
/// colon and with `_` for each dot, and the token.
pub fn requestPath(buf: []u8, unique: []const u8, token: []const u8) ![]const u8 {
    var w: std.Io.Writer = .fixed(buf);
    try w.writeAll("/org/freedesktop/portal/desktop/request/");
    for (unique) |ch| switch (ch) {
        ':' => {},
        '.' => try w.writeByte('_'),
        else => try w.writeByte(ch),
    };
    try w.print("/{s}", .{token});
    return w.buffered();
}

/// Writes the body of `OpenFile` or `SaveFile`: the parent window, the
/// title, and the options.
pub fn writeBody(w: *dbus.Writer, opts: *const plat.FileDialog, parent: []const u8, token: []const u8) void {
    w.string(parent);
    w.string(opts.title);
    const a = w.beginArray(8);
    w.dictString("handle_token", token);
    w.dictBool("modal", true);
    switch (opts.kind) {
        .open => w.dictBool("multiple", opts.multiple),
        .folder => w.dictBool("directory", true),
        .save => if (opts.initial_file.len > 0) w.dictString("current_name", opts.initial_file),
    }
    if (opts.kind != .folder and opts.filters.len > 0) {
        w.beginStruct();
        w.string("filters");
        w.variant("a(sa(us))");
        const fa = w.beginArray(8);
        for (opts.filters) |f| {
            w.beginStruct();
            w.string(f.name);
            const pa = w.beginArray(8);
            for (f.patterns) |p| {
                w.beginStruct();
                // 0: a glob pattern.
                w.uint(0);
                w.string(p);
            }
            w.endArray(pa);
        }
        w.endArray(fa);
    }
    if (opts.initial_dir.len > 0) {
        w.beginStruct();
        w.string("current_folder");
        w.variant("ay");
        w.byteString(opts.initial_dir);
    }
    w.endArray(a);
}

/// The path of a `file://` URI, with each `%XX` decoded. Another scheme,
/// a bad escape, and an escape of NUL (the separator of the paths of a
/// drop) give null.
pub fn uriPath(gpa: std.mem.Allocator, uri: []const u8) !?[]u8 {
    const prefix = "file://";
    if (!std.mem.startsWith(u8, uri, prefix)) return null;
    var rest = uri[prefix.len..];
    // A host part: file://host/path. Only an empty host or localhost is local.
    const slash = std.mem.indexOfScalar(u8, rest, '/') orelse return null;
    const host = rest[0..slash];
    if (host.len > 0 and !std.mem.eql(u8, host, "localhost")) return null;
    rest = rest[slash..];
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    while (i < rest.len) : (i += 1) {
        if (rest[i] == '%') {
            const b = if (i + 2 < rest.len) std.fmt.parseInt(u8, rest[i + 1 .. i + 3], 16) catch 0 else 0;
            if (b == 0) {
                out.deinit(gpa);
                return null;
            }
            try out.append(gpa, b);
            i += 2;
            continue;
        }
        if (rest[i] == 0) {
            out.deinit(gpa);
            return null;
        }
        try out.append(gpa, rest[i]);
    }
    return try out.toOwnedSlice(gpa);
}

/// Adds the `file://` URI of an absolute path to `out`. Each byte other
/// than a letter, a digit, and `/-._~` becomes `%XX`.
pub fn appendFileUri(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), path: []const u8) !void {
    try out.appendSlice(gpa, "file://");
    for (path) |b| {
        if (std.ascii.isAlphanumeric(b) or std.mem.indexOfScalar(u8, "/-._~", b) != null) {
            try out.append(gpa, b);
        } else {
            var buf: [3]u8 = undefined;
            try out.appendSlice(gpa, std.fmt.bufPrint(&buf, "%{X:0>2}", .{b}) catch unreachable);
        }
    }
}

/// The paths of the `file://` URIs of a `text/uri-list` (RFC 2483), with
/// a NUL between two paths: the data of a drop of files. A line of `#`
/// is a comment, and a URI of another scheme or host is left out.
pub fn uriListPaths(gpa: std.mem.Allocator, list: []const u8) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    var it = std.mem.tokenizeAny(u8, list, "\r\n");
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        const p = try uriPath(gpa, line) orelse continue;
        defer gpa.free(p);
        if (out.items.len > 0) try out.append(gpa, 0);
        try out.appendSlice(gpa, p);
    }
    return out.toOwnedSlice(gpa);
}

/// The URIs of a `text/uri-list` as text, one on each line, with no
/// comment: the data of a drop of links on a target of text.
pub fn uriListText(gpa: std.mem.Allocator, list: []const u8) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    var it = std.mem.tokenizeAny(u8, list, "\r\n");
    while (it.next()) |line| {
        const uri = std.mem.trim(u8, line, " \t");
        if (uri.len == 0 or uri[0] == '#') continue;
        if (out.items.len > 0) try out.append(gpa, '\n');
        try out.appendSlice(gpa, uri);
    }
    return out.toOwnedSlice(gpa);
}

/// Reads the body of a `Response` signal. A response other than 0 (the
/// user canceled, or the dialog ended in another way) gives null.
pub fn readResponse(gpa: std.mem.Allocator, body: []const u8, opts: *const plat.FileDialog) !?plat.FileDialogResult {
    var r: dbus.Reader = .{ .data = body };
    if (try r.uint() != 0) return null;
    var paths: std.ArrayListUnmanaged([]u8) = .empty;
    errdefer {
        for (paths.items) |p| gpa.free(p);
        paths.deinit(gpa);
    }
    var filter: ?u32 = null;
    const end = try r.beginArray(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.signature();
        if (std.mem.eql(u8, key, "uris") and std.mem.eql(u8, sig, "as")) {
            const uend = try r.beginArray(4);
            while (r.pos < uend) {
                const uri = try r.string();
                if (try uriPath(gpa, uri)) |p| {
                    errdefer gpa.free(p);
                    try paths.append(gpa, p);
                }
            }
        } else if (std.mem.eql(u8, key, "current_filter") and std.mem.eql(u8, sig, "(sa(us))")) {
            try r.alignTo(8);
            const name = try r.string();
            var k: usize = 0;
            try r.skip("a(us)", &k);
            for (opts.filters, 0..) |f, n| if (std.mem.eql(u8, f.name, name)) {
                filter = @intCast(n);
                break;
            };
        } else {
            var k: usize = 0;
            try r.skip(sig, &k);
        }
    }
    if (paths.items.len == 0) {
        paths.deinit(gpa);
        return null;
    }
    // A save adds the default extension to a name with none.
    if (opts.kind == .save and opts.default_ext.len > 0) {
        const p = paths.items[0];
        const base = std.fs.path.basename(p);
        if (std.mem.indexOfScalar(u8, base, '.') == null) {
            const longer = try std.fmt.allocPrint(gpa, "{s}.{s}", .{ p, opts.default_ext });
            gpa.free(p);
            paths.items[0] = longer;
        }
    }
    return .{ .paths = try paths.toOwnedSlice(gpa), .filter = filter };
}

/// Runs a file dialog of the portal to its end. `parent` is the handle of
/// the parent window (`wayland:<handle>`) or empty. `idle` runs while the
/// dialog is open.
pub fn fileDialog(gpa: std.mem.Allocator, conn: *dbus.Conn, opts: *const plat.FileDialog, parent: []const u8, idle: ?dbus.Conn.Idle) !?plat.FileDialogResult {
    token_counter += 1;
    var tbuf: [24]u8 = undefined;
    const token = try std.fmt.bufPrint(&tbuf, "ztk{d}", .{token_counter});
    var pbuf: [256]u8 = undefined;
    const path = try requestPath(&pbuf, conn.unique, token);
    var rbuf: [400]u8 = undefined;
    // The match goes first, so the signal cannot come before it.
    try conn.addMatch(try std.fmt.bufPrint(&rbuf, "type='signal',interface='org.freedesktop.portal.Request',member='Response',path='{s}'", .{path}));
    var w: dbus.Writer = .{ .gpa = gpa };
    defer w.deinit();
    writeBody(&w, opts, parent, token);
    const member = if (opts.kind == .save) "SaveFile" else "OpenFile";
    const reply = try conn.call(.{ .destination = dest, .path = obj, .interface = iface, .member = member, .signature = "ssa{sv}", .body = try w.bytes() }, 10_000);
    defer reply.deinit(gpa);
    var rr = reply.reader();
    const handle = try rr.string();
    // An old portal gives another path. Its signal can then come before this match.
    if (!std.mem.eql(u8, handle, path)) {
        try conn.addMatch(try std.fmt.bufPrint(&rbuf, "type='signal',interface='org.freedesktop.portal.Request',member='Response',path='{s}'", .{handle}));
    }
    const sig = try conn.waitSignal(handle, "org.freedesktop.portal.Request", "Response", idle);
    defer sig.deinit(gpa);
    return readResponse(gpa, sig.body, opts);
}

// ---- Settings ----

/// The keys of the setting for less motion: GNOME has `enable-animations`
/// (false: less motion), and KDE has `AnimationDurationFactor` (0: no
/// animations).
pub const motion_keys = [_][2][]const u8{
    .{ "org.gnome.desktop.interface", "enable-animations" },
    .{ "org.kde.kdeglobals.KDE", "AnimationDurationFactor" },
};

/// Reads a value of a setting body: a variant, maybe in a second variant
/// (`Read` of version 1 of the portal). A boolean or a number gives true
/// for less motion.
pub fn motionValue(r: *dbus.Reader) !?bool {
    var sig = try r.signature();
    if (std.mem.eql(u8, sig, "v")) sig = try r.signature();
    if (std.mem.eql(u8, sig, "b")) return !(try r.boolean());
    if (std.mem.eql(u8, sig, "d")) return (try r.double()) == 0;
    return null;
}

/// The setting for less motion from `org.freedesktop.portal.Settings`, or
/// null when the portal has none of `motion_keys`.
pub fn reducedMotion(gpa: std.mem.Allocator, conn: *dbus.Conn) ?bool {
    for (motion_keys) |k| {
        for ([_][]const u8{ "ReadOne", "Read" }) |member| {
            var w: dbus.Writer = .{ .gpa = gpa };
            defer w.deinit();
            w.string(k[0]);
            w.string(k[1]);
            const reply = conn.call(.{ .destination = dest, .path = obj, .interface = "org.freedesktop.portal.Settings", .member = member, .signature = "ss", .body = w.bytes() catch return null }, 2000) catch continue;
            defer reply.deinit(gpa);
            var r = reply.reader();
            if (motionValue(&r) catch null) |v| return v;
        }
    }
    return null;
}

/// The less-motion value of a `SettingChanged` signal (namespace, key,
/// value), or null for another setting.
pub fn motionChange(body: []const u8) ?bool {
    var r: dbus.Reader = .{ .data = body };
    const ns = r.string() catch return null;
    const key = r.string() catch return null;
    for (motion_keys) |k| if (std.mem.eql(u8, k[0], ns) and std.mem.eql(u8, k[1], key)) {
        return motionValue(&r) catch null;
    };
    return null;
}

pub const setting_rule = "type='signal',interface='org.freedesktop.portal.Settings',member='SettingChanged',path='/org/freedesktop/portal/desktop'";

/// The namespace of the appearance keys of the portal: `color-scheme`
/// (u: 0 no preference, 1 dark, 2 light) and `accent-color` ((ddd): red,
/// green, and blue from 0 to 1; a value out of that range is no accent).
pub const appearance_ns = "org.freedesktop.appearance";

/// The first value of a setting body, after the variants around it: its
/// signature. The reader stands at the value.
fn settingSig(r: *dbus.Reader) ![]const u8 {
    var sig = try r.signature();
    if (std.mem.eql(u8, sig, "v")) sig = try r.signature();
    return sig;
}

/// True for the dark scheme, from the value of `color-scheme`.
pub fn schemeValue(r: *dbus.Reader) !?bool {
    if (!std.mem.eql(u8, try settingSig(r), "u")) return null;
    return (try r.uint()) == 1;
}

/// The color of the value of `accent-color`, or null for no accent.
pub fn accentValue(r: *dbus.Reader) !?geom.Color {
    if (!std.mem.eql(u8, try settingSig(r), "(ddd)")) return null;
    try r.alignTo(8);
    var c: [3]u8 = undefined;
    for (&c) |*x| {
        const v = try r.double();
        if (!(v >= 0 and v <= 1)) return null;
        x.* = @intFromFloat(@round(v * 255));
    }
    return .{ .r = c[0], .g = c[1], .b = c[2] };
}

/// The reply of `ReadOne` (version 2 of the portal), or of `Read`.
fn readSetting(gpa: std.mem.Allocator, conn: *dbus.Conn, ns: []const u8, key: []const u8) ?dbus.Message {
    for ([_][]const u8{ "ReadOne", "Read" }) |member| {
        var w: dbus.Writer = .{ .gpa = gpa };
        defer w.deinit();
        w.string(ns);
        w.string(key);
        return conn.call(.{ .destination = dest, .path = obj, .interface = "org.freedesktop.portal.Settings", .member = member, .signature = "ss", .body = w.bytes() catch return null }, 2000) catch continue;
    }
    return null;
}

/// True for more contrast, from the value of `contrast` (u: 0 no
/// preference, 1 high contrast).
pub fn contrastValue(r: *dbus.Reader) !?bool {
    if (!std.mem.eql(u8, try settingSig(r), "u")) return null;
    return (try r.uint()) == 1;
}

/// The factor of `text-scaling-factor` of GNOME, or null for a value
/// that is no factor of text.
pub fn scaleValue(r: *dbus.Reader) !?f64 {
    if (!std.mem.eql(u8, try settingSig(r), "d")) return null;
    const v = try r.double();
    if (!(v > 0 and v < 16)) return null;
    return v;
}

/// The namespace and the key of the size of text of GNOME.
pub const text_scale_ns = "org.gnome.desktop.interface";
pub const text_scale_key = "text-scaling-factor";

/// The dark scheme, the accent color, the contrast, and the size of text
/// of the portal. The value is null when the portal has no `color-scheme`
/// key.
pub fn appearance(gpa: std.mem.Allocator, conn: *dbus.Conn) ?Look {
    const m = readSetting(gpa, conn, appearance_ns, "color-scheme") orelse return null;
    var look: Look = .{};
    {
        defer m.deinit(gpa);
        var r = m.reader();
        look.dark = (schemeValue(&r) catch null) orelse false;
    }
    if (readSetting(gpa, conn, appearance_ns, "accent-color")) |a| {
        defer a.deinit(gpa);
        var r = a.reader();
        look.accent = accentValue(&r) catch null;
    }
    if (readSetting(gpa, conn, appearance_ns, "contrast")) |a| {
        defer a.deinit(gpa);
        var r = a.reader();
        look.contrast = contrastValue(&r) catch null;
    }
    for (font_keys) |key| if (readSetting(gpa, conn, text_scale_ns, key)) |a| {
        defer a.deinit(gpa);
        var r = a.reader();
        if (fontValue(key, &r)) |f| look.font = f.over(look.font);
    };
    if (readSetting(gpa, conn, text_scale_ns, text_scale_key)) |a| {
        defer a.deinit(gpa);
        var r = a.reader();
        look.text_scale = scaleValue(&r) catch null;
    }
    return look;
}

/// The appearance of the desktop: the scheme, the accent color, the
/// contrast, and the size of text. Null: the portal has no such key.
pub const Look = struct { dark: bool = false, accent: ?geom.Color = null, contrast: ?bool = null, text_scale: ?f64 = null, font: FontLook = .{} };

/// A change of the appearance in a `SettingChanged` signal. A change of
/// a font key has only the field of that key.
pub const LookChange = union(enum) { dark: bool, accent: ?geom.Color, contrast: bool, text_scale: f64, font: FontLook };

/// The font keys of GNOME, in `text_scale_ns`.
pub const font_keys = [_][]const u8{ "font-antialiasing", "font-hinting", "font-rgba-order" };

/// The font keys of GNOME. Null: the portal has no such key.
pub const FontLook = struct {
    antialiasing: ?enum { none, grayscale, rgba } = null,
    hinting: ?fr.HintStyle = null,
    order: ?fr.Rgba = null,

    /// `f`, with each key that `f` does not have from `under`.
    pub fn over(f: FontLook, under: FontLook) FontLook {
        return .{
            .antialiasing = f.antialiasing orelse under.antialiasing,
            .hinting = f.hinting orelse under.hinting,
            .order = f.order orelse under.order,
        };
    }

    /// The font render settings: `grayscale` gives gray glyphs, `rgba`
    /// subpixel glyphs in the order of `font-rgba-order` (`rgb` when it
    /// is not set), and `none` no anti-aliasing.
    pub fn settings(f: FontLook) fr.Settings {
        var s: fr.Settings = .{};
        if (f.antialiasing) |a| switch (a) {
            .none => s.antialias = false,
            .grayscale => {
                s.antialias = true;
                s.rgba = .none;
            },
            .rgba => {
                s.antialias = true;
                s.rgba = f.order orelse .rgb;
            },
        };
        if (f.hinting) |h| {
            s.hinting = h != .none;
            s.hintstyle = h;
        }
        return s;
    }
};

/// The value of a font key of GNOME, or null for a bad value.
pub fn fontValue(key: []const u8, r: *dbus.Reader) ?FontLook {
    const sig = settingSig(r) catch return null;
    if (!std.mem.eql(u8, sig, "s")) return null;
    const v = r.string() catch return null;
    if (std.mem.eql(u8, key, "font-antialiasing")) {
        const a = std.meta.stringToEnum(@typeInfo(@FieldType(FontLook, "antialiasing")).optional.child, v) orelse return null;
        return .{ .antialiasing = a };
    }
    if (std.mem.eql(u8, key, "font-hinting")) return .{ .hinting = std.meta.stringToEnum(fr.HintStyle, v) orelse return null };
    if (std.mem.eql(u8, key, "font-rgba-order")) return .{ .order = std.meta.stringToEnum(fr.Rgba, v) orelse return null };
    return null;
}

/// The appearance change of a `SettingChanged` signal, or null for another
/// setting.
pub fn appearanceChange(body: []const u8) ?LookChange {
    var r: dbus.Reader = .{ .data = body };
    const ns = r.string() catch return null;
    const key = r.string() catch return null;
    if (std.mem.eql(u8, ns, text_scale_ns)) for (font_keys) |k| if (std.mem.eql(u8, key, k)) {
        return .{ .font = fontValue(key, &r) orelse return null };
    };
    if (std.mem.eql(u8, ns, text_scale_ns) and std.mem.eql(u8, key, text_scale_key)) {
        const v = (scaleValue(&r) catch null) orelse return null;
        return .{ .text_scale = v };
    }
    if (!std.mem.eql(u8, ns, appearance_ns)) return null;
    if (std.mem.eql(u8, key, "contrast")) {
        const v = (contrastValue(&r) catch null) orelse return null;
        return .{ .contrast = v };
    }
    if (std.mem.eql(u8, key, "color-scheme")) {
        const d = (schemeValue(&r) catch null) orelse return null;
        return .{ .dark = d };
    }
    if (std.mem.eql(u8, key, "accent-color")) return .{ .accent = accentValue(&r) catch null };
    return null;
}

/// The namespace of the title bar keys of GNOME, and of the double click time.
pub const titlebar_ns = "org.gnome.desktop.wm.preferences";
pub const mouse_ns = "org.gnome.desktop.peripherals.mouse";
const titlebar_keys = [_][]const u8{ "button-layout", "titlebar-font", "action-double-click-titlebar", "action-middle-click-titlebar", "action-right-click-titlebar" };

/// The action of a click on the title bar of a value of GNOME. `lower`,
/// `toggle-shade`, and an unknown name do nothing.
pub fn actionOf(v: []const u8) plat.TitlebarAction {
    if (std.mem.startsWith(u8, v, "toggle-maximize")) return .toggle_maximize;
    if (std.mem.eql(u8, v, "minimize")) return .minimize;
    if (std.mem.eql(u8, v, "menu")) return .menu;
    return .none;
}

/// Sets the key `ns key` of `p` from its value at `r`. False: no title bar
/// key, or a value of another type.
pub fn titlebarSet(p: *plat.TitlebarPrefs, ns: []const u8, key: []const u8, r: *dbus.Reader) bool {
    if (std.mem.eql(u8, ns, mouse_ns) and std.mem.eql(u8, key, "double-click")) {
        if (!std.mem.eql(u8, settingSig(r) catch return false, "i")) return false;
        const v: i32 = @bitCast(r.uint() catch return false);
        if (v <= 0 or v > 5000) return false;
        p.double_click_ms = @intCast(v);
        return true;
    }
    if (!std.mem.eql(u8, ns, titlebar_ns)) return false;
    const idx = for (titlebar_keys, 0..) |k, i| {
        if (std.mem.eql(u8, k, key)) break i;
    } else return false;
    if (!std.mem.eql(u8, settingSig(r) catch return false, "s")) return false;
    const v = r.string() catch return false;
    switch (idx) {
        0 => p.button_layout.set(v),
        1 => p.font.set(v),
        2 => p.double_click = actionOf(v),
        3 => p.middle_click = actionOf(v),
        else => p.right_click = actionOf(v),
    }
    return true;
}

/// The title bar settings of the portal; a key that the portal does not
/// have keeps its default.
pub fn titlebarPrefs(gpa: std.mem.Allocator, conn: *dbus.Conn) plat.TitlebarPrefs {
    var p: plat.TitlebarPrefs = .{};
    for (titlebar_keys) |key| if (readSetting(gpa, conn, titlebar_ns, key)) |m| {
        defer m.deinit(gpa);
        var r = m.reader();
        _ = titlebarSet(&p, titlebar_ns, key, &r);
    };
    if (readSetting(gpa, conn, mouse_ns, "double-click")) |m| {
        defer m.deinit(gpa);
        var r = m.reader();
        _ = titlebarSet(&p, mouse_ns, "double-click", &r);
    }
    return p;
}

/// Applies a `SettingChanged` signal to `p`. True: a title bar key changed.
pub fn titlebarChange(p: *plat.TitlebarPrefs, body: []const u8) bool {
    var r: dbus.Reader = .{ .data = body };
    const ns = r.string() catch return false;
    const key = r.string() catch return false;
    return titlebarSet(p, ns, key, &r);
}

const t = std.testing;

test "portal: SettingChanged of the title bar keys" {
    var p: plat.TitlebarPrefs = .{};
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string(titlebar_ns);
    w.string("button-layout");
    w.variant("s");
    w.string("close:");
    try t.expect(titlebarChange(&p, try w.bytes()));
    try t.expectEqualStrings("close:", p.button_layout.get());
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    w2.string(titlebar_ns);
    w2.string("action-middle-click-titlebar");
    w2.variant("v");
    w2.variant("s");
    w2.string("minimize");
    try t.expect(titlebarChange(&p, try w2.bytes()));
    try t.expectEqual(plat.TitlebarAction.minimize, p.middle_click);
    var w3: dbus.Writer = .{ .gpa = t.allocator };
    defer w3.deinit();
    w3.string(mouse_ns);
    w3.string("double-click");
    w3.variant("i");
    w3.int(250);
    try t.expect(titlebarChange(&p, try w3.bytes()));
    try t.expectEqual(@as(u32, 250), p.double_click_ms);
    // Another key, and a value of the wrong type, change nothing.
    var w4: dbus.Writer = .{ .gpa = t.allocator };
    defer w4.deinit();
    w4.string(titlebar_ns);
    w4.string("titlebar-font");
    w4.variant("u");
    w4.uint(3);
    try t.expect(!titlebarChange(&p, try w4.bytes()));
    try t.expectEqual(@as(u8, 0), p.font.len);
    try t.expectEqual(plat.TitlebarAction.toggle_maximize, actionOf("toggle-maximize-vertically"));
    try t.expectEqual(plat.TitlebarAction.none, actionOf("lower"));
}

test "portal: SettingChanged of the animations of GNOME and of KDE" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string("org.gnome.desktop.interface");
    w.string("enable-animations");
    w.variant("b");
    w.boolean(false);
    try t.expectEqual(@as(?bool, true), motionChange(try w.bytes()));
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    w2.string("org.kde.kdeglobals.KDE");
    w2.string("AnimationDurationFactor");
    w2.variant("v");
    w2.variant("d");
    w2.alignTo(8);
    w2.raw(&@as([8]u8, @bitCast(@as(f64, 1.0))));
    try t.expectEqual(@as(?bool, false), motionChange(try w2.bytes()));
    var w3: dbus.Writer = .{ .gpa = t.allocator };
    defer w3.deinit();
    w3.string("org.freedesktop.appearance");
    w3.string("color-scheme");
    w3.variant("u");
    w3.uint(1);
    try t.expectEqual(@as(?bool, null), motionChange(try w3.bytes()));
}

test "portal: SettingChanged of the color scheme and of the accent color" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string(appearance_ns);
    w.string("color-scheme");
    w.variant("u");
    w.uint(1);
    try t.expectEqual(LookChange{ .dark = true }, appearanceChange(try w.bytes()).?);
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    w2.string(appearance_ns);
    w2.string("color-scheme");
    w2.variant("v");
    w2.variant("u");
    w2.uint(2);
    try t.expectEqual(LookChange{ .dark = false }, appearanceChange(try w2.bytes()).?);
    var w3: dbus.Writer = .{ .gpa = t.allocator };
    defer w3.deinit();
    w3.string(appearance_ns);
    w3.string("accent-color");
    w3.variant("(ddd)");
    w3.alignTo(8);
    for ([_]f64{ 1.0, 0.5, 0.0 }) |v| w3.raw(&@as([8]u8, @bitCast(v)));
    const c = appearanceChange(try w3.bytes()).?.accent.?;
    try t.expectEqual(@as(u8, 255), c.r);
    try t.expectEqual(@as(u8, 128), c.g);
    try t.expectEqual(@as(u8, 0), c.b);
    // A value out of the range is no accent.
    var w4: dbus.Writer = .{ .gpa = t.allocator };
    defer w4.deinit();
    w4.string(appearance_ns);
    w4.string("accent-color");
    w4.variant("(ddd)");
    w4.alignTo(8);
    for ([_]f64{ -1.0, 0.5, 0.0 }) |v| w4.raw(&@as([8]u8, @bitCast(v)));
    try t.expectEqual(LookChange{ .accent = null }, appearanceChange(try w4.bytes()).?);
    var w5: dbus.Writer = .{ .gpa = t.allocator };
    defer w5.deinit();
    w5.string("org.gnome.desktop.interface");
    w5.string("enable-animations");
    w5.variant("b");
    w5.boolean(true);
    try t.expect(appearanceChange(try w5.bytes()) == null);
}

test "portal: SettingChanged of the contrast and of the size of text" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string(appearance_ns);
    w.string("contrast");
    w.variant("u");
    w.uint(1);
    try t.expectEqual(LookChange{ .contrast = true }, appearanceChange(try w.bytes()).?);
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    w2.string(appearance_ns);
    w2.string("contrast");
    w2.variant("v");
    w2.variant("u");
    w2.uint(0);
    try t.expectEqual(LookChange{ .contrast = false }, appearanceChange(try w2.bytes()).?);
    var w3: dbus.Writer = .{ .gpa = t.allocator };
    defer w3.deinit();
    w3.string(text_scale_ns);
    w3.string(text_scale_key);
    w3.variant("d");
    w3.alignTo(8);
    w3.raw(&@as([8]u8, @bitCast(@as(f64, 1.5))));
    try t.expectEqual(LookChange{ .text_scale = 1.5 }, appearanceChange(try w3.bytes()).?);
    // A factor of 0 is no size of text.
    var w4: dbus.Writer = .{ .gpa = t.allocator };
    defer w4.deinit();
    w4.string(text_scale_ns);
    w4.string(text_scale_key);
    w4.variant("d");
    w4.alignTo(8);
    w4.raw(&@as([8]u8, @bitCast(@as(f64, 0))));
    try t.expect(appearanceChange(try w4.bytes()) == null);
}

test "portal: the font keys of GNOME" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string(text_scale_ns);
    w.string("font-hinting");
    w.variant("s");
    w.string("slight");
    try t.expectEqual(LookChange{ .font = .{ .hinting = .slight } }, appearanceChange(try w.bytes()).?);
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    w2.string(text_scale_ns);
    w2.string("font-antialiasing");
    w2.variant("v");
    w2.variant("s");
    w2.string("rgba");
    const c = appearanceChange(try w2.bytes()).?;
    try t.expectEqual(LookChange{ .font = .{ .antialiasing = .rgba } }, c);
    // rgba with no order is rgb; with the order bgr it is bgr.
    try t.expectEqual(fr.Rgba.rgb, c.font.settings().rgba.?);
    const f = (FontLook{ .order = .bgr }).over(c.font);
    try t.expectEqual(fr.Rgba.bgr, f.settings().rgba.?);
    try t.expectEqual(@as(?bool, false), (FontLook{ .hinting = .none }).settings().hinting);
    try t.expectEqual(@as(?bool, false), (FontLook{ .antialiasing = .none }).settings().antialias);
    try t.expectEqual(fr.Settings{}, (FontLook{}).settings());
    var w3: dbus.Writer = .{ .gpa = t.allocator };
    defer w3.deinit();
    w3.string(text_scale_ns);
    w3.string("font-rgba-order");
    w3.variant("s");
    w3.string("diagonal");
    try t.expect(appearanceChange(try w3.bytes()) == null);
}

test "portal: the request path of a unique name" {
    var buf: [128]u8 = undefined;
    try t.expectEqualStrings("/org/freedesktop/portal/desktop/request/1_42/ztk1", try requestPath(&buf, ":1.42", "ztk1"));
}

test "portal: a file URI gives its decoded path" {
    const p = (try uriPath(t.allocator, "file:///data/a/My%20File.txt")).?;
    defer t.allocator.free(p);
    try t.expectEqualStrings("/data/a/My File.txt", p);
    try t.expect(try uriPath(t.allocator, "https://example.com/x") == null);
    try t.expect(try uriPath(t.allocator, "file://other/x") == null);
}

test "portal: a uri-list gives the paths of its files and its URIs as text" {
    const gpa = std.testing.allocator;
    const list = "# from a file manager\r\nfile:///tmp/a%20b.txt\r\nhttps://example.org/x\r\nfile://localhost/srv/c\r\nfile://other/d\r\n";
    const paths = try uriListPaths(gpa, list);
    defer gpa.free(paths);
    try std.testing.expectEqualStrings("/tmp/a b.txt\x00/srv/c", paths);
    const text = try uriListText(gpa, list);
    defer gpa.free(text);
    try std.testing.expectEqualStrings("file:///tmp/a%20b.txt\nhttps://example.org/x\nfile://localhost/srv/c\nfile://other/d", text);
    const spaced = try uriListPaths(gpa, "  file:///a\t\r\n \r\n\tfile:///b \r\n");
    defer gpa.free(spaced);
    try std.testing.expectEqualStrings("/a\x00/b", spaced);
    const bad = try uriListPaths(gpa, "file:///tmp/%00x%2\r\nfile:///tmp/%zz\r\nfile:///tmp/x%2\r\nfile:///ok%41\r\n");
    defer gpa.free(bad);
    try std.testing.expectEqualStrings("/okA", bad);
    const none = try uriListPaths(gpa, "https://example.org/\n");
    defer gpa.free(none);
    try std.testing.expectEqualStrings("", none);
}

test "portal: a path gives its file URI and back" {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(t.allocator);
    try appendFileUri(t.allocator, &out, "/data/a/My File%é.txt");
    try t.expectEqualStrings("file:///data/a/My%20File%25%C3%A9.txt", out.items);
    const p = (try uriPath(t.allocator, out.items)).?;
    defer t.allocator.free(p);
    try t.expectEqualStrings("/data/a/My File%é.txt", p);
}

/// A `Response` body: the response code, the URIs, and the filter name.
fn responseBody(w: *dbus.Writer, code: u32, uris: []const []const u8, filter: ?[]const u8) !void {
    w.uint(code);
    const a = w.beginArray(8);
    w.beginStruct();
    w.string("uris");
    w.variant("as");
    const ua = w.beginArray(4);
    for (uris) |u| w.string(u);
    w.endArray(ua);
    if (filter) |f| {
        w.beginStruct();
        w.string("current_filter");
        w.variant("(sa(us))");
        w.beginStruct();
        w.string(f);
        const pa = w.beginArray(8);
        w.beginStruct();
        w.uint(0);
        w.string("*.png");
        w.endArray(pa);
    }
    w.beginStruct();
    w.string("choices");
    w.variant("a(ss)");
    const ca = w.beginArray(8);
    w.endArray(ca);
    w.endArray(a);
}

test "portal: a response gives the paths and the filter" {
    const filters = [_]plat.FileDialog.Filter{ .{ .name = "Text", .patterns = &.{"*.txt"} }, .{ .name = "Images", .patterns = &.{"*.png"} } };
    const opts: plat.FileDialog = .{ .kind = .open, .multiple = true, .filters = &filters };
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    try responseBody(&w, 0, &.{ "file:///tmp/a.png", "file:///tmp/b%25.png" }, "Images");
    const res = (try readResponse(t.allocator, try w.bytes(), &opts)).?;
    defer res.deinit(t.allocator);
    try t.expectEqual(@as(usize, 2), res.paths.len);
    try t.expectEqualStrings("/tmp/a.png", res.paths[0]);
    try t.expectEqualStrings("/tmp/b%.png", res.paths[1]);
    try t.expectEqual(@as(?u32, 1), res.filter);
}

test "portal: a canceled dialog gives null, and a save adds the extension" {
    const opts: plat.FileDialog = .{ .kind = .save, .default_ext = "txt" };
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    try responseBody(&w, 1, &.{}, null);
    try t.expect(try readResponse(t.allocator, try w.bytes(), &opts) == null);
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    try responseBody(&w2, 0, &.{"file:///tmp/notes"}, null);
    const res = (try readResponse(t.allocator, try w2.bytes(), &opts)).?;
    defer res.deinit(t.allocator);
    try t.expectEqualStrings("/tmp/notes.txt", res.paths[0]);
}

test "portal: the options of an open have the filters and the folder" {
    const filters = [_]plat.FileDialog.Filter{.{ .name = "Text", .patterns = &.{ "*.txt", "*.md" } }};
    const opts: plat.FileDialog = .{ .kind = .open, .title = "Open", .initial_dir = "/tmp", .filters = &filters };
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    writeBody(&w, &opts, "", "ztk9");
    var r: dbus.Reader = .{ .data = try w.bytes() };
    try t.expectEqualStrings("", try r.string());
    try t.expectEqualStrings("Open", try r.string());
    var k: usize = 0;
    try r.skip("a{sv}", &k);
    try t.expectEqual(r.data.len, r.pos);
    // The keys in order.
    var r2: dbus.Reader = .{ .data = try w.bytes() };
    _ = try r2.string();
    _ = try r2.string();
    const end = try r2.beginArray(8);
    var keys: [8][]const u8 = undefined;
    var n: usize = 0;
    while (r2.pos < end) : (n += 1) {
        try r2.alignTo(8);
        keys[n] = try r2.string();
        var j: usize = 0;
        try r2.skip("v", &j);
    }
    try t.expectEqual(@as(usize, 5), n);
    try t.expectEqualStrings("handle_token", keys[0]);
    try t.expectEqualStrings("filters", keys[3]);
    try t.expectEqualStrings("current_folder", keys[4]);
}

/// The bus and the portal for the test: SASL, Hello, AddMatch, and an
/// OpenFile that answers with one file.
fn fakeBus(fd: i32) void {
    const linux = std.os.linux;
    var line: [256]u8 = undefined;
    var got: usize = 0;
    var ok_sent = false;
    // The client sends AUTH, gets OK, and sends BEGIN. Read one byte at a
    // time, so the first message stays in the socket.
    while (std.mem.indexOf(u8, line[0..got], "BEGIN\r\n") == null) {
        if (got == line.len) return;
        const rc = linux.read(fd, line[got..].ptr, 1);
        if (@as(isize, @bitCast(rc)) <= 0) return;
        got += rc;
        if (!ok_sent and std.mem.endsWith(u8, line[0..got], "\r\n")) {
            if (std.mem.indexOf(u8, line[0..got], "\x00AUTH EXTERNAL ") != 0) return;
            _ = linux.write(fd, "OK 0123456789abcdef\r\n", 21);
            ok_sent = true;
        }
    }
    var c: dbus.Conn = .{ .gpa = t.allocator, .fd = fd };
    while (true) {
        const m = c.read(2000) catch return;
        defer m.deinit(t.allocator);
        var w: dbus.Writer = .{ .gpa = t.allocator };
        defer w.deinit();
        if (std.mem.eql(u8, m.member, "Hello")) {
            w.string(":1.7");
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "s", .body = w.bytes() catch return }) catch return;
        } else if (std.mem.eql(u8, m.member, "AddMatch")) {
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial }) catch return;
        } else if (std.mem.eql(u8, m.member, "ReadOne")) {
            var r = m.reader();
            _ = r.string() catch return;
            const key = r.string() catch return;
            // The settings of a dark desktop with an orange accent, high
            // contrast, and text at 1.25.
            if (std.mem.eql(u8, key, "color-scheme") or std.mem.eql(u8, key, "contrast")) {
                w.variant("u");
                w.uint(1);
            } else if (std.mem.eql(u8, key, text_scale_key)) {
                w.variant("d");
                w.alignTo(8);
                w.raw(&@as([8]u8, @bitCast(@as(f64, 1.25))));
            } else {
                w.variant("(ddd)");
                w.alignTo(8);
                for ([_]f64{ 1.0, 0.5, 0.0 }) |v| w.raw(&@as([8]u8, @bitCast(v)));
            }
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "v", .body = w.bytes() catch return }) catch return;
            if (std.mem.eql(u8, key, text_scale_key)) return;
        } else if (std.mem.eql(u8, m.member, "OpenFile")) {
            const path = "/org/freedesktop/portal/desktop/request/1_7/ztk" ++ "";
            var pbuf: [128]u8 = undefined;
            const req = std.fmt.bufPrint(&pbuf, "{s}{d}", .{ path, token_counter }) catch return;
            w.string(req);
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "o", .body = w.bytes() catch return }) catch return;
            var b: dbus.Writer = .{ .gpa = t.allocator };
            defer b.deinit();
            responseBody(&b, 0, &.{"file:///srv/data/report%201.csv"}, null) catch return;
            _ = c.send(.{ .type = .signal, .path = req, .interface = "org.freedesktop.portal.Request", .member = "Response", .signature = "ua{sv}", .body = b.bytes() catch return }) catch return;
            return;
        }
    }
}

test "portal: an open over a fake bus gives the file of the response" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    const th = try std.Thread.spawn(.{}, fakeBus, .{fds[1]});
    defer {
        th.join();
        _ = linux.close(fds[1]);
    }
    const conn = try dbus.Conn.fromFd(t.allocator, fds[0]);
    defer conn.deinit();
    try t.expectEqualStrings(":1.7", conn.unique);
    const opts: plat.FileDialog = .{ .kind = .open, .title = "Open a report" };
    const res = (try fileDialog(t.allocator, conn, &opts, "", null)).?;
    defer res.deinit(t.allocator);
    try t.expectEqualStrings("/srv/data/report 1.csv", res.paths[0]);
}

test "portal: a read 600 ms after the start of the budget on a bus that answers" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    var b: dbus.Budget = .{};
    var ts: linux.timespec = .{ .sec = 0, .nsec = 600 * std.time.ns_per_ms };
    _ = linux.nanosleep(&ts, null);
    const th = try std.Thread.spawn(.{}, fakeBus, .{fds[1]});
    defer {
        th.join();
        _ = linux.close(fds[1]);
    }
    const end = b.begin() orelse return error.TestUnexpectedResult;
    const conn = try dbus.Conn.fromFdWith(t.allocator, fds[0], .{ .deadline_us = end });
    defer conn.deinit();
    conn.deadline_us = end;
    const look = appearance(t.allocator, conn) orelse return error.TestUnexpectedResult;
    b.finish(conn.timed_out);
    try t.expect(look.dark);
    try t.expect(!b.spent());
}

test "portal: the appearance over a fake bus has the scheme and the accent" {
    const linux = std.os.linux;
    var fds: [2]i32 = undefined;
    if (@as(isize, @bitCast(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds))) < 0) return error.SkipZigTest;
    const th = try std.Thread.spawn(.{}, fakeBus, .{fds[1]});
    defer {
        th.join();
        _ = linux.close(fds[1]);
    }
    const conn = try dbus.Conn.fromFd(t.allocator, fds[0]);
    defer conn.deinit();
    const look = appearance(t.allocator, conn).?;
    try t.expect(look.dark);
    try t.expectEqual(geom.Color{ .r = 255, .g = 128, .b = 0 }, look.accent.?);
    try t.expectEqual(@as(?bool, true), look.contrast);
    try t.expectEqual(@as(?f64, 1.25), look.text_scale);
}
