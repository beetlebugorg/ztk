//! The embedded windows and images of a `text` widget: the subcommands
//! `window` and `image`, their options, and the text widget as the
//! geometry manager of its embedded windows.
//!
//! Each embed has one character of the buffer, U+FFFC, at its position,
//! so an embed has one unit of index space as `text.n` gives. The list
//! of embeds keeps the position of each one. An insert at or before an
//! embed moves it by the new text, and a delete of the range of an embed
//! removes the embed and deletes its window. `get` and the undo stack
//! leave out the characters of the embeds.
//!
//! The layout gives the character of an embed the width of its window
//! or image with `-padx` on each side, and the height with `-pady` above
//! and below. `-align` places the box in the display line: `baseline`
//! puts its bottom on the baseline, so it adds to the ascent, and `top`,
//! `center`, and `bottom` add the height that the box needs past the
//! text below the line, above it, or on both sides. The paint draws an
//! image in its box. `arrange` gives each window the box of its
//! character in the window of the widget, and unmaps a window outside
//! the content or in elided text. `-create` runs in an idle call when
//! the embed has no window, and the result is the window of the embed.
//!
//! The peers of a text share the list of embeds. The window of an embed
//! shows in the peer that set it (`owner`), and the other peers keep its
//! space.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const layout = @import("../layout.zig");
const bind = @import("../bind.zig");
const buffer = @import("../text_widget/buffer.zig");
const text = @import("text.zig");
const textview = @import("textview.zig");
const tl = @import("textlayout.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;

/// The character of an embed in the buffer: U+FFFC, the object replacement character.
pub const char = "\u{FFFC}";
pub const codepoint: u21 = 0xFFFC;

pub const Kind = enum { window, image };

/// The values of `-align`, in the order of the message of `wish`.
pub const Align = enum { baseline, bottom, center, top };
const align_words = [_][]const u8{ "baseline", "bottom", "center", "top" };

const Opt = enum { valign, create, padx, pady, stretch, window, image, name };
const window_opts = [_]Opt{ .valign, .create, .padx, .pady, .stretch, .window };
const image_opts = [_]Opt{ .valign, .padx, .pady, .image, .name };

pub const Embed = struct {
    kind: Kind,
    pos: Pos,
    /// The name of an image embed in the widget: `-name` or `-image`,
    /// with `#n` when the name is in use. Owned.
    id: []u8 = &.{},
    valign: Align = .center,
    padx: i32 = 0,
    pady: i32 = 0,
    /// The texts of `-padx` and `-pady` with Tcl 9, which gives `1.5` and
    /// `1c` back as the script gave them. An unset one reads as empty, as
    /// in Tk 9.1 (textImage.test 1.16, textWind.test 2.17). Owned.
    pad_text: [2][]u8 = .{ &.{}, &.{} },
    stretch: bool = false,
    /// The texts of `-create`, `-image`, and `-name`. Owned.
    create: []u8 = &.{},
    /// The value of `-create` when it has a command value of ztcl.
    create_held: ?Value = null,
    image: []u8 = &.{},
    name: []u8 = &.{},
    /// The window of the embed in each peer that has one, or that ran
    /// `-create` for it: `-window` belongs to one peer, and `-create` runs
    /// in each peer.
    clients: std.ArrayListUnmanaged(Client) = .empty,

    fn free(e: *Embed, app: *@import("../app.zig").App) void {
        const gpa = app.gpa;
        if (e.create_held) |v| app.it.release(v);
        e.clients.deinit(gpa);
        gpa.free(e.id);
        gpa.free(e.create);
        gpa.free(e.image);
        gpa.free(e.name);
        for (e.pad_text) |t| gpa.free(t);
        gpa.destroy(e);
    }
};

/// The window of an embed in one peer.
pub const Client = struct {
    peer: *Widget,
    win: ?*Widget = null,
    /// True after `-create` ran in the peer with no window.
    created: bool = false,
    /// True after a second run of `-create` that failed.
    retried: bool = false,
};

/// The client of the peer `w`, or null.
fn clientOf(e: *const Embed, w: *const Widget) ?*Client {
    for (e.clients.items) |*c| if (c.peer == w) return c;
    return null;
}

/// The client of the peer `w`, new when it has none.
fn clientFor(e: *Embed, w: *Widget) !*Client {
    if (clientOf(e, w)) |c| return c;
    try e.clients.append(w.app.gpa, .{ .peer = w });
    return &e.clients.items[e.clients.items.len - 1];
}

/// The window of the embed in the peer `w`.
pub fn winOf(e: *const Embed, w: *const Widget) ?*Widget {
    const c = clientOf(e, w) orelse return null;
    return c.win;
}

fn optName(o: Opt) []const u8 {
    return switch (o) {
        .valign => "-align",
        .create => "-create",
        .padx => "-padx",
        .pady => "-pady",
        .stretch => "-stretch",
        .window => "-window",
        .image => "-image",
        .name => "-name",
    };
}

fn optDefault(o: Opt) []const u8 {
    return switch (o) {
        .valign => "center",
        .padx, .pady, .stretch => "0",
        else => "",
    };
}

fn optValue(a: std.mem.Allocator, w: *const Widget, e: *const Embed, o: Opt) ![]const u8 {
    return switch (o) {
        .valign => align_words[@backingInt(e.valign)],
        .create => e.create,
        .padx => if (w.app.it.tcl9()) e.pad_text[0] else try std.fmt.allocPrint(a, "{d}", .{e.padx}),
        .pady => if (w.app.it.tcl9()) e.pad_text[1] else try std.fmt.allocPrint(a, "{d}", .{e.pady}),
        .stretch => if (e.stretch) "1" else "0",
        .window => if (winOf(e, w)) |c| c.path else "",
        .image => e.image,
        .name => e.name,
    };
}

fn optsOf(k: Kind) []const Opt {
    return if (k == .window) &window_opts else &image_opts;
}

fn findOpt(it: *ztcl.Interp, k: Kind, s: []const u8) ztcl.Error!Opt {
    for (optsOf(k)) |o| if (std.mem.eql(u8, optName(o), s)) return o;
    var hit: ?Opt = null;
    var n: usize = 0;
    if (s.len > 1) for (optsOf(k)) |o| if (std.mem.startsWith(u8, optName(o), s)) {
        hit = o;
        n += 1;
    };
    if (n == 1) return hit.?;
    return it.fail("unknown option \"{s}\"", .{s});
}

// ---- The list of embeds ----

/// True when the text `w` has an embed of the image `name`.
pub fn usesImage(w: *Widget, name: []const u8) bool {
    if (!text.isText(w) or w.data == null) return false;
    for (text.data(w).embeds.items) |e| if (e.kind == .image and std.mem.eql(u8, e.image, name)) return true;
    return false;
}

/// The embed at a position, or null.
pub fn at(w: *const Widget, p: Pos) ?*Embed {
    for (text.data(w).embeds.items) |e| if (e.pos.eql(p)) return e;
    return null;
}

/// True when the character at `p` is the character of an embed.
pub fn isEmbed(w: *const Widget, p: Pos) bool {
    if (text.data(w).embeds.items.len == 0) return false;
    return at(w, p) != null;
}

/// The position of an embedded window by its path, or of an image by its name.
pub fn named(w: *const Widget, name: []const u8) ?Pos {
    for (text.data(w).embeds.items) |e| switch (e.kind) {
        .window => if (winOf(e, w)) |c| if (std.mem.eql(u8, c.path, name)) return e.pos,
        .image => if (std.mem.eql(u8, e.id, name)) return e.pos,
    };
    return null;
}

/// Moves the embeds at or after `p` past the text from `p` to `e`.
pub fn shiftInsert(w: *Widget, p: Pos, e: Pos) void {
    for (text.data(w).embeds.items) |x| if (!x.pos.lt(p)) {
        x.pos = buffer.shiftInsert(x.pos, p, e);
    };
}

/// Removes the embeds from `a` to `z`, before the delete of the range.
/// Their windows, of each peer, go in `gone`: the caller destroys them
/// after the delete, because a Destroy binding is a script.
pub fn deleteIn(w: *Widget, a: Pos, z: Pos, gone: *std.ArrayList(*Widget)) void {
    const d = text.data(w);
    var i: usize = 0;
    while (i < d.embeds.items.len) {
        const e = d.embeds.items[i];
        if (!e.pos.lt(a) and e.pos.lt(z)) {
            _ = d.embeds.orderedRemove(i);
            for (e.clients.items) |cl| if (cl.win) |c| {
                unmanage(c);
                gone.append(w.app.gpa, c) catch {};
            };
            e.free(w.app);
            continue;
        }
        i += 1;
    }
}

/// Moves the embeds after a delete from `a` to `z`.
pub fn shiftDelete(w: *Widget, a: Pos, z: Pos) void {
    for (text.data(w).embeds.items) |x| x.pos = buffer.shiftDelete(x.pos, a, z);
}

/// Frees the embeds with the last peer of a text, or else drops the
/// clients of `w`.
pub fn deinit(w: *Widget, last: bool) void {
    const d = text.viewData(w);
    for (d.embeds.items) |e| {
        if (last) {
            for (e.clients.items) |cl| if (cl.win) |c| unmanage(c);
            e.free(w.app);
        } else if (clientOf(e, w)) |cl| {
            if (cl.win) |c| unmanage(c);
            _ = e.clients.swapRemove(cl - e.clients.items.ptr);
        }
    }
    if (last) d.embeds.deinit(w.app.gpa);
    if (d.create_idle) |id| _ = w.app.loop.cancel(id);
    d.create_idle = null;
}

/// Adds the text from `a` to `z` to `out`, without the characters of the embeds.
pub fn getText(w: *Widget, a: Pos, z: Pos, out: *std.ArrayList(u8), gpa: std.mem.Allocator) !void {
    const d = text.data(w);
    var from = a;
    // The embeds in the range, in the order of the positions.
    var cuts: std.ArrayList(Pos) = .empty;
    defer cuts.deinit(gpa);
    for (d.embeds.items) |e| if (!e.pos.lt(a) and e.pos.lt(z)) try cuts.append(gpa, e.pos);
    sort.stable(Pos, cuts.items, {}, struct {
        fn f(_: void, x: Pos, y: Pos) bool {
            return x.lt(y);
        }
    }.f);
    for (cuts.items) |c| {
        if (from.lt(c)) try d.buf.get(from, c, out, gpa);
        from = d.buf.forward(c, 1);
    }
    if (from.lt(z)) try d.buf.get(from, z, out, gpa);
}

// ---- The size and the box ----

/// The size of the window or the image of an embed, with no padding.
pub fn contentSize(w: *Widget, e: *const Embed) geom.Size {
    switch (e.kind) {
        .window => {
            const c = winOf(e, w) orelse return .{};
            // A window out of view has had no layout pass yet: its size
            // comes from its options now, as `winfo reqheight` gives it.
            if (c.dirty.measure) {
                w.app.ensureStyle(c);
                layout.measureNow(c);
            }
            return .{ .w = c.req.w, .h = c.req.h };
        },
        .image => {
            const ph = w.app.images.find(e.image) orelse return .{};
            return .{ .w = @intCast(ph.logicalWidth()), .h = @intCast(ph.logicalHeight()) };
        },
    }
}

/// The box of an embed in its display line, from the left of the content
/// and the top of the display line.
pub fn box(w: *Widget, e: *const Embed, dl: tl.DLine, pc: tl.Piece) geom.Rect {
    const s = contentSize(w, e);
    var h = s.h;
    // With `-stretch`, a window reaches from the pad at the top of the line
    // to the pad at the bottom, or to the baseline with `-align baseline`.
    const stretch = e.kind == .window and e.stretch;
    if (stretch) h = @max(if (e.valign == .baseline) dl.ascent - e.pady else dl.h - 2 * e.pady, h);
    // With `-align baseline` the bottom of the embed is on the baseline,
    // and its pad at the bottom goes below it, as in Tk.
    const y: i32 = switch (e.valign) {
        .top => e.pady,
        .bottom => dl.h - h - e.pady,
        .center => @divTrunc(dl.h - h, 2),
        .baseline => dl.ascent - h,
    };
    return .{ .x = pc.x + e.padx, .y = if (stretch) e.pady else y, .w = s.w, .h = h };
}

// ---- The subcommands ----

/// `window` and `image`.
pub fn cmdEmbed(w: *Widget, it: *ztcl.Interp, argv: []const Value, kind: Kind) ztcl.Error!Value {
    const word = if (kind == .window) "window" else "image";
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} option ?arg ...?\"", .{ w.path, word });
    const sub = try it.str(argv[2]);
    const subs = [_][]const u8{ "cget", "configure", "create", "names" };
    const which = text.unique(&subs, sub) orelse {
        // A start of more than one subcommand is ambiguous.
        var many = false;
        for (subs) |n| many = many or std.mem.startsWith(u8, n, sub);
        const bad = if (many) "ambiguous" else "bad";
        if (kind == .window) return options.failCode(it, "TCL LOOKUP INDEX {window option}", sub, "{s} window option \"{s}\": must be cget, configure, create, or names", .{ bad, sub });
        return options.failCode(it, "TCL LOOKUP INDEX option", sub, "{s} option \"{s}\": must be cget, configure, create, or names", .{ bad, sub });
    };
    const a = it.alloc();
    switch (which) {
        0 => {
            if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} cget index option\"", .{ w.path, word });
            const e = try embedAt(w, it, argv[3], kind);
            const o = try findOpt(it, kind, try it.str(argv[4]));
            return optTyped(w, e, o);
        },
        1 => {
            if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} configure index ?-option value ...?\"", .{ w.path, word });
            const e = try embedAt(w, it, argv[3], kind);
            if (argv.len == 4) {
                var out: std.ArrayList(Value) = .empty;
                for (optsOf(kind)) |o| try out.append(a, try optList(a, w, e, o));
                return try ztcl.value.newList(a, out.items);
            }
            if (argv.len == 5) return try optList(a, w, e, try findOpt(it, kind, try it.str(argv[4])));
            try apply(w, it, e, argv[4..]);
            text.repaintView(w);
            return Value.empty;
        },
        2 => {
            if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} create index ?-option value ...?\"", .{ w.path, word });
            return try create(w, it, argv[3], argv[4..], kind);
        },
        else => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} names\"", .{ w.path, word });
            var out: std.ArrayList(Value) = .empty;
            for (text.data(w).embeds.items) |e| if (e.kind == kind) switch (kind) {
                .window => if (winOf(e, w)) |c| try out.append(a, .{ .str = c.path }),
                .image => try out.append(a, .{ .str = e.id }),
            };
            return try ztcl.value.newList(a, out.items);
        },
    }
}

