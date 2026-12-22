const std = @import("std");
const pd = @import("pathdata.zig");
const bo = @import("boolean.zig");
const P = pd.P;
const A = std.mem.Allocator;

fn flatArea(a: A, segs: []const pd.Seg, tol: f64) !f64 {
    if (segs.len == 0) return 0;
    const f = try pd.flatten(a, segs, tol);
    var s: f64 = 0;
    for (f.subs) |sub| for (sub.pts, 0..) |p, i| {
        const q = sub.pts[(i + 1) % sub.pts.len];
        const o = sub.pts[0];
        s += (p[0] - o[0]) * (q[1] - o[1]) - (q[0] - o[0]) * (p[1] - o[1]);
    };
    return s / 2;
}
const X = struct { x: f64, k: usize, d: i32 };
/// The 1D measure on the line y of op(operands), by flattened operands.
fn measure(a: A, fs: []const pd.Flat, rules: []const bo.Rule, op: bo.Op, y: f64) !f64 {
    var xs: std.ArrayList(X) = .empty;
    for (fs, 0..) |f, k| for (f.subs) |s| for (s.pts, 0..) |p, i| {
        const q = s.pts[(i + 1) % s.pts.len];
        if ((p[1] <= y) == (q[1] <= y)) continue;
        try xs.append(a, .{ .x = p[0] + (y - p[1]) / (q[1] - p[1]) * (q[0] - p[0]), .k = k, .d = if (q[1] > p[1]) 1 else -1 });
    };
    std.mem.sort(X, xs.items, {}, struct {
        fn l(_: void, b: X, c: X) bool { return b.x < c.x; }
    }.l);
    var wn: [4]i32 = @splat(0);
    var sum: f64 = 0;
    for (xs.items, 0..) |x, i| {
        wn[x.k] += x.d;
        if (i + 1 == xs.items.len) break;
        var c: usize = 0;
        var in0 = false;
        for (0..fs.len) |k| {
            const in = if (rules[k] == .evenodd) @mod(wn[k], 2) != 0 else wn[k] != 0;
            if (k == 0) in0 = in;
            c += @intFromBool(in);
        }
        const in = switch (op) {
            .unite => c > 0,
            .intersect => c == fs.len,
            .subtract => in0 and c == 1,
            .exclude => c % 2 == 1,
        };
        if (in) sum += xs.items[i + 1].x - x.x;
    }
    return sum;
}

fn pick(r: std.Random, k: usize, s: f64) P {
    var p: P = .{ r.float(f64) * s, r.float(f64) * s };
    if (k != 0) for (&p) |*x| { x.* = @round(x.* * (if (k == 2) @as(f64, 10) else 1)) / (if (k == 2) @as(f64, 10) else 1); };
    return p;
}
fn poly(a: A, r: std.Random, k: usize, s: f64, curves: bool) ![]pd.Seg {
    var out: std.ArrayList(pd.Seg) = .empty;
    for (0..r.intRangeAtMost(usize, 1, 2)) |_| {
        const st = pick(r, k, s);
        try out.append(a, .{ .move = st });
        var last = st;
        for (0..r.intRangeAtMost(usize, 1, 7)) |_| {
            var to = pick(r, k, s);
            const w = r.uintLessThan(u8, 12);
            if (w == 0) to = last; // zero length
            if (w == 1) to = st;
            const c = if (curves) r.uintLessThan(u8, 6) else 0;
            try out.append(a, switch (c) {
                1 => .{ .quad = .{ pick(r, k, s), to } },
                2 => .{ .cubic = .{ pick(r, k, s), pick(r, k, s), to } },
                3 => .{ .arc = .{ .rx = @round(r.float(f64) * s / 2), .ry = @round(r.float(f64) * s / 2) + 1, .rot = @floatFromInt(r.uintLessThan(u32, 24) * 15), .large = r.boolean(), .sweep = r.boolean(), .to = to } },
                else => .{ .line = to },
            });
            last = to;
        }
        if (r.boolean()) try out.append(a, .close);
    }
    return out.items;
}
fn circle(a: A, c: P, rad: f64, cw: bool) ![]pd.Seg {
    const o = try a.alloc(pd.Seg, 4);
    o[0] = .{ .move = .{ c[0] + rad, c[1] } };
    o[1] = .{ .arc = .{ .rx = rad, .ry = rad, .rot = 0, .large = false, .sweep = cw, .to = .{ c[0] - rad, c[1] } } };
    o[2] = .{ .arc = .{ .rx = rad, .ry = rad, .rot = 0, .large = false, .sweep = cw, .to = .{ c[0] + rad, c[1] } } };
    o[3] = .close;
    return o;
}

