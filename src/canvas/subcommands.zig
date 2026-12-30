//! The subcommands of a canvas widget (`canvas.zig`) of Tk 8.6.16: each
//! one parses its words and calls the part of the canvas that does the work.
//! `move`, `moveto`, `scale`, and `rotate` change coordinates; `raise` and
//! `lower` restack the items in order; `bind` keeps the item bindings by tag
//! or id.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const bind = @import("../bind.zig");
const items = @import("items.zig");
const along = @import("along.zig");
const xform = @import("xform.zig");
const tcmd = @import("transformcmd.zig");
const groups = @import("groups.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const ItemT = @import("canvas.zig").ItemT;
const Spin = @import("extent.zig").Spin;
const changed = @import("canvas.zig").changed;
const configureItem = @import("create.zig").configureItem;
const unchanged = @import("create.zig").unchanged;
const createItem = @import("create.zig").createItem;
const dataOf = @import("canvas.zig").dataOf;
const setCoords = @import("create.zig").setCoords;
const setTags = @import("create.zig").setTags;
const coordIndex = @import("textedit.zig").coordIndex;
const deleteChars = @import("textedit.zig").deleteChars;
const defaultText = @import("create.zig").defaultText;
const deleteItem = @import("create.zig").deleteItem;
const dist = @import("search.zig").dist;
const editable = @import("textedit.zig").editable;
const effState = @import("search.zig").effState;
const expectCoords = @import("create.zig").expectCoords;
const findItems = @import("search.zig").findItems;
const findOpt = @import("create.zig").findOpt;
const first = @import("search.zig").first;
const idsValue = @import("search.zig").idsValue;
const insertInto = @import("textedit.zig").insertInto;
const insertPoints = @import("textedit.zig").insertPoints;
const itemIndex = @import("textedit.zig").itemIndex;
const movePoint = @import("textedit.zig").movePoint;
const replacePoints = @import("textedit.zig").replacePoints;
const itemBox = @import("extent.zig").itemBox;
const itemOptText = @import("create.zig").itemOptText;
const matching = @import("search.zig").matching;
const origin = @import("view.zig").origin;
const readCoords = @import("create.zig").readCoords;
const search = @import("search.zig").search;
const selectCmd = @import("textedit.zig").selectCmd;
const scanTo = @import("view.zig").scanTo;
const textIndex = @import("textedit.zig").textIndex;
const toPhoto = @import("photo.zig").toPhoto;
const touch = @import("extent.zig").touch;
const view = @import("view.zig").view;

// ---- The subcommands ----

const unsupported = [_][]const u8{};

pub fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const d = dataOf(w);
    const a = it.alloc();
    const args = argv[2..];
    for (unsupported) |u| if (std.mem.eql(u8, sub, u)) return it.fail("{s} is not supported in this stage", .{u});
    if (std.mem.eql(u8, sub, "create")) return try createItem(w, it, argv);
    // Extension subcommands: no Tk name, so no message of Tk lists them.
    if (std.mem.eql(u8, sub, "transform")) return try tcmd.command(w, it, args);
    if (std.mem.eql(u8, sub, "bulk")) return try @import("bulk.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "svg")) return try @import("export.zig").svgCommand(w, it, args);
    if (std.mem.eql(u8, sub, "pdf")) return try @import("export.zig").pdfCommand(w, it, args);
    if (std.mem.eql(u8, sub, "snap")) return try @import("snapcmd.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "pick")) return try @import("pickcmd.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "group")) return try groups.command(w, it, args);
    if (std.mem.eql(u8, sub, "path")) return try @import("pathcmd.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "paint")) return try @import("paintcmd.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "view")) return try @import("viewcmd.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "history")) return try @import("history.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "artboard")) return try @import("artboard.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "guide")) return try @import("guide.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "layer")) return try @import("layers.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "changes")) return try @import("changes.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "postscript")) return try @import("postscript.zig").command(w, it, args);
    if (std.mem.eql(u8, sub, "xview") or std.mem.eql(u8, sub, "yview")) return try view(w, it, argv, sub[0] == 'y');
    if (std.mem.eql(u8, sub, "coords")) {
        if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} coords tagOrId ?x y x y ...?\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        if (args.len == 1) {
            const vals = try a.alloc(Value, item.coords().len);
            for (item.coords(), vals) |c, *s| s.* = .{ .str = try options.formatDouble(a, c) };
            return try ztcl.value.wrapList(a, vals);
        }
        try coordsOf(w, it, item, args[1..]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "itemconfigure")) {
        if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} itemconfigure tagOrId ?-option value ...?\"", .{w.path});
        var list = try matching(w, it, args[0]);
        if (args.len <= 2) {
            if (list.len == 0) return Value.empty;
            const item = list[0];
            const opts = items.optsOf(item.type);
            // The -height of an arc of Tk 9.1 keeps no value: its entry
            // is always 0.0, after -fill.
            const height9 = item.type == .arc and it.tcl9();
            const height_entry: Value = if (height9) try ztcl.value.newList(a, &.{ .{ .str = "-height" }, Value.empty, Value.empty, Value.empty, .{ .str = "0.0" } }) else Value.empty;
            if (args.len == 2) {
                if (height9 and @import("create.zig").isArcHeight(try it.str(args[1]))) return height_entry;
                const i = try findOpt(it, opts, try it.str(args[1]));
                return try optEntry(it, item, i);
            }
            var vals: std.ArrayList(Value) = try .initCapacity(a, opts.len + 1);
            for (opts, 0..) |o, i| if (items.listed(o, item.style.vals[i] != null)) {
                vals.appendAssumeCapacity(try optEntry(it, item, i));
                if (height9 and o.field == .fill) vals.appendAssumeCapacity(height_entry);
            };
            return try ztcl.value.wrapList(a, vals.items);
        }
        var files: @import("create.zig").BitmapFiles = .{};
        for (list) |item| try files.add(w, it, item.type, args[1..]);
        if (files.read(w, it)) {
            if (!w.alive()) return Value.empty;
            list = try matching(w, it, args[0]);
        }
        for (list) |item| {
            if (try unchanged(w, it, item, args[1..])) continue;
            try configureItem(w, it, item, args[1..]);
            touch(w, item);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "itemcget")) {
        if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} itemcget tagOrId option\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        // The -height of an arc of Tk 9.1 keeps no value.
        if (item.type == .arc and it.tcl9() and @import("create.zig").isArcHeight(try it.str(args[1]))) return .{ .str = "0.0" };
        const i = try findOpt(it, items.optsOf(item.type), try it.str(args[1]));
        return .{ .str = try a.dupe(u8, try itemOptText(item, it, i)) };
    }
    if (std.mem.eql(u8, sub, "delete")) {
        for (args) |v| {
            // A group goes with each item under it.
            const list = try groups.expand(d, a, try matching(w, it, v));
            for (list) |item| if (!item.deleted) {
                item.deleted = true;
                deleteItem(w, item);
            };
        }
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "move") or std.mem.eql(u8, sub, "moveto")) {
        const to = sub.len == 6;
        if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} tagOrId {s}\"", .{ w.path, sub, if (to) "x y" else "xAmount yAmount" });
        const list = try matching(w, it, args[0]);
        var dx: f64 = 0;
        var dy: f64 = 0;
        if (to) {
            // An empty value keeps the axis. The corner of the box of the
            // lowest item goes to the point, and the others move with it.
            const tx: ?f64 = if ((try it.str(args[1])).len > 0) try dist(w, it, args[1]) else null;
            const ty: ?f64 = if ((try it.str(args[2])).len > 0) try dist(w, it, args[2]) else null;
            // A group has no place and no coordinates.
            const low = for (list) |item| {
                if (item.type != .group) break item;
            } else return Value.empty;
            // An item with no area, such as an image item with no image,
            // has its corner at its point, and at -1, -1 with no point.
            const c = low.coords();
            const at: [2]f64 = if (itemBox(w, low)) |b|
                .{ @floatFromInt(b[0]), @floatFromInt(b[1]) }
            else if (c.len >= 2) .{ c[0], c[1] } else .{ -1, -1 };
            if (tx) |x| dx = x - at[0];
            if (ty) |y| dy = y - at[1];
        } else {
            dx = try dist(w, it, args[1]);
            dy = try dist(w, it, args[2]);
        }
        try moveItems(w, it, list, dx, dy);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "scale")) {
        if (args.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} scale tagOrId xOrigin yOrigin xScale yScale\"", .{w.path});
        const ox = try dist(w, it, args[1]);
        const oy = try dist(w, it, args[2]);
        const sx = try dbl(it, args[3]);
        const sy = try dbl(it, args[4]);
        if (sx == 0 or sy == 0) return it.failCode("TK CANVAS BAD_SCALE", "scale factor cannot be zero", .{});
        for (try matching(w, it, args[0])) |item| {
            if (item.style.attr.transform != null) {
                try tcmd.pre(w, it, item, xform.about(xform.scale(sx, sy), ox, oy));
                continue;
            }
            // Each arc of a path scales too (ztk#1249).
            if (item.type == .path) {
                const pathedit = @import("pathedit.zig");
                const gpa = item.ex().gpa;
                const segs = pathedit.scaled(gpa, item.pathSegs(), ox, oy, sx, sy) catch return error.OutOfMemory;
                pathedit.replace(w, item, segs) catch {
                    gpa.free(segs);
                    return error.OutOfMemory;
                };
                touch(w, item);
                continue;
            }
            const c = item.coords();
            var i: usize = 0;
            // A text, image, bitmap, or window item moves its point only.
            while (i + 1 < c.len) : (i += 2) {
                c[i] = ox + (c[i] - ox) * sx;
                c[i + 1] = oy + (c[i + 1] - oy) * sy;
            }
            @import("create.zig").orderCorners(item);
            touch(w, item);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "rotate")) {
        if (args.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} rotate tagOrId x y angle\"", .{w.path});
        const center: [2]f64 = .{ try dist(w, it, args[1]), try dist(w, it, args[2]) };
        const angle = try dbl(it, args[3]);
        const spin = Spin.degrees(angle);
        for (try matching(w, it, args[0])) |item| {
            // Anticlockwise on the screen, as `spin` turns.
            if (item.style.attr.transform != null) {
                try tcmd.pre(w, it, item, xform.about(xform.rotate(-angle), center[0], center[1]));
                continue;
            }
            spin.item(item, center);
            // The axis of each arc of a path turns with it.
            if (item.type == .path) for (item.pathSegs()) |*sg| if (sg.* == .arc) {
                sg.arc.rot -= angle;
            };
            touch(w, item);
        }
        return Value.empty;
    }

    if (std.mem.eql(u8, sub, "image")) return try toPhoto(w, it, args);
    if (std.mem.eql(u8, sub, "addtag")) {
        if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} addtag tag searchCommand ?arg ...?\"", .{w.path});
        const tag = try it.str(args[0]);
        const list = try findItems(w, it, args[1..], try std.mem.concat(a, u8, &.{ "addtag ", tag }));
        for (list) |item| if (!item.hasTag(tag)) {
            const names = try std.mem.concat(a, []const u8, &.{ item.tagNames(), &.{tag} });
            try setTags(w, item, names);
        };
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "dtag")) {
        if (args.len < 1 or args.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} dtag tagOrId ?tagToDelete?\"", .{w.path});
        const tag = try it.str(args[if (args.len == 2) 1 else 0]);
        for (try matching(w, it, args[0])) |item| {
            if (!item.hasTag(tag)) continue;
            var names: std.ArrayListUnmanaged([]const u8) = .empty;
            for (item.tagNames()) |t| if (!std.mem.eql(u8, t, tag)) try names.append(a, t);
            try setTags(w, item, names.items);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "gettags")) {
        if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} gettags tagOrId\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        var out: std.ArrayList(u8) = .empty;
        for (item.tagNames(), 0..) |t, k| {
            if (k > 0) try out.append(a, ' ');
            try ztcl.value.appendElement(a, &out, t, k == 0);
        }
        if (d.current == item) {
            if (item.tagNames().len > 0) try out.append(a, ' ');
            try out.appendSlice(a, "current");
        }
        return .{ .str = out.items };
    }
    if (std.mem.eql(u8, sub, "find")) return try idsValue(it, try findItems(w, it, args, "find"));
    if (std.mem.eql(u8, sub, "type")) {
        if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} type tag\"", .{w.path});
        const item = (try first(w, it, args[0])) orelse return Value.empty;
        return .{ .str = items.type_names[@backingInt(item.type)] };
    }
    if (std.mem.eql(u8, sub, "bbox")) {
        if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} bbox tagOrId ?tagOrId ...?\"", .{w.path});
        var r: ?items.Box = null;
        for (args) |v| for (try groups.tops(d, a, try matching(w, it, v))) |item| {
            // The state of a group does not go to its items yet.
            if (item.type != .group and effState(w, item) == .hidden) continue;
            const b = (if (item.type == .group) groups.box(w, item) else itemBox(w, item)) orelse continue;
            r = if (r) |o| .{ @min(o[0], b[0]), @min(o[1], b[1]), @max(o[2], b[2]), @max(o[3], b[3]) } else b;
        };
        const b = r orelse return Value.empty;
        return try ztcl.value.newList(a, &.{ .{ .int = b[0] }, .{ .int = b[1] }, .{ .int = b[2] }, .{ .int = b[3] } });
    }
    if (std.mem.eql(u8, sub, "raise") or std.mem.eql(u8, sub, "lower")) {
        const up = sub[0] == 'r';
        if (args.len < 1 or args.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} tagOrId ?{s}?\"", .{ w.path, sub, if (up) "aboveThis" else "belowThis" });
        var ref: ?*ItemT = null;
        if (args.len == 2) {
            const r = try matching(w, it, args[1]);
            if (r.len == 0) {
                // Tk 9 does nothing, with no error (CANV_RAISE and
                // CANV_LOWER of generic/tkCanvas.c at core-9-1-0).
                if (it.tcl9()) return Value.empty;
                return it.failCode("TK CANVAS ITEM", "tagOrId \"{s}\" doesn't match any items", .{try it.str(args[1])});
            }
            ref = if (up) r[r.len - 1] else r[0];
        }
        if (d.parents.count() > 0) {
            try groups.restack(w, it, try matching(w, it, args[0]), ref, up);
            changed(w);
            return Value.empty;
        }
        const layers = @import("layers.zig");
        // One item by its ID moves with no pass over the other items.
        const one = try search(w, it, args[0]);
        if (one.q == .id) {
            const item = dataOf(w).store.get(one.q.id) orelse return Value.empty;
            var to = ref;
            if (dataOf(w).layers != null) {
                // With layers: into the layer of the reference, or to the
                // top or the bottom of its own layer (ztk#1245).
                if (ref) |r| {
                    if (r.pos.layer != item.pos.layer and r != item) {
                        item.pos.layer = r.pos.layer;
                        @import("extent.zig").markStale(w, item);
                    }
                } else to = layers.edgeOf(w, item.pos.layer, up);
            }
            if (to) |t| if (t == item) return Value.empty;
            try restackOne(w, item, to, up);
            changed(w);
            return Value.empty;
        }
        if (try markMoving(w, it, args[0]) == 0) return Value.empty;
        if (dataOf(w).layers != null) if (ref) |r| layers.adopt(w, r);
        try restack(w, ref, up);
        try layers.sortItems(w);
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "bind")) return try bindItem(w, it, args);
    if (std.mem.eql(u8, sub, "canvasx") or std.mem.eql(u8, sub, "canvasy")) {
        if (args.len < 1 or args.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} screen{c} ?gridspacing?\"", .{ w.path, sub, sub[6] });
        // As Tk: the screen coordinate in whole pixels, rounded away
        // from zero, and the grid the same on each side of zero.
        // At a zoom the window pixel is 1 / zoom canvas units.
        const s = try dist(w, it, args[0]);
        const o = origin(w)[if (sub[6] == 'y') 1 else 0];
        var v = @round(s) / d.zoom + o;
        if (args.len == 2) {
            const g = try dist(w, it, args[1]);
            if (g > 0) v = std.math.sign(v) * g * @trunc(@abs(v) / g + 0.5);
        }
        return .{ .str = try options.formatDouble(a, v) };
    }
    if (std.mem.eql(u8, sub, "scan")) {
        if (args.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} scan mark|dragto x y ?dragGain?\"", .{w.path});
        const given = try it.str(args[0]);
        const op = for ([_][]const u8{ "mark", "dragto" }) |o| {
            if (given.len > 0 and std.mem.startsWith(u8, o, given)) break o;
        } else return options.failCode(it, "TCL LOOKUP INDEX {scan option}", given, "{s} scan option \"{s}\": must be {s}", .{ if (given.len == 0) "ambiguous" else "bad", given, if (it.tcl9()) "dragto or mark" else "mark or dragto" });
        const mark = op[0] == 'm';
        if (mark and args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} scan mark x y\"", .{w.path});
        if (args.len > 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} scan dragto x y ?gain?\"", .{w.path});
        const x: i32 = @intCast(std.math.clamp(try it.int(args[1]), -1 << 30, 1 << 30));
        const y: i32 = @intCast(std.math.clamp(try it.int(args[2]), -1 << 30, 1 << 30));
        if (mark) {
            d.scan_x = x;
            d.scan_y = y;
            const o = origin(w);
            d.scan_ox = o[0];
            d.scan_oy = o[1];
            return Value.empty;
        }
        // The gain can be a fraction, which Tk does not take. The error of
        // a word that is no number is the one of Tk.
        const gain: f64 = if (args.len == 4) dbl(it, args[3]) catch @floatFromInt(try it.int(args[3])) else 10;
        const g = gain / d.zoom;
        scanTo(w, d.scan_ox - g * @as(f64, @floatFromInt(x - d.scan_x)), d.scan_oy - g * @as(f64, @floatFromInt(y - d.scan_y)));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "focus")) {
        if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} focus ?tagOrId?\"", .{w.path});
        if (args.len == 0) return if (d.focus_item) |f| .{ .int = f.id } else Value.empty;
        if ((try it.str(args[0])).len == 0) {
            d.focus_item = null;
        } else {
            for (try matching(w, it, args[0])) |item| if (editable(item)) {
                d.focus_item = item;
                break;
            };
        }
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "select")) return try selectCmd(w, it, args);
    if (std.mem.eql(u8, sub, "icursor")) {
        if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} icursor tagOrId index\"", .{w.path});
        for (try matching(w, it, args[0])) |item| if (item.type == .text) {
            item.exm().insert = try textIndex(w, it, item, args[1]);
        };
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "index")) {
        if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} index tagOrId string\"", .{w.path});
        for (try matching(w, it, args[0])) |item| if (editable(item)) {
            return .{ .int = try itemIndex(w, it, item, args[1]) };
        };
        return it.failCode("TK CANVAS INDEXABLE_ITEM", "can't find an indexable item \"{s}\"", .{try it.str(args[0])});
    }
    if (std.mem.eql(u8, sub, "insert")) {
        if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} insert tagOrId beforeThis string\"", .{w.path});
        for (try matching(w, it, args[0])) |item| try insertInto(w, it, item, args[1], args[2]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "dchars")) {
        if (args.len < 2 or args.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} dchars tagOrId first ?last?\"", .{w.path});
        for (try matching(w, it, args[0])) |item| try deleteChars(w, it, item, args[1], if (args.len == 3) args[2] else args[1]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "rchars")) {
        if (args.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} rchars tagOrId first last string\"", .{w.path});
        for (try matching(w, it, args[0])) |item| {
            if (!editable(item)) continue;
            const f = try itemIndex(w, it, item, args[1]);
            if (item.type == .path) {
                // One step: after a delete, the index can name the start of
                // the next subpath, and the new points would go there.
                try replacePoints(w, it, item, f, try coordIndex(it, item, args[2]), args[3]);
                continue;
            }
            try deleteChars(w, it, item, args[1], args[2]);
            if (item.type == .text) try insertInto(w, it, item, .{ .int = f }, args[3]) else try insertPoints(w, it, item, f, args[3]);
        }
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "imove")) {
        if (args.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} imove tagOrId index x y\"", .{w.path});
        const x = try dist(w, it, args[2]);
        const y = try dist(w, it, args[3]);
        for (try matching(w, it, args[0])) |item| {
            if (item.type != .line and item.type != .polygon and item.type != .path) continue;
            try movePoint(w, it, item, args[1], x, y);
        }
        return Value.empty;
    }
    return null;
}

