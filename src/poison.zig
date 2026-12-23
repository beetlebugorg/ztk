//! The check of a build with `-Dpoison`: code that keeps a pointer over a
//! script fails at the first use of it, in each test that runs a script
//! there, also when the script of the test changes nothing.
//!
//! - The App has its memory from `base/fence.zig`, so a pointer to memory
//!   that a script freed is a fault.
//! - `shake` runs at the end of an `App.leave` that is inside another one,
//!   and after each script that ztk runs for an event or a callback. A
//!   command of ztk inside a script ends in the first, so each script that
//!   changed the state of ztk passes one of them. It gives each list and each hash table of the
//!   App and of the widgets new memory. A pointer to an entry of a menu, a
//!   slice of a list, or an iterator that the code kept is then a fault,
//!   as when a script had made the table grow.
//!
//! The walk finds the tables by the types of the fields. It moves only
//! memory that starts an allocation of the fence, so it never touches a
//! table of an arena. It goes through a pointer only to a live allocation
//! of the size of its type, so a pointer that is stale by design does no
//! harm. It moves no single object: other objects point to it, and the
//! fence covers it.
//!
//! A script that runs no command of ztk, such as a `-command` of a sort
//! that only compares, passes no `shake`: code that holds a pointer over it
//! fails only when the script of the test changes the table.
//!
//! `ZTK_POISON=1` turns `shake` off and keeps the fence. `ZTK_POISON=0`
//! turns both off. With no `-Dpoison` this file adds no code.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;
const Fence = @import("base/fence.zig").Fence;

pub const on = @import("build_options").poison;

/// The bytes of addresses of one fence. A test makes an App of its own, so
/// a range is short-lived; the program has one for its life.
const range = if (builtin.is_test) 1 << 36 else 1 << 40;

/// The most tables that one shake moves, and the most fields it reads.
const max_moves = 1000;
const max_visits = 40_000;
/// After this count of shakes of one App, only each 32nd one runs, so a
/// test of 100,000 events ends.
const full_shakes = 1000;

/// 0: off, 1: the fence only, 2: the fence and the moves.
fn level() u8 {
    const S = struct {
        var v: ?u8 = null;
    };
    if (S.v) |v| return v;
    const s = std.c.getenv("ZTK_POISON");
    S.v = if (s) |x| x[0] -| '0' else 2;
    return S.v.?;
}

/// The fence for a new App, or null with no check.
pub fn create(gpa: std.mem.Allocator) ?*Fence {
    if (comptime !on) return null;
    if (level() == 0 or Fence.of(gpa) != null) return null;
    // A test with an allocator of its own counts bytes or fails a request.
    if (builtin.is_test and gpa.vtable != std.testing.allocator.vtable) return null;
    return Fence.create(gpa, range) catch null;
}

/// The function of `Class.shake` for a class whose `Widget.data` is a `Data`.
pub fn shaker(comptime Data: type) ?*const fn (*Walk, *anyopaque) void {
    if (comptime !on) return null;
    return struct {
        fn f(k: *Walk, p: *anyopaque) void {
            k.pointer(*Data, @ptrCast(@alignCast(p)));
        }
    }.f;
}

/// The fields of the App with tables that a script changes. The others
/// belong to the render thread, or have no table.
const app_fields = .{
    "widgets",    "classes",        "bg_queue",  "styles",   "ttk",       "events",       "wm",            "menu_wm",
    "atoms",      "bindings",       "focus",     "dispatch", "gen_queue", "focus_queue",  "embed_records", "loop",
    "anims",      "key_anims",      "opt_anims", "lamp",     "clipboard", "named_fonts",  "option_db",     "virtual_events",
    "text_input", "osk",            "lens",      "trays",    "share",     "hotkeys",      "shortcuts",     "documents",
    "attribs",    "doc_controller", "dnd",       "grab",     "tip",       "popdown",      "menu_pops",     "popovers",
    "menu_ids",   "tooltips",       "tops",      "images",   "pictures",  "file_bitmaps",
};