/// The value of an option as Tk gives it: a number for `-padx`, `-pady`,
/// and `-stretch`, and else text (ztk#2515).
fn optTyped(w: *const Widget, e: *const Embed, o: Opt) ztcl.Error!Value {
    const it = w.app.it;
    const t = try it.alloc().dupe(u8, try optValue(it.alloc(), w, e, o));
    return switch (o) {
        .padx, .pady, .stretch => try options.typed(it, .pixels, t) orelse .{ .str = t },
        else => .{ .str = t },
    };
}

fn optList(a: std.mem.Allocator, w: *const Widget, e: *const Embed, o: Opt) !Value {
    const vals = [_]Value{ .{ .str = optName(o) }, Value.empty, Value.empty, .{ .str = optDefault(o) }, try optTyped(w, e, o) };
    return try ztcl.value.newList(a, &vals);
}

fn embedAt(w: *Widget, it: *ztcl.Interp, v: Value, kind: Kind) ztcl.Error!*Embed {
    const p = try text.getIndex(w, it, v);
    if (at(w, p)) |e| if (e.kind == kind) return e;
    return it.fail("no embedded {s} at index \"{s}\"", .{ if (kind == .window) "window" else "image", try it.str(v) });
}

/// Parsed values of an option list, checked before any change.
const Pending = struct {
    valign: ?Align = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
    pad_text: [2]?[]const u8 = .{ null, null },
    stretch: ?bool = null,
    create: ?[]const u8 = null,
    window: ?[]const u8 = null,
    image: ?[]const u8 = null,
    name: ?[]const u8 = null,
    create_held: ?Value = null,
};

