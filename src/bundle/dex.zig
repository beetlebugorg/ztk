//! A writer of a Dalvik executable (`classes.dex`, format 035) for the
//! few small classes that the Android runtime of ztk needs in an APK:
//! listeners of the views of Android, which call native methods of
//! `libztk.so`. JNI can call Java, but it cannot make a class that
//! implements an interface, so these classes must come in a dex file.
//! The writer needs no Android SDK and no Java.
//!
//! The input is a list of class definitions. The code of a method is a
//! list of symbolic instructions, which name the methods and the fields
//! that they use. `write` collects each string, type, prototype, field,
//! and method of the classes and of their code, sorts each table as the
//! format asks (strings by their code points, types by their string,
//! prototypes by the return type and then the parameters, fields and
//! methods by class, name, and type), and then encodes the instructions
//! with the indexes of the sorted tables.
//!
//! The file is the header (0x70 bytes), the id tables, and the data:
//! the code items, the type lists, the string data, the class data, and
//! the map. The header ends with the Adler-32 checksum of the file after
//! the checksum field, and before it the SHA-1 of the file after the
//! signature field.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sorting = @import("../base/sort.zig");
const Allocator = std.mem.Allocator;

pub const acc_public: u32 = 0x1;
pub const acc_private: u32 = 0x2;
pub const acc_protected: u32 = 0x4;
pub const acc_static: u32 = 0x8;
pub const acc_final: u32 = 0x10;
pub const acc_native: u32 = 0x100;
pub const acc_constructor: u32 = 0x10000;

/// A method by its class, name, return type, and parameter types, as
/// type descriptors such as `Landroid/view/View;` or `J`.
pub const MethodRef = struct {
    class: []const u8,
    name: []const u8,
    ret: []const u8,
    params: []const []const u8 = &.{},
};

pub const FieldRef = struct { class: []const u8, name: []const u8, type: []const u8 };

/// The instructions that the classes of ztk need. Registers are numbers
/// of the frame; the parameters are its last registers.
pub const Insn = union(enum) {
    /// invoke-direct {regs}, meth (35c), for a constructor.
    invoke_direct: Invoke,
    /// invoke-super {regs}, meth (35c), for the method of the super class
    /// that a method overrides.
    invoke_super: Invoke,
    /// invoke-static/range {vFIRST .. vFIRST+COUNT-1}, meth (3rc).
    invoke_static_range: struct { m: MethodRef, first: u16, count: u8 },
    /// invoke-virtual/range (3rc).
    invoke_virtual_range: struct { m: MethodRef, first: u16, count: u8 },
    iget_wide: struct { a: u4, b: u4, f: FieldRef },
    iput_wide: struct { a: u4, b: u4, f: FieldRef },
    /// const/4 vA, #B.
    const4: struct { a: u4, v: i4 },
    /// const/16 vAA, #BBBB.
    const16: struct { a: u8, v: i16 },
    /// const-wide/16 vAA, #BBBB.
    const_wide16: struct { a: u8, v: i16 },
    move_from16: struct { a: u8, b: u16 },
    move_wide_from16: struct { a: u8, b: u16 },
    move_object_from16: struct { a: u8, b: u16 },
    move_result: u8,
    move_result_wide: u8,
    move_result_object: u8,
    int_to_long: struct { a: u4, b: u4 },
    long_to_int: struct { a: u4, b: u4 },
    /// check-cast vAA, type.
    check_cast: struct { a: u8, type: []const u8 },
    return_void,
    @"return": u8,
    return_wide: u8,
    return_object: u8,
};

/// The method and the registers of an instruction of the format 35c.
pub const Invoke = struct { m: MethodRef, regs: []const u4 };

pub const Code = struct { registers: u16, ins: u16, outs: u16, insns: []const Insn };

pub const MethodDef = struct {
    name: []const u8,
    ret: []const u8,
    params: []const []const u8 = &.{},
    flags: u32,
    /// Null for a native or an abstract method.
    code: ?Code = null,
};

pub const FieldDef = struct { name: []const u8, type: []const u8, flags: u32 };

pub const ClassDef = struct {
    name: []const u8,
    super: []const u8 = "Ljava/lang/Object;",
    interfaces: []const []const u8 = &.{},
    flags: u32 = acc_public | acc_final,
    fields: []const FieldDef = &.{},
    methods: []const MethodDef = &.{},
};

