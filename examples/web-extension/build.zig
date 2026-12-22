//! A package that depends on ztk and adds a native command to the web
//! build: `zig build` writes zig-out/web/ztk.wasm with `demo::twice`,
//! and `ztk.js`, `webgpu.js`, and the fonts. `-Dnone` builds the module
//! with no extensions, the same file as `zig build wasm` of ztk.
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
}
