//! The test commands of the Tk test binary that need the state of ztk,
//! for the test files of Tk (tools/tksuite.tcl). The `ztk` program
//! registers them only with the flag `--test-commands`, which a bundled
//! app never reads, so no app has them.
//!
//! `testembed ?all?` lists the embedded windows of the app, newest first,
//! as unixEmbed.test reads them: for each, the id of the container, the
//! path of the container when it is in this app, the id of the wrapper of
//! the embedded toplevel once that toplevel is mapped, and the path of
//! the toplevel when it is in this app. Without `all`, each id is `XXX`
//! and an id that is not known is empty. The wrapper id is the id of
//! `testwrapper` in tools/tktest.tcl. The forms follow the results of the
//! Tk 8.6.16 and 9.1.0 test binaries for unixEmbed.test.
//!
//! A record lives while its container or its toplevel lives in this app:
//! a container with `-container 1` makes one, `toplevel -use` fills the
//! toplevel into the record of its container in this app or makes one,
//! the first map of the toplevel sets the wrapper, and the destroy of the
//! container or of the toplevel drops the record.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;
const Value = ztcl.Value;

/// Set by the `ztk` program from `--test-commands`, before the first app.
pub var on: bool = false;

/// One embedded window that the app knows.
pub const Record = struct {
    cid: i64,
    container: ?*Widget = null,
    wrapper: ?i64 = null,
    top: ?*Widget = null,
};

/// The bit that tools/tktest.tcl sets in the id of a toplevel for the id
/// of its wrapper.
const wrapper_bit: i64 = 0x40000000;

pub fn register(it: *ztcl.Interp) !void {
    if (!on) return;
    try it.register("testembed", cmdEmbed);
}

/// A container with `-container 1`.
pub fn container(c: *Widget) void {
    if (!on) return;
    const app = c.app;
    for (app.embed_records.items) |r| if (r.container == c) return;
    app.embed_records.append(app.gpa, .{ .cid = widget.windowId(c), .container = c }) catch {};
}

/// `toplevel -use CID`.
pub fn attach(top: *Widget, cid: i64) void {
    if (!on) return;
    const app = top.app;
    for (app.embed_records.items) |*r| if (r.cid == cid and r.top == null) {
        r.top = top;
        return;
    };
    app.embed_records.append(app.gpa, .{ .cid = cid, .top = top }) catch {};
}

/// The first map of an embedded toplevel: its wrapper exists.
pub fn mapped(top: *Widget) void {
    if (!on) return;
    const id = widget.windowId(top) | wrapper_bit;
    for (top.app.embed_records.items) |*r| if (r.top == top and r.wrapper == null) {
        r.wrapper = id;
    };
    // A container in another app of the process (a child interpreter).
    if (top.app.wmOf(top).embed) |c| if (c.app != top.app and c.alive()) {
        for (c.app.embed_records.items) |*r| if (r.container == c and r.wrapper == null) {
            r.wrapper = id;
        };
    };
}

/// The toplevel of another app in a container of this one: its wrapper
/// id, from the message of the toplevel.
pub fn remoteMapped(c: *Widget, tid: i64) void {
    if (!on) return;
    for (c.app.embed_records.items) |*r| if (r.container == c and r.wrapper == null) {
        r.wrapper = tid | wrapper_bit;
    };
}

/// The destroy of a widget: its records go.
pub fn destroyed(w: *Widget) void {
    if (!on) return;
    const list = &w.app.embed_records;
    var i: usize = 0;
    while (i < list.items.len) {
        const r = list.items[i];
        if (r.container == w or r.top == w) _ = list.orderedRemove(i) else i += 1;
    }
}

fn cmdEmbed(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len > 2) return it.wrongArgs("testembed ?all?");
    const all = argv.len == 2 and std.mem.eql(u8, try it.str(argv[1]), "all");
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    var k = app.embed_records.items.len;
    while (k > 0) {
        k -= 1;
        const r = app.embed_records.items[k];
        const f = [4]Value{
            try idValue(a, r.cid, all),
            .{ .str = try a.dupe(u8, if (r.container) |c| c.path else "") },
            if (r.wrapper) |id| try idValue(a, id, all) else Value.empty,
            .{ .str = try a.dupe(u8, if (r.top) |t| t.path else "") },
        };
        try out.append(a, try ztcl.value.newList(a, &f));
    }
    return ztcl.value.newList(a, out.items);
}

fn idValue(a: std.mem.Allocator, id: i64, all: bool) !Value {
    if (!all) return .{ .str = "XXX" };
    return .{ .str = try std.fmt.allocPrint(a, "0x{x}", .{id}) };
}
