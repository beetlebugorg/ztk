//! The subcommand `tag` of the `text` widget, and the bindings of tags.
//!
//! The options of a tag go through the parse of `options.zig` with the
//! specs below, so a bad value gives the message of `wish`. The tag
//! keeps the text of each option for `tag cget` and `tag configure`,
//! and a parsed value for the paint. An empty text clears an option.
//!
//! The tag `sel` always exists. Its options show the selection options
//! of the widget until a script sets them with `tag configure`, and the
//! paint then uses the colors of the part `::selection` of the theme.
//!
//! The bindings of the tags are in a table of the widget. The event
//! hook of the class moves the mark `current` to the character under
//! the pointer when no button is down. It sends `<Leave>` to the tags
//! that the old character has and the new one does not, and `<Enter>`
//! to the new tags. A button, key, wheel, or virtual event runs the
//! bindings of the tags of `current`, the lowest priority first.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const textdebug = @import("textdebug.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const bind = @import("../bind.zig");
const text = @import("text.zig");
const tags_mod = @import("../text_widget/tags.zig");
const buffer = @import("../text_widget/buffer.zig");
const index = @import("../text_widget/index.zig");
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;
const Tag = tags_mod.Tag;

const wrap_words = [_][]const u8{ "char", "none", "word", "" };
const tabstyle_words = [_][]const u8{ "tabular", "wordprocessor", "" };

/// The specs for the parse of each tag option, in the order of
/// `tags.option_names`. Each one accepts an empty text.
pub const specs = [_]Spec{
    .{ .name = "-background", .type = .color, .allow_empty = true },
    .{ .name = "-bgstipple", .type = .bitmap, .allow_empty = true },
    .{ .name = "-borderwidth", .type = .pixels, .allow_empty = true },
    .{ .name = "-elide", .type = .boolean, .allow_empty = true },
    .{ .name = "-fgstipple", .type = .bitmap, .allow_empty = true },
    .{ .name = "-font", .type = .font, .allow_empty = true },
    .{ .name = "-foreground", .type = .color, .allow_empty = true },
    .{ .name = "-justify", .type = .justify, .allow_empty = true },
    .{ .name = "-lmargin1", .type = .pixels, .allow_empty = true },
    .{ .name = "-lmargin2", .type = .pixels, .allow_empty = true },
    .{ .name = "-lmargincolor", .type = .color, .allow_empty = true },
    // Tk 9.1: the locale of the text of the tag, for `pathName locale`.
    .{ .name = "-locale", .type = .locale, .allow_empty = true, .tk9 = true },
    .{ .name = "-offset", .type = .pixels, .allow_empty = true, .neg_ok = true },
    .{ .name = "-overstrike", .type = .boolean, .allow_empty = true },
    .{ .name = "-overstrikefg", .type = .color, .allow_empty = true },
    .{ .name = "-relief", .type = .relief, .allow_empty = true },
    .{ .name = "-rmargin", .type = .pixels, .allow_empty = true },
    .{ .name = "-rmargincolor", .type = .color, .allow_empty = true },
    .{ .name = "-selectbackground", .type = .color, .allow_empty = true },
    .{ .name = "-selectforeground", .type = .color, .allow_empty = true },
    .{ .name = "-spacing1", .type = .pixels, .allow_empty = true },
    .{ .name = "-spacing2", .type = .pixels, .allow_empty = true },
    .{ .name = "-spacing3", .type = .pixels, .allow_empty = true },
    .{ .name = "-tabs", .type = .string, .allow_empty = true },
    .{ .name = "-tabstyle", .type = .word, .words = &tabstyle_words, .allow_empty = true },
    .{ .name = "-underline", .type = .boolean, .allow_empty = true },
    .{ .name = "-underlinefg", .type = .color, .allow_empty = true },
    .{ .name = "-wrap", .type = .word, .words = &wrap_words, .allow_empty = true },
};

comptime {
    for (specs, tags_mod.option_names) |s, n| std.debug.assert(std.mem.eql(u8, s.name, n));
}

const tab_words = [_][]const u8{ "left", "right", "center", "numeric" };

