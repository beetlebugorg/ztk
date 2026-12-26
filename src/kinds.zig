//! The kinds of a value that a widget keeps as text. Tk keeps the object
//! of the script, so a read gives back a number, a list, or a byte array.
//! A widget with many small values, such as the cells of a treeview,
//! keeps the text and a short word of kinds: `i` an integer, `d` a double,
//! `b` a byte array, `s` text, and `(` with the kinds of the items and `)`
//! a list. Plain text has the empty word, so it needs no memory. `restore`
//! makes the value from the text and the word. The text decides: a text
//! that is not of its kind stays text, so the string form never changes.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const Allocator = std.mem.Allocator;

/// The deepest list whose items keep their kinds. A deeper list is text.
const max_depth = 32;

/// The kinds of `v` in memory of `gpa`, or the empty word for plain text.
pub fn of(gpa: Allocator, v: Value) Allocator.Error![]u8 {
    if (v == .str) return &.{};
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try write(gpa, &out, v, 0);
    if (std.mem.eql(u8, out.items, "s")) {
        out.deinit(gpa);
        return &.{};
    }
    return out.toOwnedSlice(gpa);
}

/// The kinds of a value that Tk reads as a list. The word is empty for a
/// text and for a list of texts, because `restoreList` gives texts then.
pub fn ofList(gpa: Allocator, v: Value) Allocator.Error![]u8 {
    if (v != .list) return &.{};
    for (v.list.items()) |x| {
        if (x != .str) return of(gpa, v);
    }
    return &.{};
}

/// The list of `text` with the word `kinds` of `ofList`. The empty text
/// is the empty text.
pub fn restoreList(it: *ztcl.Interp, text: []const u8, kinds: []const u8) ztcl.Error!Value {
    if (kinds.len > 0) return restore(it, text, kinds);
    if (text.len == 0) return Value.empty;
    return try listOf(it, text) orelse .{ .str = text };
}

fn write(gpa: Allocator, out: *std.ArrayList(u8), v: Value, depth: usize) Allocator.Error!void {
    switch (v) {
        .int => try out.append(gpa, 'i'),
        .double => try out.append(gpa, 'd'),
        .bytes => try out.append(gpa, 'b'),
        .list => |l| {
            if (depth == max_depth) return out.append(gpa, 's');
            try out.append(gpa, '(');
            for (l.items()) |x| try write(gpa, out, x, depth + 1);
            try out.append(gpa, ')');
        },
        else => try out.append(gpa, 's'),
    }
}

/// The value of `text` with the word `kinds` of `of`. The text lives as
/// long as the result.
pub fn restore(it: *ztcl.Interp, text: []const u8, kinds: []const u8) ztcl.Error!Value {
    var rest = kinds;
    return read(it, text, &rest);
}

fn read(it: *ztcl.Interp, text: []const u8, rest: *[]const u8) ztcl.Error!Value {
    if (rest.len == 0) return .{ .str = text };
    const k = rest.*[0];
    rest.* = rest.*[1..];
    switch (k) {
        'i' => return intOf(text) orelse .{ .str = text },
        'd' => return try doubleOf(it, text) orelse .{ .str = text },
        'b' => return try bytesOf(it, text) orelse .{ .str = text },
        '(' => {
            const items = it.list(.{ .str = text }) catch |e| {
                if (e != error.TclError) return e;
                rest.* = "";
                return .{ .str = text };
            };
            const out = try it.alloc().alloc(Value, items.len);
            for (items, out) |x, *o| o.* = if (rest.len > 0 and rest.*[0] != ')') try read(it, try it.str(x), rest) else x;
            if (rest.len > 0) rest.* = rest.*[1..];
            return withText(it, out, text);
        },
        else => return .{ .str = text },
    }
}

/// `text` as an int, when the int has the same string form.
pub fn intOf(text: []const u8) ?Value {
    const n = std.fmt.parseInt(i64, text, 10) catch return null;
    var buf: [24]u8 = undefined;
    const back = std.fmt.bufPrint(&buf, "{d}", .{n}) catch return null;
    return if (std.mem.eql(u8, back, text)) .{ .int = n } else null;
}

/// `text` as a double, when the double has the same string form.
pub fn doubleOf(it: *ztcl.Interp, text: []const u8) error{OutOfMemory}!?Value {
    const v: Value = .{ .double = std.fmt.parseFloat(f64, text) catch return null };
    return if (std.mem.eql(u8, try v.toStr(it.alloc()), text)) v else null;
}

/// `text` as a byte array, when each character is U+0000 to U+00FF.
pub fn bytesOf(it: *ztcl.Interp, text: []const u8) error{OutOfMemory}!?Value {
    const out = try it.alloc().alloc(u8, text.len);
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (n += 1) {
        const len = std.unicode.utf8ByteSequenceLength(text[i]) catch return null;
        if (i + len > text.len) return null;
        const c = std.unicode.utf8Decode(text[i..][0..len]) catch return null;
        if (c > 0xFF) return null;
        out[n] = @intCast(c);
        i += len;
    }
    return try ztcl.value.newBytes(it.alloc(), out[0..n]);
}

/// `text` as a list of texts with the string form `text`, or null when it
/// is no list, or when a list cannot stand for the text.
pub fn listOf(it: *ztcl.Interp, text: []const u8) ztcl.Error!?Value {
    const items = it.list(.{ .str = text }) catch |e| return if (e == error.TclError) null else e;
    const v = try withText(it, items, text);
    return if (v == .list) v else null;
}

/// The list of `items` with the string form `text`, as Tcl keeps the
/// string of a list that it reads from a text. ztcl reads a list of one
/// item as its item, and a list of no items as the empty text, so there a
/// text such as `{5}` or a blank stays text.
pub fn withText(it: *ztcl.Interp, items: []const Value, text: []const u8) ztcl.Error!Value {
    const v = try ztcl.value.newList(it.alloc(), items);
    if (std.mem.eql(u8, try ztcl.value.listToString(it.alloc(), items), text)) return v;
    if (items.len == 0 or (items.len == 1 and items[0].asNumber() != null)) return .{ .str = text };
    v.list.obj.str = text;
    v.list.obj.str_for = items.len;
    return v;
}
