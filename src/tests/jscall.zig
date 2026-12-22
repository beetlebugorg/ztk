//! Tests of the calls of a page (`src/jscall.zig`): a word is never
//! script text, a list of the page is a Tcl list, and the command of a
//! function ends with its widget. The page is a fake one, which keeps the
//! ids that it must drop and gives the arguments back.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const jscall = @import("../jscall.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

var calls: jscall = undefined;
var fail_next = false;
var dropped: [8]u32 = undefined;
var dropped_len: usize = 0;
var got: [256]u8 = undefined;
var got_len: usize = 0;

fn pageCall(id: u32, args: []const u8) i32 {
    got_len = args.len;
    @memcpy(got[0..args.len], args);
    var out: Items = .{};
    defer out.list.deinit(t.allocator);
    out.text(if (fail_next) "no [exit] $x" else if (id == 1) "one {" else "other") catch return 1;
    _ = calls.setReply(out.list.items);
    return @intFromBool(fail_next);
}

fn pageDrop(id: u32) void {
    dropped[dropped_len] = id;
    dropped_len += 1;
}

const Items = struct {
    list: std.ArrayList(u8) = .empty,

    fn head(s: *Items, kind: u32, n: u32) !void {
        var b: [8]u8 = undefined;
        std.mem.writeInt(u32, b[0..4], kind, .little);
        std.mem.writeInt(u32, b[4..8], n, .little);
        try s.list.appendSlice(t.allocator, &b);
    }
    fn text(s: *Items, v: []const u8) !void {
        try s.head(0, @intCast(v.len));
        try s.list.appendSlice(t.allocator, v);
    }
};

/// Runs the command of `words`. A word "\x01N" is the function N.
fn run(words: []const []const u8) ztcl.Error!ztcl.Value {
    var s: Items = .{};
    defer s.list.deinit(t.allocator);
    for (words) |w| {
        if (w.len == 2 and w[0] == 1) try s.head(1, w[1] - '0') else try s.text(w);
    }
    return calls.run(s.list.items);
}

fn start(h: *Harness) !void {
    try h.init();
    fail_next = false;
    dropped_len = 0;
    calls.init(t.allocator, h.app, .{ .call = pageCall, .drop = pageDrop });
}

test "jscall: a word of a page is one argument, never code (ztk#1138)" {
    var h: Harness = undefined;
    try start(&h);
    defer calls.deinit();
    defer h.deinit();
    for ([_][]const u8{ "a b", "[set ::bad 1]", "{", "}", "a}{b", "$::env", "\"", "\\", "a\nb;set ::bad 1", "#x", "", "é\u{1f600}" }) |v| {
        const r = try run(&.{ "set", "::v", v });
        try t.expectEqualStrings(v, try h.it.str(r));
        const same = try run(&.{ "string", "cat", v });
        try t.expectEqualStrings(v, try h.it.str(same));
    }
    try t.expectEqualStrings("0", try h.eval("info exists ::bad"));
    // The name of the command is a word too.
    try t.expectError(error.TclError, run(&.{"set ::bad 1"}));
    try t.expectEqualStrings("invalid command name \"set ::bad 1\"", try h.it.str(h.it.result));
    // A list with a list in it.
    var s: Items = .{};
    defer s.list.deinit(t.allocator);
    try s.text("lindex");
    try s.head(2, 2);
    try s.text("a b");
    try s.head(2, 2);
    try s.text("[c]");
    try s.text("{");
    try s.text("1");
    try s.text("0");
    try t.expectEqualStrings("[c]", try h.it.str(try calls.run(s.list.items)));
    // Bytes that end too early, and no words.
    try t.expectError(error.TclError, calls.run(s.list.items[0 .. s.list.items.len - 1]));
    try t.expectError(error.TclError, calls.run(""));
}

test "jscall: a function is a command, and it ends with its widget (ztk#1138)" {
    var h: Harness = undefined;
    try start(&h);
    defer calls.deinit();
    defer h.deinit();
    _ = try run(&.{ "button", ".b", "-command", "\x011" });
    try t.expectEqualStrings("::ztk::js::1", try h.eval(".b cget -command"));
    try t.expectEqualStrings("one {", try h.eval(".b invoke"));
    _ = try h.eval("::ztk::js::1 {a b} {}");
    try t.expectEqualStrings("\x03\x00\x00\x00a b\x00\x00\x00\x00", got[0..got_len]);
    fail_next = true;
    try t.expectEqualStrings("no [exit] $x", try h.evalError(".b invoke"));
    fail_next = false;
    // A second function of the same widget, and one of a child.
    _ = try run(&.{ ".b", "configure", "-command", "\x012" });
    _ = try run(&.{ "bind", ".b", "<Destroy>", "\x013" });
    _ = try run(&.{ "after", "100000", "\x014" });
    try t.expectEqual(0, dropped_len);
    got_len = 99;
    _ = try h.eval("destroy .b");
    // The binding of <Destroy> ran before the end of its command.
    try t.expectEqual(0, got_len);
    try t.expectEqualSlices(u32, &.{ 1, 2, 3 }, dropped[0..dropped_len]);
    // The function with no widget stays until a script deletes it.
    try t.expectEqualStrings("::ztk::js::4", try h.eval("info commands ::ztk::js::*"));
    _ = try h.eval("rename ::ztk::js::4 {}");
    try t.expectEqual(4, dropped[3]);
    // A command that fails keeps no function.
    try t.expectError(error.TclError, run(&.{ "button", ".x", "-nosuch", "\x015" }));
    try t.expectEqual(5, dropped[4]);
    try t.expectEqualStrings("", try h.eval("info commands ::ztk::js::*"));
}

test "jscall: the commands that wait" {
    var s: Items = .{};
    defer s.list.deinit(t.allocator);
    try s.text("::tk_messageBox");
    try t.expect(jscall.canWait(s.list.items));
    s.list.clearRetainingCapacity();
    try s.text("update");
    try t.expect(!jscall.canWait(s.list.items));
    try t.expect(!jscall.canWait("\x00"));
}
