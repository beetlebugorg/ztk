//! `CANVAS pick X Y ?-halo PX? ?-all? ?-hidden? ?-locked?`: the items at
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
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const events = @import("events.zig");
const search = @import("search.zig");
const ItemT = @import("canvas.zig").ItemT;
const dataOf = @import("canvas.zig").dataOf;
const Widget = widget.Widget;
const Value = ztcl.Value;

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} pick x y ?-halo px? ?-all? ?-hidden? ?-locked?\"", .{w.path});
    const x = try it.real(args[0]);
    const y = try it.real(args[1]);
    var halo = events.closeEnough(w);
    var all = false;
    var flags: events.HitFlags = .{};
    var k: usize = 2;
    while (k < args.len) : (k += 1) {
        const opt = try it.str(args[k]);
        if (std.mem.eql(u8, opt, "-all")) {
            all = true;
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
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -all, -halo, -hidden, or -locked", .{opt});
    }
    if (!std.math.isFinite(x) or !std.math.isFinite(y)) return Value.empty;
    const gpa = w.app.gpa;
    if (!all) {
        const item = (try events.hits(w, x, y, halo, flags, gpa, null)) orelse return Value.empty;
        return .{ .int = item.id };
    }
    var list: std.ArrayListUnmanaged(*ItemT) = .empty;
    defer list.deinit(gpa);
    _ = try events.hits(w, x, y, halo, flags, gpa, &list);
    return search.idsValue(it, list.items);
}
