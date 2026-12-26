//! Splits a linked WebAssembly module into a core and parts that the page
//! loads at their first use (ztk#845).
//!
//! The input is the output of `wasm-ld --emit-relocs` with names. Its
//! section `linking` lists each function and each data symbol, and its
//! sections `reloc.CODE` and `reloc.DATA` list each use of a symbol, so the
//! tool has the exact graph of what uses what. For each part it starts from
//! the functions whose names begin with a seed, and adds each function and
//! each data symbol that only the part uses, until nothing changes.
//!
//! The core keeps the index of each function, so no other section needs a
//! new number. The body of a function that moved is `unreachable`. When
//! code outside the part can call it, or its address is in the function
//! table, the body is a stub: it calls through a new slot of the table, and
//! when the slot is empty it first calls the import WAIT with the number of
//! the part. The page loads the part there. The core exports what the parts
//! import: functions as `fN`, globals as `gN`, and the table as `T`.
//!
//! A part imports the memory, the table, and those exports from the module
//! `c`. Its element segments fill the slots, and also put its functions at
//! their old places in the table. Its data segments write its data at the
//! addresses of the link, which stay free in the core. The code of a part
//! has no address to relocate. One link gives both files, so the layout of
//! each type is the same on both sides; a part works only with the core of
//! the same run.
//!
//! Strings can share bytes after a link: a byte that a symbol of the core
//! covers stays in the core, and the part has it too.
//!
//! The page needs the names of the files: the core has them in the custom
//! section `ztk.parts`, one line `NAME-HASH.wasm` for each part. The hash
//! is of the core and of the part, so a page with an old file in its cache
//! never gives a part to the core of another build.
//!
//! Use: wasm-split SPEC WAIT IN OUT-FOLDER
//! It writes OUT-FOLDER/ztk.wasm and OUT-FOLDER/parts/NAME-HASH.wasm, each
//! in its shortest form (`wasm-pack` of ztcl). A spec with no part gives
//! the module in one file.
//! SPEC is a text file. `part NAME` starts a part, `seed PREFIX` adds the
//! functions with that prefix, `keep NAME` leaves one function in the core,
//! and `#` starts a comment. The parts have the numbers 0, 1, ... in order.
//! `guard NAME FUNCTION` is for an entry that can fail: when its slot is
//! empty, its stub calls FUNCTION of the core, which has the same type,
//! and gives the result of FUNCTION when the slot is still empty.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const wasm_pack = @import("wasm-pack");

const Error = error{ BadModule, UnknownOpcode, NoRelocations, NoWaitImport, NoGuard, CannotMove, OutOfMemory };

/// The least gap that ends a data segment of the core: a new segment costs
/// about 8 bytes.
const min_gap = 16;

const Reader = struct {
    b: []const u8,
    pos: usize = 0,

    fn byte(r: *Reader) Error!u8 {
        if (r.pos >= r.b.len) return error.BadModule;
        r.pos += 1;
        return r.b[r.pos - 1];
    }

    fn take(r: *Reader, n: usize) Error![]const u8 {
        if (n > r.b.len - r.pos) return error.BadModule;
        r.pos += n;
        return r.b[r.pos - n .. r.pos];
    }

    fn uleb(r: *Reader) Error!u64 {
        var v: u64 = 0;
        var shift: u7 = 0;
        while (true) {
            const x = try r.byte();
            if (shift >= 64) return error.BadModule;
            v |= @as(u64, x & 0x7f) << @intCast(shift);
            shift += 7;
            if (x & 0x80 == 0) return v;
        }
    }

    fn int(r: *Reader) Error!u32 {
        return std.math.cast(u32, try r.uleb()) orelse error.BadModule;
    }

    fn sleb(r: *Reader) Error!i64 {
        var v: u64 = 0;
        var shift: u7 = 0;
        while (true) {
            const x = try r.byte();
            if (shift >= 64) return error.BadModule;
            v |= @as(u64, x & 0x7f) << @intCast(shift);
            shift += 7;
            if (x & 0x80 != 0) continue;
            if (shift < 64 and x & 0x40 != 0) v |= ~@as(u64, 0) << @intCast(shift);
            return @bitCast(v);
        }
    }

    fn name(r: *Reader) Error![]const u8 {
        return r.take(try r.int());
    }

    /// The bytes that F reads.
    fn span(r: *Reader, comptime f: fn (*Reader) Error!void) Error![]const u8 {
        const at = r.pos;
        try f(r);
        return r.b[at..r.pos];
    }
};

const Out = struct {
    l: std.ArrayList(u8) = .empty,
    a: Allocator,

    fn byte(o: *Out, b: u8) Error!void {
        try o.l.append(o.a, b);
    }

    fn bytes(o: *Out, s: []const u8) Error!void {
        try o.l.appendSlice(o.a, s);
    }

    fn uleb(o: *Out, v0: u64) Error!void {
        var v = v0;
        while (v > 0x7f) : (v >>= 7) try o.byte(@as(u8, @intCast(v & 0x7f)) | 0x80);
        try o.byte(@intCast(v));
    }

    fn sleb(o: *Out, v0: i64) Error!void {
        var v = v0;
        while (true) {
            const b: u8 = @intCast(v & 0x7f);
            v >>= 7;
            if ((v == 0 and b & 0x40 == 0) or (v == -1 and b & 0x40 != 0)) return o.byte(b);
            try o.byte(b | 0x80);
        }
    }

    fn name(o: *Out, s: []const u8) Error!void {
        try o.uleb(s.len);
        try o.bytes(s);
    }

    /// `i32.const V; end`, the offset of a segment.
    fn offset(o: *Out, v: u32) Error!void {
        try o.byte(0x41);
        try o.sleb(@as(i32, @bitCast(v)));
        try o.byte(0x0b);
    }

    fn section(o: *Out, id: u8, content: []const u8) Error!void {
        try o.byte(id);
        try o.uleb(content.len);
        try o.bytes(content);
    }
};

