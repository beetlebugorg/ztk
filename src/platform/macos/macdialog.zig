//! The native dialogs of macOS: `NSOpenPanel` for an open and a folder,
//! `NSSavePanel` for a save, `NSAlert` for `tk_messageBox`, and
//! `NSColorPanel` for `tk_chooseColor`. The call blocks until the dialog
//! ends, as `tk_getOpenFile` needs. With a parent window, the panel is a
//! sheet of it: `beginSheetModalForWindow:completionHandler:` starts it,
//! `runModalForWindow:` runs until the completion handler stops the modal
//! loop, and the call returns. The handler is a global block of the block
//! ABI of clang, with no captured value.
//!
//! The filters of `-filetypes` become the allowed extensions of the
//! panel, the union of each filter. A pattern `*` or `*.*` allows each
//! file. A save with a default extension and no filter allows that
//! extension and others, so the panel adds it to a name with none.
//!
//! `NSFontPanel` for `tk fontchooser` does not block: as in Tk on macOS,
//! the panel stays open, and each change goes to the backend as an event.
//! A target object of the font manager takes `changeFont:` and
//! `changeAttributes:`. The font manager converts the current font with
//! each change, so the family, the size, the traits, the underline, and
//! the strikethrough follow the panel. A notification of the close of the
//! panel gives the close.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const nsapp = @import("nsapp.zig");
const plat = @import("../platform.zig");
const geom = @import("../../base/geom.zig");
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

/// NSModalResponseOK.
const response_ok: isize = 1;

// ---- The block of the completion handler ----

extern "c" var _NSConcreteGlobalBlock: anyopaque;

const BlockDescriptor = extern struct { reserved: c_ulong, size: c_ulong };
const Block = extern struct {
    isa: *anyopaque,
    flags: c_int,
    reserved: c_int,
    invoke: *const fn (*const Block, isize) callconv(.c) void,
    descriptor: *const BlockDescriptor,
};

/// BLOCK_IS_GLOBAL.
const block_is_global: c_int = 1 << 28;

fn onEnd(_: *const Block, response: isize) callconv(.c) void {
    objc.call(fn (Id, Sel, isize) callconv(.c) void, nsapp.get(), "stopModalWithCode:", .{response});
}

const end_descriptor: BlockDescriptor = .{ .reserved = 0, .size = @sizeOf(Block) };
var end_block: Block = undefined;

fn endBlock() *const Block {
    end_block = .{ .isa = &_NSConcreteGlobalBlock, .flags = block_is_global, .reserved = 0, .invoke = onEnd, .descriptor = &end_descriptor };
    return &end_block;
}

// ---- The filters ----

/// The extension of a pattern such as `*.txt` or `.txt`, or "" for a
/// pattern that allows each file, or null for a pattern with no plain
/// extension.
fn extensionOf(pattern: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, pattern, "*") or std.mem.eql(u8, pattern, "*.*")) return "";
    var p = pattern;
    if (std.mem.startsWith(u8, p, "*")) p = p[1..];
    if (!std.mem.startsWith(u8, p, ".") or p.len < 2) return null;
    const ext = p[1..];
    if (std.mem.indexOfAny(u8, ext, "*?[]/") != null) return null;
    return ext;
}

/// The allowed extensions of a dialog, or null to allow each file.
pub fn extensions(gpa: std.mem.Allocator, opts: *const plat.FileDialog) !?[][]const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    errdefer list.deinit(gpa);
    for (opts.filters) |f| for (f.patterns) |pat| {
        const ext = extensionOf(pat) orelse continue;
        if (ext.len == 0) {
            list.deinit(gpa);
            return null;
        }
        for (list.items) |x| {
            if (std.mem.eql(u8, x, ext)) break;
        } else try list.append(gpa, ext);
    };
    if (list.items.len == 0 and opts.kind == .save and opts.default_ext.len > 0)
        try list.append(gpa, std.mem.trimStart(u8, opts.default_ext, "."));
    if (list.items.len == 0) {
        list.deinit(gpa);
        return null;
    }
    return try list.toOwnedSlice(gpa);
}

// ---- The dialog ----

fn str(text: []const u8) Id {
    const s = objc.nsString(text);
    return objc.call(fn (Id, Sel) callconv(.c) Id, s, "autorelease", .{});
}