pub const Error = error{ OutOfMemory, TooMany, BadDescriptor };

const Proto = struct { ret: []const u8, params: []const []const u8 };

/// The tables of the file while they fill and after the sort.
const Tables = struct {
    a: Allocator,
    strings: std.ArrayList([]const u8) = .empty,
    types: std.ArrayList([]const u8) = .empty,
    protos: std.ArrayList(Proto) = .empty,
    fields: std.ArrayList(FieldRef) = .empty,
    methods: std.ArrayList(MethodRef) = .empty,

    fn addString(t: *Tables, s: []const u8) !void {
        for (t.strings.items) |x| if (std.mem.eql(u8, x, s)) return;
        try t.strings.append(t.a, s);
    }
    fn addType(t: *Tables, d: []const u8) !void {
        if (d.len == 0) return error.BadDescriptor;
        try t.addString(d);
        for (t.types.items) |x| if (std.mem.eql(u8, x, d)) return;
        try t.types.append(t.a, d);
    }
    fn addProto(t: *Tables, ret: []const u8, params: []const []const u8) !void {
        try t.addType(ret);
        for (params) |p| try t.addType(p);
        try t.addString(try shorty(t.a, ret, params));
        for (t.protos.items) |x| if (protoEql(x, .{ .ret = ret, .params = params })) return;
        try t.protos.append(t.a, .{ .ret = ret, .params = params });
    }
    fn addField(t: *Tables, f: FieldRef) !void {
        try t.addType(f.class);
        try t.addType(f.type);
        try t.addString(f.name);
        for (t.fields.items) |x| if (fieldEql(x, f)) return;
        try t.fields.append(t.a, f);
    }
    fn addMethod(t: *Tables, m: MethodRef) !void {
        try t.addType(m.class);
        try t.addString(m.name);
        try t.addProto(m.ret, m.params);
        for (t.methods.items) |x| if (methodEql(x, m)) return;
        try t.methods.append(t.a, m);
    }

    fn stringIdx(t: *const Tables, s: []const u8) u32 {
        for (t.strings.items, 0..) |x, i| if (std.mem.eql(u8, x, s)) return @intCast(i);
        unreachable;
    }
    fn typeIdx(t: *const Tables, d: []const u8) u32 {
        for (t.types.items, 0..) |x, i| if (std.mem.eql(u8, x, d)) return @intCast(i);
        unreachable;
    }
    fn protoIdx(t: *const Tables, ret: []const u8, params: []const []const u8) u32 {
        for (t.protos.items, 0..) |x, i| if (protoEql(x, .{ .ret = ret, .params = params })) return @intCast(i);
        unreachable;
    }
    fn fieldIdx(t: *const Tables, f: FieldRef) u32 {
        for (t.fields.items, 0..) |x, i| if (fieldEql(x, f)) return @intCast(i);
        unreachable;
    }
    fn methodIdx(t: *const Tables, m: MethodRef) u32 {
        for (t.methods.items, 0..) |x, i| if (methodEql(x, m)) return @intCast(i);
        unreachable;
    }

    /// Sorts each table in the order of the format. The strings are
    /// ASCII here, so the order of the bytes is the order of the code points.
    fn sort(t: *Tables) void {
        sorting.stable([]const u8, t.strings.items, {}, lessBytes);
        sorting.stable([]const u8, t.types.items, t, lessType);
        sorting.stable(Proto, t.protos.items, t, lessProto);
        sorting.stable(FieldRef, t.fields.items, t, lessField);
        sorting.stable(MethodRef, t.methods.items, t, lessMethod);
    }
};

fn lessBytes(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.order(u8, x, y) == .lt;
}
fn lessType(t: *Tables, x: []const u8, y: []const u8) bool {
    return t.stringIdx(x) < t.stringIdx(y);
}
fn lessProto(t: *Tables, x: Proto, y: Proto) bool {
    const rx = t.typeIdx(x.ret);
    const ry = t.typeIdx(y.ret);
    if (rx != ry) return rx < ry;
    const n = @min(x.params.len, y.params.len);
    for (x.params[0..n], y.params[0..n]) |px, py| {
        const a = t.typeIdx(px);
        const b = t.typeIdx(py);
        if (a != b) return a < b;
    }
    return x.params.len < y.params.len;
}
fn lessField(t: *Tables, x: FieldRef, y: FieldRef) bool {
    const cx = t.typeIdx(x.class);
    const cy = t.typeIdx(y.class);
    if (cx != cy) return cx < cy;
    const nx = t.stringIdx(x.name);
    const ny = t.stringIdx(y.name);
    if (nx != ny) return nx < ny;
    return t.typeIdx(x.type) < t.typeIdx(y.type);
}
fn lessMethod(t: *Tables, x: MethodRef, y: MethodRef) bool {
    const cx = t.typeIdx(x.class);
    const cy = t.typeIdx(y.class);
    if (cx != cy) return cx < cy;
    const nx = t.stringIdx(x.name);
    const ny = t.stringIdx(y.name);
    if (nx != ny) return nx < ny;
    return t.protoIdx(x.ret, x.params) < t.protoIdx(y.ret, y.params);
}

