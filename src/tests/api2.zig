//! Tests of the Zig API (src/api.zig) and of the C ABI (src/abi.zig) on
//! the headless backend: the second part of tests/api.zig, in its own
//! file so that the two compile in two parts of the tests (build.zig,
//! -Dtest-group).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const api = @import("../api.zig");
const t = std.testing;

fn start(ui: *api.Ui) !void {
    try ui.init(t.allocator, .{ .headless = true, .io = t.io });
}

test "api: the C ABI runs a widget command from the handle, as Tcl would" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    const e = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    const h = try c.handle(e.path);
    const p: abi.Value = .{ .str = e.path };

    try c.runWidget(h, &.{ p, .{ .str = "insert" }, .{ .str = "end" }, .{ .str = "hi" } });
    try t.expectEqualStrings("hi", try c.runWidgetText(h, &.{ p, .{ .str = "get" } }));

    // One compute unit, as a call through Tcl spends.
    const before = ui.it.compute_limit;
    _ = try c.runWidgetText(h, &.{ p, .{ .str = "get" } });
    const direct = before - ui.it.compute_limit;
    const before2 = ui.it.compute_limit;
    _ = try c.runText(&.{ p, .{ .str = "get" } });
    try t.expectEqual(before2 - ui.it.compute_limit, direct);

    // A bad subcommand is an error, with the message of Tcl.
    try t.expectError(error.Refused, c.runWidgetText(h, &.{ p, .{ .str = "nosuch" } }));

    // With a trace of execution, the call goes through Tcl.
    var buf: [128]u8 = undefined;
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "proc saw args {{incr ::seen}}; trace add execution {s} enter saw", .{e.path}));
    _ = try ui.it.eval("set ::seen 0");
    _ = try c.runWidgetText(h, &.{ p, .{ .str = "get" } });
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval("set ::seen")));

    // A delete of the command destroys the widget, as in Tk, so a call
    // through the handle finds no widget.
    const e2 = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    const h2 = try c.handle(e2.path);
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "rename {s} {{}}", .{e2.path}));
    try t.expectError(error.Destroyed, c.runWidgetText(h2, &.{ .{ .str = e2.path }, .{ .str = "get" } }));
}

test "api: the flag group of canvas_pick is a word with true only" {
    const abi = @import("../abi.zig");
    const abi_export = @import("../abi_export.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    const w = (try api.Canvas.create(&ui, ui.root(), .{})).widget;
    var buf: [256]u8 = undefined;
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "pack {s}; {s} create group; {s} create rectangle 10 10 90 90 -fill red -parent 1; update", .{ w.path, w.path, w.path }));
    const eq = t.expectEqualStrings;
    // The C ABI runs the widget from its handle. The item 2 is in the
    // group 1; `-group 0` is an error.
    const call = abi_export.CallOf(api.call_decls.canvas_pick);
    const Opts = abi_export.CallOptions(@import("../api/types.zig").CanvasPick);
    const k = try c.handle(w.path);
    try eq("1", try call.run(&c, .{ k, 50, 50, &Opts{ .set_group = true, .group = true } }));
    try eq("2", try call.run(&c, .{ k, 50, 50, &Opts{ .set_group = true, .group = false } }));
    try eq("2", try call.run(&c, .{ k, 50, 50, &Opts{ .group = true } }));

    // `Widget.run`: a proc gives the words after the path back.
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "rename {s} real; proc {s} args {{return $args}}", .{ w.path, w.path }));
    try eq("pick 5.0 6.0 -group", try w.canvasPick(.{ .x = 5, .y = 6, .group = true }));
    try eq("pick 5.0 6.0", try w.canvasPick(.{ .x = 5, .y = 6, .group = false }));
    try eq("pick 5.0 6.0", try w.canvasPick(.{ .x = 5, .y = 6 }));
}

/// The typed calls of the entry and the canvas, through the C ABI.
const fast = struct {
    const abi = @import("../abi.zig");
    fn Of(comptime d: anytype) type {
        return @import("../abi_export.zig").CallOf(d);
    }
    const D = api.call_decls;
    fn entry_get(c: *abi.Ui, h: u64) !?[]const u8 {
        return try Of(D.entry_get).run(c, .{h});
    }
    fn entry_insert(c: *abi.Ui, h: u64, i: [*:0]const u8, x: [*:0]const u8) !bool {
        try Of(D.entry_insert).run(c, .{ h, i, x });
        return true;
    }
    fn entry_delete(c: *abi.Ui, h: u64, a: [*:0]const u8, b: [*:0]const u8) !bool {
        try Of(D.entry_delete).run(c, .{ h, a, b });
        return true;
    }
    fn entry_set_cursor(c: *abi.Ui, h: u64, i: [*:0]const u8) !bool {
        try Of(D.entry_set_cursor).run(c, .{ h, i });
        return true;
    }
    fn entry_select(c: *abi.Ui, h: u64, a: [*:0]const u8, b: [*:0]const u8) !bool {
        try Of(D.entry_select).run(c, .{ h, a, b });
        return true;
    }
    fn entry_clear_selection(c: *abi.Ui, h: u64) !bool {
        try Of(D.entry_clear_selection).run(c, .{h});
        return true;
    }
    fn canvas_move(c: *abi.Ui, h: u64, i: [*:0]const u8, dx: i64, dy: i64) !bool {
        try Of(D.canvas_move).run(c, .{ h, i, dx, dy });
        return true;
    }
    fn canvas_coords(c: *abi.Ui, h: u64, i: [*:0]const u8, x: [*:0]const u8) !bool {
        try Of(D.canvas_coords).run(c, .{ h, i, x });
        return true;
    }
};

test "api: the typed entry calls of the C ABI give what Tcl gives" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    var buf: [160]u8 = undefined;
    // A ttk entry and a classic entry, each with the same edits through
    // the fast path and through Tcl.
    inline for (.{ "ttk::entry", "entry" }) |cls| {
        _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} .f1; {s} .t1", .{ cls, cls }));
        const h = try c.handle(".f1");
        try t.expect(try fast.entry_insert(&c, h, "end", "hello world"));
        try t.expect(try fast.entry_delete(&c, h, "5", "end"));
        try t.expect(try fast.entry_insert(&c, h, "0", ">"));
        _ = try ui.it.eval(".t1 insert end {hello world}; .t1 delete 5 end; .t1 insert 0 >");
        try t.expectEqualStrings(try ui.it.str(try ui.it.eval(".t1 get")), (try fast.entry_get(&c, h)).?);
        // The cursor and the selection, as through Tcl.
        try t.expect(try fast.entry_set_cursor(&c, h, "2"));
        try t.expect(try fast.entry_select(&c, h, "1", "end"));
        _ = try ui.it.eval(".t1 icursor 2; .t1 selection range 1 end");
        inline for (.{ "index insert", "index sel.first", "index sel.last" }) |q| {
            const a = try ui.it.str(try ui.it.eval(".f1 " ++ q));
            const b = try ui.it.str(try ui.it.eval(".t1 " ++ q));
            try t.expectEqualStrings(b, a);
        }
        try t.expect(try fast.entry_clear_selection(&c, h));
        try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval(".f1 selection present")));
        try t.expectError(error.Refused, fast.entry_select(&c, h, "0", "nowhere"));
        // A bad index is the error of Tcl.
        try t.expectError(error.Refused, fast.entry_insert(&c, h, "nowhere", "x"));
        // A disabled entry takes no edit, as through Tcl.
        _ = try ui.it.eval(if (comptime std.mem.eql(u8, cls, "entry")) ".f1 configure -state disabled" else ".f1 state disabled");
        try t.expect(try fast.entry_insert(&c, h, "end", "!"));
        try t.expectEqualStrings(">hello", (try fast.entry_get(&c, h)).?);
        // One compute unit, as a call through Tcl.
        const before = ui.it.compute_limit;
        _ = try fast.entry_get(&c, h);
        try t.expectEqual(before - 1, ui.it.compute_limit);
        _ = try ui.it.eval("destroy .f1 .t1");
    }
    // A spinbox runs its widget command; a label has no get.
    _ = try ui.it.eval("label .l; spinbox .s");
    const hs = try c.handle(".s");
    try t.expect(try fast.entry_insert(&c, hs, "end", "12"));
    try t.expectEqualStrings("12", (try fast.entry_get(&c, hs)).?);
    try t.expectError(error.Refused, fast.entry_get(&c, try c.handle(".l")));
}

