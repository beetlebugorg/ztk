//! `CANVAS bulk create` and `CANVAS bulk configure` (ticket A9 of
//! docs/dev/canvas-scene.md, ztk#1239): many items with one command.
//!
//! `bulk create TYPE COORDS ?-stride N? ?option value ...?` makes one
//! item for each N numbers of COORDS. The first item goes through the
//! path of `create`, which parses and checks the options and gives the
//! item a shared style. Each other item then takes that style and that
//! tag set with one more reference, and its own coordinates: no parse,
//! no Tcl value, and no new style for each item. An item type with extra
//! state (text, image, bitmap, window, picture) or a style that could not
//! be shared makes each item through `create` in a Zig loop.
//!
//! `bulk configure IDS ?option LIST ...?` gives item K of IDS the value K
//! of each LIST, through `configureItem`.
//!
//! `bulk pack` and `bulk import` move a group of vector items as bytes.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const Value = ztcl.Value;
const canvas = @import("canvas.zig");
const items = @import("items.zig");
const create = @import("create.zig");

const dataOf = canvas.dataOf;

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} bulk create|configure|pack|import ?arg ...?\"", .{w.path});
    const sub = try it.str(args[0]);
    if (std.mem.eql(u8, sub, "create")) return bulkCreate(w, it, args[1..]);
    if (std.mem.eql(u8, sub, "configure")) return bulkConfigure(w, it, args[1..]);
    if (std.mem.eql(u8, sub, "pack")) return @import("packed_items.zig").pack(w, it, args[1..]);
    if (std.mem.eql(u8, sub, "import")) return @import("packed_items.zig").unpack(w, it, args[1..]);
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be create, configure, pack, or import", .{sub});
}

/// The numbers of one item of `t` when the script gives no `-stride`.
fn defaultStride(t: items.Type) usize {
    return switch (t) {
        .text, .image, .bitmap, .window, .picture => 2,
        .polygon => 6,
        else => 4,
    };
}

fn bulkCreate(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const use = "wrong # args: should be \"{s} bulk create type coords ?-stride n? ?option value ...?\"";
    if (args.len < 2 or args.len % 2 != 0) return it.fail(use, .{w.path});
    const a = it.alloc();
    const gpa = w.app.gpa;
    const d = dataOf(w);
    // The type, by the rules of `create`, then the numbers.
    const t = try create.typeArg(it, args[0]);
    if (t == .path) return it.fail("bulk create does not make path items", .{});
    var cs: std.ArrayListUnmanaged(f64) = .empty;
    try create.readCoords(w, it, &.{args[1]}, &cs);
    // The options, with -stride taken out.
    var stride: ?usize = null;
    var opts: std.ArrayListUnmanaged(Value) = .empty;
    var k: usize = 2;
    while (k < args.len) : (k += 2) {
        if (std.mem.eql(u8, try it.str(args[k]), "-stride")) {
            const n = try it.int(args[k + 1]);
            if (n < 2 or @rem(n, 2) != 0) return it.fail("bad stride \"{s}\": must be an even count of 2 or more", .{try it.str(args[k + 1])});
            stride = @intCast(n);
            continue;
        }
        try opts.appendSlice(a, args[k .. k + 2]);
    }
    if (cs.items.len == 0) return it.fail("no coordinates", .{});
    // The first item: `create` checks the type, its coordinates, and the
    // options.
    const n_each = stride orelse defaultStride(t);
    if (cs.items.len % n_each != 0) return it.fail("{d} coordinates are not a whole count of items of {d}", .{ cs.items.len, n_each });
    // The bitmap files first, as `create` reads them: a trace on `open` can
    // delete items or destroy the canvas, and no item exists yet.
    var files: create.BitmapFiles = .{};
    try files.add(w, it, t, opts.items);
    if (files.read(w, it) and !w.alive()) return Value.empty;
    const first_id = try createOne(w, it, args[0], cs.items[0..n_each], opts.items);
    // A file that did not read runs the trace again in `createOne`.
    if (!w.alive()) return Value.empty;
    const first = d.store.get(@intCast(first_id)) orelse return Value.empty;
    const count = cs.items.len / n_each;
    var last_id = first_id;
    const fast = !canvas.hasExtra(t) and first.style.interned;
    var i: usize = 1;
    while (i < count) : (i += 1) {
        const c = cs.items[i * n_each ..][0..n_each];
        if (!fast) {
            last_id = try createOne(w, it, args[0], c, opts.items);
            continue;
        }
        const id = d.next_id;
        d.next_id += 1;
        const st = first.style;
        st.refs += 1;
        const item = d.store.add(gpa, .{ .id = id, .type = t, .style = st }) catch |e| {
            d.styles.release(gpa, st);
            return e;
        };
        if (first.tags) |set| set.refs += 1;
        item.tags = first.tags;
        try d.tag_index.change(gpa, item, &.{}, item.tagNames());
        item.setCoordSlice(try d.coords.alloc(gpa, c.len));
        @memcpy(item.coords(), c);
        create.orderCorners(item);
        @import("extent.zig").markStale(w, item);
        try d.order.append(gpa, item);
        try @import("layers.zig").placeNew(w, item);
        try d.store.bind(gpa, item);
        @import("along.zig").placed(w, item);
        last_id = id;
    }
    canvas.changed(w);
    const out = [_]Value{ .{ .int = first_id }, .{ .int = last_id } };
    return ztcl.value.newList(a, &out);
}