fn limits(r: *Reader) Error!void {
    const flag = try r.byte();
    _ = try r.uleb();
    if (flag & 1 != 0) _ = try r.uleb();
}

const Symbol = struct {
    kind: enum { function, data, other },
    name: []const u8 = "",
    /// The function, or the segment of a data symbol.
    index: u32 = 0,
    offset: u32 = 0,
    size: u32 = 0,
    defined: bool = false,
};

const Body = struct { at: usize, bytes: []const u8 };
const Segment = struct { at: usize, bytes: []const u8, address: u32 };
const Range = struct { start: u32, end: u32 };
const Global = struct { type: []const u8 };

pub const Part = struct {
    name: []const u8,
    seeds: std.ArrayList([]const u8) = .empty,
    keeps: std.ArrayList([]const u8) = .empty,
    guards: std.ArrayList([2][]const u8) = .empty,
    // The result.
    wasm: []const u8 = "",
    functions: usize = 0,
    entries: usize = 0,
    data: usize = 0,
};

/// The node of the graph for each function (its index) and, after them, for
/// each data symbol.
const Module = struct {
    a: Allocator,
    in: []const u8,
    types: []const u8 = "",
    /// The parameters of each type.
    params: std.ArrayList(u32) = .empty,
    /// The results of each type.
    results: std.ArrayList(u32) = .empty,
    /// The type of each function, with the imports first.
    ftype: std.ArrayList(u32) = .empty,
    imports: u32 = 0,
    wait: ?u32 = null,
    globals: std.ArrayList([]const u8) = .empty,
    /// The value of each global with a 32-bit constant.
    values: std.ArrayList(?u32) = .empty,
    /// The addresses that the module exports: the host can read and write
    /// the data there with no call.
    exported_data: std.ArrayList(u32) = .empty,
    memory_min: u64 = 0,
    memory_name: []const u8 = "",
    table_type: u8 = 0x70,
    table_min: u32 = 0,
    exports: std.DynamicBitSetUnmanaged = .{},
    exports_raw: []const u8 = "",
    exports_n: u32 = 0,
    /// The place of each function in the table, or 0.
    slot: []u32 = &.{},
    bodies: std.ArrayList(Body) = .empty,
    segments: std.ArrayList(Segment) = .empty,
    symbols: std.ArrayList(Symbol) = .empty,
    code_at: usize = 0,
    data_at: usize = 0,
    /// The data symbol that stands for each symbol: symbols at one address
    /// are one node.
    same: []u32 = &.{},
    names: [][]const u8 = &.{},

    fn functionCount(m: *const Module) u32 {
        return @intCast(m.ftype.items.len);
    }
};

const Section = struct { id: u8, name: []const u8, content: []const u8, at: usize };

fn sections(a: Allocator, in: []const u8) Error![]Section {
    if (in.len < 8 or !std.mem.eql(u8, in[0..8], "\x00asm\x01\x00\x00\x00")) return error.BadModule;
    var list: std.ArrayList(Section) = .empty;
    var r: Reader = .{ .b = in, .pos = 8 };
    while (r.pos < in.len) {
        const id = try r.byte();
        const len = try r.int();
        const at = r.pos;
        const content = try r.take(len);
        var s: Section = .{ .id = id, .name = "", .content = content, .at = at };
        if (id == 0) {
            var c: Reader = .{ .b = content };
            s.name = try c.name();
            s.content = content[c.pos..];
        }
        try list.append(a, s);
    }
    return list.items;
}

fn find(list: []const Section, id: u8, name: []const u8) ?Section {
    for (list) |s| if (s.id == id and std.mem.eql(u8, s.name, name)) return s;
    return null;
}