test "api: the typed grid of the C ABI gives what grid of Tcl gives" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    // The fields of ztk_grid_options (src/abi_export.zig).
    const Opts = struct {
        set_row: bool = false,
        row: i64 = 0,
        set_column: bool = false,
        column: i64 = 0,
        set_rowspan: bool = false,
        rowspan: i64 = 0,
        set_columnspan: bool = false,
        columnspan: i64 = 0,
        sticky: ?[*:0]const u8 = null,
        set_padx: bool = false,
        padx: i64 = 0,
        set_padx_right: bool = false,
        padx_right: i64 = 0,
        set_pady: bool = false,
        pady: i64 = 0,
        set_pady_bottom: bool = false,
        pady_bottom: i64 = 0,
        set_ipadx: bool = false,
        ipadx: i64 = 0,
        set_ipady: bool = false,
        ipady: i64 = 0,
        in_: u64 = 0,
    };
    _ = try ui.it.eval("frame .p; frame .p.a; frame .p.b; frame .q; frame .q.a; frame .q.b");
    const o: Opts = .{ .set_row = true, .row = 2, .set_column = true, .column = 1, .set_columnspan = true, .columnspan = 2, .sticky = "nsew", .set_padx = true, .padx = 2, .set_padx_right = true, .padx_right = 5, .set_pady = true, .pady = 3, .set_ipady = true, .ipady = 4 };
    const call = abi.adapt.ztkCall(api.call_decls.grid);
    const before = ui.it.compute_limit;
    try call.run(&c, try c.handle(".p.a"), o);
    try t.expectEqual(before - 1, ui.it.compute_limit);
    try call.run(&c, try c.handle(".p.b"), Opts{});
    _ = try ui.it.eval("grid .q.a -row 2 -column 1 -columnspan 2 -sticky nsew -padx {2 5} -pady 3 -ipady 4; grid .q.b");
    inline for (.{ "a", "b" }) |n| {
        const x = try ui.it.str(try ui.it.eval("string map {.p .q} [grid info .p." ++ n ++ "]"));
        const y = try ui.it.str(try ui.it.eval("grid info .q." ++ n));
        try t.expectEqualStrings(y, x);
    }
    // A second call changes only the options that it sets.
    try call.run(&c, try c.handle(".p.a"), Opts{ .set_row = true, .row = 0 });
    try t.expectEqualStrings("-in .p -column 1 -row 0 -columnspan 2 -rowspan 1 -ipadx 0 -ipady 4 -padx {2 5} -pady 3 -sticky nesw", try ui.it.str(try ui.it.eval("grid info .p.a")));
    // A bad sticky or a toplevel is the error of Tcl.
    try t.expectError(error.Refused, call.run(&c, try c.handle(".p.a"), Opts{ .sticky = "q" }));
    try t.expectError(error.Refused, call.run(&c, try c.handle("."), Opts{}));
    // A value out of the range of Tcl is refused with the message of Tcl.
    try t.expectError(error.Refused, call.run(&c, try c.handle(".p.a"), Opts{ .set_row = true, .row = -1 }));
    try t.expectEqualStrings("bad row value \"-1\": must be a non-negative integer", try ui.it.str(ui.it.result));
    try t.expectError(error.Refused, call.run(&c, try c.handle(".p.a"), Opts{ .set_rowspan = true, .rowspan = 0 }));
    try t.expectError(error.Refused, call.run(&c, try c.handle(".p.a"), Opts{ .set_ipadx = true, .ipadx = -2 }));
    // -in, and another grid: the core, with no words of Tcl.
    _ = try ui.it.eval("rename grid tk_grid; proc grid args {error no}");
    try call.run(&c, try c.handle(".p.b"), Opts{ .in_ = try c.handle(".p"), .set_row = true, .row = 5 });
    _ = try ui.it.eval("rename grid {}; rename tk_grid grid");
    try t.expectEqualStrings("5", try ui.it.str(try ui.it.eval("dict get [grid info .p.b] -row")));
}

test "api: the typed place of the C ABI gives what place of Tcl gives" {
    const abi = @import("../abi.zig");
    const types = @import("../api/types.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    // The fields of ztk_place_options (src/abi_export.zig).
    const Opts = struct {
        set_x: bool = false,
        x: i64 = 0,
        set_y: bool = false,
        y: i64 = 0,
        set_relx: bool = false,
        relx: f64 = 0,
        set_rely: bool = false,
        rely: f64 = 0,
        set_width: bool = false,
        width: i64 = 0,
        set_height: bool = false,
        height: i64 = 0,
        set_relwidth: bool = false,
        relwidth: f64 = 0,
        set_relheight: bool = false,
        relheight: f64 = 0,
        set_anchor: bool = false,
        anchor: c_int = 0,
        set_bordermode: bool = false,
        bordermode: c_int = 0,
        in_: u64 = 0,
    };
    _ = try ui.it.eval("frame .p; frame .p.f; frame .p.a; frame .q; frame .q.f; frame .q.a");
    const call = abi.adapt.ztkCall(api.call_decls.place);
    const before = ui.it.compute_limit;
    try call.run(&c, try c.handle(".p.a"), Opts{ .set_x = true, .x = 4, .set_rely = true, .rely = 0.5, .set_width = true, .width = 30, .set_relheight = true, .relheight = 0.25, .set_anchor = true, .anchor = @backingInt(types.Anchor.center), .set_bordermode = true, .bordermode = @backingInt(types.BorderMode.outside), .in_ = try c.handle(".p.f") });
    try t.expectEqual(before - 1, ui.it.compute_limit);
    _ = try ui.it.eval("place .q.a -x 4 -rely 0.5 -width 30 -relheight 0.25 -anchor center -bordermode outside -in .q.f");
    try t.expectEqualStrings(try ui.it.str(try ui.it.eval("place info .q.a")), try ui.it.str(try ui.it.eval("string map {.p .q} [place info .p.a]")));
    // A second call changes only the options that it sets.
    try call.run(&c, try c.handle(".p.a"), Opts{ .set_y = true, .y = 7 });
    _ = try ui.it.eval("place .q.a -y 7");
    try t.expectEqualStrings(try ui.it.str(try ui.it.eval("place info .q.a")), try ui.it.str(try ui.it.eval("string map {.p .q} [place info .p.a]")));
    // The errors of Tcl, and a bad enum.
    try t.expectError(error.Refused, call.run(&c, try c.handle(".p.a"), Opts{ .in_ = try c.handle(".p.a") }));
    try t.expectEqualStrings("can't place \".p.a\" relative to itself", try ui.it.str(ui.it.result));
    try t.expectError(error.Refused, call.run(&c, try c.handle("."), Opts{}));
    try t.expectError(error.BadArgument, call.run(&c, try c.handle(".p.a"), Opts{ .set_bordermode = true, .bordermode = 7 }));
}

test "api: winfo, focus, and clipboard of the C ABI run their typed core" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    _ = try ui.it.eval("frame .f -width 40 -height 30; pack .f; entry .e; pack .e; update");
    const f = try c.handle(".f");
    // The command of Tcl is not looked up: another winfo does not see the calls.
    _ = try ui.it.eval("rename winfo tk_winfo; proc winfo args {error no}");
    defer _ = ui.it.eval("rename winfo {}; rename tk_winfo winfo") catch {};
    try t.expectEqual(@as(i64, 40), try abi.adapt.ztkCall(api.call_decls.winfo_width).call(&c, .{f}));
    try t.expectEqual(true, try abi.adapt.ztkCall(api.call_decls.winfo_exists).call(&c, .{f}));
    try t.expectEqualStrings("Frame", try abi.adapt.ztkCall(api.call_decls.winfo_class).call(&c, .{f}));
    try t.expectEqualStrings("pack", try abi.adapt.ztkCall(api.call_decls.winfo_manager).call(&c, .{f}));
    try abi.adapt.ztkCall(api.call_decls.focus).call(&c, .{try c.handle(".e")});
    try t.expectEqualStrings(".e", try ui.it.str(try ui.it.eval("focus")));
    try abi.adapt.ztkCall(api.call_decls.clipboard_clear).call(&c, .{f});
    try abi.adapt.ztkCall(api.call_decls.clipboard_append).call(&c, .{ f, @as([*:0]const u8, "copied") });
    try t.expectEqualStrings("copied", try abi.adapt.ztkCall(api.call_decls.clipboard_get).call(&c, .{f}));
    try t.expectEqualStrings("copied", try ui.it.str(try ui.it.eval("clipboard get")));
    // wm runs its core with the typed arguments.
    _ = try ui.it.eval("toplevel .top");
    const top = try c.handle(".top");
    try abi.adapt.ztkCall(api.call_decls.wm_set_title).call(&c, .{ top, @as([*:0]const u8, "Typed") });
    try abi.adapt.ztkCall(api.call_decls.wm_set_minsize).call(&c, .{ top, @as(i64, 50), @as(i64, 60) });
    try abi.adapt.ztkCall(api.call_decls.wm_withdraw).call(&c, .{top});
    try t.expectEqualStrings("withdrawn", try abi.adapt.ztkCall(api.call_decls.wm_get_state).call(&c, .{top}));
    _ = try ui.it.eval("rename winfo {}; rename tk_winfo winfo");
    try t.expectEqualStrings("Typed {50 60}", try ui.it.str(try ui.it.eval("list [wm title .top] [wm minsize .top]")));
    try t.expectError(error.Refused, abi.adapt.ztkCall(api.call_decls.wm_withdraw).call(&c, .{f}));
    try t.expectEqualStrings("window \".f\" isn't a top-level window", try ui.it.str(ui.it.result));
    _ = try ui.it.eval("rename winfo tk_winfo; proc winfo args {error no}");
}

test "api: the typed canvas move and coords of the C ABI give what Tcl gives" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    _ = try ui.it.eval("canvas .a; canvas .b; foreach w {.a .b} { $w create rectangle 1 2 3 4 -tags r; $w create line 0 0 5 5 -tags r; $w create oval 0 0 9 9 }");
    const h = try c.handle(".a");
    const before = ui.it.compute_limit;
    try t.expect(try fast.canvas_move(&c, h, "r", 3, -4));
    try t.expectEqual(before - 1, ui.it.compute_limit);
    try t.expect(try fast.canvas_coords(&c, h, "3", "10 11 2c 13"));
    try t.expect(try fast.canvas_coords(&c, h, "2", "0 0 1 1 2 2"));
    _ = try ui.it.eval(".b move r 3 -4; .b coords 3 10 11 2c 13; .b coords 2 0 0 1 1 2 2");
    inline for (.{ "1", "2", "3" }) |id| {
        const x = try ui.it.str(try ui.it.eval(".a coords " ++ id));
        const y = try ui.it.str(try ui.it.eval(".b coords " ++ id));
        try t.expectEqualStrings(y, x);
    }
    // No item: nothing changes, as in Tcl.
    try t.expect(try fast.canvas_move(&c, h, "nothing", 1, 1));
    try t.expect(try fast.canvas_coords(&c, h, "nothing", "1 2 3 4"));
    // A bad distance or count is the error of Tcl.
    try t.expectError(error.Refused, fast.canvas_coords(&c, h, "1", "1 2 x 4"));
    try t.expectError(error.Refused, fast.canvas_coords(&c, h, "1", "1 2 3"));
    // A label has no move: the error of its widget command.
    _ = try ui.it.eval("label .l");
    try t.expectError(error.Refused, fast.canvas_move(&c, try c.handle(".l"), "1", 1, 1));
}