pub fn dbl(it: *ztcl.Interp, v: Value) ztcl.Error!f64 {
    const t = try it.str(v);
    const f = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
    if (!std.math.isFinite(f)) return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
    return f;
}

fn optEntry(it: *ztcl.Interp, item: *const ItemT, i: usize) ztcl.Error!Value {
    const a = it.alloc();
    const o = items.optsOf(item.type)[i];
    return try ztcl.value.newList(a, &.{ .{ .str = o.name }, Value.empty, Value.empty, .{ .str = defaultText(item.type, o, it.tcl9()) }, .{ .str = try a.dupe(u8, try itemOptText(item, it, i)) } });
}

/// `$w coords tagOrId x y ...` with the coordinates: sets the
/// coordinates of `item`. The typed path of the C ABI calls it too
/// (src/api/edit_calls.zig).
pub fn coordsOf(w: *Widget, it: *ztcl.Interp, item: *ItemT, words: []const Value) ztcl.Error!void {
    var cs: std.ArrayListUnmanaged(f64) = .empty;
    // An undo puts back a line of which `dchars` left one point.
    const check = !dataOf(w).history.busy;
    if (check and item.type != .path) try @import("create.zig").checkCoordWords(it, item.type, words);
    try readCoords(w, it, words, &cs);
    if (check) try expectCoords(it, item.type, cs.items.len);
    try setCoords(w, item, cs.items);
    try @import("create.zig").keepChord(w, it, item);
    @import("create.zig").orderCorners(item);
    touch(w, item);
}

