//! ZCV1, a stream of editable canvas items. A display list is data only.
//! The first use of a style or path defines it. Later items can refer back
//! to it. The geometry, tags and transform remain independent on import.
//! All temporary storage belongs to the caller's arena.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const path = @import("../draw/pathdata.zig");
const Allocator = std.mem.Allocator;
const Bytes = []const u8;
const magic = "ZCV1";

/// These numbers and the order of names are part of the file format.
pub const Kind = enum(u8) { path = 1, line, text, polygon, rectangle, oval };
pub const names = [_]Bytes{
    "-fill",          "-outline",     "-width",         "-font",         "-fillrule",        "-joinstyle",     "-capstyle",     "-miterlimit",
    "-opacity",       "-fillopacity", "-strokeopacity", "-strokescale",  "-dash",            "-dashoffset",    "-state",        "-anchor",
    "-angle",         "-justify",     "-smooth",        "-splinesteps",  "-underline",       "-arrow",         "-arrowshape",   "-activefill",
    "-activeoutline", "-activewidth", "-activedash",    "-disabledfill", "-disabledoutline", "-disabledwidth", "-disableddash",
};
pub const Option = struct { code: u8, value: Bytes };

pub const Item = struct {
    /// Slot of the decoded style, in order of first use.
    style_index: usize = 0,
    kind: Kind,
    options: []const Option = &.{},
    text: ?Bytes = null,
    tags: ?Bytes = null,
    transform: ?Bytes = null,
    coords: []const f64 = &.{},
    segments: []const path.Seg = &.{},
    /// Only on readForCanvas. Line paths borrow the points in coords.
    lines: []const path.LineEnd = &.{},
};

const Style = struct { kind: Kind, options: []const Option };
const Op = enum(u8) { move, line, close, quad, cubic, arc };
pub const Error = error{ OutOfMemory, BadPacket, TooLarge };

/// The limit applies to *expanded* data too. A short back reference can
/// otherwise request a copy of a long path (or a long tag list) per item.
const Budget = struct {
    left: usize = 128 * 1024 * 1024,

    fn take(b: *Budget, count: usize, size: usize) Error!void {
        if (count > b.left / size) return error.TooLarge;
        b.left -= count * size;
    }

    fn style(b: *Budget, opts: []const Option) Error!void {
        for (opts) |o| try b.take(o.value.len + 1, 1);
    }
};