var walks: u32 = 0;

/// `shake` after the script of an event or a callback that no other call
/// of `App.enter` is around: `App.leave` does it for the others.
pub fn afterScript(app: *App) void {
    if (comptime !on) return;
    if (app.callback_depth == 0) shake(app);
}

/// Moves each table that a script can change.
pub fn shake(app: *App) void {
    if (comptime !on) return;
    if (app.closing or level() < 2) return;
    const fence = Fence.of(app.gpa) orelse return;
    app.shakes +%= 1;
    if (app.shakes > full_shakes and app.shakes % 32 != 0) return;
    walks +%= 1;
    @import("base/fence.zig").beginWalk(walks);
    var k: Walk = .{ .fence = fence, .id = walks };
    inline for (app_fields) |name| k.value(@FieldType(App, name), &@field(app, name));
    // A pointer of the walk is for one widget at a time: the table of the
    // widgets does not change under it.
    var it = app.widgets.valueIterator();
    while (it.next()) |p| {
        const w = p.*;
        k.value(@TypeOf(w.children), &w.children);
        k.value(@TypeOf(w.classes), &w.classes);
        k.value(@TypeOf(w.placed), &w.placed);
        if (w.class.shake) |f| if (w.data) |d| f(&k, d);
    }
}

/// A table is a list, a hash table, or an array hash table of std. All
/// three have their memory in one or two allocations with no pointer into
/// it but their own, so a copy of the bytes is a move.
const Table = enum { none, list, hash, array_hash, multi };

fn tableOf(comptime T: type) Table {
    if (@hasField(T, "items") and @hasField(T, "capacity")) return .list;
    if (@hasField(T, "metadata") and @hasField(T, "available")) return .hash;
    if (@hasField(T, "entries") and @hasField(T, "index_header")) return .array_hash;
    if (@hasField(T, "bytes") and @hasField(T, "capacity") and @hasField(T, "len")) return .multi;
    return .none;
}

fn canHold(comptime T: type) bool {
    @setEvalBranchQuota(1_000_000);
    return comptime holds(T);
}

/// True when a value of `T` can hold a table or a pointer to one.
fn holds(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .@"struct" => |s| blk: {
            if (s.layout == .@"packed" or closed(T)) break :blk false;
            if (tableOf(T) != .none) break :blk true;
            for (s.field_types, s.field_attrs) |F, a| if (!a.@"comptime" and holds(F)) break :blk true;
            break :blk false;
        },
        .@"union" => |u| blk: {
            if (u.tag_type == null or closed(T)) break :blk false;
            for (u.field_types) |F| if (holds(F)) break :blk true;
            break :blk false;
        },
        .optional => |o| holds(o.child),
        .array => |a| holds(a.child),
        .pointer => |p| !p.attrs.@"const" and @typeInfo(p.child) == .@"struct" and (p.size == .one or p.size == .slice) and !closed(p.child),
        else => false,
    };
}

/// The types that the walk does not open: the roots that `shake` walks,
/// the values of the interpreter, and what another thread reads.
fn closed(comptime T: type) bool {
    if (T == App or T == Widget or T == ztcl.Interp or T == ztcl.Value) return true;
    if (T == @import("platform/platform.zig").Window or T == @import("hub.zig").Hub) return true;
    if (T == std.mem.Allocator or T == std.Io) return true;
    const name = @typeName(T);
    for (.{ "render.", "scene.", "platform.", "Io.", "Thread.", "interp.", "atomic." }) |pre|
        if (std.mem.startsWith(u8, name, pre)) return true;
    return false;
}

