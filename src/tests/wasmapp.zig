//! Tests of `ztk::wasm::run`: a WebAssembly module with the interface
//! `tk` runs as an app, its widgets are widgets of Tk, and an event of a
//! widget calls the module.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "wasm app: the hello module makes its widgets and answers a click" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The module is a file: the test reads it from the folder of the repository.
    const ztcl = @import("ztcl");
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setRoot(&h.it, ".");
    try t.expectEqualStrings("wrong # args: should be \"ztk::wasm::run file\"", try h.evalError("ztk::wasm::run"));
    _ = try h.eval("ztk::wasm::run tests/wasm/hello.wasm; update");
    // The module made a label, an entry, and a button, with the names of set-id.
    try t.expectEqualStrings("Label Entry Button", try h.eval("list [winfo class [ztk::wasm::widget msg]] [winfo class [ztk::wasm::widget name]] [winfo class [ztk::wasm::widget greet]]"));
    try t.expectEqualStrings("Type a name.", try h.eval("[ztk::wasm::widget msg] cget -text"));
    try t.expectEqualStrings("Hello from Go", try h.eval("wm title ."));
    // A click of the button calls the module, which reads the entry and
    // writes the label.
    _ = try h.eval("[ztk::wasm::widget name] insert end Tk; [ztk::wasm::widget greet] invoke; update");
    try t.expectEqualStrings("Hello, Tk, from Go!", try h.eval("[ztk::wasm::widget msg] cget -text"));
    try t.expectEqualStrings("", h.err.items);
}