/// Checks a list of tab stops: positive screen distances, each with an
/// optional alignment.
pub fn checkTabs(w: *const Widget, it: *ztcl.Interp, s: []const u8) ztcl.Error!void {
    const items = try it.list(.{ .str = s });
    var prev_pixels = false;
    for (items) |v| {
        const word = try it.str(v);
        if (options.parsePixels(word, w.app.scaling)) |px| {
            if (px <= 0) return options.failCode(it, "TK VALUE TAB_STOP", null, "tab stop \"{s}\" is not at a positive distance", .{word});
            prev_pixels = true;
            continue;
        }
        // After a distance, a word that starts with a letter is an
        // alignment, and any other word is a bad distance.
        if (!prev_pixels or word.len == 0 or !std.ascii.isAlphabetic(word[0])) return options.failPixels(it, "TK VALUE PIXELS", word, false);
        var ok = false;
        for (tab_words) |tw| if (word.len > 0 and std.mem.startsWith(u8, tw, word)) {
            ok = true;
        };
        if (!ok) return options.failCode(it, "TCL LOOKUP INDEX {tab alignment}", word, "bad tab alignment \"{s}\": must be left, right, center, or numeric", .{word});
        prev_pixels = false;
    }
}

/// `checkTabs` for the option `-tabs` of the widget: an error adds the
/// line of Tk to `errorInfo`.
pub fn checkWidgetTabs(w: *const Widget, it: *ztcl.Interp, s: []const u8) ztcl.Error!void {
    checkTabs(w, it, s) catch |e| {
        it.startContext("\n    (while processing -tabs option)", .{});
        return e;
    };
}

/// Sets one option of a tag from its text.
pub fn setOption(w: *Widget, it: *ztcl.Interp, tag: *Tag, i: usize, s: []const u8) ztcl.Error!void {
    var norm: []const u8 = s;
    const parsed = try options.parseValue(w, it, specs[i], s, &norm);
    if (i == @backingInt(tags_mod.Opt.tabs) and s.len > 0) try checkTabs(w, it, s);
    const gpa = w.app.gpa;
    // Tk 9 keeps a boolean of a tag as 0 or 1.
    const copy = try gpa.dupe(u8, if (it.tcl9() and parsed == .boolean) norm else s);
    gpa.free(tag.text[i]);
    tag.text[i] = copy;
    tag.value[i] = if (s.len == 0) .none else switch (parsed) {
        .color => |c| .{ .color = c },
        .pixels => |p| .{ .pixels = p },
        .boolean => |b| .{ .boolean = b },
        .word => |x| .{ .word = x },
        .justify => |j| .{ .word = @backingInt(j) },
        .relief => |r| .{ .word = @backingInt(r) },
        else => .text,
    };
}

/// Sets the text of an option of `sel` with no parsed value, so that the
/// paint still uses the colors of the theme.
pub fn showOnly(w: *Widget, tag: *Tag, o: tags_mod.Opt, s: []const u8) !void {
    const gpa = w.app.gpa;
    const i = @backingInt(o);
    const copy = try gpa.dupe(u8, s);
    gpa.free(tag.text[i]);
    tag.text[i] = copy;
    tag.value[i] = .none;
}