test "api: the typed pack of the C ABI gives what pack of Tcl gives" {
    const abi = @import("../abi.zig");
    const types = @import("../api/types.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    // The fields of ztk_pack_options (src/abi_export.zig).
    const Opts = struct {
        set_side: bool = false,
        side: c_int = 0,
        set_fill: bool = false,
        fill: c_int = 0,
        set_expand: bool = false,
        expand: bool = false,
        set_anchor: bool = false,
        anchor: c_int = 0,
        set_padx: bool = false,
        padx: i64 = 0,
        set_padx_right: bool = false,
        padx_right: i64 = 0,
        set_pady: bool = false,
        pady: i64 = 0,
        set_pady_bottom: bool = false,
        pady_bottom: i64 = 0,
        set_ipadx: bool = false,
        ipadx: i64 = 0,
        set_ipady: bool = false,
        ipady: i64 = 0,
        in_: u64 = 0,
        before: u64 = 0,
        after: u64 = 0,
    };
    _ = try ui.it.eval("frame .p; frame .p.a; frame .p.b; frame .q; frame .q.a; frame .q.b");
    const o: Opts = .{
        .set_side = true,
        .side = @backingInt(types.Side.left),
        .set_fill = true,
        .fill = @backingInt(types.Fill.y),
        .set_expand = true,
        .expand = true,
        .set_anchor = true,
        .anchor = @backingInt(types.Anchor.n),
        .set_padx = true,
        .padx = 2,
        .set_pady = true,
        .pady = 3,
        .set_pady_bottom = true,
        .pady_bottom = 4,
        .set_ipadx = true,
        .ipadx = 5,
    };
    const call = abi.adapt.ztkCall(api.call_decls.pack);
    const before = ui.it.compute_limit;
    try call.run(&c, try c.handle(".p.a"), o);
    try t.expectEqual(before - 1, ui.it.compute_limit);
    try call.run(&c, try c.handle(".p.b"), Opts{});
    _ = try ui.it.eval("pack .q.a -side left -fill y -expand 1 -anchor n -padx 2 -pady {3 4} -ipadx 5; pack .q.b");
    inline for (.{ "a", "b" }) |n| {
        const x = try ui.it.str(try ui.it.eval("string map {.p .q} [pack info .p." ++ n ++ "]"));
        const y = try ui.it.str(try ui.it.eval("pack info .q." ++ n));
        try t.expectEqualStrings(y, x);
    }
    try t.expectEqualStrings(".p.a .p.b", try ui.it.str(try ui.it.eval("pack slaves .p")));
    // A second call changes only the options that it sets.
    try call.run(&c, try c.handle(".p.a"), Opts{ .set_side = true, .side = @backingInt(types.Side.top) });
    try t.expectEqualStrings("-in .p -anchor n -expand 1 -fill y -ipadx 5 -ipady 0 -padx 2 -pady {3 4} -side top", try ui.it.str(try ui.it.eval("pack info .p.a")));
    // -before and -after give the place in the list, with no words of Tcl.
    try call.run(&c, try c.handle(".p.b"), Opts{ .before = try c.handle(".p.a") });
    try t.expectEqualStrings(".p.b .p.a", try ui.it.str(try ui.it.eval("pack slaves .p")));
    try call.run(&c, try c.handle(".p.b"), Opts{ .after = try c.handle(".p.a") });
    try t.expectEqualStrings(".p.a .p.b", try ui.it.str(try ui.it.eval("pack slaves .p")));
    // A pad below 0 is refused with the message of Tcl, and an enum out
    // of its range is a bad argument.
    try t.expectError(error.Refused, call.run(&c, try c.handle(".p.a"), Opts{ .set_padx = true, .padx = -1 }));
    try t.expectEqualStrings("bad padx value \"-1\": must be positive screen distance", try ui.it.str(ui.it.result));
    try t.expectError(error.BadArgument, call.run(&c, try c.handle(".p.a"), Opts{ .set_side = true, .side = 9 }));
    try t.expectError(error.Refused, call.run(&c, try c.handle("."), Opts{}));
    // The call runs the core, not the command of Tcl: another pack does
    // not see it.
    _ = try ui.it.eval("rename pack tk_pack; proc pack args {error no}");
    _ = try ui.it.eval("frame .p.c");
    try call.run(&c, try c.handle(".p.c"), Opts{ .in_ = try c.handle(".p") });
    _ = try ui.it.eval("rename pack {}; rename tk_pack pack");
    try t.expectEqualStrings(".p.a .p.b .p.c", try ui.it.str(try ui.it.eval("pack slaves .p")));
}

test "api: font, image, option, bindtags, selection, tk, and tkwait" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    // font
    try t.expectEqualStrings("big", try ui.fontCreate(.{ .name = "big", .family = "Helvetica", .size = 20, .weight = "bold" }));
    try t.expectEqualStrings("bold", try ui.fontActual("big", "-weight"));
    try t.expect(try ui.fontMeasure("big", "hello") > 0);
    try t.expect(try ui.fontMetrics("big", "-linespace") > 0);
    try ui.fontSet(.{ .name = "big", .size = 30 });
    try t.expectEqualStrings("30", try ui.it.str(try ui.it.eval("font configure big -size")));
    try t.expect((try ui.fontFamilies()).len > 0);
    try ui.fontDelete("big");
    try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval("expr {\"big\" in [font names]}")));
    // image: a PNG of one pixel
    const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
    try t.expectEqualStrings("dot", try ui.imageCreatePhoto(.{ .name = "dot", .data = png }));
    try t.expectEqual(@as(i64, 1), try ui.imageWidth("dot"));
    try t.expectEqual(@as(i64, 1), try ui.imageHeight("dot"));
    try t.expectEqualStrings("photo", try ui.imageType("dot"));
    try t.expect(std.mem.indexOf(u8, try ui.imageNames(), "dot") != null);
    try ui.imageDelete("dot");
    // option
    try ui.optionAdd("*Label.background", "gray90");
    const l = try api.Label.create(&ui, root, .{ .text = "x" });
    try t.expectEqualStrings("gray90", try l.widget.optionGet("background", "Background"));
    try ui.optionClear();
    try t.expectEqualStrings("", try l.widget.optionGet("background", "Background"));
    // bindtags
    const a = ui.arena.allocator();
    const tags = try a.dupe(u8, try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(a, "bindtags {s}", .{l.widget.path}))));
    try t.expectEqualStrings(tags, try l.widget.bindtagsGet());
    try l.widget.bindtagsSet("mytag all");
    try t.expectEqualStrings("mytag all", try l.widget.bindtagsGet());
    // selection
    try root.selectionClear(.{});
    try root.selectionClear(.{ .selection = "CLIPBOARD" });
    // tk
    const name = try a.dupe(u8, try ui.tkSetAppname("demo"));
    try t.expectEqualStrings(name, try ui.tkGetAppname());
    try ui.tkSetScaling(2.0);
    try t.expectEqual(@as(f64, 2.0), try std.fmt.parseFloat(f64, try ui.tkGetScaling()));
    const ws = try ui.tkWindowingsystem();
    try t.expect(std.mem.eql(u8, ws, "x11") or std.mem.eql(u8, ws, "aqua") or std.mem.eql(u8, ws, "win32"));
    // tkwait: a timer sets the variable and destroys the widget.
    _ = try ui.it.eval("after 1 {set ::done 1}");
    try ui.tkwaitVariable("done");
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval("set ::done")));
    const b = try api.Label.create(&ui, root, .{ .text = "gone" });
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "after 1 {{destroy {s}}}", .{b.widget.path}));
    try b.widget.tkwaitWindow();
    try t.expectEqualStrings("0", try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "winfo exists {s}", .{b.widget.path}))));
}

test "api: ztk::clock, snapshot, tree, hotkey, and limit" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const l = try api.Label.create(&ui, root, .{ .text = "pic" });
    try l.widget.pack(.{});
    try ui.update();
    try ui.clockSet(1000);
    try t.expectEqual(@as(i64, 1000), try ui.clockGet());
    const png = try ui.arena.allocator().dupe(u8, try l.widget.snapshot());
    try t.expect(std.mem.startsWith(u8, png, "iVBORw0KGgo"));
    try t.expectEqualStrings(png, try l.widget.snapshotAs(.png));
    // The base64 of "RIFF" and of "%PDF-".
    try t.expect(std.mem.startsWith(u8, try l.widget.snapshotAs(.webp), "UklGR"));
    try t.expect(std.mem.startsWith(u8, try l.widget.snapshotAs(.pdf), "JVBERi"));
    try t.expect(std.mem.indexOf(u8, try root.tree(), l.widget.path) != null);
    try t.expectEqualStrings("", try ui.hotkeyNames());
    // A shortcut of the system needs the grant of the embedder.
    const Nop = struct {
        fn press(_: *@This(), _: api.Press) void {}
    };
    var nop: Nop = .{};
    try t.expectError(error.Refused, ui.hotkeyAdd("Control-Alt-k", .from(&nop, Nop.press)));
    try t.expectEqualStrings("4", try ui.limitCompute(1000, "expr {2 + 2}"));
    try t.expectError(error.Refused, ui.limitCompute(50, "while 1 {}"));
}

