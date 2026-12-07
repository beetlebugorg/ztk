//! Tests of the Zig API (src/api.zig) on the headless backend.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const api = @import("../api.zig");
const t = std.testing;

fn start(ui: *api.Ui) !void {
    try ui.init(t.allocator, .{ .headless = true, .io = t.io });
}

test "api: create, set, typed get, pack, and destroy" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    try ui.title("Hello");
    const f = try api.Frame.create(&ui, ui.root(), .{ .width = 200, .height = 100, .relief = .groove });
    try f.pack(.{ .fill = .both, .expand = true });
    const l = try api.Label.create(&ui, f, .{ .text = "Hello", .anchor = .w });
    try l.pack(.{ .side = .top, .padx = 4 });
    try t.expectEqualStrings("Hello", try l.get(.text));
    try t.expectEqual(api.Anchor.w, try l.get(.anchor));
    try t.expectEqual(@as(i32, 200), try f.get(.width));
    try t.expectEqual(api.Relief.groove, try f.get(.relief));
    // Only the fields that are not null change.
    try l.set(.{ .text = "Bye" });
    try t.expectEqualStrings("Bye", try l.get(.text));
    try t.expectEqual(api.Anchor.w, try l.get(.anchor));
    try t.expectError(error.Refused, l.set(.{ .foreground = "not-a-color" }));
    try t.expect(std.mem.indexOf(u8, ui.lastError(), "not-a-color") != null);
    try ui.update();
    try l.destroy();
    try t.expect(!l.exists());
    try t.expectError(error.Destroyed, l.set(.{ .text = "x" }));
    try t.expectError(error.Destroyed, l.get(.text));
}

test "api: grid" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Label.create(&ui, ui.root(), .{ .text = "a" });
    try l.grid(.{ .row = 1, .column = 2, .sticky = "nsew" });
    const r = try ui.it.eval("dict get [grid info .w1] -column");
    try t.expectEqualStrings("2", try ui.it.str(r));
}

test "api: the accessible name, from Zig and from Tcl" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Label.create(&ui, ui.root(), .{ .text = "★", .a11y = .{ .name = "Favorite", .description = "Marks the item" } });
    var buf: [64]u8 = undefined;
    const script = try std.fmt.bufPrint(&buf, "ztk::accessible {s}", .{l.widget.path});
    try t.expectEqualStrings("-name Favorite -description {Marks the item}", try ui.it.str(try ui.it.eval(script)));
    _ = try ui.it.eval("label .x -text Plain; ztk::accessible .x -name {Plain label}");
    try t.expectEqualStrings("Plain label", try ui.it.str(try ui.it.eval("lindex [ztk::accessible .x] 1")));
}

test "api: a callback calls a method of the state" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const State = struct {
        n: u32 = 0,
        fn press(s: *@This(), _: api.Press) void {
            s.n += 1;
        }
    };
    var state: State = .{};
    const w = try ui.create("button", ui.root(), .{ .command = api.Callback(api.Press).from(&state, State.press) });
    var buf: [64]u8 = undefined;
    _ = ui.it.eval(try std.fmt.bufPrint(&buf, "{s} invoke; {s} invoke", .{ w.path, w.path })) catch |e| {
        std.debug.print("error: {s}\n", .{ui.lastError()});
        return e;
    };
    try t.expectEqual(@as(u32, 2), state.n);
}