/// The items of one move. The first question about a long list makes the
/// set, so a move with no text along a path makes none.
const Among = struct {
    a: std.mem.Allocator,
    list: []const *ItemT,
    set: std.AutoHashMapUnmanaged(*const ItemT, void) = .empty,

    pub fn has(m: *Among, item: *const ItemT) !bool {
        if (m.list.len <= 8) {
            for (m.list) |x| if (x == item) return true;
            return false;
        }
        if (m.set.count() == 0) {
            try m.set.ensureTotalCapacity(m.a, std.math.cast(u32, m.list.len) orelse return error.OutOfMemory);
            for (m.list) |x| m.set.putAssumeCapacity(x, {});
        }
        return m.set.contains(item);
    }
};

/// Moves each item of `list` by `dx`, `dy`, as `$w move`. The typed path
/// of the C ABI calls it too (src/api/edit_calls.zig).
pub fn moveItems(w: *Widget, it: *ztcl.Interp, list: []const *ItemT, dx: f64, dy: f64) ztcl.Error!void {
    var among: Among = .{ .a = it.alloc(), .list = list };
    for (list) |item| {
        // A text along a path slides on it (ztk#1260).
        if (along.on(item) and try along.slide(w, it, item, dx, dy, &among)) continue;
        // An item with a transform moves by its translation (ztk#1241).
        if (item.style.attr.transform != null) {
            try tcmd.pre(w, it, item, xform.translate(dx, dy));
            continue;
        }
        moveItem(item, dx, dy);
        touch(w, item);
    }
}

