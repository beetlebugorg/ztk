//! The permissions of `ztk run`: the capabilities of the key `allow` and
//! the network policy of the key `net` of a project need the consent of
//! the user before the main script runs.
//!
//! `pending` finds what needs an answer. It uses the store of the
//! answers "always" of `ztcl run` (`~/.ztcl_allow`, ztcl `consent.zig`),
//! so one answer counts for both programs: a stored answer holds for the
//! real path of the folder and the hash of the code. A capability that a
//! stored answer gives gets no question; changed code gets the question
//! for each capability again.
//!
//! With a window, `main.zig` asks in the dialog of
//! `library/permissions.tcl` and gives the answer to `save`. With no
//! window, it asks the question of ztcl on the terminal
//! (`consent.askProject`).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const ztcl = @import("ztcl");
const sa = ztcl.scriptallow;
const consent = ztcl.consent;
const Capability = ztcl.interp.Capability;

pub const dialog_script = @embedFile("library/permissions.tcl");

/// What needs an answer, and the keys to store the answer "always".
pub const Pending = struct {
    need: u64,
    net: ?[]const u8,
    keep: u64,
    changed: bool,
    key: [64]u8,
    net_key: [64]u8,
    confine: []const u8,
    code: [64]u8,
};

/// The bits of the capability names of `allow`, or null for a name that
/// is not a capability.
pub fn bitsOf(allow: []const []const u8) ?u64 {
    var bits: u64 = 0;
    for (allow) |n| bits |= Capability.parse(std.mem.trim(u8, n, " \t")) orelse return null;
    return bits;
}

pub fn asker(io: Io, a: std.mem.Allocator, home: ?[]const u8) consent.Asker {
    const S = struct {
        var in: Io.Reader = .fixed("");
        var buf: [64]u8 = undefined;
        var out: Io.Writer.Discarding = undefined;
    };
    S.out = .init(&S.buf);
    return .{ .io = io, .a = a, .in = &S.in, .out = &S.out.writer, .home = home, .cmd = "ztk run" };
}

/// What the project of this folder asks for that `--net` and the store
/// do not give, or null when nothing needs an answer or the real path of
/// the folder cannot be read (then the terminal question decides).
pub fn pending(io: Io, a: std.mem.Allocator, home: ?[]const u8, allow: u64, net: ?[]const u8, given_net: ?[]const u8, code: [64]u8) !?Pending {
    const policy: ?[]const u8 = if (net) |n| blk: {
        const t = std.mem.trim(u8, n, " \t");
        if (t.len == 0 or std.mem.eql(u8, t, "loopback")) break :blk null;
        if (given_net) |g| if (std.mem.eql(u8, std.mem.trim(u8, g, " \t"), t)) break :blk null;
        break :blk t;
    } else null;
    if (allow == 0 and policy == null) return null;
    const folder = Io.Dir.cwd().realPathFileAlloc(io, ".", a) catch return null;
    const key = sa.projectKey(folder);
    const net_key = sa.netKey(folder);
    const confine = sa.confinement(null);
    const store = consent.readStore(asker(io, a, home));
    const prev = sa.projectStored(store.text, &key, confine);
    const changed = if (prev) |pv| !std.mem.eql(u8, pv.code, &code) else false;
    const keep: u64 = if (prev) |pv| (if (changed) 0 else sa.withIncluded(pv.have) & allow) else 0;
    var need = allow & ~keep;
    if (need & @backingInt(Capability.exec) != 0) need &= ~@backingInt(Capability.env);
    const left = if (policy) |p| (if (sa.netStored(store.text, &net_key, p, &code)) null else p) else null;
    if (need == 0 and left == null) return null;
    return .{ .need = need, .net = left, .keep = keep, .changed = changed, .key = key, .net_key = net_key, .confine = confine, .code = code };
}

/// Stores the answer "always" for `p`. False when the store cannot be
/// written.
pub fn save(io: Io, a: std.mem.Allocator, home: ?[]const u8, p: Pending) !bool {
    const q = asker(io, a, home);
    const store = consent.readStore(q);
    const path = store.path orelse return false;
    if (!sa.storable(p.confine) or !sa.storable(&p.key)) return false;
    var all = store.text;
    if (p.need != 0) all = try sa.projectStore(a, all, &p.key, sa.withIncluded(p.keep | p.need), p.confine, &p.code);
    if (p.net) |n| {
        if (!sa.storable(n)) return false;
        all = try sa.netStore(a, all, &p.net_key, n, &p.code);
    }
    return consent.saveStore(q, path, all);
}

/// The Tcl command that shows the dialog for `p`, for the app `name`.
pub fn showCommand(a: std.mem.Allocator, name: []const u8, p: Pending) ![]const u8 {
    var caps: std.ArrayList(u8) = .empty;
    var first = true;
    inline for (@typeInfo(Capability).@"enum".field_names, @typeInfo(Capability).@"enum".field_values) |f_name, f_value| {
        if (p.need & f_value != 0) {
            // `appendElement` adds no separator: the caller adds the space.
            if (!first) try caps.append(a, ' ');
            try ztcl.value.appendElement(a, &caps, f_name, first);
            first = false;
        }
    }
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "::ztk::priv::perm::show");
    for ([_][]const u8{ name, caps.items, p.net orelse "", if (p.changed) "1" else "0" }) |w| {
        try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, w, false);
    }
    return out.items;
}

test "showCommand: one word for each argument, with spaces" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const p: Pending = .{ .need = @backingInt(Capability.file) | @backingInt(Capability.socket), .net = "any", .keep = 0, .changed = false, .key = @splat(0), .net_key = @splat(0), .confine = "", .code = @splat(0) };
    try std.testing.expectEqualStrings("::ztk::priv::perm::show {My app} {file socket} any 0", try showCommand(arena.allocator(), "My app", p));
}

test "bitsOf" {
    try std.testing.expectEqual(@backingInt(Capability.file) | @backingInt(Capability.event), bitsOf(&.{ "file", " event" }).?);
    try std.testing.expect(bitsOf(&.{"nothing"}) == null);
}