/// Runs the dialog. `parent` is the `NSWindow` of the parent, or null.
pub fn run(gpa: std.mem.Allocator, opts: *const plat.FileDialog, parent: ?Id) ?plat.FileDialogResult {
    const pool = objc.Pool.push();
    defer pool.pop();
    const panel = switch (opts.kind) {
        .save => objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSSavePanel").?, "savePanel", .{}),
        .open, .folder => objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSOpenPanel").?, "openPanel", .{}),
    };
    if (opts.kind != .save) {
        objc.call(fn (Id, Sel, bool) callconv(.c) void, panel, "setCanChooseFiles:", .{opts.kind == .open});
        objc.call(fn (Id, Sel, bool) callconv(.c) void, panel, "setCanChooseDirectories:", .{opts.kind == .folder});
        objc.call(fn (Id, Sel, bool) callconv(.c) void, panel, "setAllowsMultipleSelection:", .{opts.multiple and opts.kind == .open});
    }
    objc.call(fn (Id, Sel, bool) callconv(.c) void, panel, "setCanCreateDirectories:", .{true});
    if (opts.title.len > 0) {
        objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setTitle:", .{str(opts.title)});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setMessage:", .{str(opts.title)});
    }
    if (opts.initial_dir.len > 0) {
        const url = objc.call(fn (Class, Sel, Id, bool) callconv(.c) Id, objc.class("NSURL").?, "fileURLWithPath:isDirectory:", .{ str(opts.initial_dir), true });
        objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setDirectoryURL:", .{url});
    }
    if (opts.kind == .save and opts.initial_file.len > 0)
        objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setNameFieldStringValue:", .{str(opts.initial_file)});
    if (extensions(gpa, opts) catch null) |exts| {
        defer gpa.free(exts);
        const arr = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableArray").?, "array", .{});
        for (exts) |e| objc.call(fn (Id, Sel, Id) callconv(.c) void, arr, "addObject:", .{str(e)});
        // The list of extensions works on each macOS of the plan, with no
        // UniformTypeIdentifiers framework.
        objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setAllowedFileTypes:", .{arr});
        objc.call(fn (Id, Sel, bool) callconv(.c) void, panel, "setAllowsOtherFileTypes:", .{opts.kind == .save});
    }

    const app = nsapp.get();
    const response: isize = if (parent) |win| blk: {
        objc.call(fn (Id, Sel, Id, *const Block) callconv(.c) void, panel, "beginSheetModalForWindow:completionHandler:", .{ win, endBlock() });
        const r = objc.call(fn (Id, Sel, Id) callconv(.c) isize, app, "runModalForWindow:", .{panel});
        // An abort of the modal loop leaves the sheet open.
        if (objc.call(fn (Id, Sel) callconv(.c) ?Id, win, "attachedSheet", .{}) == panel)
            objc.call(fn (Id, Sel, Id) callconv(.c) void, win, "endSheet:", .{panel});
        break :blk r;
    } else objc.call(fn (Id, Sel) callconv(.c) isize, panel, "runModal", .{});
    if (response != response_ok) return null;

    var paths: std.ArrayList([]u8) = .empty;
    errdefer {
        for (paths.items) |p| gpa.free(p);
        paths.deinit(gpa);
    }
    if (opts.kind == .save) {
        const url = objc.call(fn (Id, Sel) callconv(.c) ?Id, panel, "URL", .{}) orelse return null;
        paths.append(gpa, pathOf(gpa, url) orelse return null) catch return null;
    } else {
        const urls = objc.call(fn (Id, Sel) callconv(.c) Id, panel, "URLs", .{});
        const n = objc.call(fn (Id, Sel) callconv(.c) usize, urls, "count", .{});
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const url = objc.call(fn (Id, Sel, usize) callconv(.c) Id, urls, "objectAtIndex:", .{i});
            const p = pathOf(gpa, url) orelse continue;
            paths.append(gpa, p) catch {
                gpa.free(p);
                return null;
            };
        }
    }
    if (paths.items.len == 0) return null;
    return .{ .paths = paths.toOwnedSlice(gpa) catch return null };
}

// ---- The message box ----

const Button = plat.MessageBox.Button;