fn tagOrFail(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!*Tag {
    const name = try it.str(v);
    return text.data(w).buf.tags.find(name) orelse it.fail("tag \"{s}\" isn't defined in text widget", .{name});
}

fn findOpt(it: *ztcl.Interp, name: []const u8) ztcl.Error!usize {
    return options.find(it, &specs, name);
}

/// The value of an option of a tag as Tk gives it: `-tabs` is a list, and
/// a number is a number in Tk 9.1 and text in Tk 8.6 (ztk#2515).
fn optValue(it: *ztcl.Interp, tag: *const Tag, i: usize) ztcl.Error!Value {
    const t = try it.alloc().dupe(u8, tag.text[i]);
    if (std.mem.eql(u8, specs[i].name, "-tabs")) return options.numberList(it, .pixels, t);
    if (!it.tcl9()) return .{ .str = t };
    return try options.typed(it, specs[i].type, t) orelse .{ .str = t };
}

fn optItem(it: *ztcl.Interp, tag: *const Tag, i: usize) ztcl.Error!Value {
    const a = it.alloc();
    const vals = try a.alloc(Value, 5);
    vals[0] = .{ .str = specs[i].name };
    vals[1] = Value.empty;
    vals[2] = Value.empty;
    vals[3] = Value.empty;
    vals[4] = try optValue(it, tag, i);
    return try ztcl.value.wrapList(a, vals);
}

/// Adds or removes a tag on the ranges of `args`: pairs of indexes, or
/// one index for one character.
fn maxPos(x: Pos, y: Pos) Pos {
    return if (x.lt(y)) y else x;
}

fn minPos(x: Pos, y: Pos) Pos {
    return if (x.lt(y)) x else y;
}

/// The first and the last position from `a` to `z` that an add of the
/// tag gives the tag (outside `ranges`) or a remove clears it from
/// (inside `ranges`), or null for no change. `ranges` is in order.
fn changedSpan(ranges: []const tags_mod.Range, a: Pos, z: Pos, add: bool) ?[2]Pos {
    var first: ?Pos = null;
    var last: Pos = a;
    if (add) {
        var cur = a;
        for (ranges) |r| {
            if (!cur.lt(r.z)) continue;
            if (!r.a.lt(z)) break;
            if (cur.lt(r.a)) {
                if (first == null) first = cur;
                last = r.a;
            }
            cur = maxPos(cur, r.z);
        }
        if (cur.lt(z)) {
            if (first == null) first = cur;
            last = z;
        }
    } else for (ranges) |r| {
        const x = maxPos(a, r.a);
        const y = minPos(z, r.z);
        if (!x.lt(y)) continue;
        if (first == null) first = x;
        last = y;
    }
    return if (first) |f| .{ f, last } else null;
}

fn changeRanges(w: *Widget, it: *ztcl.Interp, tag: *Tag, args: []const Value, add: bool) ztcl.Error!void {
    const d = text.data(w);
    var lo: u32 = std.math.maxInt(u32);
    var hi: u32 = 0;
    var i: usize = 0;
    // `<<Selection>>` goes for an add of a range, and for a remove that
    // clears a character.
    var any = false;
    defer if (any and std.mem.eql(u8, tag.name, "sel")) {
        const tb = @import("textbind.zig");
        if (add) tb.selectionChanged(w) else tb.selectionEvent(w);
    };
    while (i < args.len) : (i += 2) {
        const a = try text.getIndex(w, it, args[i]);
        const z = if (i + 1 < args.len) try text.getIndex(w, it, args[i + 1]) else d.buf.forward(a, 1);
        // As in Tk, an empty range ends the command.
        if (!a.lt(z)) break;
        if (add) any = true;
        // Only the characters that get or lose the tag change, as in Tk.
        const span = changedSpan(tag.ranges.items, a, z, add) orelse {
            // No character changes, but Tk redisplays, with nothing to
            // draw, when the tag starts or ends after `a` and up to `z`:
            // TextRedrawTag of generic/tkTextDisp.c of Tk 8.6.16
            // (docs/references/tk.md) searches the toggles to `z`.
            if (tag.affectsLayout()) for (tag.ranges.items) |r| {
                if ((a.lt(r.a) and !z.lt(r.a)) or (a.lt(r.z) and !z.lt(r.z))) {
                    textdebug.redisplay(w);
                    break;
                }
            };
            continue;
        };
        if (add) try tag.add(w.app.gpa, a, z) else try tag.remove(w.app.gpa, a, z);
        any = true;
        lo = @min(lo, span[0].line);
        hi = @max(hi, span[1].line);
    }
    // Only the lines of the ranges can change their heights, and only
    // for a tag with an option of the layout.
    text.tagLinesChanged(w, tag, lo, hi);
}

const sub_names = [_][]const u8{ "add", "bind", "cget", "configure", "delete", "lower", "names", "nextrange", "prevrange", "raise", "ranges", "remove" };

pub fn cmdTag(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = text.data(w);
    const a = it.alloc();
    const gpa = w.app.gpa;
    const path = w.path;
    d.buf.gen +%= 1;
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag option ?arg ...?\"", .{path});
    const sub = try it.str(argv[2]);
    const which = text.unique(&sub_names, sub) orelse return text.badSub(it, &sub_names, "tag", sub, "add, bind, cget, configure, delete, lower, names, nextrange, prevrange, raise, ranges, or remove");
    const args = argv[3..];
    switch (which) {
        0, 11 => {
            const word = if (which == 0) "add" else "remove";
            if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag {s} tagName index1 ?index2 index1 index2 ...?\"", .{ path, word });
            const name = try it.str(args[0]);
            // `remove` of an unknown tag makes the tag, as in wish.
            const tag = try d.buf.tags.ensure(gpa, name);
            try changeRanges(w, it, tag, args[1..], which == 0);
            return Value.empty;
        },
        1 => return cmdBind(w, it, args),
        2 => {
            if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag cget tagName option\"", .{path});
            const tag = try tagOrFail(w, it, args[0]);
            const i = try findOpt(it, try it.str(args[1]));
            return optValue(it, tag, i);
        },
        3 => {
            if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag configure tagName {s}\"", .{ path, if (it.tcl9()) "?-option value ...?" else "?-option? ?value? ?-option value ...?" });
            const tag = try d.buf.tags.ensure(gpa, try it.str(args[0]));
            if (args.len == 1) {
                var vals: std.ArrayListUnmanaged(Value) = .empty;
                for (specs, 0..) |s, i| if (!options.hiddenIn(s, it)) try vals.append(a, try optItem(it, tag, i));
                return try ztcl.value.wrapList(a, vals.items);
            }
            if (args.len == 2) return try optItem(it, tag, try findOpt(it, try it.str(args[1])));
            var k: usize = 1;
            var layout = false;
            while (k < args.len) : (k += 2) {
                const n = try it.str(args[k]);
                const i = try findOpt(it, n);
                if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{n});
                try setOption(w, it, tag, i, try it.str(args[k + 1]));
                if (tags_mod.isLayoutOpt(i)) layout = true;
            }
            if (std.mem.eql(u8, tag.name, "sel")) try text.selToWidget(w, it);
            text.tagRangesChanged(w, tag, layout);
            return Value.empty;
        },
        4 => {
            if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag delete tagName ?tagName ...?\"", .{path});
            for (args) |v| {
                const name = try it.str(v);
                const tag = d.buf.tags.find(name) orelse continue;
                // As in Tk, `sel` and its characters stay.
                if (std.mem.eql(u8, name, "sel")) continue;
                d.bindings.removeTag(name);
                text.forgetTag(w, name);
                text.tagRangesChanged(w, tag, false);
                d.buf.tags.delete(gpa, tag);
            }
            text.repaintView(w);
            return Value.empty;
        },
        5, 9 => {
            const word = if (which == 5) "lower" else "raise";
            const what = if (which == 5) "belowThis" else "aboveThis";
            if (args.len != 1 and args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag {s} tagName ?{s}?\"", .{ path, word, what });
            const tag = try tagOrFail(w, it, args[0]);
            const ref = if (args.len == 2) try tagOrFail(w, it, args[1]) else null;
            if (ref == tag) return Value.empty;
            if (which == 5) d.buf.tags.lower(tag, ref) else d.buf.tags.raise(tag, ref);
            // The order of two tags of colors changes only the paint.
            if (tag.affectsLayout() or (ref != null and ref.?.affectsLayout())) text.tagsChanged(w) else {
                text.repaintView(w);
                queuePick(w);
            }
            return Value.empty;
        },
        6 => {
            if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag names ?index?\"", .{path});
            var out: std.ArrayList(Value) = .empty;
            const at: ?Pos = if (args.len == 1) try text.getIndex(w, it, args[0]) else null;
            for (d.buf.tags.order.items) |tag| {
                if (at) |p| if (!tag.has(p)) continue;
                try out.append(a, .{ .str = try a.dupe(u8, tag.name) });
            }
            return try ztcl.value.newList(a, out.items);
        },
        7, 8 => {
            const word = if (which == 7) "nextrange" else "prevrange";
            if (args.len != 2 and args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag {s} tagName index1 ?index2?\"", .{ path, word });
            // As in Tk, an unknown tag gives no error for a bad index.
            const tag = d.buf.tags.find(try it.str(args[0])) orelse return Value.empty;
            const p = try text.getIndex(w, it, args[1]);
            const limit: ?Pos = if (args.len == 3) try text.getIndex(w, it, args[2]) else null;
            var found: ?tags_mod.Range = null;
            if (which == 7) {
                const z = limit orelse d.buf.end();
                for (tag.ranges.items) |r0| {
                    const r = inView(d.buf, r0) orelse continue;
                    if (r.a.lt(p)) continue;
                    if (r.a.lt(z)) found = r;
                    break;
                }
            } else {
                const z = limit orelse d.buf.start();
                var k = tag.ranges.items.len;
                while (k > 0) {
                    k -= 1;
                    const r = inView(d.buf, tag.ranges.items[k]) orelse continue;
                    if (!r.a.lt(p)) continue;
                    if (!r.a.lt(z)) found = r;
                    break;
                }
            }
            const r = found orelse return Value.empty;
            var b1: [32]u8 = undefined;
            var b2: [32]u8 = undefined;
            const vals = try a.alloc(Value, 2);
            vals[0] = .{ .str = try a.dupe(u8, index.format(&b1, d.buf, r.a)) };
            vals[1] = .{ .str = try a.dupe(u8, index.format(&b2, d.buf, r.z)) };
            return try ztcl.value.wrapList(a, vals);
        },
        else => {
            if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag ranges tagName\"", .{path});
            const tag = d.buf.tags.find(try it.str(args[0])) orelse return Value.empty;
            var out: std.ArrayList(Value) = .empty;
            for (tag.ranges.items) |r0| {
                const r = inView(d.buf, r0) orelse continue;
                var b1: [32]u8 = undefined;
                try out.append(a, .{ .str = try a.dupe(u8, index.format(&b1, d.buf, r.a)) });
                try out.append(a, .{ .str = try a.dupe(u8, index.format(&b1, d.buf, r.z)) });
            }
            return try ztcl.value.newList(a, out.items);
        },
    }
}