fn protoEql(x: Proto, y: Proto) bool {
    if (!std.mem.eql(u8, x.ret, y.ret) or x.params.len != y.params.len) return false;
    for (x.params, y.params) |a, b| if (!std.mem.eql(u8, a, b)) return false;
    return true;
}
fn fieldEql(x: FieldRef, y: FieldRef) bool {
    return std.mem.eql(u8, x.class, y.class) and std.mem.eql(u8, x.name, y.name) and std.mem.eql(u8, x.type, y.type);
}
fn methodEql(x: MethodRef, y: MethodRef) bool {
    return std.mem.eql(u8, x.class, y.class) and std.mem.eql(u8, x.name, y.name) and protoEql(.{ .ret = x.ret, .params = x.params }, .{ .ret = y.ret, .params = y.params });
}

/// The short form of a prototype: one letter for the return type and for
/// each parameter, with L for each reference type.
fn shorty(a: Allocator, ret: []const u8, params: []const []const u8) ![]const u8 {
    const s = try a.alloc(u8, 1 + params.len);
    s[0] = shortOf(ret);
    for (params, 1..) |p, i| s[i] = shortOf(p);
    return s;
}
fn shortOf(d: []const u8) u8 {
    return if (d[0] == '[' or d[0] == 'L') 'L' else d[0];
}

/// The classes of the code, for the tables.
fn collect(t: *Tables, classes: []const ClassDef) !void {
    for (classes) |c| {
        try t.addType(c.name);
        try t.addType(c.super);
        for (c.interfaces) |i| try t.addType(i);
        for (c.fields) |f| try t.addField(.{ .class = c.name, .name = f.name, .type = f.type });
        for (c.methods) |m| {
            try t.addMethod(.{ .class = c.name, .name = m.name, .ret = m.ret, .params = m.params });
            const code = m.code orelse continue;
            for (code.insns) |in| switch (in) {
                .invoke_direct, .invoke_super => |x| try t.addMethod(x.m),
                .invoke_static_range => |x| try t.addMethod(x.m),
                .invoke_virtual_range => |x| try t.addMethod(x.m),
                .iget_wide => |x| try t.addField(x.f),
                .iput_wide => |x| try t.addField(x.f),
                .check_cast => |x| try t.addType(x.type),
                else => {},
            };
        }
    }
}