/// The buttons of a box in the order of `addButtonWithTitle:`: the first
/// is the default of the Return key and is on the right. The default of
/// the box comes first, then the others in the order of Tk.
pub fn buttonOrder(opts: *const plat.MessageBox, out: *[3]Button) []const Button {
    const all: []const Button = switch (opts.buttons) {
        .ok => &.{.ok},
        .okcancel => &.{ .ok, .cancel },
        .yesno => &.{ .yes, .no },
        .yesnocancel => &.{ .yes, .no, .cancel },
        .retrycancel => &.{ .retry, .cancel },
        .abortretryignore => &.{ .abort, .retry, .ignore },
    };
    var n: usize = 0;
    for (all) |b| if (b == opts.default) {
        out[n] = b;
        n += 1;
    };
    if (n == 0) {
        out[0] = all[0];
        n = 1;
    }
    for (all) |b| if (b != out[0]) {
        out[n] = b;
        n += 1;
    };
    return out[0..n];
}

/// NSAlertFirstButtonReturn.
const first_button: isize = 1000;

/// Runs an alert to its end and gives the button. With a parent, the
/// alert is a sheet of it, as for the file dialogs.
pub fn messageBox(opts: *const plat.MessageBox, parent: ?Id) ?Button {
    const pool = objc.Pool.push();
    defer pool.pop();
    const alert = objc.call(fn (Id, Sel) callconv(.c) Id, objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSAlert").?, "alloc", .{}), "init", .{});
    defer objc.call(fn (Id, Sel) callconv(.c) void, alert, "release", .{});
    // NSAlertStyleWarning 0, Informational 1, Critical 2.
    const style: usize = switch (opts.icon) {
        .@"error" => 2,
        .warning => 0,
        .info, .question => 1,
    };
    objc.call(fn (Id, Sel, usize) callconv(.c) void, alert, "setAlertStyle:", .{style});
    objc.call(fn (Id, Sel, Id) callconv(.c) void, alert, "setMessageText:", .{str(if (opts.message.len > 0) opts.message else opts.title)});
    if (opts.detail.len > 0) objc.call(fn (Id, Sel, Id) callconv(.c) void, alert, "setInformativeText:", .{str(opts.detail)});
    var buf: [3]Button = undefined;
    const order = buttonOrder(opts, &buf);
    for (order) |b| _ = objc.call(fn (Id, Sel, Id) callconv(.c) Id, alert, "addButtonWithTitle:", .{str(b.label())});
    const window = objc.call(fn (Id, Sel) callconv(.c) Id, alert, "window", .{});
    if (opts.title.len > 0) objc.call(fn (Id, Sel, Id) callconv(.c) void, window, "setTitle:", .{str(opts.title)});
    const response: isize = if (parent) |win| blk: {
        objc.call(fn (Id, Sel, Id, *const Block) callconv(.c) void, alert, "beginSheetModalForWindow:completionHandler:", .{ win, endBlock() });
        const r = objc.call(fn (Id, Sel, Id) callconv(.c) isize, nsapp.get(), "runModalForWindow:", .{window});
        if (objc.call(fn (Id, Sel) callconv(.c) ?Id, win, "attachedSheet", .{}) == window)
            objc.call(fn (Id, Sel, Id) callconv(.c) void, win, "endSheet:", .{window});
        break :blk r;
    } else objc.call(fn (Id, Sel) callconv(.c) isize, alert, "runModal", .{});
    const i = response - first_button;
    if (i < 0 or i >= @as(isize, @intCast(order.len))) return null;
    return order[@intCast(i)];
}

// ---- The color panel ----

const NoteBlock = extern struct {
    isa: *anyopaque,
    flags: c_int,
    reserved: c_int,
    invoke: *const fn (*const NoteBlock, Id) callconv(.c) void,
    descriptor: *const BlockDescriptor,
};

fn onClose(_: *const NoteBlock, _: Id) callconv(.c) void {
    objc.call(fn (Id, Sel) callconv(.c) void, nsapp.get(), "stopModal", .{});
}

const note_descriptor: BlockDescriptor = .{ .reserved = 0, .size = @sizeOf(NoteBlock) };
var close_block: NoteBlock = undefined;

/// Runs the shared color panel as a modal window until it closes, and
/// gives its color in sRGB. The panel of macOS has no Cancel: its color
/// at the close is the answer, as Tk on macOS gives it.
pub fn colorDialog(opts: *const plat.ColorDialog) ?geom.Color {
    const pool = objc.Pool.push();
    defer pool.pop();
    const panel = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSColorPanel").?, "sharedColorPanel", .{});
    const c = opts.initial;
    const first = objc.call(fn (Class, Sel, f64, f64, f64, f64) callconv(.c) Id, objc.class("NSColor").?, "colorWithSRGBRed:green:blue:alpha:", .{
        @as(f64, @floatFromInt(c.r)) / 255.0, @as(f64, @floatFromInt(c.g)) / 255.0, @as(f64, @floatFromInt(c.b)) / 255.0, 1.0,
    });
    objc.call(fn (Id, Sel, bool) callconv(.c) void, panel, "setShowsAlpha:", .{false});
    objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setColor:", .{first});
    if (opts.title.len > 0) objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setTitle:", .{str(opts.title)});
    close_block = .{ .isa = &_NSConcreteGlobalBlock, .flags = block_is_global, .reserved = 0, .invoke = onClose, .descriptor = &note_descriptor };
    const center = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
    const observer = objc.call(fn (Id, Sel, Id, Id, ?Id, *const NoteBlock) callconv(.c) Id, center, "addObserverForName:object:queue:usingBlock:", .{ str("NSWindowWillCloseNotification"), panel, null, &close_block });
    defer objc.call(fn (Id, Sel, Id) callconv(.c) void, center, "removeObserver:", .{observer});
    objc.call(fn (Id, Sel, ?Id) callconv(.c) void, panel, "makeKeyAndOrderFront:", .{null});
    _ = objc.call(fn (Id, Sel, Id) callconv(.c) isize, nsapp.get(), "runModalForWindow:", .{panel});
    const chosen = objc.call(fn (Id, Sel) callconv(.c) Id, panel, "color", .{});
    const srgb = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSColorSpace").?, "sRGBColorSpace", .{});
    const rgb = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, chosen, "colorUsingColorSpace:", .{srgb}) orelse return null;
    const comp = struct {
        fn of(col: Id, sel: [*:0]const u8) u8 {
            const v = objc.call(fn (Id, Sel) callconv(.c) f64, col, sel, .{});
            return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255.0));
        }
    };
    return .{ .r = comp.of(rgb, "redComponent"), .g = comp.of(rgb, "greenComponent"), .b = comp.of(rgb, "blueComponent") };
}