fn cmdBind(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const d = text.data(w);
    const a = it.alloc();
    if (args.len < 1 or args.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag bind tagName ?sequence? ?command?\"", .{w.path});
    const name = try it.str(args[0]);
    if (args.len == 1) {
        const pats = try d.bindings.list(name, a);
        const vals = try a.alloc(Value, pats.len);
        for (pats, vals) |p, *s| {
            var b: [128]u8 = undefined;
            s.* = .{ .str = try a.dupe(u8, bind.formatPattern(p, &b)) };
        }
        return try ztcl.value.wrapList(a, vals);
    }
    const p = try bind.parsePattern(it, try it.str(args[1]));
    switch (p.type) {
        .key_press, .key_release, .button_press, .button_release, .motion, .enter, .leave, .virtual, .mouse_wheel => {},
        else => return it.fail("requested illegal events; only key, button, motion, enter, leave, and virtual events may be used", .{}),
    }
    if (args.len == 2) {
        const v = d.bindings.getValue(name, p) orelse return Value.empty;
        if (it.holdsCommandValue(v)) return v;
        return .{ .str = try a.dupe(u8, try it.str(v)) };
    }
    _ = try d.buf.tags.ensure(w.app.gpa, name);
    d.bindings.setValue(it, name, p, args[2]) catch return error.OutOfMemory;
    return Value.empty;
}