test "area identity" {
    var prng = std.Random.DefaultPrng.init(20261222);
    const r = prng.random();
    var bad: usize = 0;
    var unstable: usize = 0;
    var worst: f64 = 0;
    var worst_scan: f64 = 0;
    const N = 30000;
    for (0..N) |n| {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const kind = n % 10;
        const s: f64 = switch (kind) { 1, 4 => 6, 9 => 3, else => 100 };
        var x = try poly(a, r, kind % 3, s, kind >= 3);
        var y = try poly(a, r, kind % 3, s, kind >= 3);
        switch (kind) {
            5 => y = x,
            6 => y = try pd.reverse(a, x),
            7 => { // tangent and equal circles
                const ra = @round(r.float(f64) * 20) + 1;
                const rb = @round(r.float(f64) * 20) + 1;
                x = try circle(a, .{ 50, 50 }, ra, true);
                const d = switch (r.uintLessThan(u8, 4)) { 0 => ra + rb, 1 => @abs(ra - rb), 2 => ra, else => 0 };
                const th = @as(f64, @floatFromInt(r.uintLessThan(u32, 8))) * std.math.pi / 4.0;
                y = try circle(a, .{ 50 + d * @cos(th), 50 + d * @sin(th) }, rb, r.boolean());
            },
            8 => { // nearly the same shape
                const z = try a.dupe(pd.Seg, x);
                for (z) |*q| if (q.* == .line) { q.line[0] += r.float(f64) * 1e-6; };
                y = z;
            },
            else => {},
        }
        const rules = [2]bo.Rule{ if (r.boolean()) .evenodd else .nonzero, if (r.boolean()) .evenodd else .nonzero };
        const ops = [2]bo.Operand{ .{ .segs = x, .rule = rules[0] }, .{ .segs = y, .rule = rules[1] } };
        const go = struct {
            fn f(aa: A, op: bo.Op, os: []const bo.Operand) !f64 {
                return flatArea(aa, try bo.combine(aa, op, os), 1e-5);
            }
        }.f;
        const res = blk: {
            const aa = go(a, .unite, ops[0..1]) catch |e| break :blk e;
            const ab = go(a, .unite, ops[1..2]) catch |e| break :blk e;
            const u = go(a, .unite, &ops) catch |e| break :blk e;
            const i = go(a, .intersect, &ops) catch |e| break :blk e;
            const m = go(a, .subtract, &ops) catch |e| break :blk e;
            const e = go(a, .exclude, &ops) catch |er| break :blk er;
            break :blk [6]f64{ aa, ab, u, i, m, e };
        } catch |e| {
            unstable += 1;
            std.debug.print("ERR {t} kind {d} n {d}\n  {s}\n  {s}\n", .{ e, kind, n, try pd.format(a, x), try pd.format(a, y) });
            continue;
        };
        const e1 = @abs(res[2] + res[3] - res[0] - res[1]);
        const e2 = @abs(res[4] + res[3] - res[0]);
        const e3 = @abs(res[5] + res[3] - res[2]);
        const er = @max(e1, @max(e2, e3)) / (s * s);
        // Scan lines, from the operands alone.
        const fs = [2]pd.Flat{ try pd.flatten(a, x, 1e-4), try pd.flatten(a, y, 1e-4) };
        var scan: f64 = 0;
        for (std.enums.values(bo.Op)) |op| {
            const out = try bo.combine(a, op, &ops);
            var t: f64 = 0;
            const of = [1]pd.Flat{try pd.flatten(a, if (out.len == 0) &.{.{ .move = .{ 0, 0 } }} else out, 1e-4)};
            for (0..60) |l| {
                const yy = (@as(f64, @floatFromInt(l)) + 0.4713) / 60 * s * 1.4 - 0.2 * s;
                t += @abs(try measure(a, &fs, &rules, op, yy) - try measure(a, &of, &.{.nonzero}, .unite, yy));
            }
            scan = @max(scan, t / 60 / s);
        }
        if (kind != 9) worst = @max(worst, er);
        worst_scan = @max(worst_scan, scan);
        if (er > 1e-4 or scan > 3e-4) {
            bad += 1;
            if (bad < 12) std.debug.print("BAD kind {d} n {d} area {d} scan {d} {any} rules {t} {t}\n  {s}\n  {s}\n", .{ kind, n, er, scan, res, rules[0], rules[1], try pd.format(a, x), try pd.format(a, y) });
        }
    }
    std.debug.print("pairs {d} bad {d} errors {d} worst area {d} worst scan {d}\n", .{ N, bad, unstable, worst, worst_scan });
}