fn moveItem(item: *ItemT, dx: f64, dy: f64) void {
    const c = item.coords();
    var i: usize = 0;
    while (i + 1 < c.len) : (i += 2) {
        c[i] += dx;
        c[i + 1] += dy;
    }
}

/// Moves the items with the `moving` flag above or below `ref`, or to
/// the top or the bottom, in their order, and clears the flags. The work
/// is linear in the count of items and uses one list of the allocator of
/// the application: a plot lowers a tag of thousands of items for each
/// point.
fn restack(w: *Widget, ref: ?*ItemT, up: bool) !void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const all = try d.order.toSlice(gpa);
    defer gpa.free(all);
    defer for (all) |x| {
        x.moving = false;
    };
    // The place is after the items that stay and that are below `ref`,
    // and after `ref` for a raise when it stays. A reference item that
    // also moves goes with the others, as in Tk.
    var keep: usize = 0;
    var at: usize = if (up or ref != null) all.len else 0;
    for (all) |x| {
        if (x == ref) at = keep + @intFromBool(up and !x.moving);
        if (!x.moving) keep += 1;
    }
    if (keep == all.len) return;
    at = @min(at, keep);
    const out = try gpa.alloc(*ItemT, all.len);
    defer gpa.free(out);
    const moved = all.len - keep;
    var ki: usize = 0;
    var mi: usize = 0;
    for (all) |x| {
        if (x.moving) {
            out[at + mi] = x;
            mi += 1;
        } else {
            out[if (ki < at) ki else ki + moved] = x;
            ki += 1;
        }
    }
    d.order.rebuild(gpa, out);
    if (d.along.any()) for (all) |x| if (x.moving) along.placed(w, x);
}

