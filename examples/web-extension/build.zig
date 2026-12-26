//! A package that depends on ztk and adds a native command to the web
//! build: `zig build` writes zig-out/web/ztk.wasm with `demo::twice`,
//! and `ztk.js`, `webgpu.js`, and the fonts. `-Dnone` builds the module
//! with no extensions, the same file as `zig build wasm` of ztk.
//!
//! `zig build android -Dtarget=x86_64-linux-android` (or aarch64) writes
//! the runtime of an Android app with the same command, and more in
//! src/android.zig with C code, as
//! zig-out/lib/ztk/runtime/TARGET/libztk.so, for `ztk bundle --runner`.
//! With `-Dnone` it is the runtime of `zig build android` of ztk.
//! `-Dsplit` writes the module in parts, with the folder parts/.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn build(b: *std.Build) void {
    const none = b.option(bool, "none", "Build with no extensions") orelse false;
    const dep = b.dependency("ztk", .{});
    const web = ztk.webBase(dep.builder, .{});
    const ext = b.createModule(.{
        .root_source_file = b.path("src/demo.zig"),
        .target = web.target,
        .optimize = web.optimize,
        .imports = &.{.{ .name = "ztcl", .module = web.ztcl }},
    });
    const opts: ztk.WasmOptions = .{ .extensions = if (none) null else ext };
    if (b.option(bool, "split", "Write the module in parts") orelse false) {
        b.getInstallStep().dependOn(&b.addInstallDirectory(.{ .source_dir = ztk.webSplit(b, web, opts), .install_dir = .prefix, .install_subdir = "web" }).step);
        return;
    }
    const wasm = ztk.webWasm(b, web, opts);
    b.getInstallStep().dependOn(ztk.installWeb(b, web, wasm, "web"));

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const android_step = b.step("android", "The runtime of an Android app with demo::twice (-Dtarget=aarch64-linux-android or x86_64-linux-android)");
    if (!target.result.abi.isAndroid()) {
        android_step.dependOn(&b.addFail("zig build android needs -Dtarget=aarch64-linux-android or -Dtarget=x86_64-linux-android").step);
        return;
    }
    const android = ztk.androidBase(b.dependency("ztk", .{ .target = target, .optimize = optimize }));
    // demo::twice of the web, and demo::format with C code that calls the
    // C library of the NDK, which androidRuntime links.
    const native = b.createModule(.{
        .root_source_file = b.path("src/android.zig"),
        .target = android.target,
        .optimize = android.optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "ztcl", .module = android.ztcl }},
    });
    native.addCSourceFile(.{ .file = b.path("src/format.c") });
    const lib = ztk.androidRuntime(b, android, .{ .extensions = if (none) null else native });
    android_step.dependOn(ztk.installAndroid(b, android, lib));
}