// ---- The font panel ----

/// A choice of the user in the font panel, or its close. `family` lives
/// until the next change.
pub const PanelChange = struct {
    closed: bool = false,
    family: []const u8 = "",
    size: u16 = 0,
    bold: bool = false,
    italic: bool = false,
    underline: bool = false,
    overstrike: bool = false,
};

/// Where the changes of the panel go: the backend makes each one an
/// event.
pub const PanelSink = struct {
    ctx: *anyopaque,
    f: *const fn (ctx: *anyopaque, c: PanelChange) void,
};

/// The state of the panel while it shows: the font that the changes of
/// the panel convert, one at a time, and its effects.
var font_now: ?Id = null;
var font_underline = false;
var font_strike = false;
var panel_sink: ?PanelSink = null;
var panel_target: ?Id = null;
var panel_observer: ?Id = null;
var family_buf: [256]u8 = undefined;

/// NSBoldFontMask and NSItalicFontMask of NSFontManager.
const bold_mask: usize = 2;
const italic_mask: usize = 1;

fn fontManager() Id {
    return objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSFontManager").?, "sharedFontManager", .{});
}

/// Gives the font of the panel to the sink.
fn report() void {
    const sink = panel_sink orelse return;
    const f = font_now orelse return;
    const fam = objc.call(fn (Id, Sel) callconv(.c) ?Id, f, "familyName", .{}) orelse return;
    const name = objc.utf8(fam);
    const n = @min(name.len, family_buf.len);
    @memcpy(family_buf[0..n], name[0..n]);
    const traits = objc.call(fn (Id, Sel, Id) callconv(.c) usize, fontManager(), "traitsOfFont:", .{f});
    const pt = objc.call(fn (Id, Sel) callconv(.c) f64, f, "pointSize", .{});
    sink.f(sink.ctx, .{
        .family = family_buf[0..n],
        .size = @intFromFloat(std.math.clamp(@round(pt), 1, 999)),
        .bold = traits & bold_mask != 0,
        .italic = traits & italic_mask != 0,
        .underline = font_underline,
        .overstrike = font_strike,
    });
}

