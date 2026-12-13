//! The events of the callbacks of the options (types.zig): the words
//! that Tk appends to the script of an option, and the event that they
//! give. The Zig API (Ui.zig) and the C ABI (abi.zig) share them.
//!
//! - `Press`: no words.
//! - `Scroll`: two fractions, first and last.
//! - `View`: `moveto F`, or `scroll N units` or `scroll N pages`.
//! - `Data`: the last word (the status, the bytes, or the new menu).
//! - `Action`: as `Data`, from the field `%a` (the action of a tray icon).
//! - `Path`: the first word (the path of `-read` and `-write`, before
//!   the type).
//! - `Validate`: the script ends with the fields `%d %i %P %s %S %V`, so
//!   the words are those six values. The result is a boolean of Tk.
//! - `Event`: the script of `bind` ends with `%x %y %X %Y %b %K %A %D %w
//!   %h %s %d`. A field that the event does not have is `??` in Tk, and 0
//!   or empty here.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("types.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

/// The words after the name of the command in the value of the option.
pub fn suffix(comptime E: type) []const u8 {
    return switch (E) {
        t.Validate => " %d %i %P %s %S %V",
        t.Action => " %a",
        t.Event => " %x %y %X %Y %b %K %A %D %w %h %s %d",
        else => "",
    };
}

/// The value `cv`, or with the field words of `suffix` (" %d %i"),
/// the list of `cv` and those words: its text is the text of
/// `callbackValueOf`, and the run site replaces each field word with the
/// value of its field (entry.scriptOf of ztk).
pub fn withFields(it: *ztcl.Interp, cv: Value, comptime fields: []const u8) std.mem.Allocator.Error!Value {
    if (fields.len == 0) return cv;
    var words: [16]Value = undefined;
    words[0] = cv;
    var n: usize = 1;
    var parts = std.mem.tokenizeScalar(u8, fields, ' ');
    while (parts.next()) |p| : (n += 1) words[n] = .{ .str = p };
    return ztcl.value.newList(it.alloc(), words[0..n]);
}

/// The most words of an event.
pub const max_words = 16;

fn int(word: []const u8) i32 {
    return std.fmt.parseInt(i32, word, 10) catch 0;
}

/// A word of Tk, or empty for "??", the word of a field that the event
/// does not have.
fn text(word: []const u8) []const u8 {
    return if (std.mem.eql(u8, word, "??")) "" else word;
}

/// The event of `words` (the words after the name of the command), with
/// no widget: the caller sets it. Null when the words do not fit.
pub fn parse(comptime E: type, words: []const []const u8) ?E {
    var e: E = undefined;
    switch (E) {
        t.Press => {},
        t.Scroll => {
            if (words.len < 2) return null;
            e.first = std.fmt.parseFloat(f64, words[0]) catch return null;
            e.last = std.fmt.parseFloat(f64, words[1]) catch return null;
        },
        t.View => {
            if (words.len < 2) return null;
            e.action = std.meta.stringToEnum(t.ViewAction, words[0]) orelse return null;
            e.fraction = 0;
            e.number = 0;
            e.what = .units;
            switch (e.action) {
                .moveto => e.fraction = std.fmt.parseFloat(f64, words[1]) catch return null,
                .scroll => {
                    if (words.len < 3) return null;
                    const n = std.fmt.parseFloat(f64, words[1]) catch return null;
                    if (!std.math.isFinite(n) or @abs(n) > 1e9) return null;
                    e.number = @intFromFloat(@round(n));
                    e.what = std.meta.stringToEnum(t.ScrollUnit, words[2]) orelse return null;
                },
            }
        },
        t.Data, t.Action => e.data = if (words.len > 0) words[words.len - 1] else "",
        t.Path => e.data = if (words.len > 0) words[0] else "",
        t.Validate => {
            if (words.len < 6) return null;
            e.action = std.fmt.parseInt(i32, words[0], 10) catch -1;
            e.index = std.fmt.parseInt(i32, words[1], 10) catch -1;
            e.new = words[2];
            e.old = words[3];
            e.change = words[4];
            e.reason = words[5];
        },
        t.Event => {
            if (words.len < 12) return null;
            e.x = int(words[0]);
            e.y = int(words[1]);
            e.x_root = int(words[2]);
            e.y_root = int(words[3]);
            e.button = int(words[4]);
            e.keysym = text(words[5]);
            e.char = text(words[6]);
            e.delta = std.fmt.parseFloat(f64, words[7]) catch 0;
            e.width = int(words[8]);
            e.height = int(words[9]);
            e.state = int(words[10]);
            e.data = text(words[11]);
        },
        else => @compileError("event: no words for " ++ @typeName(E)),
    }
    return e;
}

/// The event type of a callback option type such as `?Callback(Scroll)`.
pub fn Of(comptime T: type) type {
    const C = switch (@typeInfo(T)) {
        .optional => |o| o.child,
        else => T,
    };
    return C.Of;
}

/// True when `T` is a `Callback` type.
pub fn isCallback(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "Of") and T == t.Callback(T.Of);
}
