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
//! less-motion keys of GNOME and KDE, and the keys `color-scheme` and
//! `accent-color` of `org.freedesktop.appearance`, become values of the
//! backend. A `SettingChanged` signal gives the new value of one key.
//!
//! The title bar that the core draws follows the keys of GNOME for the
//! window manager (`wm_ns`): the order of the buttons (`button-layout`,
//! the names of the left end, a colon, and the names of the right end),
//! the font of the title, and the action of a double click, a middle
//! click, and a right click on the bar; and the time of a double click of
//! the mouse. These are the keys that libdecor 0.2.5 reads
//! (docs/references/libdecor.md).
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");
const geom = @import("../base/geom.zig");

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

/// The path of a `file://` URI, with each `%XX` decoded. Another scheme gives null.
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
        if (rest[i] == '%' and i + 2 < rest.len) {
            if (std.fmt.parseInt(u8, rest[i + 1 .. i + 3], 16)) |b| {
                try out.append(gpa, b);
                i += 2;
                continue;
            } else |_| {}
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

/// The dark scheme and the accent color of the portal. The value is null
/// when the portal has no `color-scheme` key.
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
    return look;
}

/// The appearance of the desktop: the scheme and the accent color.
pub const Look = struct { dark: bool = false, accent: ?geom.Color = null };

/// A change of the appearance in a `SettingChanged` signal.
pub const LookChange = union(enum) { dark: bool, accent: ?geom.Color };

/// The appearance change of a `SettingChanged` signal, or null for another
/// setting.
pub fn appearanceChange(body: []const u8) ?LookChange {
    var r: dbus.Reader = .{ .data = body };
    const ns = r.string() catch return null;
    const key = r.string() catch return null;
    if (!std.mem.eql(u8, ns, appearance_ns)) return null;
    if (std.mem.eql(u8, key, "color-scheme")) {
        const d = (schemeValue(&r) catch null) orelse return null;
        return .{ .dark = d };
    }
    if (std.mem.eql(u8, key, "accent-color")) return .{ .accent = accentValue(&r) catch null };
    return null;
}

/// The namespaces of the keys of the title bar.
pub const wm_ns = "org.gnome.desktop.wm.preferences";
pub const mouse_ns = "org.gnome.desktop.peripherals.mouse";

/// The buttons of a `button-layout` value such as `appmenu:minimize,close`.
/// The part before the colon is the left end, the part after it the right
/// end. ztk draws no app menu and no icon, so `appmenu` and `icon` take no
/// place; `spacer` is a gap of the side of a button. An unknown name is
/// skipped, and each end has at most 6 items. A value with no colon is
/// all at the left.
pub fn parseButtonLayout(text: []const u8) struct { left: plat.TitlebarPrefs.Side, right: plat.TitlebarPrefs.Side } {
    var sides: [2]plat.TitlebarPrefs.Side = .{ .{}, .{} };
    const colon = std.mem.indexOfScalar(u8, text, ':');
    const parts = [2][]const u8{ if (colon) |c| text[0..c] else text, if (colon) |c| text[c + 1 ..] else "" };
    for (parts, 0..) |part, i| {
        var it = std.mem.tokenizeScalar(u8, part, ',');
        while (it.next()) |raw| {
            const name = std.mem.trim(u8, raw, " ");
            const item: plat.TitlebarPrefs.Item = if (std.mem.eql(u8, name, "close"))
                .close
            else if (std.mem.eql(u8, name, "minimize"))
                .minimize
            else if (std.mem.eql(u8, name, "maximize"))
                .maximize
            else if (std.mem.eql(u8, name, "spacer"))
                .spacer
            else
                continue;
            const s = &sides[i];
            if (s.n == s.items.len) break;
            // A button shows once: a second one is skipped.
            if (item != .spacer and std.mem.indexOfScalar(plat.TitlebarPrefs.Item, sides[0].slice(), item) != null) continue;
            if (item != .spacer and std.mem.indexOfScalar(plat.TitlebarPrefs.Item, sides[1].slice(), item) != null) continue;
            s.items[s.n] = item;
            s.n += 1;
        }
    }
    return .{ .left = sides[0], .right = sides[1] };
}

/// The action of a value of `action-*-click-titlebar`. A maximize of one
/// direction toggles the maximized state, and `lower` and `toggle-shade`,
/// which xdg-shell does not have, do nothing.
pub fn parseAction(text: []const u8) plat.TitlebarPrefs.Action {
    if (std.mem.startsWith(u8, text, "toggle-maximize")) return .toggle_maximize;
    if (std.mem.eql(u8, text, "minimize")) return .minimize;
    if (std.mem.eql(u8, text, "menu")) return .menu;
    return .none;
}