fn read(a: Allocator, in: []const u8, wait: []const u8) Error!Module {
    const list = try sections(a, in);
    var m: Module = .{ .a = a, .in = in };
    // A segment count or a start function needs work that no input has.
    if (find(list, 12, "") != null or find(list, 8, "") != null or find(list, 13, "") != null) return error.BadModule;

    m.types = (find(list, 1, "") orelse return error.BadModule).content;
    var r: Reader = .{ .b = m.types };
    for (0..try r.int()) |_| {
        if (try r.byte() != 0x60) return error.BadModule;
        const n = try r.int();
        _ = try r.take(n);
        try m.params.append(a, n);
        const out = try r.int();
        _ = try r.take(out);
        try m.results.append(a, out);
    }
    if (find(list, 2, "")) |s| {
        r = .{ .b = s.content };
        for (0..try r.int()) |_| {
            _ = try r.name();
            const name = try r.name();
            // The module imports only functions.
            if (try r.byte() != 0) return error.BadModule;
            if (std.mem.eql(u8, name, wait)) m.wait = m.imports;
            try m.ftype.append(a, try r.int());
            m.imports += 1;
        }
    }
    r = .{ .b = (find(list, 3, "") orelse return error.BadModule).content };
    for (0..try r.int()) |_| try m.ftype.append(a, try r.int());
    const n = m.functionCount();
    r = .{ .b = (find(list, 4, "") orelse return error.BadModule).content };
    if (try r.int() != 1) return error.BadModule;
    m.table_type = try r.byte();
    if (try r.byte() > 1) return error.BadModule;
    m.table_min = try r.int();
    r = .{ .b = (find(list, 5, "") orelse return error.BadModule).content };
    if (try r.int() != 1) return error.BadModule;
    _ = try r.byte();
    m.memory_min = try r.uleb();
    if (find(list, 6, "")) |s| {
        r = .{ .b = s.content };
        for (0..try r.int()) |_| {
            try m.globals.append(a, try r.take(2));
            var value: ?u32 = null;
            switch (try r.byte()) {
                0x41 => value = @bitCast(std.math.cast(i32, try r.sleb()) orelse return error.BadModule),
                0x42 => _ = try r.sleb(),
                0x43 => _ = try r.take(4),
                0x44 => _ = try r.take(8),
                else => return error.BadModule,
            }
            try m.values.append(a, value);
            if (try r.byte() != 0x0b) return error.BadModule;
        }
    }
    m.exports = try .initEmpty(a, n);
    r = .{ .b = (find(list, 7, "") orelse return error.BadModule).content };
    m.exports_n = try r.int();
    m.exports_raw = r.b[r.pos..];
    for (0..m.exports_n) |_| {
        const name = try r.name();
        const kind = try r.byte();
        const i = try r.int();
        if (kind == 0 and i < n) m.exports.set(i);
        if (kind == 2) m.memory_name = name;
        if (kind == 3 and i < m.values.items.len) {
            if (m.values.items[i]) |v| try m.exported_data.append(a, v);
        }
    }
    if (m.memory_name.len == 0) return error.BadModule;
    m.slot = try a.alloc(u32, n);
    @memset(m.slot, 0);
    if (find(list, 9, "")) |s| {
        r = .{ .b = s.content };
        for (0..try r.int()) |_| {
            if (try r.int() != 0 or try r.byte() != 0x41) return error.BadModule;
            const at: u32 = @intCast(try r.sleb());
            if (try r.byte() != 0x0b) return error.BadModule;
            for (0..try r.int()) |i| m.slot[try r.int()] = at + @as(u32, @intCast(i));
        }
    }
    const code = find(list, 10, "") orelse return error.BadModule;
    m.code_at = code.at;
    r = .{ .b = code.content };
    for (0..try r.int()) |_| {
        const len = try r.int();
        const at = r.pos;
        try m.bodies.append(a, .{ .at = at, .bytes = try r.take(len) });
    }
    if (m.bodies.items.len + m.imports != n) return error.BadModule;
    const data = find(list, 11, "") orelse return error.BadModule;
    m.data_at = data.at;
    r = .{ .b = data.content };
    for (0..try r.int()) |_| {
        if (try r.int() != 0 or try r.byte() != 0x41) return error.BadModule;
        const address: u32 = @bitCast(std.math.cast(i32, try r.sleb()) orelse return error.BadModule);
        if (try r.byte() != 0x0b) return error.BadModule;
        const len = try r.int();
        const at = r.pos;
        try m.segments.append(a, .{ .at = at, .bytes = try r.take(len), .address = address });
    }
    try readSymbols(&m, find(list, 0, "linking") orelse return error.NoRelocations);
    return m;
}

fn readSymbols(m: *Module, s: Section) Error!void {
    const a = m.a;
    var r: Reader = .{ .b = s.content };
    if (try r.int() != 2) return error.BadModule;
    while (r.pos < r.b.len) {
        const kind = try r.byte();
        var c: Reader = .{ .b = try r.name() };
        if (kind != 8) continue;
        for (0..try c.int()) |_| {
            const t = try c.byte();
            const flags = try c.int();
            const undefined_ = flags & 0x10 != 0;
            var sym: Symbol = .{ .kind = .other };
            switch (t) {
                1 => {
                    sym = .{ .kind = .data, .name = try c.name() };
                    if (!undefined_) {
                        sym.index = try c.int();
                        sym.offset = try c.int();
                        sym.size = try c.int();
                        sym.defined = sym.index < m.segments.items.len;
                    }
                },
                3 => _ = try c.int(),
                0, 2, 4, 5 => {
                    const i = try c.int();
                    const name = if (!undefined_ or flags & 0x40 != 0) try c.name() else "";
                    if (t == 0) sym = .{ .kind = .function, .index = i, .name = name, .defined = !undefined_ };
                },
                else => return error.BadModule,
            }
            try m.symbols.append(a, sym);
        }
    }
    m.names = try a.alloc([]const u8, m.functionCount());
    @memset(m.names, "");
    for (m.symbols.items) |y| {
        if (y.kind == .function and y.index < m.names.len and y.name.len > 0) {
            // LLVM puts .L before the name of a symbol of one file.
            m.names[y.index] = if (std.mem.startsWith(u8, y.name, ".L")) y.name[2..] else y.name;
        }
    }
}