test "api: ztk::inject, photo, animate, and flex" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const a = ui.arena.allocator();
    // inject: a click in the middle of a button runs its command.
    const Count = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var count: Count = .{};
    const b = try api.Button.create(&ui, root, .{ .text = "Go", .command = .from(&count, Count.press) });
    try b.widget.pack(.{});
    try ui.update();
    const x = try b.widget.winfoX() + @divTrunc(try b.widget.winfoWidth(), 2);
    const y = try b.widget.winfoY() + @divTrunc(try b.widget.winfoHeight(), 2);
    try root.injectMotion(.{ .x = x, .y = y });
    try root.injectPress(.{ .button = 1, .x = x, .y = y });
    try root.injectRelease(.{ .button = 1, .x = x, .y = y });
    try ui.update();
    try t.expectEqual(@as(u32, 1), count.n);
    // photo: a PNG of one pixel, scaled to 4 by 3.
    const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
    _ = try ui.imageCreatePhoto(.{ .name = "dot", .data = png });
    _ = try ui.imageCreatePhoto(.{ .name = "big" });
    try ui.photoResize(.{ .src = "dot", .dst = "big", .width = 4, .height = 3 });
    try t.expectEqual(@as(i64, 4), try ui.imageWidth("big"));
    try t.expectEqual(@as(i64, 3), try ui.imageHeight("big"));
    try ui.photoRotate(.{ .src = "big", .dst = "big", .degrees = 90 });
    try t.expectEqual(@as(i64, 3), try ui.imageWidth("big"));
    // animate
    const l = try api.Label.create(&ui, root, .{ .text = "fade" });
    const id = try a.dupe(u8, try l.widget.animate(.{ .option = "-background", .value = "red", .duration = 1000 }));
    try t.expect(std.mem.indexOf(u8, try ui.animateInfo(), id) != null);
    try ui.animateCancel(id);
    // flex
    const f = try api.Frame.create(&ui, root, .{});
    try f.widget.flexContainer(.{ .gap = "8", .direction = "column" });
    const item = try api.Label.create(&ui, f.widget, .{ .text = "item" });
    try item.widget.flexItem(.{ .grow = 1 });
    const info = try ui.it.str(try ui.it.eval(try std.fmt.allocPrint(a, "flex info {s}", .{item.widget.path})));
    try t.expect(std.mem.indexOf(u8, info, "-grow 1") != null);
    try item.widget.flexForget();
}

test "api: ztk::debug, game, and scene" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const root = ui.root();
    const a = ui.arena.allocator();
    // debug
    try ui.debugSetSources(true);
    const l = try api.Label.create(&ui, root, .{ .text = "why" });
    try l.widget.pack(.{});
    try ui.update();
    try t.expect(std.mem.indexOf(u8, try l.widget.debugWhyOption("-text"), "why") != null);
    try t.expect((try l.widget.debugGeometry()).len > 0);
    try t.expect(std.mem.indexOf(u8, try root.debugTree(), l.widget.path) != null);
    try ui.debugSetSources(false);
    try ui.debugSetSources(true);
    try ui.debugMark("m1");
    try t.expectEqualStrings("m1", try ui.debugMarks());
    try ui.debugForget("m1");
    // game
    const Steps = struct {
        n: u32 = 0,
        fn press(c: *@This(), _: api.Press) void {
            c.n += 1;
        }
    };
    var steps: Steps = .{};
    try ui.gameAction(.{ .name = "jump", .keys = "space" });
    try t.expect(!try ui.gamePressed("jump"));
    try ui.gameAxis(.{ .name = "x", .keys = "Left Right" });
    try t.expectEqual(@as(f64, 0), try ui.gameGetAxis("x"));
    try ui.gameLoop(.{ .update = .from(&steps, Steps.press), .rate = 60 });
    try ui.gamePause();
    try ui.gameStep(3);
    try t.expectEqual(@as(u32, 3), steps.n);
    try t.expectEqual(@as(i64, 3), try ui.gameTime());
    try ui.gameSetSeed(7);
    const r1 = try ui.gameRandomInt(1, 100);
    try ui.gameSetSeed(7);
    try t.expectEqual(r1, try ui.gameRandomInt(1, 100));
    const f = try ui.gameRandom();
    try t.expect(f >= 0 and f <= 1);
    try ui.gameSetScale(0.5);
    const loop = try ui.it.str(try ui.call(&.{ .{ .str = "ztk::game" }, .{ .str = "loop" } }));
    try t.expect(std.mem.indexOf(u8, loop, "-scale 0.5") != null);
    try t.expectError(error.Refused, ui.gameSetScale(17));
    try ui.gameStop();
    // scene
    const path = try a.dupe(u8, try ui.sceneCreate(.{ .pathname = ".sky", .width = "100", .height = "50" }));
    try t.expectEqualStrings(".sky", path);
    const sky = ui.window(path);
    try sky.sceneBackdrop("%W create rectangle 0 0 100 50 -fill navy");
    try sky.scenePaint(.{ .color = "#ffd27a", .x0 = 1, .y0 = 1, .x1 = 5, .y1 = 5 });
    try t.expect(std.mem.indexOf(u8, try sky.sceneInfo(), "items") != null);
}

test "api: the pictures of ztk::draw, native and through the calls" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const gpa = ui.app.gpa;
    // Native: a path and a picture of the drawing API, with no Tcl.
    const pic = try ui.picture("tri");
    var p: api.Ui.Draw.Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 20, 0);
    try p.lineTo(gpa, 10, 16);
    try p.close(gpa);
    try pic.fill(gpa, &p, .{ .color = .{ 1, 0, 0, 1 } });
    ui.pictureChanged();
    // The calls, as the C, Go, and Rust bindings make them.
    try t.expectEqualStrings("sq", try ui.drawCreate("sq"));
    try ui.drawFill(.{ .name = "sq", .d = "M 0 0 h 10 v 10 h -10 Z", .color = "#00ff00", .opacity = 0.5 });
    try ui.drawStroke(.{ .name = "sq", .d = "M 0 12 h 10", .color = "black", .width = 2, .cap = .round, .join = .bevel, .dash = "3 2" });
    try ui.drawPush(.{ .name = "sq", .transform = "1 0 0 1 20 0", .clip = "0 0 40 40", .opacity = 0.5 });
    try ui.drawRect(.{ .name = "sq", .x = 0, .y = 0, .width = 10, .height = 6, .color = "red", .radius = "2", .smooth = true, .borderwidth = 1, .bordercolor = "blue" });
    try ui.drawText(.{ .name = "sq", .x = 0, .y = 20, .text = "Hi", .font = "TkDefaultFont", .color = "black" });
    try ui.drawImage(.{ .name = "sq", .photo = "none", .x = 0, .y = 0, .width = 4, .height = 4, .nearest = true });
    try ui.drawPicture(.{ .name = "sq", .other = "tri", .transform = "0.5 0 0 0.5 0 0" });
    try ui.drawPop("sq");
    try t.expectEqualStrings("tri sq", try ui.drawNames());
    try t.expectEqualStrings("8", try ui.it.str(try ui.it.eval("dict get [ztk::draw info sq] commands")));
    // A canvas item shows the native picture.
    _ = try ui.it.eval("canvas .dc -width 60 -height 40; pack .dc; .dc create picture 10 10 -picture tri -tags t");
    try ui.update();
    try t.expectEqualStrings("10 10 30 26", try ui.it.str(try ui.it.eval(".dc bbox t")));
    try ui.drawClear("sq");
    try ui.drawDelete("sq");
    try t.expect(ui.deletePicture("tri"));
    try t.expect(!ui.deletePicture("tri"));
    try t.expectEqualStrings("", try ui.drawNames());
}

test "api: the ttk, button, field, scale, pane, and treeview calls of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const b = (try api.TtkButton.create(&ui, ui.root(), .{ .text = "Go" })).widget;
    _ = try b.widgetSetState("disabled");
    try t.expect(try b.widgetInstate("disabled"));
    try eq("disabled", try b.widgetGetState());

    const e = (try api.TtkEntry.create(&ui, ui.root(), .{})).widget;
    try e.entryInsert("end", "hello");
    try t.expectEqual(@as(i64, 5), try e.entryIndex("end"));
    try t.expect(try e.entryValidate());

    const sb = (try api.TtkSpinbox.create(&ui, ui.root(), .{})).widget;
    try sb.entrySetText("7");
    try eq("7", try sb.entryGet());

    const s = (try api.TtkScale.create(&ui, ui.root(), .{ .to = 10 })).widget;
    try s.scaleSetValue(4);
    try t.expectEqual(@as(f64, 4), try s.scaleGet());

    const sc = (try api.TtkScrollbar.create(&ui, ui.root(), .{})).widget;
    try sc.scrollbarSetView(0.25, 0.75);
    try eq("0.25 0.75", try sc.scrollbarGet());

    const tv = (try api.Treeview.create(&ui, ui.root(), .{})).widget;
    const a = try tv.treeviewInsert(.{ .parent = "", .index = "end", .text = "A" });
    const c = try tv.treeviewInsert(.{ .parent = "", .index = "end", .text = "B" });
    try t.expect(try tv.treeviewExists(a));
    try eq(c, try tv.treeviewNext(a));
    try tv.treeviewMove(c, "", "0");
    try t.expectEqual(@as(i64, 0), try tv.treeviewIndex(c));
    try tv.treeviewSetFocus(a);
    try eq(a, try tv.treeviewGetFocus());

    const pw = (try api.TtkPanedwindow.create(&ui, ui.root(), .{})).widget;
    const f1 = (try api.TtkFrame.create(&ui, pw, .{})).widget;
    try pw.panedwindowAdd(.{ .child = f1 });
    try eq(f1.path, try pw.panedwindowPanes());
    try pw.panedwindowForget("0");
    try eq("", try pw.panedwindowPanes());

    try t.expect((try ui.ttkStyleElementNames()).len > 0);
}