/// Sets the font of the title from a Pango description such as
/// `Cantarell Bold 11`: the words of a weight or a style at the end, the
/// size in points last, and the family before them. False for a value
/// with no family.
pub fn parseFont(text: []const u8, p: *plat.TitlebarPrefs) bool {
    var words: [16][]const u8 = undefined;
    var n: usize = 0;
    var it = std.mem.tokenizeScalar(u8, text, ' ');
    while (it.next()) |word| {
        if (n == words.len) return false;
        words[n] = word;
        n += 1;
    }
    var points: f32 = 0;
    if (n > 0) if (std.fmt.parseFloat(f32, words[n - 1])) |v| {
        if (v > 0 and v < 200) points = v;
        n -= 1;
    } else |_| {};
    var weight: u16 = 400;
    var italic = false;
    while (n > 0) {
        const word = words[n - 1];
        const ws = [_]struct { []const u8, u16 }{
            .{ "Thin", 100 },      .{ "Ultra-Light", 200 }, .{ "Light", 300 },       .{ "Book", 400 },
            .{ "Regular", 400 },   .{ "Medium", 500 },      .{ "Semi-Bold", 600 },   .{ "SemiBold", 600 },
            .{ "Bold", 700 },      .{ "Ultra-Bold", 800 },  .{ "Heavy", 900 },       .{ "Black", 900 },
        };
        const w = for (ws) |x| {
            if (std.ascii.eqlIgnoreCase(word, x[0])) break x[1];
        } else null;
        if (w) |v| {
            weight = v;
        } else if (std.ascii.eqlIgnoreCase(word, "Italic") or std.ascii.eqlIgnoreCase(word, "Oblique")) {
            italic = true;
        } else break;
        n -= 1;
    }
    if (n == 0) return false;
    const family = std.mem.trim(u8, text[0 .. @intFromPtr(words[n - 1].ptr) - @intFromPtr(text.ptr) + words[n - 1].len], " ");
    if (family.len > p.font_family.len) return false;
    @memcpy(p.font_family[0..family.len], family);
    p.font_family_len = @intCast(family.len);
    p.font_points = points;
    p.font_weight = weight;
    p.font_italic = italic;
    return true;
}

/// Sets one key of the title bar in `p` from a setting body at its
/// value. False for a key that the title bar does not read.
pub fn applyTitlebarKey(ns: []const u8, key: []const u8, r: *dbus.Reader, p: *plat.TitlebarPrefs) bool {
    if (std.mem.eql(u8, ns, mouse_ns)) {
        if (!std.mem.eql(u8, key, "double-click")) return false;
        const sig = settingSig(r) catch return false;
        if (!std.mem.eql(u8, sig, "i")) return false;
        const v: i32 = @bitCast(r.uint() catch return false);
        if (v > 0 and v < 5000) p.double_ms = @intCast(v);
        return true;
    }
    if (!std.mem.eql(u8, ns, wm_ns)) return false;
    const known = [_][]const u8{ "button-layout", "titlebar-font", "action-double-click-titlebar", "action-middle-click-titlebar", "action-right-click-titlebar" };
    for (known) |k| {
        if (!std.mem.eql(u8, key, k)) continue;
        const sig = settingSig(r) catch return false;
        if (!std.mem.eql(u8, sig, "s")) return false;
        const v = r.string() catch return false;
        if (std.mem.eql(u8, key, "button-layout")) {
            const l = parseButtonLayout(v);
            p.left = l.left;
            p.right = l.right;
        } else if (std.mem.eql(u8, key, "titlebar-font")) {
            if (!parseFont(v, p)) p.font_family_len = 0;
        } else if (std.mem.eql(u8, key, "action-double-click-titlebar")) {
            p.double_click = parseAction(v);
        } else if (std.mem.eql(u8, key, "action-middle-click-titlebar")) {
            p.middle_click = parseAction(v);
        } else {
            p.right_click = parseAction(v);
        }
        return true;
    }
    return false;
}

/// The preferences of the title bar from the portal. A key that the
/// portal does not have keeps its default.
pub fn titlebarPrefs(gpa: std.mem.Allocator, conn: *dbus.Conn) plat.TitlebarPrefs {
    var p: plat.TitlebarPrefs = .{};
    const keys = [_][2][]const u8{
        .{ wm_ns, "button-layout" },                .{ wm_ns, "titlebar-font" },
        .{ wm_ns, "action-double-click-titlebar" }, .{ wm_ns, "action-middle-click-titlebar" },
        .{ wm_ns, "action-right-click-titlebar" },  .{ mouse_ns, "double-click" },
    };
    for (keys) |k| {
        const m = readSetting(gpa, conn, k[0], k[1]) orelse continue;
        defer m.deinit(gpa);
        var r = m.reader();
        _ = applyTitlebarKey(k[0], k[1], &r, &p);
    }
    return p;
}