const Edge = struct { from: u32, to: u32 };

/// The node of code or data that is in no symbol: it is always in the core.
const outside = std.math.maxInt(u32);

/// The uses of the module, as edges from the user to the thing used.
fn graph(m: *Module, list: []const Section) Error![]Edge {
    const a = m.a;
    const nf = m.functionCount();
    // The data symbols by address. Symbols at one address are one node.
    var order: std.ArrayList(u32) = .empty;
    for (m.symbols.items, 0..) |s, i| if (s.kind == .data and s.defined) try order.append(a, @intCast(i));
    std.mem.sort(u32, order.items, m.symbols.items, struct {
        fn less(ss: []Symbol, x: u32, y: u32) bool {
            if (ss[x].index != ss[y].index) return ss[x].index < ss[y].index;
            if (ss[x].offset != ss[y].offset) return ss[x].offset < ss[y].offset;
            return x < y;
        }
    }.less);
    m.same = try a.alloc(u32, m.symbols.items.len);
    for (m.same, 0..) |*s, i| s.* = @intCast(i);
    var firsts: std.ArrayList(u32) = .empty;
    for (order.items) |i| {
        const s = m.symbols.items[i];
        if (firsts.items.len > 0) {
            const l = firsts.items[firsts.items.len - 1];
            const p = &m.symbols.items[l];
            if (p.index == s.index and p.offset == s.offset) {
                p.size = @max(p.size, s.size);
                m.same[i] = l;
                continue;
            }
        }
        try firsts.append(a, i);
    }
    var edges: std.ArrayList(Edge) = .empty;
    for ([_][]const u8{ "reloc.CODE", "reloc.DATA" }) |name| {
        const s = find(list, 0, name) orelse {
            if (std.mem.eql(u8, name, "reloc.CODE")) return error.NoRelocations;
            continue;
        };
        const in_code = std.mem.eql(u8, name, "reloc.CODE");
        var r: Reader = .{ .b = s.content };
        _ = try r.int();
        for (0..try r.int()) |_| {
            const t = try r.byte();
            const at = try r.int();
            const target = try r.int();
            switch (t) {
                3, 4, 5, 8, 9, 11, 14, 15, 16, 17, 21, 22, 23, 25 => _ = try r.sleb(),
                0, 1, 2, 6, 7, 10, 12, 13, 18, 19, 20, 24, 26 => {},
                else => return error.BadModule,
            }
            // A type index names no symbol.
            if (t == 6) continue;
            if (target >= m.symbols.items.len) return error.BadModule;
            const y = m.symbols.items[target];
            if (y.kind == .other or !y.defined) continue;
            const to = if (y.kind == .function) y.index else nf + m.same[target];
            const from = if (in_code) m.imports + place(Body, m.bodies.items, at) else owner(m, firsts.items, at) orelse outside;
            try edges.append(a, .{ .from = from, .to = to });
        }
    }
    try exportedData(m, firsts.items, &edges);
    return edges.items;
}

/// Exported data stays in the core: the host can change it before a part
/// loads, and the load of the part must not write the first values again.
/// An export names the address of a symbol. Each symbol that shares a byte
/// with that one stays with it.
fn exportedData(m: *const Module, firsts: []const u32, edges: *std.ArrayList(Edge)) Error!void {
    for (m.exported_data.items) |start| {
        var end: u64 = @as(u64, start) + 1;
        for (firsts) |i| {
            const b = bytesOf(m, i);
            if (b[0] == start) end = @max(end, b[1]);
        }
        for (firsts) |i| {
            const b = bytesOf(m, i);
            if (b[0] < end and b[1] > start) try edges.append(m.a, .{ .from = outside, .to = m.functionCount() + i });
        }
    }
}

/// The first address of the data symbol I, and the address after it.
fn bytesOf(m: *const Module, i: u32) [2]u64 {
    const s = m.symbols.items[i];
    const at = @as(u64, m.segments.items[s.index].address) + s.offset;
    return .{ at, at + s.size };
}

/// The last item that starts at or before AT.
fn place(comptime T: type, items: []const T, at: usize) u32 {
    var lo: usize = 0;
    var hi = items.len;
    while (hi - lo > 1) {
        const mid = lo + (hi - lo) / 2;
        if (items[mid].at <= at) lo = mid else hi = mid;
    }
    return @intCast(lo);
}

/// The node of the data symbol with the byte AT of the data section.
fn owner(m: *const Module, firsts: []const u32, at: usize) ?u32 {
    const seg = place(Segment, m.segments.items, at);
    const off = at - m.segments.items[seg].at;
    var lo: usize = 0;
    var hi = firsts.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const s = m.symbols.items[firsts[mid]];
        if (s.index < seg or (s.index == seg and s.offset <= off)) lo = mid + 1 else hi = mid;
    }
    if (lo == 0) return null;
    const s = m.symbols.items[firsts[lo - 1]];
    if (s.index != seg or off >= @as(usize, s.offset) + s.size) return null;
    return m.functionCount() + firsts[lo - 1];
}