test "api: the path calls of a canvas give what Tcl gives (ztk#2487)" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;
    const c = (try api.Canvas.create(&ui, ui.root(), .{})).widget;
    const a = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 0 20 20" });
    const b = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "10 0 30 20" });
    const l = try c.canvasCreateItem(.{ .kind = "line", .coords = "0 50 10 50 10 60" });
    try eq("M 0 50 L 10 50 L 10 60", try c.canvasPathFlatten(l, 0.5));
    try eq("10.0 50.0 0.0", try c.canvasPathPoint(l, 0.5));
    try c.canvasPathReverse(l);
    try eq("M 10 60 L 10 50 L 0 50", try c.canvasPathData(l));
    // The new items: a path of the stroke, and one of the letters.
    try eq("path", try c.canvasType(try c.canvasPathOutline(l)));
    const text = try c.canvasCreateItem(.{ .kind = "text", .coords = "50 50", .text = "a" });
    try eq("path", try c.canvasType(try c.canvasPathFromtext(text)));
    // An operation gives its new item, takes the items away, and can
    // have an empty result.
    const both = try std.fmt.allocPrint(t.allocator, "{s} {s}", .{ a, b });
    defer t.allocator.free(both);
    const mid = try c.canvasPathIntersect(both);
    try eq("M 10 0 L 20 0 L 20 20 L 10 20 Z", try c.canvasPathData(mid));
    try eq("", try c.canvasType(a));
    try c.canvasAddtag("two", "withtag", mid);
    const far = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "15 0 40 20", .tags = "two" });
    try eq("M 10 0 L 40 0 L 40 20 L 10 20 Z", try c.canvasPathData(try c.canvasPathUnite("two")));
    try eq("", try c.canvasType(far));
    _ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 0 1 1", .tags = "apart" });
    _ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "5 5 6 6", .tags = "apart" });
    try eq("", try c.canvasPathIntersect("apart"));
    _ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 0 20 20", .tags = "ab" });
    _ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "10 0 30 20", .tags = "ab" });
    const rest = try c.canvasPathSubtract("ab");
    try eq("M 0 0 L 10 0 L 10 20 L 0 20 Z", try c.canvasPathData(rest));
    try c.canvasAddtag("one", "withtag", rest);
    _ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 0 10 20", .tags = "one" });
    try eq("", try c.canvasPathExclude("one"));
    try t.expectError(error.Refused, c.canvasPathFlatten(l, 0));
}

test "api: the canvas, text, listbox, and menu calls of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const c = (try api.Canvas.create(&ui, ui.root(), .{})).widget;
    const id = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 0 10 10", .tags = "box" });
    try c.canvasAddtag("big", "withtag", id);
    try eq("box big", try c.canvasGettags(id));
    try eq("rectangle", try c.canvasType(id));
    try c.canvasDtag(id, "big");
    try eq(id, try c.canvasFind("withtag", "box"));

    const tx = (try api.Text.create(&ui, ui.root(), .{})).widget;
    try tx.textInsert("end", "hello");
    try eq("hello", try tx.textGet("1.0", "1.end"));
    // A mark of left gravity stays before the text that goes in at it.
    try tx.textMarkSet("m", "1.2");
    try eq("right", try tx.textGetMarkGravity("m"));
    try tx.textSetMarkGravity("m", "left");
    try eq("left", try tx.textGetMarkGravity("m"));
    try tx.textInsert("m", "X");
    try eq("1.2", try tx.textIndex("m"));
    try tx.textDelete("1.2", "1.3");
    try t.expect(try tx.textCompare("1.0", "<", "1.end"));
    try eq("1.2", try tx.textSearch("l", "1.0"));

    const lb = (try api.Listbox.create(&ui, ui.root(), .{})).widget;
    try lb.textInsert("end", "a");
    try lb.textInsert("end", "b");
    try t.expectEqual(@as(i64, 2), try lb.listboxSize());
    try lb.listboxSetSelection("1", "1");
    try eq("1", try lb.listboxGetSelection());
    // The calls of the listbox: insert, get, delete, and the view.
    try lb.listboxInsert("0", "z");
    try eq("z", try lb.listboxGet("0"));
    try lb.listboxDelete("0", "0");
    try eq("a", try lb.listboxGet("0"));
    try t.expect((try lb.listboxYview()).len > 0);
    try lb.listboxYviewMoveto(0.5);
    try lb.listboxYviewScroll(1, .units);

    const m = (try api.Menu.create(&ui, ui.root(), .{})).widget;
    try m.menuAdd(.{ .kind = "command", .label = "Open" });
    try eq("command", try m.menuType("end"));
    try eq("Open", try m.menuGetEntry("end", "-label"));
}

test "api: the wm, winfo, geometry, and command calls of calls.zig" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const eq = t.expectEqualStrings;

    const top = (try api.Toplevel.create(&ui, ui.root(), .{})).widget;
    try top.wmSetMinsize(100, 80);
    try top.wmSetResizable(false, true);
    var rbuf: [64]u8 = undefined;
    try eq("0 1", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&rbuf, "wm resizable {s}", .{top.path}))));
    const f = (try api.Frame.create(&ui, top, .{})).widget;
    try t.expect(try f.winfoExists());
    try eq(top.path, try f.winfoParent());
    try eq(top.path, try f.winfoToplevel());
    try f.grid(.{});
    try eq(f.path, try top.gridSlaves());
    try top.gridSetPropagate(false);
    try eq("0", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&rbuf, "grid propagate {s}", .{top.path}))));
    try f.gridRemove();
    try eq("", try top.gridSlaves());
    try ui.eventAdd("<<Go>>", "<Control-g>");
    try eq("<Control-Key-g>", try ui.it.str(try ui.it.eval("event info <<Go>>")));
    try t.expect((try ui.imageTypes()).len > 0);
    try f.destroyWidget();
    try t.expect(try top.winfoExists());
}

test "api: the command of a scrollbar gives moveto and scroll, and the view calls take them" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const l = try api.Listbox.create(&ui, ui.root(), .{ .height = 2 });
    try l.pack(.{});
    try l.insert(.end, &.{ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" });
    try ui.update();
    // The command of the scrollbar moves the view of the listbox, as
    // `-command {.l yview}` does in Tcl.
    const State = struct {
        list: api.Widget,
        seen: ?api.View = null,
        fn view(s: *@This(), ev: api.View) void {
            s.seen = ev;
            switch (ev.action) {
                .moveto => s.list.textYviewMoveto(ev.fraction) catch {},
                .scroll => s.list.textYviewScroll(ev.number, ev.what) catch {},
            }
        }
    };
    var state: State = .{ .list = l.widget };
    inline for (.{ "scrollbar", "ttk::scrollbar" }) |kind| {
        const sb = try ui.create(kind, ui.root(), .{ .command = api.Callback(api.View).from(&state, State.view) });
        const steps = [_]struct { words: []const u8, view: []const u8, ev: api.View }{
            .{ .words = "moveto 0.5", .view = "0.5 0.7", .ev = .{ .widget = sb, .action = .moveto, .fraction = 0.5 } },
            .{ .words = "scroll 1 units", .view = "0.6 0.8", .ev = .{ .widget = sb, .action = .scroll, .number = 1 } },
            // Tk moves a page of a listbox by its lines less 2, at least 1.
            .{ .words = "scroll -1 pages", .view = "0.5 0.7", .ev = .{ .widget = sb, .action = .scroll, .number = -1, .what = .pages } },
        };
        for (steps) |s| {
            var buf: [128]u8 = undefined;
            _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{{*}}[{s} cget -command] {s}", .{ sb.path, s.words }));
            const seen = state.seen.?;
            try t.expectEqual(s.ev.action, seen.action);
            try t.expectEqual(s.ev.fraction, seen.fraction);
            try t.expectEqual(s.ev.number, seen.number);
            try t.expectEqual(s.ev.what, seen.what);
            try t.expectEqualStrings(sb.path, seen.widget.path);
            try t.expectEqualStrings(s.view, try l.widget.textYview());
        }
        // Words that are not a view call no callback.
        state.seen = null;
        var buf: [128]u8 = undefined;
        _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{{*}}[{s} cget -command] scroll 1 lines", .{sb.path}));
        try t.expect(state.seen == null);
        try l.widget.textYviewMoveto(0);
    }
    // The other kinds: a canvas, a treeview, a text, and an entry.
    const tv = try ui.create("ttk::treeview", ui.root(), .{ .height = 2 });
    try tv.pack(.{});
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.arena.allocator(), "foreach i {{0 1 2 3 4 5 6 7 8 9}} {{ {s} insert {{}} end -text $i }}", .{tv.path}));
    try ui.update();
    try tv.treeviewYviewMoveto(0.5);
    try t.expectEqualStrings("0.5 0.7", try tv.treeviewYview());
    try tv.treeviewYviewScroll(1, .units);
    try t.expectEqualStrings("0.6 0.8", try tv.treeviewYview());
    const c = try ui.create("canvas", ui.root(), .{ .width = 100, .height = 100, .scrollregion = "0 0 1000 1000" });
    try c.pack(.{});
    try c.canvasXviewMoveto(0.25);
    try t.expectEqualStrings("0.25 0.35", try c.canvasXview());
}

