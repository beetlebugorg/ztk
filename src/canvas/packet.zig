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

pub const Writer = struct {
    out: Buffer,
    scratch: Buffer,
    styles: Dictionary = .empty,
    paths: Dictionary = .empty,
    strings: Dictionary = .empty,
    budget: Budget = .{},

    pub fn init(a: Allocator, count: usize) Error!Writer {
        var w: Writer = .{ .out = .{ .a = a }, .scratch = .{ .a = a } };
        try w.budget.take(count, 512);
        try w.out.put(magic);
        try w.out.uint(count);
        return w;
    }

    fn string(w: *Writer, s: Bytes) !void {
        try w.budget.take(s.len, 1);
        const k = try index(w.out.a, &w.strings, s);
        try w.out.uint(k);
        if (k == 0) try w.out.string(s);
    }

    pub fn add(w: *Writer, item: Item) Error!void {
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
        if (item.kind == .path) {
            try w.budget.take(item.segments.len, @sizeOf(path.Seg));
            b.data.clearRetainingCapacity();
            try b.geometry(item.segments);
            const k = try index(w.out.a, &w.paths, b.data.items);
            try w.out.uint(k);
            if (k == 0) try w.out.put(b.data.items);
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

const Reader = struct {
    a: Allocator,
    data: Bytes,
    styles: std.ArrayListUnmanaged(Style) = .empty,
    strings: std.ArrayListUnmanaged(Bytes) = .empty,
    paths: std.ArrayListUnmanaged([]const path.Seg) = .empty,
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

    fn geometry(r: *Reader) ![]const path.Seg {
        const k = try r.uint();
        if (k > r.paths.items.len) return error.BadPacket;
        if (k > 0) {
            const segs = r.paths.items[k - 1];
            try r.budget.take(segs.len, @sizeOf(path.Seg));
            return segs;
        }
        const n = try r.uint();
        if (n == 0) return error.BadPacket;
        try r.budget.take(n, @sizeOf(path.Seg));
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
        try r.paths.append(r.a, segs);
        return segs;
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
            item.segments = try r.geometry();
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
    var r: Reader = .{ .a = a, .data = data };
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