fn parse(w: *Widget, it: *ztcl.Interp, kind: Kind, pairs: []const Value) ztcl.Error!Pending {
    var p: Pending = .{};
    var i: usize = 0;
    while (i < pairs.len) : (i += 2) {
        const name = try it.str(pairs[i]);
        const o = try findOpt(it, kind, name);
        if (i + 1 >= pairs.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = try it.str(pairs[i + 1]);
        switch (o) {
            .valign => p.valign = @fromBackingInt(@intCast(text.unique(&align_words, v) orelse return it.fail("bad align \"{s}\": must be baseline, bottom, center, or top", .{v}))),
            .padx, .pady => {
                const px = options.parsePixels(v, w.app.scaling) orelse return options.failPixels(it, null, v, false);
                if (o == .padx) p.padx = px else p.pady = px;
                p.pad_text[if (o == .padx) 0 else 1] = v;
            },
            .stretch => p.stretch = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v}),
            .create => {
                p.create = v;
                p.create_held = if (it.holdsCommandValue(pairs[i + 1])) pairs[i + 1] else null;
            },
            .window => {
                if (v.len > 0) {
                    const c = w.app.find(v) orelse return options.badWindow(it, v);
                    if (c == w or c.isToplevel() or !inside(w, c)) return it.fail("can't embed {s} in {s}", .{ v, w.path });
                }
                p.window = v;
            },
            .image => {
                if (v.len > 0 and w.app.images.find(v) == null) return options.failCode(it, "TK LOOKUP IMAGE", v, "image \"{s}\" {s}", .{ v, options.notExist(it) });
                p.image = v;
            },
            .name => p.name = v,
        }
    }
    return p;
}