test "api: a checkbutton has three values: on, off, and mixed" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const all = try api.Checkbutton.create(&ui, ui.root(), .{ .text = "All folders", .tristatevalue = "some" });
    try t.expectEqual(api.Checkbutton.Tristate.off, try all.value());
    try all.setValue(.mixed);
    try t.expectEqual(api.Checkbutton.Tristate.mixed, try all.value());
    // The variable holds the tristate value, as a script sees it.
    var buf: [128]u8 = undefined;
    const vname = try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} cget -variable", .{all.widget.path})));
    const varname = try t.allocator.dupe(u8, vname);
    defer t.allocator.free(varname);
    try t.expectEqualStrings("some", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s}", .{varname}))));
    try all.setValue(.on);
    try t.expectEqual(api.Checkbutton.Tristate.on, try all.value());
    try t.expectEqualStrings("1", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s}", .{varname}))));
    // A script that sets the tristate value gives mixed too.
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "set {s} some", .{varname}));
    try t.expectEqual(api.Checkbutton.Tristate.mixed, try all.value());
    try all.setValue(.off);
    try t.expectEqual(api.Checkbutton.Tristate.off, try all.value());
    // A ttk::checkbutton shows mixed with the state alternate.
    const tc = try api.TtkCheckbutton.create(&ui, ui.root(), .{ .text = "x" });
    try tc.setValue(.mixed);
    try t.expectEqual(api.TtkCheckbutton.Tristate.mixed, try tc.value());
    try t.expectEqualStrings("alternate", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} state", .{tc.widget.path}))));
    try tc.setValue(.on);
    try t.expectEqual(api.TtkCheckbutton.Tristate.on, try tc.value());
    try t.expectEqualStrings("selected", try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} state", .{tc.widget.path}))));
    try all.destroy();
    try t.expectError(error.Destroyed, all.value());
}

test "api: the option webview of the Ui grants the web view" {
    var off: api.Ui = undefined;
    try start(&off);
    defer off.deinit();
    try t.expectError(error.Refused, api.Webview.create(&off, off.root(), .{}));
    var on: api.Ui = undefined;
    try on.init(t.allocator, .{ .headless = true, .io = t.io, .webview = true });
    defer on.deinit();
    const w = try api.Webview.create(&on, on.root(), .{ .width = 120, .height = 80 });
    try t.expectEqual(120, try w.get(.width));
}

test "api: the calls of a photo image (IMAGENAME SUB)" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const p = try ui.imageCreatePhoto(.{ .name = "dot", .width = 2, .height = 2 });
    try ui.imagePut(.{ .name = p, .data = "red" });
    try t.expectEqualStrings("255 0 0", try ui.imageGetPixel(p, 0, 0));
    try t.expectEqualStrings("2", try ui.imageGetOption(p, "-width"));
    try ui.imageSet(.{ .name = p, .width = 3 });
    try t.expectEqual(3, try ui.imageWidth(p));
    try t.expectEqualStrings("{#ff0000 #000000 #000000} {#000000 #000000 #000000}", try ui.imageData(.{ .name = p }));
    const q = try ui.imageCreatePhoto(.{ .name = "copy" });
    try ui.imageCopy(.{ .name = q, .source = p });
    try t.expectEqualStrings("255 0 0", try ui.imageGetPixel(q, 0, 0));
    try ui.imageBlank(q);
    try t.expectEqualStrings("0 0 0", try ui.imageGetPixel(q, 0, 0));
    try t.expectError(error.Refused, ui.imageGetPixel(p, 9, 9));
}

test "api: the options of a pane of a panedwindow" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var buf: [160]u8 = undefined;
    const p = (try api.Panedwindow.create(&ui, ui.root(), .{})).widget;
    const a = (try api.Frame.create(&ui, p, .{})).widget;
    const b = (try api.Frame.create(&ui, p, .{})).widget;
    try p.panedwindowAdd(.{ .child = b, .stretch = .never, .minsize = 40 });
    try p.panedwindowAdd(.{ .child = a, .before = b, .sticky = "ns" });
    const order = try std.fmt.bufPrint(&buf, "{s} {s}", .{ a.path, b.path });
    try t.expectEqualStrings(order, try p.panedwindowPanes());
    const stretch = try std.fmt.bufPrint(&buf, "{s} panecget {s} -stretch", .{ p.path, b.path });
    try t.expectEqualStrings("never", try ui.it.str(try ui.it.eval(stretch)));
    const tp = (try api.TtkPanedwindow.create(&ui, ui.root(), .{})).widget;
    const c = (try api.TtkFrame.create(&ui, tp, .{})).widget;
    try tp.panedwindowAdd(.{ .child = c, .weight = 2 });
    const weight = try std.fmt.bufPrint(&buf, "{s} pane 0 -weight", .{tp.path});
    try t.expectEqualStrings("2", try ui.it.str(try ui.it.eval(weight)));
}

fn noEvent(_: ?*anyopaque, _: api.Event) void {}

test "api: the tags of a text widget: options, tagged text, and bindings" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var buf: [160]u8 = undefined;
    const x = (try api.Text.create(&ui, ui.root(), .{})).widget;
    try x.textSetTag(.{ .tagname = "title", .font = "TkDefaultFont 14 bold", .spacing3 = 6, .underline = true, .justify = .center });
    try x.textInsertTagged("end", "ztk 1.2", "title");
    try x.textInsertTagged("end", "\nplain", "");
    const cget = try std.fmt.bufPrint(&buf, "list [{s} tag cget title -spacing3] [{s} tag cget title -justify] [{s} tag names 1.0] [{s} tag names 2.0]", .{ x.path, x.path, x.path, x.path });
    try t.expectEqualStrings("6 center title {}", try ui.it.str(try ui.it.eval(cget)));
    try x.textTagBind("title", "<Enter>", .{ .f = noEvent, .ctx = null });
    const bound = try std.fmt.bufPrint(&buf, "{s} tag bind title", .{x.path});
    try t.expectEqualStrings("<Enter>", try ui.it.str(try ui.it.eval(bound)));
}

test "api: ztk::document" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const Log = struct {
        buf: [256]u8 = undefined,
        len: usize = 0,
        fn add(l: *@This(), word: []const u8) void {
            @memcpy(l.buf[l.len..][0..word.len], word);
            l.len += word.len;
            l.buf[l.len] = ' ';
            l.len += 1;
        }
        fn read(l: *@This(), e: api.Path) void {
            l.add("read");
            l.add(e.data);
        }
        fn write(l: *@This(), e: api.Path) void {
            l.add("write");
            l.add(e.data);
        }
        fn changed(l: *@This(), _: api.Press) void {
            l.add("changed");
        }
    };
    var log: Log = .{};
    // The title of X11, with the star of a change, on each system.
    _ = try ui.it.eval("set ::ztk::priv::windowingsystem x11");
    try t.expectEqualStrings("doc", try ui.documentCreate(.{ .name = "doc", .app = "Vector", .defaultextension = ".ztv" }));
    try ui.documentSetReadCommand("doc", .from(&log, Log.read));
    try ui.documentSetWriteCommand("doc", .from(&log, Log.write));
    try ui.documentSetChangedCommand("doc", .from(&log, Log.changed));
    try t.expect(try ui.documentOpen("doc", "/w/a.ztv"));
    try t.expectEqualStrings("/w/a.ztv", try ui.documentPath("doc"));
    try ui.documentSetModified("doc", true);
    try t.expect(try ui.documentGetModified("doc"));
    try t.expectEqualStrings("*a.ztv - Vector", try ui.it.str(try ui.it.eval("wm title .")));
    try t.expect(try ui.documentSave("doc"));
    try t.expect(!try ui.documentGetModified("doc"));
    try t.expectEqualStrings("read /w/a.ztv changed changed write /w/a.ztv changed ", log.buf[0..log.len]);
    log.len = 0;
    try t.expect(try ui.documentRevert("doc"));
    try t.expectEqualStrings("read /w/a.ztv ", log.buf[0..log.len]);
    try ui.documentSet(.{ .name = "doc", .app = "Other" });
    try t.expectEqualStrings("a.ztv - Other", try ui.it.str(try ui.it.eval("wm title .")));
    try t.expect(try ui.documentChange("doc", .done));
    try t.expect(!try ui.documentChange("doc", .undone));
    const txt = (try api.Text.create(&ui, ui.root(), .{})).widget;
    try ui.documentSet(.{ .name = "doc", .history = txt });
    try t.expectEqualStrings(txt.path, try ui.it.str(try ui.it.eval("doc cget -history")));
    try t.expect(try ui.documentClose("doc"));
    try ui.documentDelete("doc");
    try t.expectError(error.Refused, ui.documentPath("doc"));
}

