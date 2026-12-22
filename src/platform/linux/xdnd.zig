//! The XDND protocol of freedesktop.org (version 5), for the drags of an
//! X11 window with other apps (ztk#62), as a target and as a source. A
//! window with the property `XdndAware` (an ATOM of the version) takes
//! drags. The source sends ClientMessages of format 32 to the window:
//!
//!   XdndEnter     l0 source, l1 version << 24 | 1 for more than 3 types,
//!                 l2..l4 the first 3 types (the rest in `XdndTypeList`
//!                 of the source).
//!   XdndPosition  l0 source, l2 root x << 16 | root y, l3 time, l4 action.
//!   XdndLeave     l0 source.
//!   XdndDrop      l0 source, l2 time.
//!
//! The target answers each position with `XdndStatus` (l0 target, l1 bit
//! 0 accept and bit 1 send more positions, l4 the action), reads the
//! data of a drop with ConvertSelection of `XdndSelection`, and ends with
//! `XdndFinished` (l0 target, l1 bit 0 accepted, l2 the action). The data
//! of files is a `text/uri-list` (RFC 2483). This file has the parts
//! with no connection: the messages, the choice of the type, and the
//! atoms. `x11.zig` sends and reads them, and `xdndsrc.zig` has the state
//! of a drag out of a window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const DropTypes = @import("../platform.zig").DropTypes;

/// The version that this target speaks, and the oldest version it takes.
pub const version: u32 = 5;
pub const min_version: u8 = 3;

/// The atom STRING of the core protocol.
const atom_string: u32 = 31;

/// The atoms of the protocol, in the order of `names`.
pub const Atoms = struct {
    aware: u32 = 0,
    enter: u32 = 0,
    position: u32 = 0,
    status: u32 = 0,
    leave: u32 = 0,
    drop: u32 = 0,
    finished: u32 = 0,
    selection: u32 = 0,
    type_list: u32 = 0,
    action_copy: u32 = 0,
    uri_list: u32 = 0,
    text_utf8: u32 = 0,
    text_plain: u32 = 0,
    utf8_string: u32 = 0,
    action_move: u32 = 0,
    proxy: u32 = 0,
};

pub const names = [_][]const u8{
    "XdndAware",    "XdndEnter",      "XdndPosition",   "XdndStatus",
    "XdndLeave",    "XdndDrop",       "XdndFinished",   "XdndSelection",
    "XdndTypeList", "XdndActionCopy", "text/uri-list",  "text/plain;charset=utf-8",
    "text/plain",   "UTF8_STRING",    "XdndActionMove", "XdndProxy",
};

comptime {
    std.debug.assert(names.len == @typeInfo(Atoms).@"struct".field_names.len);
}

/// A word of the data of a ClientMessage: l0 at byte 12.
pub fn word(e: *const [32]u8, l: usize) u32 {
    return std.mem.readInt(u32, e[12 + 4 * l ..][0..4], .little);
}

pub const Enter = struct {
    source: u32,
    version: u8,
    /// More than 3 types: the list is in `XdndTypeList` of the source.
    more: bool,
    types: [3]u32,
};

pub fn parseEnter(e: *const [32]u8) Enter {
    const l1 = word(e, 1);
    return .{
        .source = word(e, 0),
        .version = @intCast(l1 >> 24),
        .more = l1 & 1 != 0,
        .types = .{ word(e, 2), word(e, 3), word(e, 4) },
    };
}

/// The point of a position on the root window, in device pixels.
pub fn rootPoint(e: *const [32]u8) struct { x: i16, y: i16 } {
    const l2 = word(e, 2);
    return .{ .x = @bitCast(@as(u16, @truncate(l2 >> 16))), .y = @bitCast(@as(u16, @truncate(l2))) };
}

/// How the data of the chosen type reaches the script: the paths of a
/// `text/uri-list`, or text. `urls` is a uri-list for a target of text
/// only: its URIs become the text, one on each line.
pub const Kind = enum { files, urls, text };

pub const Choice = struct { target: u32, kind: Kind };

/// The type to read from the types of a source: the uri-list for files,
/// else the first text type in the order of `text_order`, else the
/// uri-list as text.
pub fn choose(a: Atoms, types: []const u32, want: DropTypes) ?Choice {
    const has_uris = a.uri_list != 0 and std.mem.indexOfScalar(u32, types, a.uri_list) != null;
    if (want.files and has_uris) return .{ .target = a.uri_list, .kind = .files };
    if (!want.text) return null;
    for ([_]u32{ a.text_utf8, a.utf8_string, a.text_plain, atom_string }) |t| {
        if (t != 0 and std.mem.indexOfScalar(u32, types, t) != null) return .{ .target = t, .kind = .text };
    }
    if (has_uris) return .{ .target = a.uri_list, .kind = .urls };
    return null;
}