/// True when the parent of `c` is the text widget or an ancestor of it.
fn inside(w: *const Widget, c: *const Widget) bool {
    const parent = c.parent orelse return false;
    var x: ?*const Widget = w;
    while (x) |y| : (x = y.parent) {
        if (y == parent) return true;
    }
    return false;
}

fn setText(gpa: std.mem.Allocator, slot: *[]u8, v: []const u8) !void {
    const copy = try gpa.dupe(u8, v);
    gpa.free(slot.*);
    slot.* = copy;
}

fn apply(w: *Widget, it: *ztcl.Interp, e: *Embed, pairs: []const Value) ztcl.Error!void {
    const p = try parse(w, it, e.kind, pairs);
    try store(w, e, p);
}

fn store(w: *Widget, e: *Embed, p: Pending) ztcl.Error!void {
    const gpa = w.app.gpa;
    if (p.valign) |v| e.valign = v;
    if (p.padx) |v| e.padx = v;
    if (p.pady) |v| e.pady = v;
    for (p.pad_text, &e.pad_text) |given, *slot| if (given) |v| setText(gpa, slot, v) catch return error.OutOfMemory;
    if (p.stretch) |v| e.stretch = v;
    if (p.create) |v| {
        setText(gpa, &e.create, v) catch return error.OutOfMemory;
        if (p.create_held) |x| try w.app.it.hold(x);
        if (e.create_held) |x| w.app.it.release(x);
        e.create_held = p.create_held;
        for (e.clients.items) |*cl| {
            cl.created = false;
            cl.retried = false;
        }
    }
    if (p.image) |v| setText(gpa, &e.image, v) catch return error.OutOfMemory;
    if (p.name) |v| setText(gpa, &e.name, v) catch return error.OutOfMemory;
    if (p.window) |v| {
        try setWindow(w, e, v);
        // The Unmap binding of the old window can delete the embed.
        if (!w.live() or std.mem.indexOfScalar(*Embed, text.viewData(w).embeds.items, e) == null) return;
    }
    // `-create` runs in each peer with no window of the embed.
    if (e.kind == .window and e.create.len > 0) for (text.viewData(w).sh.peers.items) |peer| {
        const cl = clientOf(e, peer);
        if (cl == null or (cl.?.win == null and !cl.?.created)) scheduleCreate(peer);
    };
    for (text.viewData(w).sh.peers.items) |peer| textview.noteEdit(peer, e.pos.line, 1, 1);
}