test "api: ztk::documents" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const Maker = struct {
        ui: *api.Ui,
        n: u8 = 0,
        last: [64]u8 = undefined,
        last_len: usize = 0,
        // A command of the native API gives no result: the controller takes
        // the last document that it made.
        fn make(m: *@This(), e: api.Data) void {
            m.n += 1;
            @memcpy(m.last[0..e.data.len], e.data);
            m.last_len = e.data.len;
            var buf: [16]u8 = undefined;
            const name = std.fmt.bufPrint(&buf, "d{d}", .{m.n}) catch unreachable;
            _ = m.ui.documentCreate(.{ .name = name }) catch unreachable;
        }
    };
    var m: Maker = .{ .ui = &ui };
    try ui.documentsSetTypes("{name Drawing ext ztv role editor}");
    try ui.documentsSetOpenCommand(.from(&m, Maker.make));
    try ui.documentsSetNewCommand(.from(&m, Maker.make));
    try t.expectEqualStrings("d1", try ui.documentsOpen("/w/a.ztv"));
    try t.expectEqualStrings("/w/a.ztv", m.last[0..m.last_len]);
    try t.expectEqualStrings("d1", try ui.documentsOpen("/w/a.ztv"));
    try t.expectEqualStrings("d1", try ui.documentsFind("/w/a.ztv"));
    try t.expectEqualStrings("d2", try ui.documentsNew(""));
    try t.expectEqualStrings("Drawing", m.last[0..m.last_len]);
    try t.expectEqualStrings("d1 d2", try ui.documentsList());
    try t.expectEqualStrings("d2", try ui.documentsCurrent());
    try t.expect(try ui.documentsCloseAll());
    try t.expectEqualStrings("/w/a.ztv", try ui.documentsRecent());
    try ui.documentsRecentAdd("/w/b.ztv");
    const menu = try api.Menu.create(&ui, ui.root(), .{ .tearoff = false });
    try ui.documentsRecentMenu(menu.widget);
    try t.expectEqualStrings("b.ztv", try ui.it.str(try ui.it.eval("[lindex [winfo children .] end] entrycget 0 -label")));
    try ui.documentsRecentRemove("/w/b.ztv");
    try ui.documentsRecentClear();
    try t.expectEqualStrings("", try ui.documentsRecent());
    try t.expectEqualStrings("", try ui.documentsRecover());
    try t.expectError(error.Refused, ui.documentsRecoverFile("/none"));
    try t.expectError(error.Refused, ui.documentsOpen("/w/b.txt"));
}

test "api: each enum of the options of a call is in the bindings and in the root of ztk" {
    @setEvalBranchQuota(1_000_000);
    const root = @import("../ztk.zig");
    inline for (api.calls) |C| {
        if (@typeInfo(C.Options) == .@"struct") inline for (@typeInfo(C.Options).@"struct".field_names) |n| {
            const FT = @FieldType(C.Options, n);
            const E = switch (@typeInfo(FT)) {
                .optional => |o| o.child,
                else => FT,
            };
            if (@typeInfo(E) == .@"enum") {
                const listed = comptime blk: {
                    for (api.binding_enums) |B| if (B == E) break :blk true;
                    break :blk false;
                };
                const full = @typeName(E);
                const short = comptime full[if (std.mem.lastIndexOfScalar(u8, full, '.')) |i| i + 1 else 0..];
                if (!listed) {
                    std.debug.print("{s}: the enum {s} is not in api.binding_enums\n", .{ C.name, short });
                    return error.TestUnexpectedResult;
                }
                if (!@hasDecl(root, short) or @field(root, short) != E) {
                    std.debug.print("{s}: the enum {s} is not in the root of ztk (src/ztk.zig)\n", .{ C.name, short });
                    return error.TestUnexpectedResult;
                }
            }
        };
    }
}

test "api: shortcut add holds a command value, and frees it when it goes" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    const Count = struct {
        fn press(data: ?*anyopaque, _: u64) callconv(.c) void {
            const n: *u32 = @ptrCast(@alignCast(data.?));
            n.* += 1;
        }
    };
    var n: u32 = 0;
    const h = try c.create("button", 0, &.{});
    const v = try c.callbackValueOf(api.Press, Count.press, &n, h);
    const before = ui.it.held.list.items.len;
    _ = try ui.it.callWords(&.{ .{ .str = "ztk::shortcut" }, .{ .str = "add" }, .{ .str = "a" }, .{ .str = "Control+A" }, .{ .str = "-command" }, v });
    _ = try ui.it.eval("ztk::shortcut invoke a");
    try t.expectEqual(@as(u32, 1), n);
    _ = try ui.it.eval("ztk::shortcut add a Control+B -command {}");
    try t.expectEqual(before, ui.it.held.list.items.len);
    _ = try ui.it.callWords(&.{ .{ .str = "ztk::shortcut" }, .{ .str = "command" }, .{ .str = "a" }, v });
    _ = try ui.it.eval("ztk::shortcut add a Control+C -command {}");
    try t.expectEqual(before, ui.it.held.list.items.len);
}

test "api: a callback of the C ABI is a command value with no name (ztk#2247)" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    const Count = struct {
        fn press(data: ?*anyopaque, _: u64) callconv(.c) void {
            const n: *u32 = @ptrCast(@alignCast(data.?));
            n.* += 1;
        }
    };
    var n: u32 = 0;
    const h = try c.create("button", 0, &.{});
    const v = try c.callbackValueOf(api.Press, Count.press, &n, h);
    try c.configure(h, &.{ .{ .str = "-command" }, v });
    const path = try ui.it.str(try ui.it.eval("lindex [winfo children .] end"));
    var buf: [128]u8 = undefined;
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} invoke; {s} invoke", .{ path, path }));
    try t.expectEqual(@as(u32, 2), n);
    // `cget` gives the text of the value, and no command has that name.
    const text = try ui.it.str(try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} cget -command", .{path})));
    try t.expectEqualStrings(try ui.it.str(v), text);
    try t.expectEqualStrings("", try ui.it.str(try ui.it.eval("info commands ::ztk::abi::*")));
    // The value of `cget` keeps the command, as Tk scripts use it.
    for ([_][]const u8{ "{*}[{s} cget -command] x", "eval [{s} cget -command]", "uplevel #0 [{s} cget -command]" }) |f| {
        const sc = try std.mem.replaceOwned(u8, t.allocator, f, "{s}", path);
        defer t.allocator.free(sc);
        _ = try ui.it.eval(sc);
    }
    try t.expectEqual(@as(u32, 5), n);
    // A menu entry keeps the value too, and so does its clone.
    const m = try c.create("menu", 0, &.{});
    _ = m;
    const mp = try ui.it.str(try ui.it.eval("lindex [winfo children .] end"));
    try c.run(&.{ .{ .str = mp }, .{ .str = "add" }, .{ .str = "command" }, .{ .str = "-label" }, .{ .str = "Go" }, .{ .str = "-command" }, v });
    for ([_][]const u8{ "{s} invoke 1", "{*}[{s} entrycget 1 -command]", "{s} clone {s}.c", "{s}.c invoke 1" }) |f| {
        const ms = try std.mem.replaceOwned(u8, t.allocator, f, "{s}", mp);
        defer t.allocator.free(ms);
        _ = ui.it.eval(ms) catch |e| {
            std.debug.print("menu {s}: {s}\n", .{ f, ui.lastError() });
            return e;
        };
    }
    try t.expectEqual(@as(u32, 8), n);
    _ = try ui.it.eval(try std.fmt.bufPrint(&buf, "{s} delete 1; destroy {s}", .{ mp, mp }));
    n = 5;
    // A scrollbar gets the words of its view after the value, and a
    // script that adds words to the value keeps its command (ztcl#2398).
    const V = struct {
        fn view(data: ?*anyopaque, _: u64, _: *const abi.Ui.View) callconv(.c) void {
            const k: *u32 = @ptrCast(@alignCast(data.?));
            k.* += 10;
        }
    };
    const sv = try c.callbackValueOf(api.View, V.view, &n, 0);
    _ = try c.create("scrollbar", 0, &.{ .{ .str = "-command" }, sv });
    const sp = try ui.it.str(try ui.it.eval("lindex [winfo children .] end"));
    for ([_][]const u8{ "{*}[{s} cget -command] moveto 0.5", "eval [{s} cget -command] moveto 0.5", "eval {{*}[{s} cget -command] moveto 0.5}" }) |f| {
        const sc = try std.mem.replaceOwned(u8, t.allocator, f, "{s}", sp);
        defer t.allocator.free(sc);
        _ = ui.it.eval(sc) catch |e| {
            std.debug.print("{s}: {s}\n", .{ f, ui.lastError() });
            return e;
        };
    }
    try t.expectEqual(@as(u32, 35), n);
    n = 5;
    // The same text in a new string is a plain script.
    try t.expectError(error.TclError, ui.it.eval(try std.fmt.bufPrint(&buf, "{s}", .{text})));
    try t.expectEqual(@as(u32, 5), n);
}

test "api: varUnwatch of the C ABI frees the callback of the watch (ztk#2366)" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    const S = struct {
        var n: u32 = 0;
        fn f(_: ?*anyopaque, _: u64) callconv(.c) void {
            n += 1;
        }
    };
    const v = try c.varNew("a");
    const holds = c.holds.items.len;
    const id = try t.allocator.dupe(u8, try c.varWatch(v, &S.f, null));
    defer t.allocator.free(id);
    _ = try ui.it.eval(try std.fmt.allocPrint(ui.it.alloc(), "set {s} b", .{try c.varName(v)}));
    try t.expectEqual(@as(u32, 1), S.n);
    try c.varUnwatch(v, id);
    try t.expectEqual(holds, c.holds.items.len);
    var i: u32 = 0;
    while (i < 10_000) : (i += 1) {
        const w = try t.allocator.dupe(u8, try c.varWatch(v, &S.f, null));
        defer t.allocator.free(w);
        try c.varUnwatch(v, w);
    }
    try t.expectEqual(holds, c.holds.items.len);
}