const Buffer = struct {
    a: Allocator,
    data: std.ArrayListUnmanaged(u8) = .empty,

    fn byte(b: *Buffer, x: u8) !void {
        try b.data.append(b.a, x);
    }

    fn put(b: *Buffer, s: Bytes) !void {
        try b.data.appendSlice(b.a, s);
    }

    fn uint(b: *Buffer, value: usize) !void {
        var v = value;
        while (v >= 128) : (v >>= 7) try b.byte(@as(u8, @truncate(v)) | 128);
        try b.byte(@intCast(v));
    }

    fn gridRun(b: *Buffer, points: []const [2]i32, prev: *[2]i32) !void {
        var i: usize = 0;
        while (i < points.len) {
            const chunk = points[i..][0..@min(points.len - i, 64)];
            // Reserve for the worst case, but only for a short run.
            try b.data.ensureUnusedCapacity(b.a, 10 * chunk.len);
            const dst = b.data.unusedCapacitySlice();
            var n: usize = 0;
            for (chunk) |pt| {
                inline for (0..2) |axis| {
                    const here = pt[axis];
                    if (here < -500_000_000 or here > 500_000_000) return error.BadPacket;
                    const delta = here - prev[axis];
                    prev[axis] = here;
                    const code: u32 = @bitCast((delta << 1) ^ (delta >> 31));
                    var v = code + 2;
                    if (v < 16384) {
                        // A spare second byte is overwritten by the next
                        // value for a one-byte delta.
                        dst[n] = @as(u8, @truncate(v)) | (@as(u8, @intFromBool(v >= 128)) << 7);
                        dst[n + 1] = @intCast(v >> 7);
                        n += 1 + @as(usize, @intFromBool(v >= 128));
                    } else {
                        while (v >= 128) : (v >>= 7) {
                            dst[n] = @as(u8, @truncate(v)) | 128;
                            n += 1;
                        }
                        dst[n] = @intCast(v);
                        n += 1;
                    }
                }
            }
            b.data.items.len += n;
            i += chunk.len;
        }
    }

    fn string(b: *Buffer, s: Bytes) !void {
        try b.uint(s.len);
        try b.put(s);
    }

    // Use signed deltas in hundredths only when they reproduce the exact
    // input. Two reserved codes keep all other binary32 and binary64 values.
    fn number(b: *Buffer, x: f64, prev: *i32) !void {
        if (!std.math.isFinite(x) or @abs(x) > 1e9) return error.BadPacket;
        const n = @round(x * 100);
        if (@abs(n) <= 500_000_000 and @as(u64, @bitCast(n / 100)) == @as(u64, @bitCast(x)) and
            !(x == 0 and std.math.signbit(x)))
        {
            const here: i32 = @intFromFloat(n);
            const delta = here - prev.*;
            prev.* = here;
            const code: u32 = @bitCast((delta << 1) ^ (delta >> 31));
            return b.uint(code + 2);
        }
        const f: f32 = @floatCast(x);
        if (x == f) {
            try b.byte(0);
            try b.put(&std.mem.toBytes(std.mem.nativeToLittle(u32, @bitCast(f))));
        } else {
            try b.byte(1);
            try b.put(&std.mem.toBytes(std.mem.nativeToLittle(u64, @bitCast(x))));
        }
    }

    fn point(b: *Buffer, p: path.P, prev: *[2]i32) !void {
        try b.number(p[0], &prev[0]);
        try b.number(p[1], &prev[1]);
    }

    fn op(s: path.Seg) Op {
        return switch (s) {
            .move => .move,
            .line => .line,
            .close => .close,
            .quad => .quad,
            .cubic => .cubic,
            .arc => .arc,
        };
    }

    fn geometry(b: *Buffer, segs: []const path.Seg) !void {
        if (segs.len == 0 or segs[0] != .move) return error.BadPacket;
        try b.uint(segs.len);
        var prev = [2]i32{ 0, 0 };
        var i: usize = 0;
        while (i < segs.len) {
            const code = op(segs[i]);
            const first = i;
            while (i < segs.len and op(segs[i]) == code) i += 1;
            try b.uint(((i - first - 1) << 3) | @backingInt(code));
            for (segs[first..i]) |s| switch (s) {
                .move, .line => |p| try b.point(p, &prev),
                .quad => |ps| for (ps) |p| try b.point(p, &prev),
                .cubic => |ps| for (ps) |p| try b.point(p, &prev),
                .close => {},
                .arc => |arc| {
                    try b.byte(@as(u8, @intFromBool(arc.large)) | (@as(u8, @intFromBool(arc.sweep)) << 1));
                    var v: i32 = 0;
                    for ([_]f64{ arc.rx, arc.ry, arc.rot }) |x| try b.number(x, &v);
                    try b.point(arc.to, &prev);
                },
            };
        }
    }
};

const Dictionary = std.StringHashMapUnmanaged(u32);

/// Returns zero for a literal, a one-based index for a reference. Store the
/// bytes in the arena, since the scratch buffer is reused on the next item.
fn index(a: Allocator, table: *Dictionary, data: Bytes) !u32 {
    if (table.get(data)) |k| return k;
    try table.put(a, try a.dupe(u8, data), table.count() + 1);
    return 0;
}

// Paths can be much larger than their headers. The first copy already
// lives in the output, which may move as the packet grows. Retain offsets
// into it, and compare the bytes even when the hashes match.
const Span = struct { start: usize, len: usize, digest: u64 };
const PathContext = struct {
    bytes: Bytes,
    pub fn hash(_: PathContext, k: Span) u64 {
        return k.digest;
    }
    pub fn eql(ctx: PathContext, a: Span, b: Span) bool {
        return a.digest == b.digest and a.len == b.len and
            std.mem.eql(u8, ctx.bytes[a.start..][0..a.len], ctx.bytes[b.start..][0..b.len]);
    }
};
const Paths = std.HashMapUnmanaged(Span, u32, PathContext, std.hash_map.default_max_load_percentage);

