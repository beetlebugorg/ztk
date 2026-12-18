//! The permissions of `ztk run`: the capabilities of the key `allow` and
//! the network policy of the key `net` of a project need the consent of
//! the user before the main script runs. The key `allow` also names the
//! grants of ztk (`webview`, `chromium`, `hotkey`, ztk#2386): they get
//! the same question, and their stored answer is a line of its own, so
//! ztcl, which knows only its capabilities, reads the store as before.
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
    /// The grants of ztk that need an answer (`Grant` bits).
    grants: u8 = 0,
    grant_key: [64]u8 = @splat('0'),
    net: ?[]const u8,
    keep: u64,
    changed: bool,
    key: [64]u8,
    net_key: [64]u8,
    confine: []const u8,
    /// The real path of the folder was not read: store no answer.
    folder_unknown: bool = false,
    code: [64]u8,
};

/// The grants of ztk, apart from the capabilities of ztcl. The engine
/// Chromium is a kind of web view, so `chromium` gives `webview` too.
pub const Grant = enum(u8) {
    webview = 1,
    chromium = 2,
    hotkey = 4,
};

/// The capabilities and the grants of the names of `allow`.
pub const Allow = struct { caps: u64 = 0, grants: u8 = 0 };

/// The capabilities and the grants of `allow`, or null for a name that
/// is neither.
pub fn allowOf(allow: []const []const u8) ?Allow {
    var r: Allow = .{};
    for (allow) |raw| {
        const n = std.mem.trim(u8, raw, " \t");
        if (std.meta.stringToEnum(Grant, n)) |g| {
            r.grants |= @backingInt(g);
            if (g == .chromium) r.grants |= @backingInt(Grant.webview);
        } else r.caps |= Capability.parse(n) orelse return null;
    }
    return r;
}

/// The names of the grants `g`, with `sep` between them.
pub fn grantNames(a: std.mem.Allocator, g: u8, sep: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    inline for (@typeInfo(Grant).@"enum".field_names, @typeInfo(Grant).@"enum".field_values) |f_name, f_value| {
        if (g & f_value != 0) {
            if (out.items.len > 0) try out.appendSlice(a, sep);
            try out.appendSlice(a, f_name);
        }
    }
    return out.items;
}

/// The key of the stored grants of the project of `folder`.
pub fn grantKey(folder: []const u8) [64]u8 {
    return sa.hash("ztk.project grants", folder);
}