pub const Walk = struct {
    fence: *Fence,
    id: u32,
    moves: u32 = 0,
    visits: u32 = 0,
    depth: u32 = 0,

    fn full(k: *Walk) bool {
        k.visits += 1;
        return k.moves >= max_moves or k.visits >= max_visits or k.depth >= 24;
    }

    /// Moves the allocation of the pointer in `p`. The change of its address.
    fn moved(k: *Walk, comptime P: type, p: *P) ?usize {
        const addr = @intFromPtr(p.*);
        if (k.fence.lengthAt(addr) == null or !k.fence.visit(addr, k.id)) return null;
        const to = k.fence.move(addr) orelse return null;
        k.moves += 1;
        p.* = @ptrFromInt(to);
        return to -% addr;
    }

    fn value(k: *Walk, comptime T: type, p: *T) void {
        if (comptime !canHold(T)) return;
        if (k.full()) return;
        k.depth += 1;
        defer k.depth -= 1;
        switch (@typeInfo(T)) {
            .@"struct" => |s| switch (comptime tableOf(T)) {
                .none => inline for (s.field_names, s.field_types, s.field_attrs) |name, F, a| {
                    if (!a.@"comptime") k.value(F, &@field(p, name));
                },
                .list => {
                    _ = k.moved(@TypeOf(p.items.ptr), &p.items.ptr);
                    k.each(@TypeOf(p.items[0]), p.items);
                },
                .hash => k.hash(T, p),
                .array_hash => {
                    k.value(@TypeOf(p.entries), &p.entries);
                    if (p.index_header) |*h| _ = k.moved(@TypeOf(h.*), h);
                    k.each(@TypeOf(p.values()[0]), p.values());
                },
                .multi => _ = k.moved(@TypeOf(p.bytes), &p.bytes),
            },
            .@"union" => |u| inline for (u.field_names, u.field_types) |name, F| {
                if (comptime canHold(F)) if (std.meta.activeTag(p.*) == @field(u.tag_type.?, name)) return k.value(F, &@field(p, name));
            },
            .optional => |o| if (p.*) |*x| k.value(o.child, x),
            .array => |a| k.each(a.child, p),
            .pointer => |x| switch (x.size) {
                .one => k.pointer(T, p.*),
                .slice => if (k.fence.lengthAt(@intFromPtr(p.ptr))) |n| {
                    if (n == p.len * @sizeOf(x.child) and k.fence.visit(@intFromPtr(p.ptr), k.id)) k.each(x.child, p.*);
                },
                else => {},
            },
            else => {},
        }
    }

    fn each(k: *Walk, comptime T: type, items: []T) void {
        if (comptime !canHold(T)) return;
        for (items) |*x| {
            if (k.moves >= max_moves or k.visits >= max_visits) return;
            k.value(T, x);
        }
    }

    fn pointer(k: *Walk, comptime P: type, p: P) void {
        const T = @typeInfo(P).pointer.child;
        const n = k.fence.lengthAt(@intFromPtr(p)) orelse return;
        if (n != @sizeOf(T) or !k.fence.visit(@intFromPtr(p), k.id)) return;
        k.value(T, p);
    }

    /// A hash table of std has one allocation: a header with the addresses
    /// of the keys and of the values, the metadata, the keys, the values.
    fn hash(k: *Walk, comptime T: type, p: *T) void {
        if (p.metadata) |*m| {
            // A walk of the table that asserts that it does not move.
            if (p.pointer_stability.state != .unlocked) return;
            const words = 3;
            var head: usize = @intFromPtr(m.*) - words * @sizeOf(usize);
            if (k.fence.lengthAt(head)) |len| {
                var hp: [*]usize = @ptrFromInt(head);
                if (k.moved([*]usize, &hp)) |delta| {
                    for (hp[0..words]) |*x| if (x.* >= head and x.* < head + len) {
                        x.* +%= delta;
                    };
                    m.* = @ptrFromInt(@intFromPtr(m.*) +% delta);
                    head +%= delta;
                }
            }
        }
        var it = p.valueIterator();
        while (it.next()) |x| {
            if (k.moves >= max_moves or k.visits >= max_visits) return;
            k.value(@TypeOf(x.*), x);
        }
    }
};