/// What a source offers: the type to read for a target of files, and the
/// type for a target of text.
pub const Offer = struct {
    files: ?Choice = null,
    text: ?Choice = null,

    pub fn of(a: Atoms, types: []const u32) Offer {
        return .{ .files = choose(a, types, .{ .files = true }), .text = choose(a, types, .{ .text = true }) };
    }

    pub fn kinds(o: Offer) DropTypes {
        return .{ .files = o.files != null, .text = o.text != null };
    }

    /// The type to read for a target of the types `want`, files first.
    pub fn pick(o: Offer, want: DropTypes) ?Choice {
        if (want.files) if (o.files) |c| return c;
        return if (want.text) o.text else null;
    }
};

/// A ClientMessage of format 32 to `window`, of the type `typ`.
pub fn clientMessage(window: u32, typ: u32, l: [5]u32) [32]u8 {
    var e: [32]u8 = @splat(0);
    e[0] = 33;
    e[1] = 32;
    std.mem.writeInt(u32, e[4..8], window, .little);
    std.mem.writeInt(u32, e[8..12], typ, .little);
    for (l, 0..) |v, i| std.mem.writeInt(u32, e[12 + 4 * i ..][0..4], v, .little);
    return e;
}

/// The messages of a source, the window `source`, to the window `target`.
pub fn enterMessage(a: Atoms, source: u32, target: u32, ver: u8, types: [3]u32) [32]u8 {
    return clientMessage(target, a.enter, .{ source, @as(u32, ver) << 24, types[0], types[1], types[2] });
}

pub fn positionMessage(a: Atoms, source: u32, target: u32, x: i16, y: i16, time: u32, action: u32) [32]u8 {
    const at = @as(u32, @as(u16, @bitCast(x))) << 16 | @as(u16, @bitCast(y));
    return clientMessage(target, a.position, .{ source, 0, at, time, action });
}

pub fn leaveMessage(a: Atoms, source: u32, target: u32) [32]u8 {
    return clientMessage(target, a.leave, .{ source, 0, 0, 0, 0 });
}

pub fn dropMessage(a: Atoms, source: u32, target: u32, time: u32) [32]u8 {
    return clientMessage(target, a.drop, .{ source, 0, time, 0, 0 });
}

/// The answer to a position: accept with `action`, or refuse with 0.
/// Bit 1 asks for each position, as the targets are widgets.
pub fn status(a: Atoms, target: u32, source: u32, action: u32) [32]u8 {
    return clientMessage(source, a.status, .{ target, if (action != 0) 3 else 2, 0, 0, action });
}

/// The end of a drop with `action`, or 0 for a drop that failed.
pub fn finished(a: Atoms, target: u32, source: u32, action: u32) [32]u8 {
    return clientMessage(source, a.finished, .{ target, @intFromBool(action != 0), action, 0, 0 });
}

const testing = std.testing;

const test_atoms: Atoms = .{
    .aware = 300,
    .enter = 301,
    .position = 302,
    .status = 303,
    .leave = 304,
    .drop = 305,
    .finished = 306,
    .selection = 307,
    .type_list = 308,
    .action_copy = 309,
    .uri_list = 310,
    .text_utf8 = 311,
    .text_plain = 312,
    .utf8_string = 313,
};

test "xdnd: an enter with three types and with a type list" {
    var e = clientMessage(0x400001, 301, .{ 0x600002, 5 << 24, 310, 311, 0 });
    const en = parseEnter(&e);
    try testing.expectEqual(@as(u32, 0x600002), en.source);
    try testing.expectEqual(@as(u8, 5), en.version);
    try testing.expect(!en.more);
    try testing.expectEqualSlices(u32, &.{ 310, 311, 0 }, &en.types);
    e = clientMessage(0x400001, 301, .{ 0x600002, (4 << 24) | 1, 0, 0, 0 });
    try testing.expect(parseEnter(&e).more);
    try testing.expectEqual(@as(u8, 4), parseEnter(&e).version);
}