/// The grants of `g` that the store does not give for this code.
pub fn grantsLeft(a: std.mem.Allocator, store: []const u8, key: []const u8, g: u8, code: []const u8) !u8 {
    if (g == 0) return 0;
    return if (sa.netStored(store, key, try grantNames(a, g, ","), code)) 0 else g;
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

/// Where a run is: the real path of the folder of the project, or null
/// when it cannot be read, and the confinement of the run (the --root
/// folder, or "host"). A stored answer counts only for the same folder
/// and the same confinement.
pub const Where = struct {
    folder: ?[]const u8,
    confine: []const u8,
};

/// What the project of `w.folder` asks for that `--net` and the store
/// do not give, or null when nothing needs an answer. With no folder, no
/// stored answer counts, and `save` stores none.
pub fn pending(io: Io, a: std.mem.Allocator, home: ?[]const u8, w: Where, allow: u64, grants: u8, net: ?[]const u8, given_net: ?[]const u8, code: [64]u8) !?Pending {
    const policy: ?[]const u8 = if (net) |n| blk: {
        const t = std.mem.trim(u8, n, " \t");
        if (t.len == 0 or std.mem.eql(u8, t, "loopback")) break :blk null;
        if (given_net) |g| if (std.mem.eql(u8, std.mem.trim(u8, g, " \t"), t)) break :blk null;
        break :blk t;
    } else null;
    if (allow == 0 and grants == 0 and policy == null) return null;
    const folder = w.folder orelse "";
    const key = sa.projectKey(folder);
    const net_key = sa.netKey(folder);
    const confine = w.confine;
    const text: []const u8 = if (w.folder != null) consent.readStore(asker(io, a, home)).text else "";
    const prev = sa.projectStored(text, &key, confine);
    const changed = if (prev) |pv| !std.mem.eql(u8, pv.code, &code) else false;
    const keep: u64 = if (prev) |pv| (if (changed) 0 else sa.withIncluded(pv.have) & allow) else 0;
    var need = allow & ~keep;
    if (need & @backingInt(Capability.exec) != 0) need &= ~@backingInt(Capability.env);
    const left = if (policy) |p| (if (sa.netStored(text, &net_key, p, &code)) null else p) else null;
    const grant_key = grantKey(folder);
    const grants_left = try grantsLeft(a, text, &grant_key, grants, &code);
    if (need == 0 and grants_left == 0 and left == null) return null;
    return .{ .need = need, .grants = grants_left, .grant_key = grant_key, .net = left, .keep = keep, .changed = changed, .key = key, .net_key = net_key, .confine = confine, .code = code, .folder_unknown = w.folder == null };
}

/// Stores the answer "always" for `p`. False when the store cannot be
/// written.
pub fn save(io: Io, a: std.mem.Allocator, home: ?[]const u8, p: Pending) !bool {
    if (p.folder_unknown) return false;
    const q = asker(io, a, home);
    const store = consent.readStore(q);
    const path = store.path orelse return false;
    if (p.confine.len == 0 or !sa.storable(p.confine) or !sa.storable(&p.key)) return false;
    var all = store.text;
    if (p.need != 0) all = try sa.projectStore(a, all, &p.key, sa.withIncluded(p.keep | p.need), p.confine, &p.code);
    if (p.grants != 0) all = try sa.netStore(a, all, &p.grant_key, try grantNames(a, p.grants, ","), &p.code);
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
    if (p.grants != 0) {
        if (!first) try caps.append(a, ' ');
        try caps.appendSlice(a, try grantNames(a, p.grants, " "));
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

test "allowOf" {
    try std.testing.expectEqual(@backingInt(Capability.file) | @backingInt(Capability.event), allowOf(&.{ "file", " event" }).?.caps);
    try std.testing.expect(allowOf(&.{"nosuch"}) == null);
}

test "runperm: the key allow gives the grants of ztk apart from the capabilities" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const r = allowOf(&.{ "event", "file", " chromium", "hotkey" }).?;
    try std.testing.expectEqual(@as(u8, 7), r.grants);
    try std.testing.expect(r.caps & @backingInt(Capability.event) != 0);
    try std.testing.expect(allowOf(&.{"nosuch"}) == null);
    try std.testing.expectEqualStrings("webview,chromium,hotkey", try grantNames(a, r.grants, ","));
    // The stored answer gives the same grants for the same code only.
    const key = grantKey("/p");
    var code: [64]u8 = @splat('a');
    const store = try sa.netStore(a, "", &key, "webview,chromium", &code);
    try std.testing.expectEqual(@as(u8, 0), try grantsLeft(a, store, &key, 3, &code));
    try std.testing.expectEqual(@as(u8, 7), try grantsLeft(a, store, &key, 7, &code));
    code[0] = 'b';
    try std.testing.expectEqual(@as(u8, 3), try grantsLeft(a, store, &key, 3, &code));
    // The dialog names the grants after the capabilities.
    const cmd = try showCommand(a, "Probe", .{ .need = @backingInt(Capability.file), .grants = 3, .net = null, .keep = 0, .changed = false, .key = key, .net_key = key, .confine = "host", .code = code });
    try std.testing.expect(std.mem.indexOf(u8, cmd, "{file webview chromium}") != null);
}

test "pending: a stored answer counts only for its folder and its confinement" {
    const io = std.testing.io;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try tmp.dir.realPathFileAlloc(io, ".", a);
    const file = @backingInt(Capability.file);
    const code: [64]u8 = @splat('1');
    const here: Where = .{ .folder = "/p/app", .confine = "host" };
    const p = (try pending(io, a, home, here, file, 0, null, null, code)).?;
    try std.testing.expect(try save(io, a, home, p));
    try std.testing.expect(try pending(io, a, home, here, file, 0, null, null, code) == null);
    // Under --root, in another folder, or with no folder: it asks.
    try std.testing.expect(try pending(io, a, home, .{ .folder = "/p/app", .confine = "/jail" }, file, 0, null, null, code) != null);
    try std.testing.expect(try pending(io, a, home, .{ .folder = "/p/other", .confine = "host" }, file, 0, null, null, code) != null);
    const none = (try pending(io, a, home, .{ .folder = null, .confine = "host" }, file, 0, null, null, code)).?;
    try std.testing.expect(!try save(io, a, home, none));
}