// ---- Events ----

fn buttonsDown(m: anytype) bool {
    return m.button1 or m.button2 or m.button3 or m.button4 or m.button5;
}

/// The names of the tags at a position, the lowest priority first.
fn tagsAt(w: *Widget, p: Pos, a: std.mem.Allocator) ![]const []const u8 {
    const d = text.data(w);
    var out: std.ArrayList([]const u8) = .empty;
    for (d.buf.tags.order.items) |tag| if (tag.has(p)) try out.append(a, try a.dupe(u8, tag.name));
    return out.items;
}

fn contains(list: []const []const u8, s: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, s)) return true;
    return false;
}

/// Moves `current` to the character under the pointer, with `<Leave>`
/// and `<Enter>` for the tags that change.
fn repick(w: *Widget, ev: *const bind.WidgetEvent) void {
    const d = text.data(w);
    const a = w.app.it.alloc();
    const gpa = w.app.gpa;
    d.pick_xy = .{ ev.x, ev.y };
    // Over the border and the padding, no character is current, and its
    // tags get `<Leave>` (textTag.test 18.1).
    const inside = text.content(w).contains(.{ .x = ev.x, .y = ev.y });
    const new: []const []const u8 = if (d.pointer_in and inside) blk: {
        const p = text.nearestChar(w, ev.x, ev.y);
        d.buf.setMark("current", p, null) catch {};
        break :blk tagsAt(w, p, a) catch return;
    } else &.{};
    // The tags that go get `<Leave>` in the order of their priority now,
    // the lowest first (textTag.test 16.4).
    var gone: std.ArrayList([]const u8) = .empty;
    for (d.buf.tags.order.items) |t| {
        if (contains(d.cur_tags.items, t.name) and !contains(new, t.name)) gone.append(a, a.dupe(u8, t.name) catch return) catch return;
    }
    var came: std.ArrayList([]const u8) = .empty;
    for (new) |n| if (!contains(d.cur_tags.items, n)) came.append(a, n) catch return;
    for (d.cur_tags.items) |n| gpa.free(n);
    d.cur_tags.clearRetainingCapacity();
    for (new) |n| {
        const copy = gpa.dupe(u8, n) catch break;
        d.cur_tags.append(gpa, copy) catch {
            gpa.free(copy);
            break;
        };
    }
    if (gone.items.len > 0) {
        var lv = ev.*;
        lv.type = .leave;
        bind.runTags(w.app, &d.bindings, gone.items, &lv);
        if (!w.alive()) return;
    }
    if (came.items.len > 0) {
        var en = ev.*;
        en.type = .enter;
        bind.runTags(w.app, &d.bindings, came.items, &en);
    }
}