fn create(w: *Widget, it: *ztcl.Interp, iv: Value, pairs: []const Value, kind: Kind) ztcl.Error!Value {
    const d = text.data(w);
    const gpa = w.app.gpa;
    var p = try text.getIndex(w, it, iv);
    const pend = parse(w, it, kind, pairs) catch |err| {
        if (err == error.TclError and kind == .window) dropHalfMade(w, it, pairs);
        return err;
    };
    if (kind == .image and pend.image == null and pend.name == null) return it.fail("Either a \"-name\" or a \"-image\" argument must be provided to the \"image create\" subcommand", .{});
    if (p.line >= d.buf.lineCount()) p = d.buf.last();
    const e = gpa.create(Embed) catch return error.OutOfMemory;
    e.* = .{ .kind = kind, .pos = p };
    if (kind == .image) {
        const base = if (pend.name) |n| (if (n.len > 0) n else pend.image orelse "") else pend.image.?;
        e.id = uniqueId(w, base) catch {
            gpa.destroy(e);
            return error.OutOfMemory;
        };
    }
    // The character goes into the buffer first, so the embed has its place.
    _ = text.insertRaw(w, p, char) catch {
        e.free(w.app);
        return error.OutOfMemory;
    };
    d.embeds.append(gpa, e) catch {
        e.free(w.app);
        return error.OutOfMemory;
    };
    try store(w, e, pend);
    text.repaintView(w);
    return if (kind == .image) .{ .str = try it.alloc().dupe(u8, e.id) } else Value.empty;
}

