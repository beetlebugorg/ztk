//! Canvas commands that save and place a ZCV1 group. Only drawing options
//! go into a group. In particular there are no scripts, file names, named
//! images, bitmaps, embedded windows, or cross-item references to resolve.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const create = @import("create.zig");
const items = @import("items.zig");
const path = @import("../draw/pathdata.zig");
const packet = @import("packet.zig");
const search = @import("search.zig");
const Value = ztcl.Value;
const Item = canvas.ItemT;
const Bytes = []const u8;

fn report(it: *ztcl.Interp, e: packet.Error) ztcl.Error {
    return switch (e) {
        error.BadPacket => it.fail("invalid ZCV1 canvas data", .{}),
        error.TooLarge => it.fail("canvas group too large", .{}),
        error.OutOfMemory => error.OutOfMemory,
    };
}

fn optionCode(name: Bytes) ?u8 {
    for (packet.names, 0..) |n, i| if (std.mem.eql(u8, n, name)) return @intCast(i);
    return null;
}

pub fn pack(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} bulk pack ?tagOrId?\"", .{w.path});
    const a = it.alloc();
    const list = try search.matching(w, it, if (args.len != 0) args[0] else .{ .str = "all" });
    var writer = packet.Writer.init(a, list.len) catch |e| return report(it, e);
    for (list) |item| {
        var record: packet.Item = .{ .kind = switch (item.type) {
            .path => .path,
            .line => .line,
            .text => .text,
            .polygon => .polygon,
            .rectangle => .rectangle,
            .oval => .oval,
            else => return it.fail("cannot pack canvas item {d} of type {s}", .{ item.id, @tagName(item.type) }),
        } };
        if (item.type == .path) record.segments = item.pathSegs() else record.coords = item.coords();
        var opts: [packet.names.len]packet.Option = undefined;
        var n: usize = 0;
        for (items.optsOf(item.type), 0..) |o, i| {
            if (o.field == .tags) {
                if (item.tagNames().len > 0) record.tags = try create.itemOptText(item, it, i);
                continue;
            }
            const text = item.style.vals[i] orelse continue;
            switch (o.field) {
                .d => {},
                .text => record.text = text,
                .transform => record.transform = text,
                else => {
                    const code = optionCode(o.name) orelse return it.fail("cannot pack option {s} of canvas item {d}", .{ o.name, item.id });
                    opts[n] = .{ .code = code, .value = text };
                    n += 1;
                },
            }
        }
        record.options = opts[0..n];
        writer.add(record) catch |e| return report(it, e);
    }
    return ztcl.value.newBytes(a, writer.bytes());
}

fn put(pairs: []Value, i: *usize, name: Bytes, value: Bytes) void {
    pairs[i.*] = .{ .str = name };
    pairs[i.* + 1] = .{ .str = value };
    i.* += 2;
}

// One live item supplies a parsed style for the remaining occurrences.
// Only reuse it if all its per-item options will be replaced.
const Base = struct {
    style: ?*@import("styles.zig").Style = null,
    text: bool = false,
    transform: bool = false,
};

fn make(w: *Widget, it: *ztcl.Interp, record: packet.Item, base: *Base) ztcl.Error!*Item {
    const d = canvas.dataOf(w);
    const t: items.Type = switch (record.kind) {
        .path => .path,
        .line => .line,
        .text => .text,
        .polygon => .polygon,
        .rectangle => .rectangle,
        .oval => .oval,
    };
    var pairs: [2 * (packet.names.len + 3)]Value = undefined;
    var i: usize = 0;
    const text = record.text != null;
    const transform = record.transform != null;
    const shared = if ((!base.text or text) and (!base.transform or transform)) base.style else null;
    if (shared == null) for (record.options) |o| {
        const name = packet.names[o.code];
        // Require the exact option for this type, never an abbreviation.
        for (items.optsOf(t)) |opt| {
            if (std.mem.eql(u8, name, opt.name)) break;
        } else return it.fail("invalid option {s} for packed {s}", .{ name, @tagName(t) });
        put(&pairs, &i, name, o.value);
    };
    if (record.tags) |s| put(&pairs, &i, "-tags", s);
    if (record.text) |s| put(&pairs, &i, "-text", s);
    if (record.transform) |s| put(&pairs, &i, "-transform", s);
    var cs = record.coords;
    if (t == .path and record.lines.len == 0) {
        const pts = try it.alloc().alloc(f64, 2 * path.pointCount(record.segments));
        path.points(record.segments, pts);
        cs = pts;
    }
    try create.expectCoords(it, t, cs.len);
    const gpa = w.app.gpa;
    var segs = try gpa.dupe(path.Seg, record.segments);
    defer gpa.free(segs);
    const id = d.next_id;
    d.next_id += 1;
    _ = try create.addGeometry(w, it, id, t, cs, &segs, record.lines, pairs[0..i], shared);
    const item = d.store.get(id).?;
    if (shared == null and item.style.interned and (!text or record.text.?.len <= 128) and (!transform or record.transform.?.len <= 128)) {
        base.* = .{ .style = item.style, .text = text, .transform = transform };
    }
    return item;
}

pub fn unpack(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len == 0 or args.len % 2 != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} bulk import data ?-at {{x y}}? ?-tags tags?\"", .{w.path});
    const a = it.alloc();
    var at: [2]f64 = .{ 0, 0 };
    var extra: []const Value = &.{};
    var k: usize = 1;
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        if (std.mem.eql(u8, name, "-at")) {
            const xy = try it.list(args[k + 1]);
            if (xy.len != 2) return it.fail("expected two coordinates for -at", .{});
            for (&at, xy) |*x, v| x.* = try search.dist(w, it, v);
        } else if (std.mem.eql(u8, name, "-tags")) {
            extra = try it.list(args[k + 1]);
        } else return it.fail("bad option \"{s}\": must be -at or -tags", .{name});
    }
    const data = try @import("../image.zig").binaryBytes(it, args[0]);
    const records = packet.readForCanvas(a, data) catch |e| return report(it, e);
    if (records.len == 0) return Value.empty;
    const d = canvas.dataOf(w);
    const first = d.next_id;
    if (records.len > std.math.maxInt(u32) - first) return it.fail("too many canvas items", .{});
    const bases = try a.alloc(Base, records.len);
    @memset(bases, .{});
    const made = try a.alloc(*Item, records.len);
    var count: usize = 0;
    // Kind, geometry and references have been checked. A value such as a
    // bad color can still fail the regular canvas option parser. Do not
    // expose a partial group or lose its ids on such an error.
    errdefer {
        while (count > 0) {
            count -= 1;
            create.deleteItem(w, made[count]);
        }
        d.next_id = first;
    }
    for (records) |record| {
        const item = try make(w, it, record, &bases[record.style_index]);
        made[count] = item;
        count += 1;
        if (extra.len != 0) {
            const old = item.tagNames();
            const names = try a.alloc(Bytes, old.len + extra.len);
            @memcpy(names[0..old.len], old);
            for (names[old.len..], extra) |*s, v| s.* = try it.str(v);
            try create.setTags(w, item, names);
        }
    }
    if (at[0] != 0 or at[1] != 0) try @import("subcommands.zig").moveItems(w, it, made, at[0], at[1]);
    return ztcl.value.newList(a, &.{ .{ .int = first }, .{ .int = d.next_id - 1 } });
}