fn setFontNow(f: Id) void {
    _ = objc.call(fn (Id, Sel) callconv(.c) Id, f, "retain", .{});
    if (font_now) |old| objc.call(fn (Id, Sel) callconv(.c) void, old, "release", .{});
    font_now = f;
}

/// `changeFont:` of the target: the font manager converts the current
/// font with the last change of the panel, so each change adds to the
/// ones before it.
fn onChangeFont(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const cur = font_now orelse return;
    const next = objc.call(fn (Id, Sel, Id) callconv(.c) Id, sender, "convertFont:", .{cur});
    if (next == cur) return;
    setFontNow(next);
    report();
}

/// `changeAttributes:` of the target: the underline and the strikethrough
/// of the effects of the panel.
fn onChangeAttributes(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const NSNumber = objc.class("NSNumber").?;
    const dict = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSMutableDictionary").?, "dictionary", .{});
    const num = struct {
        fn of(cls: Class, v: bool) Id {
            return objc.call(fn (Class, Sel, isize) callconv(.c) Id, cls, "numberWithInteger:", .{@intFromBool(v)});
        }
    };
    objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, dict, "setObject:forKey:", .{ num.of(NSNumber, font_underline), str("NSUnderline") });
    objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, dict, "setObject:forKey:", .{ num.of(NSNumber, font_strike), str("NSStrikethrough") });
    const out = objc.call(fn (Id, Sel, Id) callconv(.c) Id, sender, "convertAttributes:", .{dict});
    const flag = struct {
        fn of(d: Id, key: []const u8) bool {
            const v = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, d, "objectForKey:", .{str(key)}) orelse return false;
            return objc.call(fn (Id, Sel) callconv(.c) isize, v, "integerValue", .{}) != 0;
        }
    };
    const u = flag.of(out, "NSUnderline");
    const k = flag.of(out, "NSStrikethrough");
    if (u == font_underline and k == font_strike) return;
    font_underline = u;
    font_strike = k;
    report();
}

fn fontTarget() Id {
    if (panel_target) |pt| return pt;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkFontPanelTarget").?;
    b.method("changeFont:", @ptrCast(&onChangeFont), "v@:@");
    b.method("changeAttributes:", @ptrCast(&onChangeAttributes), "v@:@");
    const cls = b.finish();
    const target = objc.call(fn (Id, Sel) callconv(.c) Id, objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{}), "init", .{});
    panel_target = target;
    return target;
}

/// The close of the panel by the user.
fn onPanelClose(_: *const NoteBlock, _: Id) callconv(.c) void {
    stopWatch();
    const sink = panel_sink orelse return;
    sink.f(sink.ctx, .{ .closed = true });
}

var panel_close_block: NoteBlock = undefined;

fn stopWatch() void {
    const o = panel_observer orelse return;
    const center = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
    objc.call(fn (Id, Sel, Id) callconv(.c) void, center, "removeObserver:", .{o});
    objc.call(fn (Id, Sel) callconv(.c) void, o, "release", .{});
    panel_observer = null;
}