test "api: ztk::style and ztk::class of the C ABI run their typed core" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    _ = try ui.it.eval("frame .f; pack .f; update");
    const f = try c.handle(".f");
    // The commands of Tcl are not looked up.
    _ = try ui.it.eval("rename ztk::style tk_style; proc ztk::style args {error no}; rename ztk::class tk_class; proc ztk::class args {error no}");
    defer _ = ui.it.eval("rename ztk::style {}; rename tk_style ztk::style; rename ztk::class {}; rename tk_class ztk::class") catch {};
    const D = api.call_decls;
    const id = try t.allocator.dupeSentinel(u8, try abi.adapt.ztkCall(D.style_add).call(&c, .{@as([*:0]const u8, ".big { font-size: 30px; } {")}), 0);
    defer t.allocator.free(id);
    try t.expect(std.mem.startsWith(u8, id, "style"));
    try t.expect((try abi.adapt.ztkCall(D.style_diagnostics).call(&c, .{id.ptr})).len > 0);
    try abi.adapt.ztkCall(D.style_remove).call(&c, .{id.ptr});
    try t.expectError(error.Refused, abi.adapt.ztkCall(D.style_remove).call(&c, .{@as([*:0]const u8, "nope")}));
    try t.expectEqualStrings("bad style id \"nope\"", try ui.it.str(ui.it.result));
    try abi.adapt.ztkCall(D.style_set_scheme).call(&c, .{@as([*:0]const u8, "dark")});
    try t.expectEqualStrings("dark", try abi.adapt.ztkCall(D.style_get_scheme).call(&c, .{}));
    try abi.adapt.ztkCall(D.style_set_cursors).call(&c, .{@as([*:0]const u8, "web")});
    try t.expectEqualStrings("web", try abi.adapt.ztkCall(D.style_get_cursors).call(&c, .{}));
    try abi.adapt.ztkCall(D.style_set_theme).call(&c, .{@as([*:0]const u8, "classic")});
    try t.expectEqualStrings("classic", try abi.adapt.ztkCall(D.style_get_theme).call(&c, .{}));
    try t.expect(std.mem.indexOf(u8, try abi.adapt.ztkCall(D.style_themes).call(&c, .{}), "classic") != null);
    try t.expect(std.mem.startsWith(u8, try abi.adapt.ztkCall(D.style_system).call(&c, .{}), "scheme dark"));
    try abi.adapt.ztkCall(D.class_add).call(&c, .{ f, @as([*:0]const u8, "a") });
    try abi.adapt.ztkCall(D.class_add).call(&c, .{ f, @as([*:0]const u8, "b") });
    try abi.adapt.ztkCall(D.class_remove).call(&c, .{ f, @as([*:0]const u8, "a") });
    try t.expectEqualStrings("b", try abi.adapt.ztkCall(D.class_names).call(&c, .{f}));
    try abi.adapt.ztkCall(D.class_clear).call(&c, .{f});
    try t.expectEqualStrings("", try abi.adapt.ztkCall(D.class_names).call(&c, .{f}));
}

test "api: the calls of pack, grid, and place of the C ABI run their typed functions" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    _ = try ui.it.eval("frame .p; frame .g; pack .p .g; label .p.a; label .p.b; pack .p.a .p.b; label .g.a; grid .g.a -row 1 -column 2; label .q; place .q -x 5 -y 6; update");
    const D = api.call_decls;
    // The commands of Tcl are not looked up.
    _ = try ui.it.eval("foreach n {pack grid place raise lower} {rename $n tk_$n; proc $n args {error no}}");
    defer _ = ui.it.eval("foreach n {pack grid place raise lower} {rename $n {}; rename tk_$n $n}") catch {};
    const p = try c.handle(".p");
    const g = try c.handle(".g");
    try t.expectEqualStrings(".p.a .p.b", try abi.adapt.ztkCall(D.pack_slaves).call(&c, .{p}));
    try t.expect(std.mem.startsWith(u8, try abi.adapt.ztkCall(D.pack_info).call(&c, .{try c.handle(".p.a")}), "-in .p"));
    try abi.adapt.ztkCall(D.pack_forget).call(&c, .{try c.handle(".p.a")});
    try t.expectEqualStrings(".p.b", try abi.adapt.ztkCall(D.pack_content).call(&c, .{p}));
    try abi.adapt.ztkCall(D.pack_set_propagate).call(&c, .{ p, false });
    try t.expectEqualStrings("3 2", try abi.adapt.ztkCall(D.grid_size).call(&c, .{g}));
    try t.expect(std.mem.indexOf(u8, try abi.adapt.ztkCall(D.grid_info).call(&c, .{try c.handle(".g.a")}), "-column 2") != null);
    try abi.adapt.ztkCall(D.grid_set_anchor).call(&c, .{ g, @as([*:0]const u8, "se") });
    try t.expectError(error.Refused, abi.adapt.ztkCall(D.grid_set_anchor).call(&c, .{ g, @as([*:0]const u8, "bad") }));
    try abi.adapt.ztkCall(D.grid_remove).call(&c, .{try c.handle(".g.a")});
    try t.expectEqualStrings("", try abi.adapt.ztkCall(D.grid_slaves).call(&c, .{g}));
    try t.expectEqualStrings("-in . -x 5 -relx 0 -y 6 -rely 0 -width {} -relwidth {} -height {} -relheight {} -anchor nw -bordermode inside", try abi.adapt.ztkCall(D.place_info).call(&c, .{try c.handle(".q")}));
    try abi.adapt.ztkCall(D.place_forget).call(&c, .{try c.handle(".q")});
    try t.expectEqualStrings("", try abi.adapt.ztkCall(D.place_slaves).call(&c, .{try c.handle(".")}));
    try abi.adapt.ztkCall(D.lower).call(&c, .{p});
    try abi.adapt.ztkCall(D.raise).call(&c, .{p});
    _ = try ui.it.eval("foreach n {pack grid place raise lower} {rename $n {}; rename tk_$n $n}");
    try t.expectEqualStrings("se 0", try ui.it.str(try ui.it.eval("list [grid anchor .g] [pack propagate .p]")));
}

test "api: each command of the native table is registered with its function" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    inline for (api.natives.table) |e| {
        const cmd = ui.it.findCommand(e.name) orelse return error.TestUnexpectedResult;
        switch (cmd.impl) {
            .native => |f| if (f != e.f) {
                std.debug.print("native table: {s}\n", .{e.name});
                return error.TestUnexpectedResult;
            },
            else => return error.TestUnexpectedResult,
        }
    }
}

test "api: a call of a native command of the C ABI looks up no command" {
    const abi = @import("../abi.zig");
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    var c = abi.Ui.init(t.allocator, ui.app);
    defer c.deinit();
    _ = try ui.it.eval("frame .f; pack .f; update");
    const f = try c.handle(".f");
    _ = try ui.it.eval("rename bindtags tk_bindtags; proc bindtags args {error no}");
    defer _ = ui.it.eval("rename bindtags {}; rename tk_bindtags bindtags") catch {};
    const exp = @import("../abi_export.zig");
    try t.expectEqualStrings(".f Frame . all", try exp.CallOf(api.call_decls.bindtags_get).run(&c, .{f}));
}

test "api: the series of a chart from Zig and from Tcl" {
    var ui: api.Ui = undefined;
    try start(&ui);
    defer ui.deinit();
    const c = try api.Chart.create(&ui, ui.root(), .{});
    try c.addSeries(.{ .name = "open", .values = "3 5 {} 6" });
    try c.addSeries(.{ .name = "avg", .kind = .line, .values = "2 3.5", .label = "Average", .dash = 1 });
    try t.expectEqual(@as(usize, 2), try c.seriesCount());
    try t.expectEqualStrings("avg", try c.seriesName(1));
    var buf: [128]u8 = undefined;
    const ev = struct {
        fn f(u: *api.Ui, b: []u8, comptime fmt: []const u8, path: []const u8) ![]const u8 {
            return u.it.str(try u.it.eval(try std.fmt.bufPrint(b, fmt, .{path})));
        }
    }.f;
    const p = c.widget.path;
    try t.expectEqualStrings("3 5 {} 6", try ev(&ui, &buf, "{s} series cget open -values", p));
    try t.expectEqualStrings("line", try ev(&ui, &buf, "{s} series cget avg -kind", p));
    try t.expectEqualStrings("1", try ev(&ui, &buf, "{s} series cget avg -dash", p));
    try c.setSeries(.{ .name = "open", .values = "1 2", .color = "#102030" });
    try t.expectEqualStrings("1 2", try ev(&ui, &buf, "{s} series cget open -values", p));
    try t.expectEqualStrings("#102030", try ev(&ui, &buf, "{s} series cget open -color", p));
    // Tcl adds a series, and Zig sees it.
    _ = try ev(&ui, &buf, "{s} series add done -values {{4 4}}", p);
    try t.expectEqualStrings("open avg done", try ev(&ui, &buf, "{s} series names", p));
    // A value comes back with all of its digits, and very large and very
    // small values draw.
    try c.setSeries(.{ .name = "open", .values = "0.123456789 1e100 -1e308 1e308 1e-9 1e15" });
    try t.expectEqualStrings("0.123456789 1e+100 -1e+308 1e+308 1e-9 1000000000000000.0", try ev(&ui, &buf, "{s} series cget open -values", p));
    try ui.update();
    _ = try ev(&ui, &buf, "{s} configure -ymin 10", p);
    try c.setSeries(.{ .name = "open", .values = "1 2" });
    try ui.update();
    _ = try ev(&ui, &buf, "{s} configure -ymin 5 -ymax 1", p);
    try ui.update();
    _ = try ev(&ui, &buf, "{s} configure -ymin {{}} -ymax {{}}", p);
    try t.expectError(error.BadValue, c.setSeries(.{ .name = "open", .values = "1 inf" }));
    try t.expectError(error.BadValue, c.setSeries(.{ .name = "open", .values = "nan" }));
    try c.setSeries(.{ .name = "open", .values = "1 2" });
    try c.deleteSeries("avg");
    try t.expectEqual(@as(usize, 2), try c.seriesCount());
    try t.expectError(error.NoSeries, c.deleteSeries("avg"));
    try t.expectError(error.SeriesExists, c.addSeries(.{ .name = "open" }));
    try t.expectError(error.BadValue, c.addSeries(.{ .name = "bad", .values = "1 x" }));
    try t.expectError(error.NoSeries, c.seriesName(5));
    try ui.update();
}
