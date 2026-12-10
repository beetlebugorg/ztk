//! The engine of `ztk::webview` in the web build (ztk#1809): an iframe
//! of the page over the canvas, at the place of the content box of the
//! widget.
//!
//! Each call of the widget is one call of the import `ztk_webview` with
//! an operation, the id of the view, and up to two texts. `web/ztk.js`
//! makes the iframe, loads the page, and runs the scripts. A page of
//! `-html` is the `srcdoc` of a sandboxed iframe with no
//! `allow-same-origin`, so its origin is opaque and it cannot reach the
//! page of the app; the bridge script (`bridge.js`) is its first script.
//! The bridge sends each message with `postMessage` to the parent, and
//! the parent sends each script of Tcl to the iframe the same way. A page
//! of `-url` from another origin keeps its own origin and gets no bridge
//! script.
//!
//! The iframe gets its own pointer and keys, so the input functions are
//! empty, and the engine draws no frame. `web/ztk.js` asks after each
//! frame for the place of each view (`places` of `widget.zig`), and the
//! messages of the iframes come back through the export
//! `ztk_webview_post` of `src/web.zig` into `hub.zig`.
//!
//! The browser cannot hold a navigation for a decision of Tcl, so
//! `-navigate` sees no request here.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");

pub const supported = builtin.cpu.arch.isWasm() and builtin.os.tag == .freestanding;

/// The operations of the import `ztk_webview`. `web/ztk.js` has the same numbers.
pub const Op = enum(u32) { create, destroy, load, html, run, back, forward, reload, stop };

extern "env" fn ztk_webview(op: Op, id: u32, a: [*]const u8, a_len: usize, b: [*]const u8, b_len: usize) void;

fn call(op: Op, id: u32, a: []const u8, b: []const u8) void {
    ztk_webview(op, id, a.ptr, a.len, b.ptr, b.len);
}

pub fn reason() []const u8 {
    return "no web view in this build";
}

pub fn name() []const u8 {
    return "iframe";
}

pub fn open() error{Unavailable}!void {}

pub const View = struct { id: u32 };
pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
};
pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

/// The views live on the wasm allocator, as the hub does.
const gpa = std.heap.wasm_allocator;

pub fn create(id: u32, o: Options) !*View {
    const v = try gpa.create(View);
    v.* = .{ .id = id };
    call(.create, id, o.bridge, "");
    return v;
}

pub fn destroy(v: *View) void {
    call(.destroy, v.id, "", "");
    gpa.destroy(v);
}

pub fn load(v: *View, url: []const u8) void {
    call(.load, v.id, url, "");
}

pub fn html(v: *View, text: []const u8, base: []const u8) void {
    call(.html, v.id, text, base);
}

pub fn run(v: *View, js: []const u8) void {
    call(.run, v.id, js, "");
}

pub fn back(v: *View) void {
    call(.back, v.id, "", "");
}

pub fn forward(v: *View) void {
    call(.forward, v.id, "", "");
}

pub fn reload(v: *View) void {
    call(.reload, v.id, "", "");
}

pub fn stop(v: *View) void {
    call(.stop, v.id, "", "");
}

pub fn resize(_: *View, _: u32, _: u32, _: f32) void {}
pub fn setIntercept(_: *View, _: bool) void {}
pub fn setDevtools(_: *View, _: bool) void {}
pub fn decide(_: *View, _: u64, _: bool) void {}
pub fn pointer(_: *View, _: PointerKind, _: f32, _: f32, _: u8, _: u8, _: Mods) void {}
pub fn scroll(_: *View, _: f32, _: f32, _: f32, _: f32, _: Mods) void {}
pub fn key(_: *View, _: bool, _: u32, _: []const u8, _: Mods) void {}
pub fn focus(_: *View, _: bool) void {}
pub fn takeFrame(_: *View, _: *std.ArrayListUnmanaged(u8), _: std.mem.Allocator) ?[2]u32 {
    return null;
}
