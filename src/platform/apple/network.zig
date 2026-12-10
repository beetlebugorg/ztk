//! The network state of iOS and macOS for `ztcl::device network` and
//! its watch (`device.zig`).
//!
//! One `nw_path_monitor` of Network.framework, made at the first call,
//! runs on its own serial queue. Its handler keeps the newest state in
//! one atomic word, and posts it to each network watch. `read` waits up
//! to 200 ms for the first state. The list of the watches changes only
//! on that queue (`dispatch_sync_f`), so it needs no lock.
//!
//! Network.framework loads with `dlopen` at the first call.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const block = @import("../../sys/block.zig");
const watches = @import("watches.zig");

const dev = ztcl.device;

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;
const rtld_now: c_int = 2;

extern "c" fn dispatch_queue_create(label: [*:0]const u8, attr: ?*anyopaque) ?*anyopaque;
extern "c" fn dispatch_sync_f(queue: *anyopaque, ctx: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) void;
extern "c" fn dispatch_semaphore_create(value: c_long) ?*anyopaque;
extern "c" fn dispatch_semaphore_signal(sem: *anyopaque) c_long;
extern "c" fn dispatch_semaphore_wait(sem: *anyopaque, timeout: u64) c_long;
extern "c" fn dispatch_time(when: u64, delta: i64) u64;

const Nw = struct {
    create: *const fn () callconv(.c) ?*anyopaque,
    set_queue: *const fn (*anyopaque, *anyopaque) callconv(.c) void,
    set_handler: *const fn (*anyopaque, *anyopaque) callconv(.c) void,
    start: *const fn (*anyopaque) callconv(.c) void,
    status: *const fn (*anyopaque) callconv(.c) c_int,
    uses: *const fn (*anyopaque, c_int) callconv(.c) bool,
    expensive: *const fn (*anyopaque) callconv(.c) bool,
    constrained: *const fn (*anyopaque) callconv(.c) bool,
};

/// `nw_path_status_satisfied`, and the values of `nw_interface_type_t`.
const nw_satisfied: c_int = 1;
const nw_wifi: c_int = 1;
const nw_cellular: c_int = 2;
const nw_wired: c_int = 3;

const PathHandler = fn (*anyopaque, *anyopaque) callconv(.c) void;
const PathBlock = block.Block(void, PathHandler);
const path_descriptor: block.Descriptor = .{ .size = @sizeOf(PathBlock), .signature = "v@?@" };

/// The state of the monitor. `word` is 0 before the first state, and
/// then `valid | connected | kind << 2 | metered << 4 | constrained << 5`.
var nw: ?Nw = null;
var nw_tried = false;
var queue: ?*anyopaque = null;
var first: ?*anyopaque = null;
var word = std.atomic.Value(u32).init(0);
var path_block: PathBlock = undefined;

const valid: u32 = 1;

const Watch = watches.Watch;
const max_watches = watches.max;
/// The network watches: changed and read only on `queue`.
var net_watches: [max_watches]Watch = undefined;
var net_count: usize = 0;

fn loadNw() ?Nw {
    const lib = dlopen("/System/Library/Frameworks/Network.framework/Network", rtld_now) orelse return null;
    var n: Nw = undefined;
    inline for (.{
        .{ "create", "nw_path_monitor_create" },
        .{ "set_queue", "nw_path_monitor_set_queue" },
        .{ "set_handler", "nw_path_monitor_set_update_handler" },
        .{ "start", "nw_path_monitor_start" },
        .{ "status", "nw_path_get_status" },
        .{ "uses", "nw_path_uses_interface_type" },
        .{ "expensive", "nw_path_is_expensive" },
        .{ "constrained", "nw_path_is_constrained" },
    }) |f| @field(n, f[0]) = @ptrCast(@alignCast(dlsym(lib, f[1]) orelse return null));
    return n;
}