pub const Writer = struct {
    out: Buffer,
    scratch: Buffer,
    styles: Dictionary = .empty,
    paths: Paths = .empty,
    strings: Dictionary = .empty,
    budget: Budget = .{},

    pub fn init(a: Allocator, count: usize) Error!Writer {
        var w: Writer = .{ .out = .{ .a = a }, .scratch = .{ .a = a } };
        try w.budget.take(count, 512);
        try w.out.put(magic);
        try w.out.uint(count);
        return w;
    }

    /// A hint only, for callers that know the size of a long layer.
    pub fn reserve(w: *Writer, bytes_hint: usize) Error!void {
        try w.out.data.ensureTotalCapacityPrecise(w.out.a, @min(bytes_hint, w.budget.left));
    }

    fn string(w: *Writer, s: Bytes) !void {
        try w.budget.take(s.len, 1);
        const k = try index(w.out.a, &w.strings, s);
        try w.out.uint(k);
        if (k == 0) try w.out.string(s);
    }

    fn header(w: *Writer, item: Item) Error!void {
        const b = &w.scratch;
        b.data.clearRetainingCapacity();
        try w.budget.style(item.options);
        try b.byte(@backingInt(item.kind));
        try b.byte(@intCast(item.options.len));
        for (item.options) |o| {
            try b.byte(o.code);
            try b.string(o.value);
        }
        const style = try index(w.out.a, &w.styles, b.data.items);
        const flags: usize = @as(usize, @intFromBool(item.tags != null)) |
            (@as(usize, @intFromBool(item.text != null)) << 1) | (@as(usize, @intFromBool(item.transform != null)) << 2);
        try w.out.uint((style << 3) | flags);
        if (style == 0) try w.out.put(b.data.items);
        if (item.tags) |s| try w.string(s);
        if (item.text) |s| try w.string(s);
        if (item.transform) |s| try w.string(s);
    }

    /// An item whose geometry is already a set of polylines on the
    /// hundredth-unit grid. End offsets are exclusive. This writes the
    /// same ZCV1 bytes as move, line and close segments without building
    /// a curve-sized segment or re-rounding a float for each vertex.
    pub fn addGridPath(w: *Writer, item: Item, points: []const [2]i32, ends: []const usize, closed: bool) Error!void {
        if (item.kind != .path or item.coords.len != 0 or item.segments.len != 0 or item.text != null or
            ends.len == 0 or ends[ends.len - 1] != points.len) return error.BadPacket;
        const count = std.math.add(usize, points.len, if (closed) ends.len else 0) catch return error.TooLarge;
        try w.budget.take(count, @sizeOf(path.Seg));
        try w.header(item);
        const b = &w.out;
        const offset = b.data.items.len;
        try b.byte(0);
        try b.uint(count);
        var prev = [2]i32{ 0, 0 };
        var start: usize = 0;
        for (ends) |end| {
            if (end <= start or end > points.len or end - start < 2) return error.BadPacket;
            try b.uint(@backingInt(Op.move));
            try b.gridRun(points[start..][0..1], &prev);
            try b.uint(((end - start - 2) << 3) | @backingInt(Op.line));
            try b.gridRun(points[start + 1 .. end], &prev);
            if (closed) try b.uint(@backingInt(Op.close));
            start = end;
        }
        try w.finishPath(offset);
    }

    // A zero introduces literal bytes. A duplicate replaces the
    // whole literal (including the zero) with the earlier path's ID.
    fn finishPath(w: *Writer, offset: usize) Error!void {
        const data = w.out.data.items;
        const literal = data[offset + 1 ..];
        const key: Span = .{ .start = offset + 1, .len = literal.len, .digest = std.hash.Wyhash.hash(0, literal) };
        const gop = try w.paths.getOrPutContext(w.out.a, key, .{ .bytes = data });
        if (!gop.found_existing) {
            gop.value_ptr.* = w.paths.count();
            return;
        }
        w.out.data.shrinkRetainingCapacity(offset);
        try w.out.uint(gop.value_ptr.*);
    }

    pub fn add(w: *Writer, item: Item) Error!void {
        try w.header(item);
        if (item.kind == .path) {
            try w.budget.take(item.segments.len, @sizeOf(path.Seg));
            const offset = w.out.data.items.len;
            try w.out.byte(0);
            try w.out.geometry(item.segments);
            try w.finishPath(offset);
        } else {
            try w.budget.take(item.coords.len, @sizeOf(f64));
            try w.out.uint(item.coords.len / 2);
            var prev = [2]i32{ 0, 0 };
            for (item.coords, 0..) |x, j| try w.out.number(x, &prev[j & 1]);
        }
    }

    pub fn bytes(w: *const Writer) Bytes {
        return w.out.data.items;
    }
};