/// Picks `current` again at idle in each peer with the pointer: an edit,
/// a change of the tags or of their order, or a new layout can put
/// other tags under the pointer, as in Tk (textTag.test 16.3).
pub fn queuePick(w: *Widget) void {
    for (text.peers(w)) |p| {
        const d = text.viewData(p);
        if (!d.pointer_in or d.pick_buttons or d.pick_idle != null) continue;
        d.pick_idle = w.app.loop.addNativeIdle(pickIdle, p) catch null;
    }
}

fn pickIdle(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = text.viewData(w);
    d.pick_idle = null;
    if (!w.alive() or !d.pointer_in or d.pick_buttons) return;
    const ev: bind.WidgetEvent = .{ .type = .motion, .widget = w, .x = d.pick_xy[0], .y = d.pick_xy[1] };
    repick(w, &ev);
}

fn runCurrent(w: *Widget, ev: *const bind.WidgetEvent) void {
    const d = text.data(w);
    const a = w.app.it.alloc();
    const p = d.buf.getMark("current").?.pos;
    const list = tagsAt(w, p, a) catch return;
    if (list.len > 0) bind.runTags(w.app, &d.bindings, list, ev);
}

/// The event hook of the class: the bindings of the tags run before the
/// bindings of the widget.
pub fn tagEvent(w: *Widget, ev: *const bind.WidgetEvent) void {
    if (!w.alive()) return;
    const d = text.data(w);
    switch (ev.type) {
        .enter, .motion => {
            d.pointer_in = true;
            d.pick_buttons = buttonsDown(ev.mods);
            if (!d.pick_buttons) repick(w, ev);
            if (ev.type == .motion and w.alive()) runCurrent(w, ev);
        },
        .leave => {
            d.pointer_in = false;
            d.pick_buttons = buttonsDown(ev.mods);
            if (!d.pick_buttons) repick(w, ev);
        },
        .button_press => {
            d.pick_buttons = true;
            runCurrent(w, ev);
        },
        .button_release => {
            runCurrent(w, ev);
            if (!w.alive()) return;
            // `current` stays while another button is down (textTag.test
            // 16.1).
            var m = ev.*;
            switch (ev.button) {
                1 => m.mods.button1 = false,
                2 => m.mods.button2 = false,
                3 => m.mods.button3 = false,
                4 => m.mods.button4 = false,
                5 => m.mods.button5 = false,
                else => {},
            }
            d.pick_buttons = buttonsDown(m.mods);
            if (d.pick_buttons) return;
            m.mods = .{};
            repick(w, &m);
        },
        .mouse_wheel, .key_press, .key_release, .virtual => runCurrent(w, ev),
        else => {},
    }
}

/// The part of a range in the view of the peer (`-startline` and
/// `-endline`), or null with none (text.test 31.14).
fn inView(b: *const buffer.Buffer, r: tags_mod.Range) ?tags_mod.Range {
    const a = if (r.a.lt(b.start())) b.start() else r.a;
    const z = if (b.end().lt(r.z)) b.end() else r.z;
    if (!a.lt(z)) return null;
    return .{ .a = a, .z = z };
}