/// Shows the shared font panel with the font of `opts`, as Tk on macOS
/// does: the call returns at once, and the panel stays open. Each change
/// of the user goes to `sink`, and a close by the user too. On an open
/// panel the call sets the font and the title.
pub fn fontPanelShow(opts: *const plat.FontDialog, sink: PanelSink) void {
    const pool = objc.Pool.push();
    defer pool.pop();
    panel_sink = sink;
    const mgr = fontManager();
    const ini = opts.initial;
    const size: f64 = @floatFromInt(ini.size);
    var traits: usize = 0;
    if (ini.bold) traits |= bold_mask;
    if (ini.italic) traits |= italic_mask;
    const first = objc.call(fn (Id, Sel, Id, usize, isize, f64) callconv(.c) ?Id, mgr, "fontWithFamily:traits:weight:size:", .{ str(ini.family), traits, 5, size }) orelse
        objc.call(fn (Class, Sel, f64) callconv(.c) Id, objc.class("NSFont").?, "systemFontOfSize:", .{size});
    setFontNow(first);
    font_underline = ini.underline;
    font_strike = ini.overstrike;
    objc.call(fn (Id, Sel, ?Id) callconv(.c) void, mgr, "setTarget:", .{fontTarget()});
    objc.call(fn (Id, Sel, Id, bool) callconv(.c) void, mgr, "setSelectedFont:isMultiple:", .{ first, false });
    const panel = objc.call(fn (Id, Sel, bool) callconv(.c) Id, mgr, "fontPanel:", .{true});
    if (opts.title.len > 0) objc.call(fn (Id, Sel, Id) callconv(.c) void, panel, "setTitle:", .{str(opts.title)});
    if (panel_observer == null) {
        panel_close_block = .{ .isa = &_NSConcreteGlobalBlock, .flags = block_is_global, .reserved = 0, .invoke = onPanelClose, .descriptor = &note_descriptor };
        const center = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
        const o = objc.call(fn (Id, Sel, Id, Id, ?Id, *const NoteBlock) callconv(.c) Id, center, "addObserverForName:object:queue:usingBlock:", .{ str("NSWindowWillCloseNotification"), panel, null, &panel_close_block });
        panel_observer = objc.call(fn (Id, Sel) callconv(.c) Id, o, "retain", .{});
    }
    objc.call(fn (Id, Sel, ?Id) callconv(.c) void, panel, "orderFront:", .{null});
}

/// Hides the font panel, with no close event: the caller knows.
pub fn fontPanelHide() void {
    const pool = objc.Pool.push();
    defer pool.pop();
    stopWatch();
    const mgr = fontManager();
    objc.call(fn (Id, Sel, ?Id) callconv(.c) void, mgr, "setTarget:", .{null});
    if (objc.call(fn (Id, Sel, bool) callconv(.c) ?Id, mgr, "fontPanel:", .{false})) |panel|
        objc.call(fn (Id, Sel, ?Id) callconv(.c) void, panel, "orderOut:", .{null});
}

fn pathOf(gpa: std.mem.Allocator, url: Id) ?[]u8 {
    const p = objc.call(fn (Id, Sel) callconv(.c) ?Id, url, "path", .{}) orelse return null;
    return gpa.dupe(u8, objc.utf8(p)) catch null;
}

const t = std.testing;

test "macdialog: the filters become the allowed extensions" {
    const F = plat.FileDialog.Filter;
    const filters = [_]F{
        .{ .name = "Text", .patterns = &.{ "*.txt", ".md" } },
        .{ .name = "Tcl", .patterns = &.{ "*.tcl", "*.txt", "Makefile" } },
    };
    const exts = (try extensions(t.allocator, &.{ .kind = .open, .filters = &filters })).?;
    defer t.allocator.free(exts);
    try t.expectEqual(@as(usize, 3), exts.len);
    try t.expectEqualStrings("txt", exts[0]);
    try t.expectEqualStrings("md", exts[1]);
    try t.expectEqualStrings("tcl", exts[2]);

    const all = [_]F{ .{ .name = "Tcl", .patterns = &.{"*.tcl"} }, .{ .name = "All", .patterns = &.{"*"} } };
    try t.expect((try extensions(t.allocator, &.{ .kind = .open, .filters = &all })) == null);
    try t.expect((try extensions(t.allocator, &.{ .kind = .open })) == null);

    const save = (try extensions(t.allocator, &.{ .kind = .save, .default_ext = ".csv" })).?;
    defer t.allocator.free(save);
    try t.expectEqualStrings("csv", save[0]);
    try t.expect(extensionOf("*.tar.*") == null);
}

test "macdialog: the buttons of a box, the default first" {
    var buf: [3]Button = undefined;
    const ync = buttonOrder(&.{ .buttons = .yesnocancel, .default = .no }, &buf);
    try t.expectEqualSlices(Button, &.{ .no, .yes, .cancel }, ync);
    const ok = buttonOrder(&.{ .buttons = .okcancel, .default = .ok }, &buf);
    try t.expectEqualSlices(Button, &.{ .ok, .cancel }, ok);
    // A default that the box does not have: the first of Tk.
    const ari = buttonOrder(&.{ .buttons = .abortretryignore, .default = .ok }, &buf);
    try t.expectEqualSlices(Button, &.{ .abort, .retry, .ignore }, ari);
}