const Geometry = struct {
    segments: []const path.Seg = &.{},
    lines: []const path.LineEnd = &.{},
    coords: []const f64 = &.{},
    commands: usize,
};

const Reader = struct {
    a: Allocator,
    data: Bytes,
    styles: std.ArrayListUnmanaged(Style) = .empty,
    strings: std.ArrayListUnmanaged(Bytes) = .empty,
    paths: std.ArrayListUnmanaged(Geometry) = .empty,
    compact: bool,
    budget: Budget = .{},

    fn take(r: *Reader, n: usize) !Bytes {
        if (n > r.data.len) return error.BadPacket;
        const part = r.data[0..n];
        r.data = r.data[n..];
        return part;
    }

    fn byte(r: *Reader) !u8 {
        return (try r.take(1))[0];
    }

    fn uint(r: *Reader) !usize {
        var v: u32 = 0;
        inline for (0..5) |i| {
            const b = try r.byte();
            if ((i == 4 and b > 15) or (i != 0 and b == 0)) return error.BadPacket;
            v |= @as(u32, b & 127) << (i * 7);
            if (b < 128) return v;
        }
        return error.BadPacket;
    }

    fn literal(r: *Reader) !Bytes {
        const s = try r.take(try r.uint());
        if (!std.unicode.utf8ValidateSlice(s)) return error.BadPacket;
        return s;
    }

    fn string(r: *Reader) !Bytes {
        const k = try r.uint();
        if (k > r.strings.items.len) return error.BadPacket;
        const s = if (k == 0) try r.literal() else r.strings.items[k - 1];
        try r.budget.take(s.len, 1);
        if (k == 0) try r.strings.append(r.a, s);
        return s;
    }

    fn style(r: *Reader, k: usize) !Style {
        if (k > r.styles.items.len) return error.BadPacket;
        if (k > 0) {
            const s = r.styles.items[k - 1];
            try r.budget.style(s.options);
            return s;
        }
        const kind = std.enums.fromInt(Kind, try r.byte()) orelse return error.BadPacket;
        const count = try r.byte();
        if (count > names.len) return error.BadPacket;
        const opts = try r.a.alloc(Option, count);
        var seen: [names.len]bool = @splat(false);
        for (opts) |*o| {
            const code = try r.byte();
            if (code >= names.len or seen[code]) return error.BadPacket;
            seen[code] = true;
            o.* = .{ .code = code, .value = try r.literal() };
        }
        try r.budget.style(opts);
        const s: Style = .{ .kind = kind, .options = opts };
        try r.styles.append(r.a, s);
        return s;
    }

    fn number(r: *Reader, prev: *i32) !f64 {
        const code = try r.uint();
        if (code <= 1) {
            const x: f64 = if (code == 0)
                @as(f32, @bitCast(std.mem.readInt(u32, (try r.take(4))[0..4], .little)))
            else
                @bitCast(std.mem.readInt(u64, (try r.take(8))[0..8], .little));
            if (!std.math.isFinite(x) or @abs(x) > 1e9) return error.BadPacket;
            return x;
        }
        const v: i64 = @intCast(code - 2);
        const n = prev.* + ((v >> 1) ^ -(v & 1));
        if (@abs(n) > 500_000_000) return error.BadPacket;
        prev.* = @intCast(n);
        return @as(f64, @floatFromInt(n)) / 100;
    }

    fn point(r: *Reader, prev: *[2]i32) !path.P {
        return .{ try r.number(&prev[0]), try r.number(&prev[1]) };
    }

    fn arc(r: *Reader, prev: *[2]i32) !path.Arc {
        const flags = try r.byte();
        if (flags > 3) return error.BadPacket;
        var v: i32 = 0;
        return .{
            .rx = try r.number(&v),
            .ry = try r.number(&v),
            .rot = try r.number(&v),
            .large = flags & 1 != 0,
            .sweep = flags & 2 != 0,
            .to = try r.point(prev),
        };
    }

    // Read long runs of lines straight into the coordinate array. A
    // curve or a line after a close uses the general segment decoder.
    // Both decoders charge the full expanded size for every reference.
    // Hoist the size check out of runs of ordinary grid deltas.
    // A long number, a literal or the tail uses the full reader.
    inline fn lineNumber(data: *[]const u8) ?i32 {
        const s = data.*;
        const n: i32 = if (s[0] < 128) s[0] else blk: {
            if (s[1] == 0 or s[1] >= 128) return null;
            break :blk (@as(i32, s[1]) << 7) | (s[0] & 127);
        };
        if (n < 2) return null;
        data.* = s[1 + (s[0] >> 7) ..];
        return ((n - 2) >> 1) ^ -(n & 1);
    }

    fn linePoints(r: *Reader, out: []path.P, prev: *[2]i32) !void {
        var data = r.data;
        var x = prev[0];
        var y = prev[1];
        for (out) |*p| {
            if (data.len >= 4) quick: {
                var rest = data;
                const dx = lineNumber(&rest) orelse break :quick;
                const dy = lineNumber(&rest) orelse break :quick;
                x += dx;
                y += dy;
                if (@abs(x) > 500_000_000 or @abs(y) > 500_000_000) return error.BadPacket;
                const F = @Vector(2, f64);
                p.* = @as(F, @floatFromInt(@Vector(2, i32){ x, y })) / @as(F, @splat(100));
                data = rest;
                continue;
            }
            prev.* = .{ x, y };
            r.data = data;
            p.* = try r.point(prev);
            x = prev[0];
            y = prev[1];
            data = r.data;
        }
        prev.* = .{ x, y };
        r.data = data;
    }

    fn lines(r: *Reader, n: usize) !?Geometry {
        var prev = [2]i32{ 0, 0 };
        const xy = try r.a.alloc(f64, 2 * n);
        var ends: std.ArrayList(path.LineEnd) = .empty;
        var count: usize = 0;
        var i: usize = 0;
        while (i < n) {
            const code = try r.uint();
            const op = std.enums.fromInt(Op, code & 7) orelse return error.BadPacket;
            const run = (code >> 3) + 1;
            if (run > n - i or (i == 0 and op != .move)) return error.BadPacket;
            switch (op) {
                .move => for (0..run) |_| {
                    xy[count * 2 ..][0..2].* = try r.point(&prev);
                    count += 1;
                    try ends.append(r.a, .{ .end = @intCast(count), .closed = false });
                },
                .line => {
                    const last = &ends.items[ends.items.len - 1];
                    if (last.closed) return null;
                    const out: []path.P = @ptrCast(xy[count * 2 ..][0 .. run * 2]);
                    try r.linePoints(out, &prev);
                    count += run;
                    last.end = @intCast(count);
                },
                .close => {
                    const last = &ends.items[ends.items.len - 1];
                    if (last.closed or run != 1) return null;
                    last.closed = true;
                },
                else => return null,
            }
            i += run;
        }
        return .{ .coords = xy[0 .. count * 2], .lines = ends.items, .commands = n };
    }

    fn geometry(r: *Reader) !Geometry {
        const k = try r.uint();
        if (k > r.paths.items.len) return error.BadPacket;
        if (k > 0) {
            const g = r.paths.items[k - 1];
            try r.budget.take(g.commands, @sizeOf(path.Seg));
            return g;
        }
        const n = try r.uint();
        if (n == 0) return error.BadPacket;
        try r.budget.take(n, @sizeOf(path.Seg));
        if (r.compact and n >= 12) {
            const start = r.data;
            if (try r.lines(n)) |g| {
                try r.paths.append(r.a, g);
                return g;
            }
            r.data = start;
        }
        const segs = try r.a.alloc(path.Seg, n);
        var prev = [2]i32{ 0, 0 };
        var i: usize = 0;
        while (i < n) {
            const code = try r.uint();
            const op = std.enums.fromInt(Op, code & 7) orelse return error.BadPacket;
            const run = (code >> 3) + 1;
            if (run > n - i or (i == 0 and op != .move)) return error.BadPacket;
            for (segs[i..][0..run]) |*s| s.* = switch (op) {
                .move => .{ .move = try r.point(&prev) },
                .line => .{ .line = try r.point(&prev) },
                .quad => .{ .quad = .{ try r.point(&prev), try r.point(&prev) } },
                .cubic => .{ .cubic = .{ try r.point(&prev), try r.point(&prev), try r.point(&prev) } },
                .close => .close,
                .arc => .{ .arc = try r.arc(&prev) },
            };
            i += run;
        }
        const g: Geometry = .{ .segments = segs, .commands = n };
        try r.paths.append(r.a, g);
        return g;
    }

    fn next(r: *Reader) !Item {
        const header = try r.uint();
        const s = try r.style(header >> 3);
        const k = header >> 3;
        var item: Item = .{ .kind = s.kind, .options = s.options, .style_index = if (k == 0) r.styles.items.len - 1 else k - 1 };
        if (header & 1 != 0) item.tags = try r.string();
        if (header & 2 != 0) {
            if (s.kind != .text) return error.BadPacket;
            item.text = try r.string();
        }
        if (header & 4 != 0) item.transform = try r.string();
        if (s.kind == .path) {
            const g = try r.geometry();
            item.segments = g.segments;
            item.lines = g.lines;
            item.coords = g.coords;
        } else {
            const count = try r.uint();
            if (count > r.data.len / 2) return error.BadPacket;
            try r.budget.take(count, 2 * @sizeOf(f64));
            const coords = try r.a.alloc(f64, count * 2);
            var prev = [2]i32{ 0, 0 };
            for (coords, 0..) |*v, j| v.* = try r.number(&prev[j & 1]);
            item.coords = coords;
        }
        return item;
    }
};