/// Gives the part of each node: 0 for the core, or the number of the part
/// and one.
fn assign(m: *Module, edges: []const Edge, parts: []const Part) Error![]u8 {
    const a = m.a;
    const nf = m.functionCount();
    const n = nf + m.symbols.items.len;
    const in = try a.alloc(u8, n);
    @memset(in, 0);
    // A seed and an export do not take their part from their users.
    const fixed = try a.alloc(bool, n);
    @memset(fixed, false);
    for (0..nf) |f| {
        if (f < m.imports or m.exports.isSet(f)) {
            fixed[f] = true;
            continue;
        }
        for (parts, 1..) |p, k| {
            for (p.seeds.items) |s| {
                if (!std.mem.startsWith(u8, m.names[f], s)) continue;
                fixed[f] = true;
                in[f] = @intCast(k);
                for (p.keeps.items) |x| if (std.mem.eql(u8, x, m.names[f])) {
                    in[f] = 0;
                };
            }
        }
    }
    // Each other node goes to the part that has all its users. The set of a
    // part only grows, so the loop ends.
    const none = 0xff;
    const users = try a.alloc(u8, n);
    while (true) {
        @memset(users, none);
        for (edges) |e| {
            if (e.from == e.to) continue;
            const p = if (e.from == outside) 0 else in[e.from];
            if (users[e.to] == none) users[e.to] = p else if (users[e.to] != p) users[e.to] = 0;
        }
        var changed = false;
        for (in, users, fixed) |*p, u, fix| {
            if (fix or p.* != 0 or u == 0 or u == none) continue;
            p.* = u;
            changed = true;
        }
        if (!changed) return in;
    }
}

/// How the numbers of a body change in a part.
const Numbers = struct {
    functions: []const u32,
    globals: []const u32,

    const missing = std.math.maxInt(u32);
};

/// Finds the functions and the globals of a body, or, with NUMBERS, writes
/// the body with new numbers.
const Walk = struct {
    r: Reader,
    o: *Out,
    numbers: ?Numbers = null,
    functions: ?*std.DynamicBitSetUnmanaged = null,
    globals: ?*std.DynamicBitSetUnmanaged = null,

    fn u(w: *Walk) Error!u64 {
        const v = try w.r.uleb();
        try w.o.uleb(v);
        return v;
    }

    fn function(w: *Walk) Error!void {
        const i = try w.r.int();
        if (w.functions) |s| s.set(i);
        try w.o.uleb(if (w.numbers) |x| x.functions[i] else i);
    }

    fn global(w: *Walk) Error!void {
        const i = try w.r.int();
        if (w.globals) |s| s.set(i);
        try w.o.uleb(if (w.numbers) |x| x.globals[i] else i);
    }

    fn memarg(w: *Walk) Error!void {
        const al = try w.u();
        if (al & 0x40 != 0) _ = try w.u();
        _ = try w.u();
    }

    fn body(w: *Walk) Error!void {
        const r = &w.r;
        const o = w.o;
        for (0..try w.u()) |_| {
            _ = try w.u();
            try o.byte(try r.byte());
        }
        var depth: usize = 0;
        while (true) {
            const op = try r.byte();
            try o.byte(op);
            switch (op) {
                0x00, 0x01, 0x05, 0x0f, 0x1a, 0x1b, 0x45...0xc4, 0xd1 => {},
                0x02, 0x03, 0x04 => {
                    // A value type is one byte, a type index a number: both
                    // are signed numbers and keep their value.
                    try o.sleb(try r.sleb());
                    depth += 1;
                },
                0x0b => {
                    if (depth == 0) return if (r.pos == r.b.len) {} else error.BadModule;
                    depth -= 1;
                },
                0x0c, 0x0d, 0x20...0x22, 0x25, 0x26, 0x3f, 0x40 => _ = try w.u(),
                0x23, 0x24 => try w.global(),
                0x10, 0x12, 0xd2 => try w.function(),
                0x0e => for (0..try w.u() + 1) |_| {
                    _ = try w.u();
                },
                0x11, 0x13 => {
                    _ = try w.u();
                    _ = try w.u();
                },
                0x1c => try o.bytes(try r.take(@intCast(try w.u()))),
                0x28...0x3e => try w.memarg(),
                0x41, 0x42 => try o.sleb(try r.sleb()),
                0x43 => try o.bytes(try r.take(4)),
                0x44 => try o.bytes(try r.take(8)),
                0xd0 => try o.sleb(try r.sleb()),
                0xfc => switch (try w.u()) {
                    0...7 => {},
                    // The parts have no passive segment.
                    8, 9, 12, 13 => return error.CannotMove,
                    10, 14 => {
                        _ = try w.u();
                        _ = try w.u();
                    },
                    11, 15...17 => _ = try w.u(),
                    else => return error.UnknownOpcode,
                },
                0xfd => switch (try w.u()) {
                    0...11, 92, 93 => try w.memarg(),
                    12, 13 => try o.bytes(try r.take(16)),
                    21...34 => try o.byte(try r.byte()),
                    84...91 => {
                        try w.memarg();
                        try o.byte(try r.byte());
                    },
                    14...20, 35...83, 94...275 => {},
                    else => return error.UnknownOpcode,
                },
                else => return error.UnknownOpcode,
            }
        }
    }
};

