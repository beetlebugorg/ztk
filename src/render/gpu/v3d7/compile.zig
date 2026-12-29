//! Compiles one primitive of prim.glsl with Mesa on a Raspberry Pi 5 and
//! draws one box with it. `make-programs.py` runs it and reads what Mesa
//! prints. It loads the EGL library of the system at its start, so it needs
//! no header and no library to build.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const Pointer = ?*anyopaque;
const Text = [*:0]const u8;
extern "c" fn dlopen(name: Text, flags: c_int) Pointer;
extern "c" fn dlsym(lib: Pointer, name: Text) Pointer;
extern "c" fn fopen(name: Text, mode: Text) Pointer;
extern "c" fn fread(to: [*]u8, size: usize, n: usize, f: Pointer) usize;
extern "c" fn exit(code: c_int) noreturn;

var find: *const fn (Text) callconv(.c) Pointer = undefined;

fn fail(comptime f: []const u8, a: anytype) noreturn {
    std.debug.print("ERROR " ++ f ++ "\n", a);
    exit(1);
}
/// Calls the function NAME of EGL or GL with ARGS. Each argument has its C
/// type already.
fn call(comptime R: type, name: Text, args: anytype) R {
    const p = find(name) orelse fail("no {s}", .{name});
    const F = switch (args.len) {
        0 => fn () callconv(.c) R,
        1 => fn (@TypeOf(args[0])) callconv(.c) R,
        2 => fn (@TypeOf(args[0]), @TypeOf(args[1])) callconv(.c) R,
        3 => fn (@TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2])) callconv(.c) R,
        4 => fn (@TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3])) callconv(.c) R,
        5 => fn (@TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3]), @TypeOf(args[4])) callconv(.c) R,
        6 => fn (@TypeOf(args[0]), @TypeOf(args[1]), @TypeOf(args[2]), @TypeOf(args[3]), @TypeOf(args[4]), @TypeOf(args[5])) callconv(.c) R,
        else => comptime unreachable,
    };
    return @call(.auto, @as(*const F, @ptrCast(@alignCast(p))), args);
}
fn e(v: u32) u32 {
    return v;
}
fn n(v: i32) i32 {
    return v;
}

fn shader(kind: u32, s: Text) u32 {
    const x = call(u32, "glCreateShader", .{kind});
    call(void, "glShaderSource", .{ x, n(1), @as([*]const Text, &.{s}), @as(?[*]const i32, null) });
    call(void, "glCompileShader", .{x});
    var ok: i32 = 0;
    call(void, "glGetShaderiv", .{ x, e(0x8b81), &ok });
    if (ok == 0) {
        var b: [2000:0]u8 = @splat(0);
        call(void, "glGetShaderInfoLog", .{ x, n(b.len), @as(?*i32, null), @as([*]u8, &b) });
        fail("{s}", .{std.mem.sliceTo(&b, 0)});
    }
    return x;
}

pub export fn main(count: c_int, args: [*]const Text) c_int {
    if (count != 3) fail("compile FILE KIND", .{});
    var body: [20000]u8 = undefined;
    const len = fread(&body, 1, body.len, fopen(args[1], "r") orelse fail("no {s}", .{args[1]}));
    if (len == body.len) fail("{s} is too long", .{args[1]});
    var text: [21000]u8 = undefined;
    const source = std.fmt.bufPrintSentinel(&text, "#version 310 es\n#extension GL_EXT_shader_framebuffer_fetch : require\n#define {s}\n{s}", .{ args[2], body[0..len] }, 0) catch fail("too long", .{});

    const lib = dlopen("libEGL.so.1", 2) orelse fail("no libEGL.so.1", .{});
    find = @ptrCast(@alignCast(dlsym(lib, "eglGetProcAddress") orelse fail("no eglGetProcAddress", .{})));
    // The surfaceless platform of Mesa: a context with no window.
    const none: Pointer = null;
    const d = call(Pointer, "eglGetPlatformDisplayEXT", .{ e(0x31dd), none, none });
    if (call(u32, "eglInitialize", .{ d, none, none }) == 0) fail("no display", .{});
    _ = call(u32, "eglBindAPI", .{e(0x30a0)});
    const want = [_]i32{ 0x3098, 3, 0x3038 };
    const context = call(Pointer, "eglCreateContext", .{ d, none, none, @as([*]const i32, &want) });
    if (call(u32, "eglMakeCurrent", .{ d, none, none, context }) == 0) fail("no context", .{});

    // The picture: 128 x 128, RGBA8UI.
    var t: u32 = 0;
    call(void, "glGenTextures", .{ n(1), &t });
    call(void, "glBindTexture", .{ e(0x0de1), t });
    call(void, "glTexStorage2D", .{ e(0x0de1), n(1), e(0x8d7c), n(128), n(128) });
    var b: u32 = 0;
    call(void, "glGenFramebuffers", .{ n(1), &b });
    call(void, "glBindFramebuffer", .{ e(0x8d40), b });
    call(void, "glFramebufferTexture2D", .{ e(0x8d40), e(0x8ce0), e(0x0de1), t, n(0) });
    call(void, "glViewport", .{ n(0), n(0), n(128), n(128) });
    // The shader storage buffer.
    var m: u32 = 0;
    call(void, "glGenBuffers", .{ n(1), &m });
    call(void, "glBindBufferBase", .{ e(0x90d2), e(0), m });
    call(void, "glBufferData", .{ e(0x90d2), @as(isize, 1 << 16), none, e(0x88e4) });

    const p = call(u32, "glCreateProgram", .{});
    call(void, "glAttachShader", .{ p, shader(0x8b31, "#version 310 es\nin vec2 p;void main(){gl_Position=vec4(p,0,1);}") });
    call(void, "glAttachShader", .{ p, shader(0x8b30, source.ptr) });
    call(void, "glLinkProgram", .{p});
    call(void, "glUseProgram", .{p});
    const u: [26]u32 = @splat(1);
    call(void, "glUniform1uiv", .{ call(i32, "glGetUniformLocation", .{ p, @as(Text, "u") }), n(u.len), @as([*]const u32, &u) });
    const back = [_]u32{ 0x11, 0x22, 0x33, 0x44 };
    call(void, "glClearBufferuiv", .{ e(0x1800), n(0), @as([*]const u32, &back) });
    const q = [_]f32{ -0.5, -0.5, 0.5, -0.5, -0.5, 0.5, 0.5, 0.5 };
    call(void, "glEnableVertexAttribArray", .{e(0)});
    call(void, "glVertexAttribPointer", .{ e(0), n(2), e(0x1406), @as(u8, 0), n(0), @as([*]const f32, &q) });
    call(void, "glDrawArrays", .{ e(5), n(0), n(4) });
    call(void, "glFinish", .{});
    if (call(u32, "glGetError", .{}) != 0) fail("gl", .{});
    return 0;
}