/// Decode the whole stream before making the first item. Options, tags and
/// text borrow their bytes from the input for the duration of the import.
pub fn read(a: Allocator, data: Bytes) Error![]const Item {
    return decode(a, data, false);
}

/// The same stream for editable canvas items. Preserve the command
/// boundaries while avoiding a curve-sized record per straight line.
pub fn readForCanvas(a: Allocator, data: Bytes) Error![]const Item {
    return decode(a, data, true);
}

fn decode(a: Allocator, data: Bytes, compact: bool) Error![]const Item {
    var r: Reader = .{ .a = a, .data = data, .compact = compact };
    if (!std.mem.eql(u8, try r.take(magic.len), magic)) return error.BadPacket;
    const count = try r.uint();
    if (count > r.data.len / 2) return error.BadPacket;
    try r.budget.take(count, 512);
    const out = try a.alloc(Item, count);
    for (out) |*item| item.* = try r.next();
    if (r.data.len != 0) return error.BadPacket;
    return out;
}

test "canvas: ZCV1 shares geometry and keeps every point and command" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const segs = try path.parse(a, "M1.25 3 L-6 0 8 9 4 -5 Q.01 3.5 4 6 C 1 2 3 4 5 6 A 3 4.4 26 1 0 7.5000005 10 Z");
    const record: Item = .{ .kind = .path, .segments = segs, .tags = "marker blue", .options = &.{.{ .code = 0, .value = "#0095bb" }} };
    var w = try Writer.init(a, 3);
    try w.add(record);
    const n = w.bytes().len;
    try w.add(record);
    try t.expectEqual(n + 3, w.bytes().len);
    const c = [_]f64{ -0.0, 1e-9, 5_000_000, -5_000_000, @as(f32, 0.3), -123.45, 0, 1_000_000_000 };
    try w.add(.{ .kind = .line, .coords = &c });
    const list = try read(a, w.bytes());
    try t.expectEqual(3, list.len);
    try t.expectEqualDeep(segs, list[0].segments);
    try t.expectEqualDeep(record, list[1]);
    try t.expect(list[0].segments.ptr == list[1].segments.ptr);
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(&c), std.mem.sliceAsBytes(list[2].coords));
    for (0..w.bytes().len) |end| try t.expectError(error.BadPacket, read(a, w.bytes()[0..end]));
    try w.out.byte(0);
    try t.expectError(error.BadPacket, read(a, w.bytes()));
}