/// The bytes of segment SEG that a data symbol of part P covers, joined.
fn ranges(m: *const Module, in: []const u8, p: ?u8, seg: usize) Error![]Range {
    const nf = m.functionCount();
    var list: std.ArrayList(Range) = .empty;
    for (m.symbols.items, 0..) |s, i| {
        if (s.kind != .data or !s.defined or s.index != seg or m.same[i] != i or s.size == 0) continue;
        const have = in[nf + i];
        if (if (p) |x| have != x else have == 0) continue;
        try list.append(m.a, .{ .start = s.offset, .end = s.offset + s.size });
    }
    return join(list.items);
}

fn join(list: []Range) []Range {
    std.mem.sort(Range, list, {}, struct {
        fn less(_: void, x: Range, y: Range) bool {
            return x.start < y.start;
        }
    }.less);
    var n: usize = 0;
    for (list) |r| {
        if (n > 0 and r.start <= list[n - 1].end) {
            list[n - 1].end = @max(list[n - 1].end, r.end);
        } else {
            list[n] = r;
            n += 1;
        }
    }
    return list[0..n];
}

/// The parts of FROM that no range of KEEP covers. Both are sorted.
fn without(a: Allocator, from: []const Range, keep: []const Range) Error![]Range {
    var list: std.ArrayList(Range) = .empty;
    var k: usize = 0;
    for (from) |f| {
        var at = f.start;
        while (k < keep.len and keep[k].end <= at) k += 1;
        var j = k;
        while (j < keep.len and keep[j].start < f.end) : (j += 1) {
            if (keep[j].start > at) try list.append(a, .{ .start = at, .end = keep[j].start });
            at = @max(at, keep[j].end);
        }
        if (at < f.end) try list.append(a, .{ .start = at, .end = f.end });
    }
    return list.items;
}

/// Splits the module IN. Gives the core and sets the module of each part.
pub fn split(a: Allocator, in: []const u8, wait: []const u8, parts: []Part) Error![]const u8 {
    const list = try sections(a, in);
    var m = try read(a, in, wait);
    const wait_index = m.wait orelse return error.NoWaitImport;
    const edges = try graph(&m, list);
    const where = try assign(&m, edges, parts);
    const nf = m.functionCount();

    // The entries: functions of a part that something else uses, and those
    // with a place in the table. Each gets a new slot.
    const entry = try a.alloc(u32, nf);
    @memset(entry, 0);
    var slots: u32 = m.table_min;
    for (edges) |e| {
        if (e.to >= nf or where[e.to] == 0 or entry[e.to] != 0) continue;
        if (e.from != outside and where[e.from] == where[e.to] and m.slot[e.to] == 0) continue;
        entry[e.to] = slots;
        slots += 1;
    }

    // The guard of each entry, or 0: function 0 is an import.
    const guard = try a.alloc(u32, nf);
    @memset(guard, 0);
    for (parts) |p| for (p.guards.items) |g| {
        const f = named(&m, g[0]) orelse return error.NoGuard;
        const by = named(&m, g[1]) orelse return error.NoGuard;
        if (entry[f] == 0 or where[by] != 0 or m.ftype.items[f] != m.ftype.items[by] or m.results.items[m.ftype.items[f]] != 1) return error.NoGuard;
        guard[f] = by;
    };

    var out_functions: std.DynamicBitSetUnmanaged = try .initEmpty(a, nf);
    var out_globals: std.DynamicBitSetUnmanaged = try .initEmpty(a, m.globals.items.len);
    for (parts, 1..) |*p, k| {
        p.wasm = try part(&m, where, entry, p, @intCast(k), slots, &out_functions, &out_globals);
    }

    var o: Out = .{ .a = a };
    try o.bytes(in[0..8]);
    for (list) |s| {
        var c: Out = .{ .a = a };
        switch (s.id) {
            // The names, the debug data, and the relocations end here.
            0 => continue,
            4 => {
                try c.uleb(1);
                try c.byte(m.table_type);
                try c.byte(1);
                try c.uleb(slots);
                try c.uleb(slots);
            },
            7 => {
                try c.uleb(m.exports_n + out_functions.count() + out_globals.count() + @intFromBool(parts.len > 0));
                try c.bytes(m.exports_raw);
                var it = out_functions.iterator(.{});
                while (it.next()) |i| {
                    try c.name(try std.fmt.allocPrint(a, "f{d}", .{i}));
                    try c.byte(0);
                    try c.uleb(i);
                }
                it = out_globals.iterator(.{});
                while (it.next()) |i| {
                    try c.name(try std.fmt.allocPrint(a, "g{d}", .{i}));
                    try c.byte(3);
                    try c.uleb(i);
                }
                if (parts.len > 0) {
                    try c.name("T");
                    try c.byte(1);
                    try c.uleb(0);
                }
            },
            10 => {
                try c.uleb(m.bodies.items.len);
                for (m.bodies.items, m.imports..) |b, f| {
                    if (where[f] == 0) {
                        try c.name(b.bytes);
                        continue;
                    }
                    const params = m.params.items[m.ftype.items[f]];
                    var t: Out = .{ .a = a };
                    try t.byte(0);
                    if (entry[f] == 0) {
                        try t.byte(0x00);
                    } else {
                        // table.get SLOT; ref.is_null; if; WAIT(part); drop; end
                        try t.byte(0x41);
                        try t.sleb(entry[f]);
                        try t.bytes(&.{ 0x25, 0, 0xd1, 0x04, 0x40 });
                        if (guard[f] != 0) {
                            // GUARD(params); table.get SLOT; ref.is_null;
                            // if; return the result; end; drop. The
                            // return takes the result from below the if,
                            // so the test is a br_if to the function.
                            for (0..params) |i| {
                                try t.byte(0x20);
                                try t.uleb(i);
                            }
                            try t.byte(0x10);
                            try t.uleb(guard[f]);
                            try t.byte(0x41);
                            try t.sleb(entry[f]);
                            try t.bytes(&.{ 0x25, 0, 0xd1, 0x0d, 1, 0x1a, 0x0b });
                        } else {
                            try t.byte(0x41);
                            try t.sleb(where[f] - 1);
                            try t.byte(0x10);
                            try t.uleb(wait_index);
                            // The result, false for a load that failed: the
                            // call of the empty slot then stops the module.
                            try t.bytes(&.{ 0x1a, 0x0b });
                        }
                        for (0..params) |i| {
                            try t.byte(0x20);
                            try t.uleb(i);
                        }
                        try t.byte(0x41);
                        try t.sleb(entry[f]);
                        try t.byte(0x11);
                        try t.uleb(m.ftype.items[f]);
                        try t.byte(0);
                    }
                    try t.byte(0x0b);
                    try c.name(t.l.items);
                }
            },
            11 => {
                var n: usize = 0;
                var d: Out = .{ .a = a };
                for (m.segments.items, 0..) |seg, i| {
                    const all = [_]Range{.{ .start = 0, .end = @intCast(seg.bytes.len) }};
                    const kept = try ranges(&m, where, 0, i);
                    const moved = try without(a, try ranges(&m, where, null, i), kept);
                    var cut: std.ArrayList(Range) = .empty;
                    for (moved) |x| if (x.end - x.start >= min_gap) try cut.append(a, x);
                    for (try without(a, &all, cut.items)) |x| {
                        try d.uleb(0);
                        try d.offset(seg.address + x.start);
                        try d.name(seg.bytes[x.start..x.end]);
                        n += 1;
                    }
                }
                try c.uleb(n);
                try c.bytes(d.l.items);
            },
            else => try c.bytes(s.content),
        }
        try o.section(s.id, c.l.items);
    }
    return o.l.items;
}