/// Sets the key of a `SettingChanged` signal in `p`. False for a key that
/// the title bar does not read.
pub fn titlebarChange(body: []const u8, p: *plat.TitlebarPrefs) bool {
    var r: dbus.Reader = .{ .data = body };
    const ns = r.string() catch return false;
    const key = r.string() catch return false;
    return applyTitlebarKey(ns, key, &r, p);
}

const t = std.testing;

test "portal: the button layout of GNOME" {
    const I = plat.TitlebarPrefs.Item;
    const a = parseButtonLayout(":close");
    try t.expectEqual(@as(u8, 0), a.left.n);
    try t.expectEqualSlices(I, &.{.close}, a.right.slice());
    const b = parseButtonLayout("close,minimize:");
    try t.expectEqualSlices(I, &.{ .close, .minimize }, b.left.slice());
    try t.expectEqual(@as(u8, 0), b.right.n);
    // appmenu takes no place.
    const c = parseButtonLayout("appmenu:minimize,maximize,close");
    try t.expectEqual(@as(u8, 0), c.left.n);
    try t.expectEqualSlices(I, &.{ .minimize, .maximize, .close }, c.right.slice());
    const e = parseButtonLayout("");
    try t.expectEqual(@as(u8, 0), e.left.n + e.right.n);
    // Unknown names and a second close are skipped; a spacer stays.
    const d = parseButtonLayout("bogus,close:spacer,close,maximize,shade");
    try t.expectEqualSlices(I, &.{.close}, d.left.slice());
    try t.expectEqualSlices(I, &.{ .spacer, .maximize }, d.right.slice());
    // More than 6 items: the rest is skipped.
    const f = parseButtonLayout(":spacer,spacer,spacer,spacer,spacer,spacer,close");
    try t.expectEqual(@as(u8, 6), f.right.n);
}

test "portal: the actions and the font of the title bar" {
    try t.expectEqual(plat.TitlebarPrefs.Action.toggle_maximize, parseAction("toggle-maximize-vertically"));
    try t.expectEqual(plat.TitlebarPrefs.Action.menu, parseAction("menu"));
    try t.expectEqual(plat.TitlebarPrefs.Action.none, parseAction("lower"));
    var p: plat.TitlebarPrefs = .{};
    try t.expect(parseFont("Cantarell Bold 11", &p));
    try t.expectEqualStrings("Cantarell", p.family());
    try t.expectEqual(@as(f32, 11), p.font_points);
    try t.expectEqual(@as(u16, 700), p.font_weight);
    try t.expect(parseFont("DejaVu Sans Semi-Bold Italic 10.5", &p));
    try t.expectEqualStrings("DejaVu Sans", p.family());
    try t.expect(p.font_italic and p.font_weight == 600 and p.font_points == 10.5);
    try t.expect(!parseFont("Bold 11", &p));
}

test "portal: SettingChanged of the keys of the title bar" {
    var p: plat.TitlebarPrefs = .{};
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    w.string(wm_ns);
    w.string("button-layout");
    w.variant("s");
    w.string("close:");
    try t.expect(titlebarChange(try w.bytes(), &p));
    try t.expectEqualSlices(plat.TitlebarPrefs.Item, &.{.close}, p.left.slice());
    try t.expectEqual(@as(u8, 0), p.right.n);
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    w2.string(mouse_ns);
    w2.string("double-click");
    w2.variant("v");
    w2.variant("i");
    w2.int(250);
    try t.expect(titlebarChange(try w2.bytes(), &p));
    try t.expectEqual(@as(u32, 250), p.double_ms);
    var w3: dbus.Writer = .{ .gpa = t.allocator };
    defer w3.deinit();
    w3.string(appearance_ns);
    w3.string("color-scheme");
    w3.variant("u");
    w3.uint(1);
    try t.expect(!titlebarChange(try w3.bytes(), &p));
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
            // The settings of a dark desktop with an orange accent.
            var r = m.reader();
            _ = r.string() catch return;
            const key = r.string() catch return;
            if (std.mem.eql(u8, key, "color-scheme")) {
                w.variant("u");
                w.uint(1);
            } else {
                w.variant("(ddd)");
                w.alignTo(8);
                for ([_]f64{ 1.0, 0.5, 0.0 }) |v| w.raw(&@as([8]u8, @bitCast(v)));
            }
            _ = c.send(.{ .type = .method_return, .reply_serial = m.serial, .signature = "v", .body = w.bytes() catch return }) catch return;
            if (std.mem.eql(u8, key, "accent-color")) return;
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
}