test "canvas: ZCV1 rejects invalid declarations and numbers" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Bytes{
        "ZCV2\x00",                                 "ZCV1\x80\x00",                                 "ZCV1\xff\xff\xff\xff\xff",
        "ZCV1\x01\x08\x00",                         "ZCV1\x01\x00\x01\x00\x01",                     "ZCV1\x01\x00\x01\x00\x00\x01\x01\x02\x02",
        "ZCV1\x01\x00\x01\x00\x00\x01\x08\x02\x02", "ZCV1\x01\x00\x01\x00\x00\x01\x07\x02\x02",     "ZCV1\x01\x00\x01\x00\x00\x01\x00\x00\x00\x00\x80\x7f\x02",
        "ZCV1\x01\x00\x02\x01\xff\x00",             "ZCV1\x01\x02\x03\x00\x00\x01\xff\x01\x02\x02", "ZCV1\x01\x00\x02\x02\x00\x00\x00\x00\x00",
    }) |p| try t.expectError(error.BadPacket, read(a, p));
    try t.expectError(error.TooLarge, read(a, "ZCV1\x01\x00\x01\x00\x00\xff\xff\xff\xff\x0f"));
    var w = try Writer.init(a, 1);
    try t.expectError(error.BadPacket, w.add(.{ .kind = .text, .coords = &.{ 0, std.math.nan(f64) } }));
}