/// A `window create` that fails on an option after a good `-window`
/// destroys that window, as Tk makes the embed, sets its options in
/// order, and deletes it with its window on the error (textWind-2.19).
fn dropHalfMade(w: *Widget, it: *ztcl.Interp, pairs: []const Value) void {
    const msg = it.result;
    const code = it.err.code;
    defer {
        it.result = msg;
        it.err.code = code;
    }
    var win: ?[]const u8 = null;
    var n: usize = 2;
    while (n <= pairs.len) : (n += 2) {
        const pend = parse(w, it, .window, pairs[0..n]) catch break;
        win = pend.window;
    }
    const name = win orelse return;
    if (name.len == 0) return;
    if (w.app.find(name)) |c| widget.destroy(c);
}

/// The name of an image embed: `base`, or `base#n` with the first n that is free.
fn uniqueId(w: *Widget, base: []const u8) ![]u8 {
    const gpa = w.app.gpa;
    if (named(w, base) == null) return gpa.dupe(u8, base);
    var n: u32 = 1;
    while (true) : (n += 1) {
        const s = try std.fmt.allocPrint(gpa, "{s}#{d}", .{ base, n });
        if (named(w, s) == null) return s;
        gpa.free(s);
    }
}

// ---- `-create` ----

/// Runs `-create` in a new peer for each embed with no window in it.
pub fn initPeer(w: *Widget) void {
    for (text.viewData(w).embeds.items) |e| if (e.kind == .window and e.create.len > 0) {
        scheduleCreate(w);
        return;
    };
}

fn scheduleCreate(w: *Widget) void {
    const d = text.viewData(w);
    if (d.create_idle != null) return;
    d.create_idle = w.app.loop.addNativeIdle(runCreate, w) catch null;
}

/// Runs a script at the global level, as Tk does, and gives its result:
/// the idle call can run in an `update` of a procedure.
fn evalGlobal(app: *@import("../app.zig").App, script: []const u8) ztcl.Error!Value {
    const it = app.it;
    const frame = it.frame;
    const ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = frame;
        it.ns = ns;
    }
    return it.eval(script);
}

/// Adds `text` to `out` with the path of the peer in place of `%W`, and `%`
/// in place of `%%`.
fn expandPath(a: std.mem.Allocator, out: *std.ArrayList(u8), script: []const u8, path: []const u8) !void {
    var i: usize = 0;
    while (i < script.len) : (i += 1) {
        if (script[i] == '%' and i + 1 < script.len and (script[i + 1] == 'W' or script[i + 1] == '%')) {
            try out.appendSlice(a, if (script[i + 1] == 'W') path else "%");
            i += 1;
        } else try out.append(a, script[i]);
    }
}

/// Runs `-create` for the peer `w`, at the global level as Tk does. The
/// words of a list with a command value of ztcl get the path as values.
fn evalCreate(w: *Widget, e: *const Embed) ztcl.Error!Value {
    const app = w.app;
    const it = app.it;
    const a = it.alloc();
    const held = e.create_held orelse {
        var out: std.ArrayList(u8) = .empty;
        try expandPath(a, &out, e.create, w.path);
        return evalGlobal(app, out.items);
    };
    const frame = it.frame;
    const ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = frame;
        it.ns = ns;
    }
    if (held != .list) return it.evalTop(try it.heldScript(held));
    const items = held.list.items();
    const words = try a.dupe(Value, items);
    for (words[1..]) |*x| if (x.* == .str) {
        var out: std.ArrayList(u8) = .empty;
        try expandPath(a, &out, x.str, w.path);
        x.* = .{ .str = out.items };
    };
    return it.evalTop(try it.heldScript(try ztcl.value.newList(a, words)));
}

fn runCreate(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = text.data(w);
    d.create_idle = null;
    const app = w.app;
    var k: usize = 0;
    while (k < d.embeds.items.len) : (k += 1) {
        const e = d.embeds.items[k];
        if (e.kind != .window or e.create.len == 0) continue;
        const cl = clientFor(e, w) catch return;
        if (cl.win != null or cl.created) continue;
        cl.created = true;
        const before = app.widgets.count();
        const r = evalCreate(w, e) catch |err| {
            app.backgroundError(err);
            if (!w.alive()) return;
            retryCreate(w, e, before);
            continue;
        };
        if (!w.alive()) return;
        const name = app.it.str(r) catch continue;
        // The embed list can change in the script: find the embed again.
        if (std.mem.indexOfScalar(*Embed, d.embeds.items, e) == null) continue;
        if (name.len == 0) continue;
        // A result that is no window, or a window that the text cannot
        // hold, is a background error, as in Tk.
        const c = app.find(name) orelse {
            app.backgroundError(options.badWindow(app.it, name));
            if (!w.alive()) return;
            retryCreate(w, e, before);
            continue;
        };
        if (c == w or c.isToplevel() or !inside(w, c)) {
            app.backgroundError(app.it.fail("can't embed {s} relative to {s}", .{ c.path, w.path }));
            if (!w.alive()) return;
            retryCreate(w, e, before);
            continue;
        }
        setWindow(w, e, name) catch {};
    }
}