fn named(m: *const Module, name: []const u8) ?u32 {
    for (m.names, 0..) |n, i| if (std.mem.eql(u8, n, name)) return @intCast(i);
    return null;
}

fn part(m: *const Module, where: []const u8, entry: []const u32, p: *Part, k: u8, slots: u32, out_functions: *std.DynamicBitSetUnmanaged, out_globals: *std.DynamicBitSetUnmanaged) Error![]const u8 {
    const a = m.a;
    const nf = m.functionCount();
    var uses: std.DynamicBitSetUnmanaged = try .initEmpty(a, nf);
    var globals: std.DynamicBitSetUnmanaged = try .initEmpty(a, m.globals.items.len);
    var trash: Out = .{ .a = a };
    for (m.bodies.items, m.imports..) |b, f| if (where[f] == k) {
        trash.l.clearRetainingCapacity();
        var w: Walk = .{ .r = .{ .b = b.bytes }, .o = &trash, .functions = &uses, .globals = &globals };
        try w.body();
    };
    // The numbers of the part: the imports, then its own functions.
    const map = try a.alloc(u32, nf);
    @memset(map, Numbers.missing);
    const gmap = try a.alloc(u32, m.globals.items.len);
    @memset(gmap, Numbers.missing);
    var imports: Out = .{ .a = a };
    var n: u32 = 0;
    var count: usize = 2;
    for (0..nf) |f| if (uses.isSet(f) and where[f] != k) {
        out_functions.set(f);
        try imports.name("c");
        try imports.name(try std.fmt.allocPrint(a, "f{d}", .{f}));
        try imports.byte(0);
        try imports.uleb(m.ftype.items[f]);
        map[f] = n;
        n += 1;
        count += 1;
    };
    var gn: u32 = 0;
    for (m.globals.items, 0..) |t, g| if (globals.isSet(g)) {
        out_globals.set(g);
        try imports.name("c");
        try imports.name(try std.fmt.allocPrint(a, "g{d}", .{g}));
        try imports.byte(3);
        try imports.bytes(t);
        gmap[g] = gn;
        gn += 1;
        count += 1;
    };
    try imports.name("c");
    try imports.name(m.memory_name);
    try imports.bytes(&.{ 2, 0 });
    try imports.uleb(m.memory_min);
    try imports.name("c");
    try imports.name("T");
    try imports.bytes(&.{ 1, m.table_type, 0 });
    try imports.uleb(slots);

    var types: Out = .{ .a = a };
    var elems: Out = .{ .a = a };
    var elem_count: usize = 0;
    for (m.imports..nf) |f| if (where[f] == k) {
        map[f] = n;
        n += 1;
        p.functions += 1;
        try types.uleb(m.ftype.items[f]);
        if (entry[f] == 0) continue;
        p.entries += 1;
        for ([_]u32{ entry[f], m.slot[f] }) |at| if (at != 0) {
            try elems.uleb(0);
            try elems.offset(at);
            try elems.uleb(1);
            try elems.uleb(map[f]);
            elem_count += 1;
        };
    };
    var code: Out = .{ .a = a };
    var one: Out = .{ .a = a };
    for (m.bodies.items, m.imports..) |b, f| if (where[f] == k) {
        one.l.clearRetainingCapacity();
        var w: Walk = .{ .r = .{ .b = b.bytes }, .o = &one, .numbers = .{ .functions = map, .globals = gmap } };
        try w.body();
        try code.name(one.l.items);
    };
    var data: Out = .{ .a = a };
    var data_count: usize = 0;
    for (m.segments.items, 0..) |seg, i| for (try ranges(m, where, k, i)) |x| {
        try data.uleb(0);
        try data.offset(seg.address + x.start);
        try data.name(seg.bytes[x.start..x.end]);
        data_count += 1;
        p.data += x.end - x.start;
    };

    var o: Out = .{ .a = a };
    try o.bytes(m.in[0..8]);
    try o.section(1, m.types);
    for ([_]struct { u8, usize, []const u8 }{
        .{ 2, count, imports.l.items },
        .{ 3, p.functions, types.l.items },
        .{ 9, elem_count, elems.l.items },
        .{ 10, p.functions, code.l.items },
        .{ 11, data_count, data.l.items },
    }) |s| {
        if (s[1] == 0) continue;
        var c: Out = .{ .a = a };
        try c.uleb(s[1]);
        try c.bytes(s[2]);
        try o.section(s[0], c.l.items);
    }
    return o.l.items;
}