fn one(name: []const u8, op: bo.Op, ts: []const []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const os = try a.alloc(bo.Operand, ts.len);
    for (os, ts) |*o, t| o.* = .{ .segs = pd.parse(a, t) catch |e| return std.debug.print("{s}: parse {t}\n", .{ name, e }) };
    const r = bo.combine(a, op, os) catch |e| return std.debug.print("{s}: {t}\n", .{ name, e });
    const f = try pd.format(a, r);
    std.debug.print("{s}: {s}\n", .{ name, f[0..@min(f.len, 400)] });
}
test "odd" {
    const small = "M 11 10 A 1 1 0 0 1 9 10 A 1 1 0 0 1 11 10 Z";
    try one("empty", .unite, &.{ "M 0 0", "M 5 5" });
    try one("zero line", .unite, &.{ "M 0 0 L 0 0 Z", "M 5 5 L 9 9 Z" });
    try one("huge 1e99", .unite, &.{ "M 0 0 L 1e99 0 L 0 1e99 Z", "M 0 0 H 9 V 9 Z" });
    try one("huge 1e300", .unite, &.{ "M 0 0 L 1e300 0 L 0 1e300 Z", "M 0 0 H 9 V 9 Z" });
    try one("1e15 offset", .unite, &.{ "M 1e15 0 h 10 v 10 h -10 Z", "M 1e15 5 h 5 v 10 h -5 Z" });
    for ([_][]const u8{ "1000", "10000", "20000", "50000", "100000", "1000000" }) |d| {
        var b: [100]u8 = undefined;
        try one(d, .unite, &.{ small, try std.fmt.bufPrint(&b, "M {s} 0 h 10 v 10 h -10 Z", .{d}) });
    }
    try one("small sq in 1e6", .unite, &.{ "M 0 0 H 1 V 1 H 0 Z", "M 1000000 0 h 10 v 10 h -10 Z" });
    try one("1e9 vs unit", .unite, &.{ "M 0 0 H 1 V 1 H 0 Z", "M 1e9 0 h 10 v 10 h -10 Z" });
}
fn spiral(a: A, turns: usize, k: usize) ![]pd.Seg {
    var out: std.ArrayList(pd.Seg) = .empty;
    const n = turns * k;
    for (0..2 * n) |j| {
        const i = if (j < n) j else 2 * n - 1 - j;
        const w = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(k));
        const rad = 900 + w * 0.3 + @as(f64, if (j < n) 0 else 0.15);
        const p: P = .{ rad * @cos(w * std.math.tau), rad * @sin(w * std.math.tau) };
        try out.append(a, if (j == 0) .{ .move = p } else .{ .line = p });
    }
    try out.append(a, .close);
    return out.items;
}
test "spiral" {
    for ([_]usize{ 20, 60, 100, 200 }) |t| {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const s = try spiral(a, t, 24);
        const w = try flatArea(a, s, 1e-4);
        std.debug.print("spiral {d}: want {d}\n", .{ t, w });
        const out = try bo.combine(a, .unite, &.{.{ .segs = s }});
        std.debug.print("  got {d}, {d} segs\n", .{ try flatArea(a, out, 1e-4), out.len });
    }
}
fn errOf(a: A, x: []const pd.Seg, y: []const pd.Seg, ru: [2]bo.Rule, s: f64) !f64 {
    const ops = [2]bo.Operand{ .{ .segs = x, .rule = ru[0] }, .{ .segs = y, .rule = ru[1] } };
    const fs = [2]pd.Flat{ try pd.flatten(a, x, 1e-4), try pd.flatten(a, y, 1e-4) };
    var w: f64 = 0;
    for (std.enums.values(bo.Op)) |op| {
        const out = try bo.combine(a, op, &ops);
        var t: f64 = 0;
        const of = [1]pd.Flat{try pd.flatten(a, if (out.len == 0) &.{.{ .move = .{ 0, 0 } }} else out, 1e-4)};
        for (0..60) |l| {
            const yy = (@as(f64, @floatFromInt(l)) + 0.4713) / 60 * s * 1.4 - 0.2 * s;
            t += @abs(try measure(a, &fs, &ru, op, yy) - try measure(a, &of, &.{.nonzero}, .unite, yy));
        }
        w = @max(w, t / 60 / s);
    }
    return w;
}
test "shrink" {
    var prng = std.Random.DefaultPrng.init(77);
    const r = prng.random();
    var bad = [_]usize{ 0, 0, 0 };
    var shown = [_]usize{ 0, 0, 0 };
    const N = 18000;
    for (0..N) |n| {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const k = n % 3; // 0 free pairs, 1 small whole numbers, 2 nearly equal pairs
        const s: f64 = if (k == 1) 8 else 100;
        var x = try poly(a, r, if (k == 2) 2 else k, s, true);
        var y = if (k == 2) try a.dupe(pd.Seg, x) else try poly(a, r, k, s, true);
        if (k == 2) for (y) |*q| if (q.* == .line) { q.line[0] += r.float(f64) * 1e-6; };
        const ru = [2]bo.Rule{ if (r.boolean()) .evenodd else .nonzero, if (r.boolean()) .evenodd else .nonzero };
        if ((errOf(a, x, y, ru, s) catch |e| { std.debug.print("ERR {t} {d}\n", .{ e, n }); continue; }) < 1e-3) continue;
        bad[k] += 1;
        if (shown[k] >= 4) continue;
        shown[k] += 1;
        var again = true;
        while (again) {
            again = false;
            for ([_]usize{ 0, 1 }) |w| {
                const l = if (w == 0) x else y;
                for (1..l.len) |i| {
                    if (k == 2 and w == 1) break;
                    const c = try std.mem.concat(a, pd.Seg, &.{ l[0..i], l[i + 1 ..] });
                    const o = if (k == 2) try std.mem.concat(a, pd.Seg, &.{ y[0..i], y[i + 1 ..] }) else if (w == 0) y else x;
                    const x2 = if (w == 0) c else o;
                    const y2 = if (w == 0) o else c;
                    if ((errOf(a, x2, y2, ru, s) catch 0) >= 1e-3) { x = x2; y = y2; again = true; break; }
                }
                if (again) break;
            }
        }
        std.debug.print("kind {d} n {d} err {d} {t} {t}\n  {s}\n  {s}\n", .{ k, n, try errOf(a, x, y, ru, s), ru[0], ru[1], try pd.format(a, x), try pd.format(a, y) });
        for (std.enums.values(bo.Op)) |op| std.debug.print("   {t}: {s}\n", .{ op, try pd.format(a, try bo.combine(a, op, &.{ .{ .segs = x, .rule = ru[0] }, .{ .segs = y, .rule = ru[1] } })) });
    }
    std.debug.print("of {d} each: bad {any}\n", .{ N / 3, bad });
}
test "zeroq" {
    try one("loop", .unite, &.{"M 30 30 C 80 30 70 90 30 30 Z"});
    try one("loop + zero cubic", .unite, &.{"M 30 30 C 80 30 70 90 30 30 C 30 30 30 30 30 30 Z"});
    try one("loop + zero quad, other operand", .unite, &.{"M 30 30 C 80 30 70 90 30 30 Z", "M 30 30 Q 30 30 30 30 L 0 0 L 0 9 Z"});
    const a = std.heap.page_allocator;
    var io: std.ArrayList(pd.Seg) = .empty;
    var i: usize = 0;
    // a comb pair: n by n crossings
    for ([_]usize{ 100 }) |n| {
        var arena: std.heap.ArenaAllocator = .init(a);
        defer arena.deinit();
        const b = arena.allocator();
        var ops: [2]bo.Operand = undefined;
        for (0..2) |w| {
            io = .empty;
            i = 0;
            while (i < n) : (i += 1) {
                const c: f64 = @floatFromInt(2 * i);
                const e: f64 = @floatFromInt(2 * n);
                const q = [4]P{ .{ c, 0 }, .{ c + 1, 0 }, .{ c + 1, e }, .{ c, e } };
                for (q, 0..) |p, k| {
                    const v: P = if (w == 0) p else .{ p[1], p[0] };
                    try io.append(b, if (k == 0) .{ .move = v } else .{ .line = v });
                }
                try io.append(b, .close);
            }
            ops[w] = .{ .segs = io.items };
        }
        const o = try bo.combine(b, .intersect, &ops);
        std.debug.print("comb {d}: {d} segs, arena {d} MB\n", .{ n, o.len, arena.queryCapacity() >> 20 });
    }
}