test "xdnd: the root point of a position, with a negative x" {
    const e = clientMessage(1, 302, .{ 2, 0, (@as(u32, @as(u16, @bitCast(@as(i16, -5)))) << 16) | 700, 0, 309 });
    const p = rootPoint(&e);
    try testing.expectEqual(@as(i16, -5), p.x);
    try testing.expectEqual(@as(i16, 700), p.y);
}

test "xdnd: the messages of a source" {
    const a = test_atoms;
    const en = parseEnter(&enterMessage(a, 5, 6, 4, .{ 310, 311, 0 }));
    try testing.expectEqual(Enter{ .source = 5, .version = 4, .more = false, .types = .{ 310, 311, 0 } }, en);
    const p = positionMessage(a, 5, 6, -7, 300, 99, 309);
    try testing.expectEqualSlices(u8, &.{ 33, 32, 0, 0, 6, 0, 0, 0 }, p[0..8]);
    try testing.expectEqual(@as(i16, -7), rootPoint(&p).x);
    try testing.expectEqual(@as(i16, 300), rootPoint(&p).y);
    try testing.expectEqual(@as(u32, 99), word(&p, 3));
    try testing.expectEqual(@as(u32, 309), word(&p, 4));
    const d = dropMessage(a, 5, 6, 77);
    try testing.expectEqual(@as(u32, 305), std.mem.readInt(u32, d[8..12], .little));
    try testing.expectEqual(@as(u32, 77), word(&d, 2));
    try testing.expectEqual(@as(u32, 5), word(&leaveMessage(a, 5, 6), 0));
}

test "xdnd: the choice of the type" {
    const a = test_atoms;
    const both: DropTypes = .{ .files = true, .text = true };
    try testing.expectEqual(Choice{ .target = 310, .kind = .files }, choose(a, &.{ 312, 310 }, both).?);
    try testing.expectEqual(Choice{ .target = 311, .kind = .text }, choose(a, &.{ 312, 311, 310 }, .{ .text = true }).?);
    try testing.expectEqual(Choice{ .target = 31, .kind = .text }, choose(a, &.{31}, both).?);
    try testing.expectEqual(Choice{ .target = 310, .kind = .urls }, choose(a, &.{310}, .{ .text = true }).?);
    try testing.expectEqual(@as(?Choice, null), choose(a, &.{311}, .{ .files = true }));
    try testing.expectEqual(@as(?Choice, null), choose(a, &.{ 310, 311 }, .{}));
}

test "xdnd: an offer gives the type for the target under the pointer" {
    const o = Offer.of(test_atoms, &.{ 312, 310 });
    try testing.expectEqual(DropTypes{ .files = true, .text = true }, o.kinds());
    try testing.expectEqual(Choice{ .target = 310, .kind = .files }, o.pick(.{ .files = true, .text = true }).?);
    try testing.expectEqual(Choice{ .target = 312, .kind = .text }, o.pick(.{ .text = true }).?);
    try testing.expectEqual(@as(?Choice, null), o.pick(.{}));
    const t = Offer.of(test_atoms, &.{313});
    try testing.expectEqual(DropTypes{ .text = true }, t.kinds());
    try testing.expectEqual(@as(?Choice, null), t.pick(.{ .files = true }));
}

test "xdnd: the status and the finished messages" {
    const a = test_atoms;
    const s = status(a, 0x400001, 0x600002, 309);
    try testing.expectEqual(@as(u8, 33), s[0]);
    try testing.expectEqual(@as(u8, 32), s[1]);
    try testing.expectEqual(@as(u32, 0x600002), std.mem.readInt(u32, s[4..8], .little));
    try testing.expectEqual(@as(u32, 303), std.mem.readInt(u32, s[8..12], .little));
    try testing.expectEqual(@as(u32, 0x400001), word(&s, 0));
    try testing.expectEqual(@as(u32, 3), word(&s, 1));
    try testing.expectEqual(@as(u32, 309), word(&s, 4));
    const r = status(a, 0x400001, 0x600002, 0);
    try testing.expectEqual(@as(u32, 2), word(&r, 1));
    try testing.expectEqual(@as(u32, 0), word(&r, 4));
    const f = finished(a, 0x400001, 0x600002, 309);
    try testing.expectEqual(@as(u32, 306), std.mem.readInt(u32, f[8..12], .little));
    try testing.expectEqual(@as(u32, 1), word(&f, 1));
    try testing.expectEqual(@as(u32, 309), word(&f, 2));
    try testing.expectEqual(@as(u32, 0), word(&finished(a, 1, 2, 0), 1));
}
