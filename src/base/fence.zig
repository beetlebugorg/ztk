//! An allocator that makes each use of freed memory a fault at once, for
//! a build with `-Dpoison`. Each allocation has pages of its own in one
//! reserved range. A free closes the pages, and the range gives no address
//! two times, so a read or a write through a stale pointer stops the
//! program at that instruction. A grow always moves, because a list that
//! grows in place hides a pointer that the next larger list breaks.
//!
//! The table of the range has one entry for each page: the length of the
//! allocation that starts there, its state, and the stack of the call that
//! ended it. The fault handler prints that stack, then the handler of std
//! prints the stack of the stale use.
//!
//! `move` gives a live allocation new pages and closes the old ones. The
//! caller sets the owner's pointer (`src/poison.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const posix = std.posix;
const Alignment = std.mem.Alignment;

/// The systems with `mprotect` and signals. Elsewhere `-Dpoison` is an error.
pub const supported = switch (builtin.os.tag) {
    .linux, .macos => true,
    else => false,
};

const State = enum(u8) { never, live, freed, moved };
const trace_len = 12;

const Entry = struct {
    len: usize,
    /// The number of the last walk of `src/poison.zig` that was here.
    mark: u32,
    state: std.atomic.Value(State),
    trace_n: u8,
    trace: [trace_len]usize,
};

/// The stacks of the last walks, by the number of the walk: the tables
/// that one walk moves have one stack, and a capture is slower than a move.
const Walk = struct { id: u32 = 0, n: u8 = 0, trace: [trace_len]usize = undefined };
var walks: [1024]Walk = @splat(.{});

/// Keeps the stack of the caller for the tables that the walk `id` moves.
pub fn beginWalk(id: u32) void {
    const w = &walks[id % walks.len];
    w.id = id;
    w.n = @intCast(std.debug.captureCurrentStackTrace(.{ .first_address = @returnAddress() }, &w.trace).return_addresses.len);
}

/// The fences that live, for the fault handler.
var fences: std.atomic.Value(?*Fence) = .init(null);
var lock: std.atomic.Value(bool) = .init(false);
var old_segv: posix.Sigaction = undefined;
var old_bus: posix.Sigaction = undefined;
var handler_on = false;