/// The 16-bit units of the code of a method.
fn encode(t: *const Tables, a: Allocator, insns: []const Insn) ![]u16 {
    var out: std.ArrayList(u16) = .empty;
    for (insns) |in| switch (in) {
        .invoke_direct, .invoke_super => |x| {
            const op: u16 = if (in == .invoke_super) 0x6f else 0x70;
            const r = x.regs;
            if (r.len > 5) return error.TooMany;
            var g: [5]u16 = @splat(0);
            for (r, 0..) |v, i| g[i] = v;
            try out.appendSlice(a, &.{
                op | (@as(u16, @intCast(r.len)) << 12) | (g[4] << 8),
                @intCast(t.methodIdx(x.m)),
                g[0] | (g[1] << 4) | (g[2] << 8) | (g[3] << 12),
            });
        },
        .invoke_static_range => |x| try out.appendSlice(a, &.{ 0x77 | (@as(u16, x.count) << 8), @intCast(t.methodIdx(x.m)), x.first }),
        .invoke_virtual_range => |x| try out.appendSlice(a, &.{ 0x74 | (@as(u16, x.count) << 8), @intCast(t.methodIdx(x.m)), x.first }),
        .iget_wide => |x| try out.appendSlice(a, &.{ 0x53 | (@as(u16, x.b) << 12) | (@as(u16, x.a) << 8), @intCast(t.fieldIdx(x.f)) }),
        .iput_wide => |x| try out.appendSlice(a, &.{ 0x5a | (@as(u16, x.b) << 12) | (@as(u16, x.a) << 8), @intCast(t.fieldIdx(x.f)) }),
        .const4 => |x| try out.append(a, 0x12 | (@as(u16, @as(u4, @bitCast(x.v))) << 12) | (@as(u16, x.a) << 8)),
        .const16 => |x| try out.appendSlice(a, &.{ 0x13 | (@as(u16, x.a) << 8), @bitCast(x.v) }),
        .const_wide16 => |x| try out.appendSlice(a, &.{ 0x16 | (@as(u16, x.a) << 8), @bitCast(x.v) }),
        .move_from16 => |x| try out.appendSlice(a, &.{ 0x02 | (@as(u16, x.a) << 8), x.b }),
        .move_wide_from16 => |x| try out.appendSlice(a, &.{ 0x05 | (@as(u16, x.a) << 8), x.b }),
        .move_object_from16 => |x| try out.appendSlice(a, &.{ 0x08 | (@as(u16, x.a) << 8), x.b }),
        .move_result => |r| try out.append(a, 0x0a | (@as(u16, r) << 8)),
        .move_result_wide => |r| try out.append(a, 0x0b | (@as(u16, r) << 8)),
        .move_result_object => |r| try out.append(a, 0x0c | (@as(u16, r) << 8)),
        .int_to_long => |x| try out.append(a, 0x81 | (@as(u16, x.b) << 12) | (@as(u16, x.a) << 8)),
        .long_to_int => |x| try out.append(a, 0x84 | (@as(u16, x.b) << 12) | (@as(u16, x.a) << 8)),
        .check_cast => |x| try out.appendSlice(a, &.{ 0x1f | (@as(u16, x.a) << 8), @intCast(t.typeIdx(x.type)) }),
        .return_void => try out.append(a, 0x0e),
        .@"return" => |r| try out.append(a, 0x0f | (@as(u16, r) << 8)),
        .return_wide => |r| try out.append(a, 0x10 | (@as(u16, r) << 8)),
        .return_object => |r| try out.append(a, 0x11 | (@as(u16, r) << 8)),
    };
    return out.toOwnedSlice(a);
}

fn uleb(out: *std.ArrayList(u8), a: Allocator, v: u32) !void {
    var x = v;
    while (true) {
        const b: u8 = @truncate(x & 0x7f);
        x >>= 7;
        if (x == 0) return out.append(a, b);
        try out.append(a, b | 0x80);
    }
}

fn put32(buf: []u8, at: usize, v: u32) void {
    std.mem.writeInt(u32, buf[at..][0..4], v, .little);
}

fn alignTo(out: *std.ArrayList(u8), a: Allocator, n: usize) !void {
    while (out.items.len % n != 0) try out.append(a, 0);
}