test "canvas: grid polylines produce the identical ZCV1 packet and shared path" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const style = Item{ .kind = .path, .tags = "region", .options = &.{.{ .code = 0, .value = "#3b7f92" }} };
    const pts = [_][2]i32{ .{ -500000000, 40 }, .{ 500000000, 60 }, .{ -3, 32769 }, .{ 12, -345 }, .{ 12, 41 }, .{ -2000, 51 }, .{ 9495, 0 } };
    for ([_]bool{ true, false }) |closed| {
        var w = try Writer.init(a, 2);
        var ref = try Writer.init(a, 2);
        var segs: std.ArrayList(path.Seg) = .empty;
        for (pts, 0..) |p, i| {
            const pos = path.P{ @as(f64, @floatFromInt(p[0])) / 100, @as(f64, @floatFromInt(p[1])) / 100 };
            try segs.append(a, if (i == 0 or i == 3) .{ .move = pos } else .{ .line = pos });
            if (closed and (i == 2 or i == 6)) try segs.append(a, .close);
        }
        var complete = style;
        complete.segments = segs.items;
        for (0..2) |_| {
            try w.addGridPath(style, &pts, &.{ 3, 7 }, closed);
            try ref.add(complete);
        }
        try t.expectEqualSlices(u8, ref.bytes(), w.bytes());
        const restored = try read(a, w.bytes());
        try t.expectEqualSlices(path.Seg, segs.items, restored[0].segments);
        try t.expectEqual(restored[0].segments.ptr, restored[1].segments.ptr);
    }
    for ([_][]const usize{ &.{}, &.{ 8, 7 }, &.{ 1, 7 }, &.{ 4, 4, 7 }, &.{6} }) |bad| {
        var w = try Writer.init(a, 1);
        try t.expectError(error.BadPacket, w.addGridPath(style, &pts, bad, true));
    }
    var w = try Writer.init(a, 1);
    try t.expectError(error.BadPacket, w.addGridPath(style, &.{ .{ 0, 0 }, .{ 500000001, 0 } }, &.{2}, false));
}

test "canvas: compact paths keep the points and subpaths through close and edit" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Bytes{
        "M1 2 L3 4 5 6 7 8 0 0 Z M-1 -2 L3 -4 7 8 9 0 0 0 Z",
        "M0 0 M-1 -1 M2 3 Z M4 5 L1 2 3 4 5 6 7 8 9 10 11 12 13 14",
        "M1 2 L3 4 5 6 7 8 0 0 Z L-1 -2 3 -4 7 8 9 0 0 0 Z",
        "M1 2 L3 4 5 6 7 8 0 0 Z M-1 -2 L3 -4 7 8 9 0 0 0 Q1 2 3 4 Z",
        "M1 2 L3 4 5 6 7 8 0 0 Z Z M-1 -2 L3 -4 7 8 9 0 0 0 Z",
    }, 0..) |d, i| {
        const segs = try path.parse(a, d);
        var w = try Writer.init(a, 2);
        for (0..2) |_| try w.add(.{ .kind = .path, .segments = segs });
        const items = try readForCanvas(a, w.bytes());
        try t.expectEqual(@as(usize, 2), items.len);
        for (items) |rec| {
            try t.expectEqual(i < 2, rec.lines.len > 0);
            if (rec.lines.len == 0) {
                try t.expectEqualDeep(segs, @constCast(rec.segments));
                continue;
            }
            const xy = try a.dupe(f64, rec.coords);
            var view = try path.LineEnd.view(t.allocator, rec.lines, xy);
            defer view.deinit(t.allocator);
            var flat = try path.flatten(t.allocator, segs, 0.25);
            defer flat.deinit(t.allocator);
            try t.expectEqualDeep(flat.subs, view.subs);
            try t.expectEqualDeep(segs, try path.LineEnd.expand(a, rec.lines, xy));
            xy[0] += 10;
            const changed = try path.LineEnd.expand(a, rec.lines, xy);
            try t.expectEqual(xy[0], changed[0].move[0]);
        }
        for (0..w.bytes().len) |k| try t.expectError(error.BadPacket, readForCanvas(a, w.bytes()[0..k]));
    }
}