/// Reads the text of a spec. Gives null for a line that it does not know.
pub fn spec(a: Allocator, text: []const u8) Allocator.Error!?[]Part {
    var parts: std.ArrayList(Part) = .empty;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |full| {
        const line = std.mem.trim(u8, full, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        const sp = std.mem.indexOfScalar(u8, line, ' ') orelse return null;
        const word = line[0..sp];
        const value = std.mem.trim(u8, line[sp..], " \t");
        if (std.mem.eql(u8, word, "part")) {
            try parts.append(a, .{ .name = value });
            continue;
        }
        if (parts.items.len == 0) return null;
        const p = &parts.items[parts.items.len - 1];
        if (std.mem.eql(u8, word, "seed")) {
            try p.seeds.append(a, value);
        } else if (std.mem.eql(u8, word, "keep")) {
            try p.keeps.append(a, value);
        } else if (std.mem.eql(u8, word, "guard")) {
            const at = std.mem.indexOfScalar(u8, value, ' ') orelse return null;
            try p.guards.append(a, .{ value[0..at], std.mem.trim(u8, value[at..], " \t") });
        } else return null;
    }
    return parts.items;
}

/// The packed files of a split: the core first, then each part.
pub const File = struct { path: []const u8, data: []const u8 };

/// Splits IN and packs each module. The core gets the section `ztk.parts`.
pub fn files(a: Allocator, in: []const u8, wait: []const u8, parts: []Part) ![]File {
    var list: std.ArrayList(File) = .empty;
    var core: Out = .{ .a = a };
    try core.bytes(try wasm_pack.packChecked(a, try split(a, in, wait, parts)));
    try list.append(a, .{ .path = "ztk.wasm", .data = "" });
    var names: Out = .{ .a = a };
    try names.name("ztk.parts");
    for (parts) |p| {
        const data = try wasm_pack.packChecked(a, p.wasm);
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(core.l.items);
        h.update(data);
        const digest = h.finalResult();
        const file = try std.fmt.allocPrint(a, "{s}-{x}.wasm", .{ p.name, digest[0..5] });
        try names.bytes(file);
        try names.byte('\n');
        try list.append(a, .{ .path = try std.fmt.allocPrint(a, "parts/{s}", .{file}), .data = data });
    }
    if (parts.len > 0) try core.section(0, names.l.items);
    list.items[0].data = core.l.items;
    return list.items;
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 5) {
        std.debug.print("usage: wasm-split SPEC WAIT IN OUT-FOLDER\n", .{});
        std.process.exit(2);
    }
    const cwd = Io.Dir.cwd();
    const parts = try spec(a, try cwd.readFileAlloc(io, args[1], a, .limited(1 << 20))) orelse {
        std.debug.print("wasm-split: {s}: a line is not `part NAME`, `seed PREFIX`, `keep NAME`, or `guard NAME FUNCTION`\n", .{args[1]});
        std.process.exit(1);
    };
    const in = try cwd.readFileAlloc(io, args[3], a, .limited(256 << 20));
    const out = files(a, in, args[2], parts) catch |e| {
        std.debug.print("wasm-split: {s}: {t}\n", .{ args[3], e });
        std.process.exit(1);
    };
    // A seed that finds nothing is a name that the source changed.
    for (parts) |p| if (p.functions == 0) {
        std.debug.print("wasm-split: the part {s} has no function\n", .{p.name});
        std.process.exit(1);
    };
    try cwd.createDirPath(io, args[4]);
    if (parts.len > 0) try cwd.createDirPath(io, try std.fs.path.join(a, &.{ args[4], "parts" }));
    for (out) |f| try cwd.writeFile(io, .{ .sub_path = try std.fs.path.join(a, &.{ args[4], f.path }), .data = f.data });
}