/// `restack` for one item: it leaves its place and goes just above or
/// below `ref`, or to the top or the bottom. The order moves at most one
/// chunk of items (`order.zig`), so a raise of each of 24,000 items by
/// its ID does not pay for the whole list each time.
fn restackOne(w: *Widget, item: *ItemT, ref: ?*ItemT, up: bool) !void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    // A reference item that also moves stays where it is.
    if (ref == item) return;
    try d.order.reserve(gpa);
    d.order.remove(gpa, item);
    // The memory of a split is there from `reserve`.
    const r = if (ref) |x| d.order.insertNext(gpa, x, item, up) else if (up) d.order.append(gpa, item) else d.order.prepend(gpa, item);
    r catch unreachable;
    along.placed(w, item);
}

/// Sets the `moving` flag of each item that matches. Gives the count.
fn markMoving(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const s = try search(w, it, v);
    const d = dataOf(w);
    if (s.q == .id) {
        const one = d.store.get(s.q.id) orelse return 0;
        one.moving = true;
        return 1;
    }
    var n: usize = 0;
    var oi7 = d.order.iterator();
    while (oi7.next()) |item| if (s.matches(item)) {
        item.moving = true;
        n += 1;
    };
    return n;
}

fn bindItem(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    const a = it.alloc();
    if (args.len < 1 or args.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} bind tagOrId ?sequence? ?command?\"", .{w.path});
    const tag = try it.str(args[0]);
    // An id of no item is an error, as in Tk; a tag of no item is not.
    if (tag.len > 0 and std.ascii.isDigit(tag[0]) and for (tag) |ch| {
        if (!std.ascii.isDigit(ch)) break false;
    } else true) {
        const id = std.fmt.parseInt(u32, tag, 10) catch 0;
        const live = if (id == 0) false else if (d.store.get(id)) |item| !item.deleted else false;
        if (!live) return it.failWords(&.{ "TK", "LOOKUP", "CANVAS_ITEM", tag }, "item \"{s}\" doesn't exist", .{tag});
    }
    const q = (try search(w, it, args[0])).q;
    if (args.len == 1) {
        const pats = try d.bindings.list(tag, a);
        const vals = try a.alloc(Value, pats.len);
        for (pats, vals) |p, *s| {
            var buf: [128]u8 = undefined;
            s.* = .{ .str = try a.dupe(u8, bind.formatPattern(p, &buf)) };
        }
        return try ztcl.value.wrapList(a, vals);
    }
    const p = try bind.parsePattern(it, try it.str(args[1]));
    switch (p.type) {
        .key_press, .key_release, .button_press, .button_release, .motion, .enter, .leave, .virtual, .mouse_wheel => {},
        // A query of an event that no binding can have is empty.
        else => if (args.len == 3) return it.failCode("TK CANVAS BAD_EVENTS", "requested illegal events; only key, button, motion, enter, leave, and virtual events may be used", .{}),
    }
    if (args.len == 2) {
        const v = d.bindings.getValue(tag, p) orelse return Value.empty;
        if (it.holdsCommandValue(v)) return v;
        return .{ .str = try a.dupe(u8, try it.str(v)) };
    }
    d.bindings.setValue(it, tag, p, args[2]) catch return error.OutOfMemory;
    // An event looks up the plain tags of an item. An expression runs for
    // each item that it matches, so the events need its program.
    if (q == .expr) try @import("events.zig").keepExpr(w, tag, (try d.bindings.list(tag, a)).len > 0);
    return Value.empty;
}