/// Starts the monitor at the first call. False when the system has no
/// Network.framework. Main thread only.
fn startMonitor() bool {
    if (nw != null) return true;
    if (nw_tried) return false;
    nw_tried = true;
    const n = loadNw() orelse return false;
    const q = dispatch_queue_create("ztk.network", null) orelse return false;
    first = dispatch_semaphore_create(0) orelse return false;
    const m = n.create() orelse return false;
    queue = q;
    nw = n;
    path_block = PathBlock.make(onPath, &path_descriptor, {});
    n.set_queue(m, q);
    n.set_handler(m, path_block.id());
    n.start(m);
    return true;
}

/// The handler of the monitor, on `queue`.
fn onPath(_: *anyopaque, path: *anyopaque) callconv(.c) void {
    const n = nw.?;
    var w: u32 = valid;
    if (n.status(path) == nw_satisfied) {
        w |= 2;
        const kind: dev.NetKind = if (n.uses(path, nw_wifi)) .wifi else if (n.uses(path, nw_cellular)) .cellular else if (n.uses(path, nw_wired)) .ethernet else .none;
        w |= @as(u32, @backingInt(kind)) << 2;
        if (n.expensive(path)) w |= 1 << 4;
        if (n.constrained(path)) w |= 1 << 5;
    } else w |= @as(u32, @backingInt(dev.NetKind.none)) << 2;
    const old = word.swap(w, .acq_rel);
    if (old == 0) _ = dispatch_semaphore_signal(first.?);
    if (old == w) return;
    for (net_watches[0..net_count]) |x| x.sink.post(x.handle, .{ .network = decode(w) });
}

fn decode(w: u32) dev.Network {
    return .{
        .connected = w & 2 != 0,
        .kind = @fromBackingInt(@intCast((w >> 2) & 3)),
        .metered = w & (1 << 4) != 0,
        .constrained = w & (1 << 5) != 0,
    };
}

/// The network state now, or null when the system gives none in 200 ms.
pub fn read() ?dev.Network {
    if (!startMonitor()) return null;
    if (word.load(.acquire) == 0) {
        if (dispatch_semaphore_wait(first.?, dispatch_time(0, 200_000_000)) != 0) return null;
        // The semaphore wakes one waiter; give it back for the next one.
        _ = dispatch_semaphore_signal(first.?);
    }
    return decode(word.load(.acquire));
}

const NetOp = struct { watch: Watch, add: bool, ok: bool = false };

fn netOp(ctx: ?*anyopaque) callconv(.c) void {
    const op: *NetOp = @ptrCast(@alignCast(ctx.?));
    if (op.add) {
        if (net_count == max_watches) return;
        net_watches[net_count] = op.watch;
        net_count += 1;
        op.ok = true;
        const w = word.load(.acquire);
        if (w != 0) op.watch.sink.post(op.watch.handle, .{ .network = decode(w) });
        return;
    }
    op.ok = watches.remove(&net_watches, &net_count, op.watch.handle);
}

/// Sends each change of the network state to `sink` for `handle`, the
/// state now first when the monitor has one.
pub fn watch(sink: *dev.Sink, handle: u32) bool {
    if (!startMonitor()) return false;
    var op: NetOp = .{ .watch = .{ .sink = sink, .handle = handle }, .add = true };
    dispatch_sync_f(queue.?, &op, netOp);
    return op.ok;
}

/// Ends the watch `handle`. False when it is no network watch.
pub fn stop(handle: u32) bool {
    const q = queue orelse return false;
    var op: NetOp = .{ .watch = .{ .sink = undefined, .handle = handle }, .add = false };
    dispatch_sync_f(q, &op, netOp);
    return op.ok;
}

test "network: the word of the network state" {
    const w: u32 = valid | 2 | (@as(u32, @backingInt(dev.NetKind.cellular)) << 2) | (1 << 4);
    const n = decode(w);
    try std.testing.expect(n.connected and n.metered and !n.constrained);
    try std.testing.expectEqual(dev.NetKind.cellular, n.kind);
}