/// Tk runs `-create` again at the next layout of the line when it gave no
/// window. The windows that a script makes lay the text out again, so a
/// script that failed after it made a window runs once more; a script
/// that made no window waits for a new `-create`.
fn retryCreate(w: *Widget, e: *Embed, before: usize) void {
    if (w.app.widgets.count() <= before) return;
    if (std.mem.indexOfScalar(*Embed, text.data(w).embeds.items, e) == null) return;
    const cl = clientOf(e, w) orelse return;
    if (cl.win != null or cl.retried) return;
    cl.retried = true;
    cl.created = false;
    scheduleCreate(w);
}

// ---- The geometry manager of the embedded windows ----

pub const manager: layout.Manager = .{
    .name = "text",
    .measure = managerMeasure,
    .arrange = arrange,
    .forget = forget,
    .release = release,
    .has_content = hasContent,
    .propagates = noPropagate,
};

fn managerMeasure(_: *Widget) void {}

fn noPropagate(_: *const Widget) bool {
    return false;
}

fn hasContent(c: *const Widget) bool {
    for (text.viewData(c).embeds.items) |e| if (winOf(e, c) != null) return true;
    return false;
}

/// Sets the window of the embed in the peer `w`. An empty name drops the
/// window, and `-create` then runs again in the peer.
fn setWindow(w: *Widget, e: *Embed, name: []const u8) ztcl.Error!void {
    const cl = clientFor(e, w) catch return error.OutOfMemory;
    // Tk unmaps the old window at once, and its Unmap binding runs before
    // the command returns (textWind-14.1). It runs last here, as the
    // script can change the text.
    var gone: ?*Widget = null;
    const app = w.app;
    defer if (gone) |old| if (old.alive() and old.cfg_mapped) {
        old.cfg_mapped = false;
        var ev: bind.WidgetEvent = .{ .type = .unmap, .widget = old };
        bind.deliver(app, &ev);
    };
    if (cl.win) |old| {
        unmanage(old);
        gone = old;
    }
    cl.win = null;
    cl.created = false;
    if (name.len == 0) return;
    const child = w.app.find(name).?;
    try layout.claim(w, &manager);
    w.container_manager = &manager;
    // A window has one manager, so it leaves another text too.
    if (child.manager) |m| if (m != &manager or child.manager_data != @as(?*anyopaque, w)) m.forget(child);
    // A window in another embed, or in another peer, leaves it.
    for (text.viewData(w).embeds.items) |x| for (x.clients.items) |*o| if (o.win == child) {
        o.win = null;
        textview.noteEdit(o.peer, x.pos.line, 1, 1);
    };
    child.manager = &manager;
    child.manager_data = w;
    cl.win = child;
    w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
}

fn unmanage(c: *Widget) void {
    if (c.manager == &manager) {
        c.manager = null;
        c.manager_data = null;
        if (c.alive()) layout.setMapped(c, false);
    }
}

fn arrange(container: *Widget) void {
    arrangeAt(container, false);
}