/// The bytes of a dex file with the classes.
pub fn write(gpa: Allocator, classes: []const ClassDef) Error![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var t: Tables = .{ .a = a };
    try collect(&t, classes);
    t.sort();
    if (t.methods.items.len > 0xffff or t.fields.items.len > 0xffff or t.types.items.len > 0xffff) return error.TooMany;

    const header_size = 0x70;
    const string_ids_off = header_size;
    const type_ids_off = string_ids_off + 4 * t.strings.items.len;
    const proto_ids_off = type_ids_off + 4 * t.types.items.len;
    const field_ids_off = proto_ids_off + 12 * t.protos.items.len;
    const method_ids_off = field_ids_off + 8 * t.fields.items.len;
    const class_defs_off = method_ids_off + 8 * t.methods.items.len;
    const data_off = class_defs_off + 32 * classes.len;

    var out: std.ArrayList(u8) = .empty;
    try out.appendNTimes(a, 0, data_off);

    // The code items, 4-aligned, in the order of the classes and methods.
    const code_off = out.items.len;
    var code_offs: std.ArrayList(u32) = .empty;
    var n_code: u32 = 0;
    for (classes) |c| for (c.methods) |m| {
        const code = m.code orelse {
            try code_offs.append(a, 0);
            continue;
        };
        try alignTo(&out, a, 4);
        try code_offs.append(a, @intCast(out.items.len));
        const units = try encode(&t, a, code.insns);
        var hdr: [16]u8 = undefined;
        std.mem.writeInt(u16, hdr[0..2], code.registers, .little);
        std.mem.writeInt(u16, hdr[2..4], code.ins, .little);
        std.mem.writeInt(u16, hdr[4..6], code.outs, .little);
        std.mem.writeInt(u16, hdr[6..8], 0, .little);
        std.mem.writeInt(u32, hdr[8..12], 0, .little);
        std.mem.writeInt(u32, hdr[12..16], @intCast(units.len), .little);
        try out.appendSlice(a, &hdr);
        for (units) |u| try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u16, u)));
        n_code += 1;
    };

    // The type lists: the parameters of each prototype with parameters,
    // then the interfaces of each class with interfaces.
    try alignTo(&out, a, 4);
    const type_list_off = out.items.len;
    var n_lists: u32 = 0;
    const proto_params_off = try a.alloc(u32, t.protos.items.len);
    for (t.protos.items, 0..) |p, i| {
        proto_params_off[i] = 0;
        if (p.params.len == 0) continue;
        try alignTo(&out, a, 4);
        proto_params_off[i] = @intCast(out.items.len);
        try typeList(&out, a, &t, p.params);
        n_lists += 1;
    }
    const iface_off = try a.alloc(u32, classes.len);
    for (classes, 0..) |c, i| {
        iface_off[i] = 0;
        if (c.interfaces.len == 0) continue;
        try alignTo(&out, a, 4);
        iface_off[i] = @intCast(out.items.len);
        try typeList(&out, a, &t, c.interfaces);
        n_lists += 1;
    }

    // The string data: the length in UTF-16 units, the bytes, and a 0.
    const string_data_off = out.items.len;
    const str_off = try a.alloc(u32, t.strings.items.len);
    for (t.strings.items, 0..) |s, i| {
        str_off[i] = @intCast(out.items.len);
        try uleb(&out, a, @intCast(s.len));
        try out.appendSlice(a, s);
        try out.append(a, 0);
    }

    // The class data: the fields and the methods of each class, each list
    // sorted by index, with the difference of the index to the one before.
    const class_data_off = out.items.len;
    const cdata_off = try a.alloc(u32, classes.len);
    var mi: usize = 0;
    for (classes, 0..) |c, ci| {
        cdata_off[ci] = @intCast(out.items.len);
        const Entry = struct { idx: u32, flags: u32, code: u32 };
        var sfields: std.ArrayList(Entry) = .empty;
        var ifields: std.ArrayList(Entry) = .empty;
        for (c.fields) |f| {
            const e: Entry = .{ .idx = t.fieldIdx(.{ .class = c.name, .name = f.name, .type = f.type }), .flags = f.flags, .code = 0 };
            if (f.flags & acc_static != 0) try sfields.append(a, e) else try ifields.append(a, e);
        }
        var direct: std.ArrayList(Entry) = .empty;
        var virtual: std.ArrayList(Entry) = .empty;
        for (c.methods) |m| {
            const e: Entry = .{ .idx = t.methodIdx(.{ .class = c.name, .name = m.name, .ret = m.ret, .params = m.params }), .flags = m.flags, .code = code_offs.items[mi] };
            mi += 1;
            if (m.flags & (acc_static | acc_private | acc_constructor) != 0) try direct.append(a, e) else try virtual.append(a, e);
        }
        const lists = [_]*std.ArrayList(Entry){ &sfields, &ifields, &direct, &virtual };
        for (lists) |l| {
            sorting.stable(Entry, l.items, {}, struct {
                fn f(_: void, x: Entry, y: Entry) bool {
                    return x.idx < y.idx;
                }
            }.f);
            try uleb(&out, a, @intCast(l.items.len));
        }
        for (lists, 0..) |l, k| {
            var prev: u32 = 0;
            for (l.items) |e| {
                try uleb(&out, a, e.idx - prev);
                prev = e.idx;
                try uleb(&out, a, e.flags);
                if (k >= 2) try uleb(&out, a, e.code);
            }
        }
    }

    // The map of the sections, in the order of their offsets.
    try alignTo(&out, a, 4);
    const map_off = out.items.len;
    const MapItem = struct { type: u16, size: u32, off: usize };
    var map: std.ArrayList(MapItem) = .empty;
    try map.append(a, .{ .type = 0x0000, .size = 1, .off = 0 });
    if (t.strings.items.len > 0) try map.append(a, .{ .type = 0x0001, .size = @intCast(t.strings.items.len), .off = string_ids_off });
    if (t.types.items.len > 0) try map.append(a, .{ .type = 0x0002, .size = @intCast(t.types.items.len), .off = type_ids_off });
    if (t.protos.items.len > 0) try map.append(a, .{ .type = 0x0003, .size = @intCast(t.protos.items.len), .off = proto_ids_off });
    if (t.fields.items.len > 0) try map.append(a, .{ .type = 0x0004, .size = @intCast(t.fields.items.len), .off = field_ids_off });
    if (t.methods.items.len > 0) try map.append(a, .{ .type = 0x0005, .size = @intCast(t.methods.items.len), .off = method_ids_off });
    if (classes.len > 0) try map.append(a, .{ .type = 0x0006, .size = @intCast(classes.len), .off = class_defs_off });
    if (n_code > 0) try map.append(a, .{ .type = 0x2001, .size = n_code, .off = firstCode(code_offs.items, code_off) });
    if (n_lists > 0) try map.append(a, .{ .type = 0x1001, .size = n_lists, .off = firstList(proto_params_off, iface_off, type_list_off) });
    if (t.strings.items.len > 0) try map.append(a, .{ .type = 0x2002, .size = @intCast(t.strings.items.len), .off = string_data_off });
    if (classes.len > 0) try map.append(a, .{ .type = 0x2000, .size = @intCast(classes.len), .off = class_data_off });
    try map.append(a, .{ .type = 0x1000, .size = 1, .off = map_off });
    try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intCast(map.items.len))));
    for (map.items) |m| {
        var b: [12]u8 = undefined;
        std.mem.writeInt(u16, b[0..2], m.type, .little);
        std.mem.writeInt(u16, b[2..4], 0, .little);
        std.mem.writeInt(u32, b[4..8], m.size, .little);
        std.mem.writeInt(u32, b[8..12], @intCast(m.off), .little);
        try out.appendSlice(a, &b);
    }

    const buf = out.items;
    // The id tables.
    for (str_off, 0..) |o, i| put32(buf, string_ids_off + 4 * i, o);
    for (t.types.items, 0..) |d, i| put32(buf, type_ids_off + 4 * i, t.stringIdx(d));
    for (t.protos.items, 0..) |p, i| {
        const at = proto_ids_off + 12 * i;
        put32(buf, at, t.stringIdx(try shorty(a, p.ret, p.params)));
        put32(buf, at + 4, t.typeIdx(p.ret));
        put32(buf, at + 8, proto_params_off[i]);
    }
    for (t.fields.items, 0..) |f, i| {
        const at = field_ids_off + 8 * i;
        std.mem.writeInt(u16, buf[at..][0..2], @intCast(t.typeIdx(f.class)), .little);
        std.mem.writeInt(u16, buf[at + 2 ..][0..2], @intCast(t.typeIdx(f.type)), .little);
        put32(buf, at + 4, t.stringIdx(f.name));
    }
    for (t.methods.items, 0..) |m, i| {
        const at = method_ids_off + 8 * i;
        std.mem.writeInt(u16, buf[at..][0..2], @intCast(t.typeIdx(m.class)), .little);
        std.mem.writeInt(u16, buf[at + 2 ..][0..2], @intCast(t.protoIdx(m.ret, m.params)), .little);
        put32(buf, at + 4, t.stringIdx(m.name));
    }
    const no_index: u32 = 0xffffffff;
    for (classes, 0..) |c, i| {
        const at = class_defs_off + 32 * i;
        put32(buf, at, t.typeIdx(c.name));
        put32(buf, at + 4, c.flags);
        put32(buf, at + 8, t.typeIdx(c.super));
        put32(buf, at + 12, iface_off[i]);
        put32(buf, at + 16, no_index);
        put32(buf, at + 20, 0);
        put32(buf, at + 24, cdata_off[i]);
        put32(buf, at + 28, 0);
    }

    // The header.
    @memcpy(buf[0..8], "dex\n035\x00");
    put32(buf, 32, @intCast(buf.len));
    put32(buf, 36, header_size);
    put32(buf, 40, 0x12345678);
    put32(buf, 52, @intCast(map_off));
    const counts = [_][2]usize{
        .{ t.strings.items.len, string_ids_off },
        .{ t.types.items.len, type_ids_off },
        .{ t.protos.items.len, proto_ids_off },
        .{ t.fields.items.len, field_ids_off },
        .{ t.methods.items.len, method_ids_off },
        .{ classes.len, class_defs_off },
    };
    for (counts, 0..) |c, i| {
        put32(buf, 56 + 8 * i, @intCast(c[0]));
        put32(buf, 60 + 8 * i, if (c[0] == 0) 0 else @intCast(c[1]));
    }
    put32(buf, 104, @intCast(buf.len - data_off));
    put32(buf, 108, @intCast(data_off));
    var sha: [20]u8 = undefined;
    std.crypto.hash.Sha1.hash(buf[32..], &sha, .{});
    @memcpy(buf[12..32], &sha);
    put32(buf, 8, std.hash.Adler32.hash(buf[12..]));
    return gpa.dupe(u8, buf);
}

