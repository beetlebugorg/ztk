//! `CANVAS pick X Y ?-halo PX? ?-group? ?-all? ?-hidden? ?-locked?`: the items at
//! a point of the canvas, by their true shape.
//!
//! The hit test is the one of the events (`events.hits`): the point goes
//! to the space of each item through the inverse of its transform, and an
//! item is hit when the distance to its shape (`search.itemDist`) is at
//! most the halo. A filled shape is hit inside by its fill rule, an empty
//! shape only near its outline. The halo is in window pixels, so it
//! is the same at each zoom; the default is `-closeenough`. The search
//! goes from the top item down: the first hit is the result, or each hit
//! in that order with `-all`. A hidden item and a disabled item (the lock
//! of today) are left out unless `-hidden` or `-locked` asks for them. A
//! window item is never a hit, as for the events.
//!
//! With `-group`, the top group above a hit is in its place (ztk#1243);
//! an item in no group stays. The items of a group are one run of the
//! display order, so the hits in one group come one after another, and
//! `-all` drops a group that is equal to the one before it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const events = @import("events.zig");
const groups = @import("groups.zig");
const search = @import("search.zig");
const ItemT = @import("canvas.zig").ItemT;
const dataOf = @import("canvas.zig").dataOf;
const Widget = widget.Widget;
const Value = ztcl.Value;

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} pick x y ?-halo px? ?-group? ?-all? ?-hidden? ?-locked?\"", .{w.path});
    const x = try it.real(args[0]);
    const y = try it.real(args[1]);
    var halo = events.closeEnough(w);
    var all = false;
    var group = false;
    var flags: events.HitFlags = .{};
    var k: usize = 2;
    while (k < args.len) : (k += 1) {
        const opt = try it.str(args[k]);
        if (std.mem.eql(u8, opt, "-all")) {
            all = true;
        } else if (std.mem.eql(u8, opt, "-group")) {
            group = true;
        } else if (std.mem.eql(u8, opt, "-hidden")) {
            flags.hidden = true;
        } else if (std.mem.eql(u8, opt, "-locked")) {
            flags.disabled = true;
        } else if (std.mem.eql(u8, opt, "-halo")) {
            k += 1;
            if (k >= args.len) return it.fail("value for \"-halo\" missing", .{});
            const px = try it.real(args[k]);
            if (!(px >= 0 and px <= 10000)) return it.fail("the halo must be from 0 to 10000 pixels", .{});
            halo = px / dataOf(w).zoom;
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -all, -group, -halo, -hidden, or -locked", .{opt});
    }
    if (!std.math.isFinite(x) or !std.math.isFinite(y)) return Value.empty;
    const gpa = w.app.gpa;
    if (!all) {
        const item = (try events.hits(w, x, y, halo, flags, gpa, null)) orelse return Value.empty;
        return .{ .int = if (group) groups.topOf(dataOf(w), item).id else item.id };
    }
    var list: std.ArrayListUnmanaged(*ItemT) = .empty;
    defer list.deinit(gpa);
    _ = try events.hits(w, x, y, halo, flags, gpa, &list);
    if (group) {
        var n: usize = 0;
        for (list.items) |item| {
            const g = groups.topOf(dataOf(w), item);
            if (n > 0 and list.items[n - 1] == g) continue;
            list.items[n] = g;
            n += 1;
        }
        list.shrinkRetainingCapacity(n);
    }
    return search.idsValue(it, list.items);
}