pub const Fence = struct {
    backing: std.mem.Allocator,
    base: usize,
    size: usize,
    page: usize,
    table: []align(std.heap.page_size_min) u8,
    next: std.atomic.Value(usize) = .init(0),
    link: ?*Fence = null,
    /// Allocations that the system gave no page of their own, and frees
    /// that left the pages open: the check is weaker for them.
    soft: std.atomic.Value(usize) = .init(0),

    /// Reserves `size` bytes of addresses. An allocation that has no room
    /// left, and one that a caller frees but that is not from here, goes
    /// to `backing`.
    pub fn create(backing: std.mem.Allocator, size: usize) !*Fence {
        const f = try backing.create(Fence);
        errdefer backing.destroy(f);
        const page = std.heap.pageSize();
        const range = try map(size, .{});
        errdefer posix.munmap(range);
        const table = try map(std.mem.alignForward(usize, size / page * @sizeOf(Entry), page), .{ .READ = true, .WRITE = true });
        f.* = .{ .backing = backing, .base = @intFromPtr(range.ptr), .size = size, .page = page, .table = table };
        while (lock.swap(true, .acquire)) std.atomic.spinLoopHint();
        f.link = fences.load(.acquire);
        fences.store(f, .release);
        if (!handler_on) {
            handler_on = true;
            const act: posix.Sigaction = .{ .handler = .{ .sigaction = onFault }, .mask = posix.sigemptyset(), .flags = posix.SA.SIGINFO };
            posix.sigaction(.SEGV, &act, &old_segv);
            posix.sigaction(.BUS, &act, &old_bus);
        }
        lock.store(false, .release);
        return f;
    }

    /// Gives the range back. Each allocation that is left goes with it.
    pub fn destroy(f: *Fence) void {
        while (lock.swap(true, .acquire)) std.atomic.spinLoopHint();
        var at = fences.load(.acquire);
        if (at == f) {
            fences.store(f.link, .release);
        } else while (at) |x| : (at = x.link) if (x.link == f) {
            x.link = f.link;
            break;
        };
        lock.store(false, .release);
        posix.munmap(@as([*]align(std.heap.page_size_min) u8, @ptrFromInt(f.base))[0..f.size]);
        posix.munmap(f.table);
        f.backing.destroy(f);
    }

    pub fn allocator(f: *Fence) std.mem.Allocator {
        return .{ .ptr = f, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    /// The fence of an allocator, or null for another allocator.
    pub fn of(gpa: std.mem.Allocator) ?*Fence {
        return if (gpa.vtable.alloc == &alloc) @ptrCast(@alignCast(gpa.ptr)) else null;
    }

    fn entry(f: *const Fence, addr: usize) *Entry {
        const list: [*]Entry = @ptrCast(@alignCast(f.table.ptr));
        return &list[(addr - f.base) / f.page];
    }

    /// The length of the live allocation that starts at `addr`, or null.
    pub fn lengthAt(f: *const Fence, addr: usize) ?usize {
        if (addr < f.base or addr >= f.base + f.size or addr % f.page != 0) return null;
        const e = f.entry(addr);
        return if (e.state.load(.acquire) == .live) e.len else null;
    }

    /// Marks the live allocation at `addr` for the walk `walk`. False when
    /// the walk was there.
    pub fn visit(f: *const Fence, addr: usize, walk: u32) bool {
        const e = f.entry(addr);
        if (e.mark == walk) return false;
        e.mark = walk;
        return true;
    }

    /// Copies the live allocation at `addr` to new pages and closes the old
    /// ones. The new address, or null when there is no room.
    pub fn move(f: *Fence, addr: usize) ?usize {
        const len = f.lengthAt(addr) orelse return null;
        const to = f.take(len) orelse return null;
        @memcpy(to[0..len], @as([*]const u8, @ptrFromInt(addr))[0..len]);
        f.entry(@intFromPtr(to)).mark = f.entry(addr).mark;
        f.close(addr, len, .moved, 0);
        return @intFromPtr(to);
    }

    fn take(f: *Fence, len: usize) ?[*]u8 {
        const bytes = std.mem.alignForward(usize, @max(len, 1), f.page);
        const at = f.next.fetchAdd(bytes, .monotonic);
        if (at + bytes > f.size) {
            _ = f.next.fetchSub(bytes, .monotonic);
            return null;
        }
        const p: [*]u8 = @ptrFromInt(f.base + at);
        if (!protect(p, bytes, .{ .READ = true, .WRITE = true })) return null;
        const e = f.entry(f.base + at);
        e.len = len;
        e.state.store(.live, .release);
        return p;
    }

    fn close(f: *Fence, addr: usize, len: usize, state: State, ret: usize) void {
        const e = f.entry(addr);
        e.trace_n = if (state == .moved) 0 else @intCast(std.debug.captureCurrentStackTrace(.{ .first_address = ret }, &e.trace).return_addresses.len);
        e.state.store(state, .release);
        const bytes = std.mem.alignForward(usize, @max(len, 1), f.page);
        const p: [*]u8 = @ptrFromInt(addr);
        // The content goes first: a fault handler can open the page.
        posix.madvise(@alignCast(p), bytes, posix.MADV.DONTNEED) catch {};
        if (!protect(p, bytes, .{})) {
            @memset(p[0..len], 0xaa);
            _ = f.soft.fetchAdd(1, .monotonic);
        }
    }

    fn alloc(ctx: *anyopaque, len: usize, alignment: Alignment, ret: usize) ?[*]u8 {
        const f: *Fence = @ptrCast(@alignCast(ctx));
        if (alignment.toByteUnits() <= f.page) if (f.take(len)) |p| return p;
        _ = f.soft.fetchAdd(1, .monotonic);
        return f.backing.rawAlloc(len, alignment, ret);
    }

    fn owns(f: *const Fence, memory: []u8) bool {
        const a = @intFromPtr(memory.ptr);
        return a >= f.base and a < f.base + f.size;
    }

    fn resize(ctx: *anyopaque, memory: []u8, alignment: Alignment, new_len: usize, ret: usize) bool {
        const f: *Fence = @ptrCast(@alignCast(ctx));
        return !f.owns(memory) and f.backing.rawResize(memory, alignment, new_len, ret);
    }

    fn remap(ctx: *anyopaque, memory: []u8, alignment: Alignment, new_len: usize, ret: usize) ?[*]u8 {
        const f: *Fence = @ptrCast(@alignCast(ctx));
        return if (f.owns(memory)) null else f.backing.rawRemap(memory, alignment, new_len, ret);
    }

    fn free(ctx: *anyopaque, memory: []u8, alignment: Alignment, ret: usize) void {
        const f: *Fence = @ptrCast(@alignCast(ctx));
        if (!f.owns(memory)) return f.backing.rawFree(memory, alignment, ret);
        const a = @intFromPtr(memory.ptr);
        const len = f.lengthAt(a) orelse {
            f.report(a);
            @panic("poison: a free of memory that is not live");
        };
        if (len != memory.len) std.debug.panic("poison: a free of {d} bytes of an allocation of {d}", .{ memory.len, len });
        f.close(a, len, .freed, ret);
    }

    /// Prints what ended the allocation at or below `addr`.
    fn report(f: *const Fence, addr: usize) void {
        var at = addr - (addr - f.base) % f.page;
        while (at > f.base and f.entry(at).state.load(.acquire) == .never) at -= f.page;
        const e = f.entry(at);
        const what = switch (e.state.load(.acquire)) {
            .never => "never in use",
            .live => "in use, and the access is past its end",
            .freed => "freed here",
            .moved => "moved after a script here: a script could have changed this table, and the code kept a pointer into it",
        };
        std.debug.print("poison: byte {d} of an allocation of {d} bytes, {s}\n", .{ addr - at, e.len, what });
        const w = &walks[e.mark % walks.len];
        if (e.state.load(.acquire) == .moved and w.id == e.mark)
            std.debug.dumpStackTrace(&.{ .return_addresses = w.trace[0..w.n], .skipped = .none });
        if (e.trace_n > 0) std.debug.dumpStackTrace(&.{ .return_addresses = e.trace[0..e.trace_n], .skipped = .none });
    }
};

fn map(len: usize, prot: posix.PROT) ![]align(std.heap.page_size_min) u8 {
    return posix.mmap(null, len, prot, .{ .TYPE = .PRIVATE, .ANONYMOUS = true, .NORESERVE = true }, -1, 0);
}

fn protect(p: [*]u8, len: usize, prot: posix.PROT) bool {
    return posix.errno(posix.system.mprotect(@ptrCast(@alignCast(p)), len, prot)) == .SUCCESS;
}

/// Prints the record of the memory of a fault, then gives the signal to
/// the handler that was there: the return runs the access again.
fn onFault(sig: posix.SIG, info: *const posix.siginfo_t, _: ?*anyopaque) callconv(.c) void {
    posix.sigaction(.SEGV, &old_segv, null);
    posix.sigaction(.BUS, &old_bus, null);
    _ = sig;
    const addr = switch (builtin.os.tag) {
        .linux => @intFromPtr(info.fields.sigfault.addr),
        else => @intFromPtr(info.addr),
    };
    var at = fences.load(.acquire);
    while (at) |f| : (at = f.link) if (addr >= f.base and addr < f.base + f.size) return f.report(addr);
}

test "a fence gives each allocation new pages, and moves a live one" {
    if (!supported) return error.SkipZigTest;
    const t = std.testing;
    const f = try Fence.create(t.allocator, 1 << 26);
    defer f.destroy();
    const a = f.allocator();
    try t.expectEqual(f, Fence.of(a).?);
    try t.expectEqual(null, Fence.of(t.allocator));
    var list: std.ArrayListUnmanaged(u32) = .empty;
    defer list.deinit(a);
    try list.append(a, 7);
    const first = @intFromPtr(list.items.ptr);
    try list.ensureTotalCapacityPrecise(a, list.capacity + 1);
    try t.expect(@intFromPtr(list.items.ptr) != first);
    try t.expectEqual(null, f.lengthAt(first));
    const second = @intFromPtr(list.items.ptr);
    list.items.ptr = @ptrFromInt(f.move(second).?);
    try t.expectEqual(null, f.lengthAt(second));
    try t.expectEqual(7, list.items[0]);
    // The memory of the backing allocator goes back to it.
    const other = try t.allocator.dupe(u8, "x");
    a.free(other);
}