/// Places the embedded windows at the target offsets of the views, or at
/// the offsets that the paint shows (`shown` true) during a smooth scroll.
pub fn arrangeAt(container: *Widget, shown: bool) void {
    const d = text.data(container);
    var arena = std.heap.ArenaAllocator.init(container.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const c = text.content(container);
    const yoff = if (shown) d.vy.shown(container) else d.vy.pos;
    const xf = if (shown) d.vx.shown(container) else d.vx.pos;
    const xoff: i32 = num.pxRound(xf);
    for (d.embeds.items) |e| {
        const child = winOf(e, container) orelse continue;
        if (!child.alive()) continue;
        _ = arena.reset(.retain_capacity);
        const r = placeOf(container, e, a) orelse {
            if (layout.setGeom(child, child.geom, false) and shown) container.app.paint_moved = true;
            continue;
        };
        const top = c.y + num.pxRound(@as(f64, @floatFromInt(r.y)) - yoff);
        const rect: geom.Rect = .{ .x = c.x + r.x - xoff, .y = top, .w = r.w, .h = r.h };
        // A window that shows at the target of a glide is mapped during
        // the glide, as in Tk, which has no glide: `tkwait visibility`
        // after `yview end` ends (textWind.test 18.1).
        const ty = c.y + num.pxRound(@as(f64, @floatFromInt(r.y)) - d.vy.pos);
        const tx = c.x + r.x - num.pxRound(d.vx.pos);
        const visible = (rect.x + rect.w > c.x and rect.y + rect.h > c.y and rect.x < c.x + c.w and rect.y < c.y + c.h) or
            (tx + r.w > c.x and ty + r.h > c.y and tx < c.x + c.w and ty < c.y + c.h);
        // A window of another parent gets its place in that parent, and
        // shows while each widget between the text and the parent shows.
        // A window inside the text keeps its map state when the text
        // goes away, as in Tk, where no redisplay runs then (textWind-16.4).
        var shows = visible;
        var p: ?*Widget = container;
        while (p) |q| : (p = q.parent) {
            if (q == child.parent) break;
            shows = shows and q.mapped;
        }
        if (layout.setGeomIn(container, child, rect, shows) and shown) container.app.paint_moved = true;
    }
}

/// True when an embedded window stays mapped while its text is off the
/// screen: Tk unmaps it in the next redisplay of the text, so only after
/// a change of the text (textWind-16.4). A window of another parent is not
/// in the window of the text, and Tk unmaps it with the text.
pub fn keepsMapped(child: *const Widget) bool {
    if (child.manager != &manager) return false;
    const w: *const Widget = @ptrCast(@alignCast(child.manager_data orelse return false));
    return child.parent == w and w.data != null and text.viewData(w).shown_serial == w.content_serial;
}

/// The box of an embed from the left of the content and the top of the
/// text, or null when it is elided.
fn placeOf(w: *Widget, e: *const Embed, a: std.mem.Allocator) ?geom.Rect {
    const para = textview.layoutLine(w, tl.headOf(w, e.pos.line), a) catch return null;
    const top = textview.lineY(w, para.head);
    const ch = tl.charOf(para.head, para.starts, e.pos);
    for (para.lines) |dl| for (dl.pieces) |pc| {
        if (pc.c0 != ch or pc.emb == null) continue;
        if (pc.attrs.elide) return null;
        const r = box(w, e, dl, pc);
        return .{ .x = r.x, .y = @intCast(top + dl.y + r.y), .w = r.w, .h = r.h };
    };
    return null;
}

fn forget(c: *Widget) void {
    const w: *Widget = @ptrCast(@alignCast(c.manager_data orelse return));
    if (w.data == null) return;
    for (text.viewData(w).embeds.items) |e| if (clientOf(e, w)) |cl| if (cl.win == c) {
        cl.win = null;
        textview.noteEdit(w, e.pos.line, 1, 1);
        // An embed with `-create` makes a new window at the next layout,
        // as in Tk.
        cl.created = false;
        cl.retried = false;
        if (e.create.len > 0 and w.alive()) scheduleCreate(w);
    };
    c.manager = null;
    c.manager_data = null;
    text.repaintView(w);
}

/// The text goes away: its windows go away with it, as in Tk, but for
/// the windows inside it: the destroy of the text destroys those.
fn release(container: *Widget) void {
    const gpa = container.app.gpa;
    var gone: std.ArrayListUnmanaged(*Widget) = .empty;
    defer gone.deinit(gpa);
    for (text.viewData(container).embeds.items) |e| if (clientOf(e, container)) |cl| if (cl.win) |c| {
        unmanage(c);
        cl.win = null;
        if (!within(c, container)) gone.append(gpa, c) catch {};
    };
    container.container_manager = null;
    for (gone.items) |c| widget.destroy(c);
}

/// True when `c` is `w` or a widget inside it.
fn within(c: *const Widget, w: *const Widget) bool {
    var x: ?*const Widget = c;
    while (x) |y| : (x = y.parent) {
        if (y == w) return true;
    }
    return false;
}

/// The count of embeds with a window, for the paint of a smooth scroll.
pub fn windowCount(w: *const Widget) usize {
    var n: usize = 0;
    for (text.viewData(w).embeds.items) |e| if (winOf(e, w) != null) {
        n += 1;
    };
    return n;
}
