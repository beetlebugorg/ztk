//! The layouts of `ttk::style layout`: their check, and the requested
//! size of a widget whose style has a layout of the script.
//!
//! `parse` reads a layout as Ttk_ParseLayoutTemplate of Tk's
//! generic/ttk/ttkLayout.c does: element names, each with the options
//! -side, -sticky, -expand, -border, -unit, and -children, and the same
//! errors. A `-children` list with no element is "Invalid -children
//! value".
//!
//! `sizeOf` follows Ttk_NodeListSize and Ttk_NodeSize of the same file.
//! A node is the larger of its element and its children plus the padding
//! of its element. A list adds the widths of its nodes with -side left or
//! right and takes the largest of the others, and adds the heights of
//! the nodes with -side top or bottom in the same way. ztk draws its
//! widgets with its theme and only the image elements of a layout of the
//! script (`style.zig` `paintElements`), so only a layout of the script
//! counts, and only when ztk knows the size of each of its
//! elements: an image element (the size of its image), `border` (the
//! padding -borderwidth), `padding` (the padding -padding), and `null`.
//! Each other layout keeps the size of the widget.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const options = @import("../options.zig");
const Value = ztcl.Value;

pub const Side = enum { left, right, top, bottom };

pub const Node = struct {
    name: []const u8,
    side: ?Side = null,
    /// The value of -sticky, or null for the default `nswe`.
    sticky: ?[]const u8 = null,
    children: []const Node = &.{},
};

const opt_names = [_][]const u8{ "-side", "-sticky", "-expand", "-border", "-unit", "-children" };
const side_names = [_][]const u8{ "left", "right", "top", "bottom" };

/// The nodes of the layout SPEC, or an error with the message of Tk.
/// `pick` is the lookup of a word in a list with its error.
pub fn parse(it: *ztcl.Interp, spec: Value, pick: anytype) ztcl.Error![]const Node {
    const a = it.alloc();
    const words = try it.list(spec);
    var out: std.ArrayListUnmanaged(Node) = .empty;
    var i: usize = 0;
    while (i < words.len) {
        var n: Node = .{ .name = try it.str(words[i]) };
        i += 1;
        while (i < words.len) {
            const o = try it.str(words[i]);
            if (o.len == 0 or o[0] != '-') break;
            const which = try pick(it, o, &opt_names, "bad option");
            i += 1;
            if (i >= words.len) return it.fail("Missing value for option {s}", .{o});
            const v = try it.str(words[i]);
            switch (which) {
                0 => n.side = @fromBackingInt(@intCast(try pick(it, v, &side_names, "bad side"))),
                1 => {
                    for (v) |c| switch (c) {
                        'n', 's', 'e', 'w' => {},
                        else => return it.fail("Bad -sticky specification {s}", .{v}),
                    };
                    n.sticky = v;
                },
                2, 3, 4 => _ = options.parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v}),
                5 => {
                    const kids = parse(it, words[i], pick) catch return it.fail("Invalid -children value", .{});
                    if (kids.len == 0) return it.fail("Invalid -children value", .{});
                    n.children = kids;
                },
                else => unreachable,
            }
            i += 1;
        }
        try out.append(a, n);
    }
    return out.items;
}

/// The size and the inner padding (left + right, top + bottom) of one
/// element, or null when ztk does not know its size. `elem` gives the
/// size of a named element of the script, such as an image element.
pub const ElementSize = struct { w: i32 = 0, h: i32 = 0, pad_w: i32 = 0, pad_h: i32 = 0 };

/// The requested size of the nodes, or null when an element has no known
/// size.
pub fn sizeOf(nodes: []const Node, ctx: anytype) ?geom.Size {
    if (nodes.len == 0) return .{};
    const n = nodes[0];
    const e: ElementSize = ctx.element(n.name) orelse return null;
    const sub = sizeOf(n.children, ctx) orelse return null;
    const w = @max(e.w, sub.w + e.pad_w);
    const h = @max(e.h, sub.h + e.pad_h);
    const rest = sizeOf(nodes[1..], ctx) orelse return null;
    const horizontal = n.side == .left or n.side == .right;
    const vertical = n.side == .top or n.side == .bottom;
    return .{
        .w = if (horizontal) w + rest.w else @max(w, rest.w),
        .h = if (vertical) h + rest.h else @max(h, rest.h),
    };
}

/// The last part of an element name: `Button.border` gives `border`.
pub fn baseName(name: []const u8) []const u8 {
    const i = std.mem.lastIndexOfScalar(u8, name, '.') orelse return name;
    return name[i + 1 ..];
}

test "sizeOf adds the sides as Ttk_NodeListSize does" {
    const Ctx = struct {
        fn element(_: @This(), name: []const u8) ?ElementSize {
            if (std.mem.eql(u8, name, "block")) return .{ .w = 10, .h = 10 };
            if (std.mem.eql(u8, name, "border")) return .{ .pad_w = 2, .pad_h = 2 };
            return null;
        }
    };
    const block = [_]Node{.{ .name = "block" }};
    const blocks = [_]Node{
        .{ .name = "border", .side = .left, .children = &block },
        .{ .name = "border", .side = .top, .children = &block },
        .{ .name = "border", .side = .bottom, .children = &block },
    };
    const s = sizeOf(&blocks, Ctx{}).?;
    try std.testing.expectEqual(@as(i32, 24), s.w);
    try std.testing.expectEqual(@as(i32, 24), s.h);
    const unknown = [_]Node{.{ .name = "label" }};
    try std.testing.expect(sizeOf(&unknown, Ctx{}) == null);
}