/// One item through `create`, from Zig values.
fn createOne(w: *Widget, it: *ztcl.Interp, ty: Value, c: []const f64, opts: []const Value) ztcl.Error!i64 {
    const a = it.alloc();
    const argv = try a.alloc(Value, 3 + c.len + opts.len);
    argv[0] = .{ .str = w.path };
    argv[1] = .{ .str = "create" };
    argv[2] = ty;
    for (c, argv[3..][0..c.len]) |x, *o| o.* = .{ .double = x };
    @memcpy(argv[3 + c.len ..], opts);
    const r = try create.createItem(w, it, argv);
    return r.int;
}

fn bulkConfigure(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1 or args.len % 2 != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} bulk configure ids ?option list ...?\"", .{w.path});
    const a = it.alloc();
    const d = dataOf(w);
    const ids = try it.list(args[0]);
    const pairs = (args.len - 1) / 2;
    const lists = try a.alloc([]const Value, pairs);
    for (lists, 0..) |*l, p| {
        l.* = try it.list(args[2 + 2 * p]);
        if (l.len != ids.len) return it.fail("the list of \"{s}\" has {d} values for {d} items", .{ try it.str(args[1 + 2 * p]), l.len, ids.len });
    }
    // Each id first, so a bad id changes no item.
    const targets = try a.alloc(*canvas.ItemT, ids.len);
    try itemsOf(it, d, ids, targets);
    const one = try a.alloc(Value, 2 * pairs);
    const fill = struct {
        fn f(out: []Value, opts: []const Value, ls: []const []const Value, k: usize) void {
            for (ls, 0..) |l, p| {
                out[2 * p] = opts[2 * p];
                out[2 * p + 1] = l[k];
            }
        }
    }.f;
    var files: create.BitmapFiles = .{};
    for (targets, 0..) |item, k| {
        fill(one, args[1..], lists, k);
        try files.add(w, it, item.type, one);
    }
    if (files.read(w, it)) {
        if (!w.alive()) return Value.empty;
        try itemsOf(it, d, ids, targets);
    }
    for (targets, 0..) |item, k| {
        fill(one, args[1..], lists, k);
        try create.configureItem(w, it, item, one);
    }
    canvas.changed(w);
    return Value.empty;
}

/// The items of `ids`. An id with no item is an error.
fn itemsOf(it: *ztcl.Interp, d: *canvas.Data, ids: []const Value, out: []*canvas.ItemT) ztcl.Error!void {
    for (ids, out) |v, *t| {
        const id = try it.int(v);
        t.* = (if (id > 0 and id <= std.math.maxInt(u32)) d.store.get(@intCast(id)) else null) orelse return it.fail("no item with the id \"{s}\"", .{try it.str(v)});
    }
}