fn typeList(out: *std.ArrayList(u8), a: Allocator, t: *const Tables, types: []const []const u8) !void {
    try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intCast(types.len))));
    for (types) |d| try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u16, @intCast(t.typeIdx(d)))));
}

fn firstCode(offs: []const u32, fallback: usize) usize {
    for (offs) |o| if (o != 0) return o;
    return fallback;
}

fn firstList(a: []const u32, b: []const u32, fallback: usize) usize {
    var best: usize = std.math.maxInt(usize);
    for (a) |o| if (o != 0) {
        best = @min(best, o);
    };
    for (b) |o| if (o != 0) {
        best = @min(best, o);
    };
    return if (best == std.math.maxInt(usize)) fallback else best;
}

const testing = std.testing;

test "dex: the header, the tables, and the checksums of a class" {
    const a = testing.allocator;
    const cls = [_]ClassDef{.{
        .name = "Lorg/ztk/T;",
        .interfaces = &.{"Ljava/lang/Runnable;"},
        .fields = &.{.{ .name = "id", .type = "J", .flags = acc_private | acc_final }},
        .methods = &.{
            .{ .name = "<init>", .ret = "V", .params = &.{"J"}, .flags = acc_public | acc_constructor, .code = .{ .registers = 3, .ins = 3, .outs = 1, .insns = &.{
                .{ .invoke_direct = .{ .m = .{ .class = "Ljava/lang/Object;", .name = "<init>", .ret = "V" }, .regs = &.{0} } },
                .{ .iput_wide = .{ .a = 1, .b = 0, .f = .{ .class = "Lorg/ztk/T;", .name = "id", .type = "J" } } },
                .return_void,
            } } },
            .{ .name = "run", .ret = "V", .flags = acc_public, .code = .{ .registers = 3, .ins = 1, .outs = 2, .insns = &.{
                .{ .iget_wide = .{ .a = 0, .b = 2, .f = .{ .class = "Lorg/ztk/T;", .name = "id", .type = "J" } } },
                .{ .invoke_static_range = .{ .m = .{ .class = "Lorg/ztk/T;", .name = "fire", .ret = "V", .params = &.{"J"} }, .first = 0, .count = 2 } },
                .return_void,
            } } },
            .{ .name = "fire", .ret = "V", .params = &.{"J"}, .flags = acc_public | acc_static | acc_native },
        },
    }};
    const d = try write(a, &cls);
    defer a.free(d);
    try testing.expectEqualStrings("dex\n035\x00", d[0..8]);
    try testing.expectEqual(@as(u32, @intCast(d.len)), std.mem.readInt(u32, d[32..36], .little));
    try testing.expectEqual(@as(u32, 0x12345678), std.mem.readInt(u32, d[40..44], .little));
    try testing.expectEqual(std.hash.Adler32.hash(d[12..]), std.mem.readInt(u32, d[8..12], .little));
    // The strings are sorted, and each type id points at its descriptor.
    const n_str = std.mem.readInt(u32, d[56..60], .little);
    const str_ids = std.mem.readInt(u32, d[60..64], .little);
    var prev: []const u8 = "";
    for (0..n_str) |i| {
        const off = std.mem.readInt(u32, d[str_ids + 4 * i ..][0..4], .little);
        const len = d[off];
        const s = d[off + 1 .. off + 1 + len];
        try testing.expect(std.mem.order(u8, prev, s) == .lt);
        prev = s;
    }
    // Three methods of the class and two of other classes.
    try testing.expectEqual(@as(u32, 4), std.mem.readInt(u32, d[88..92], .little));
    try testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, d[96..100], .little));
}