test "canvas: ZCV1 paths survive output moves and two-byte references" {
    const t = std.testing;
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var w = try Writer.init(a, 600);
    try w.reserve(32);
    for (0..2) |pass| {
        for (0..300) |i| {
            const x: i32 = @intCast(if (pass == 0) i else 299 - i);
            const pts = [_][2]i32{ .{ x, 0 }, .{ x, 1 }, .{ x + 1, 1 } };
            try w.addGridPath(.{ .kind = .path }, &pts, &.{3}, true);
        }
    }
    const got = try read(a, w.bytes());
    for (0..300) |i| {
        try t.expectEqual(got[i].segments.ptr, got[599 - i].segments.ptr);
        try t.expectEqual(@as(f64, @floatFromInt(i)) / 100, got[i].segments[0].move[0]);
    }
}

test "canvas: short line deltas preserve escapes and reject noncanonical runs" {
    const t = std.testing;
    // Shortest/longest one and two byte deltas, then a three byte
    // delta, negative zero, an f64 literal, and an odd-length tail.
    const data = [_]u8{
        2,   127, 128, 1,    255, 127,
        128, 128, 1,   0,    0,   0,
        0,   128, 1,   0,    0,   0,
        0,   0,   0,   0xf0, 63,  4,
        2,   2,   3,   5,
    };
    var ref: Reader = .{ .a = t.allocator, .data = &data, .compact = false };
    var r = ref;
    var a = [2]i32{ 9, 8 };
    var b = a;
    var pts: [6]path.P = undefined;
    try r.linePoints(&pts, &b);
    for (pts) |p| {
        const expected = try ref.point(&a);
        try t.expectEqualSlices(u8, std.mem.asBytes(&expected), std.mem.asBytes(&p));
    }
    try t.expectEqual(a, b);
    try t.expectEqual(0, r.data.len);
    var bad: [4]u8 = .{ 2, 129, 0, 4 };
    r.data = &bad;
    try t.expectError(error.BadPacket, r.linePoints(pts[0..1], &b));
    bad = .{ 4, 2, 2, 2 };
    r.data = &bad;
    b = .{ 500_000_000, 0 };
    try t.expectError(error.BadPacket, r.linePoints(pts[0..1], &b));
    bad = .{ 3, 128, 1, 2 };
    r.data = &bad;
    b = .{ -500_000_000, 0 };
    try t.expectError(error.BadPacket, r.linePoints(pts[0..1], &b));
}

test "canvas: short ZCV1 deltas match literal coordinates across chunk boundaries" {
    const t = std.testing;
    var encoded: Buffer = .{ .a = t.allocator };
    defer encoded.data.deinit(t.allocator);
    var ref: Buffer = .{ .a = t.allocator };
    defer ref.data.deinit(t.allocator);
    var pts: [1025][2]i32 = undefined;
    var previous = [2]i32{ 0, 0 };
    const values = [_]i32{ 0, 0, 1, -1, 62, -63, 63, -64, 8190, -8191, 8191, -8192, 500_000_000, -500_000_000 };
    for (&pts, 0..) |*p, i| {
        p.* = .{ values[i % values.len], values[(i / 3) % values.len] };
        inline for (0..2) |k| try ref.number(@as(f64, @floatFromInt(p[k])) / 100, &previous[k]);
    }
    var origin = [2]i32{ 0, 0 };
    try encoded.gridRun(&pts, &origin);
    try t.expectEqualSlices(u8, ref.data.items, encoded.data.items);
    try t.expectEqual(previous, origin);
    try t.expectError(error.BadPacket, encoded.gridRun(&.{.{ 0, 500_000_001 }}, &origin));
}
