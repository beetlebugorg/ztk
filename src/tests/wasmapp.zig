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

test "wasm app: a module of a URL runs with no capability and without the host commands" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const wasmapp = @import("../wasmapp.zig");
    // The runner gives the bytes of the download. The interpreter of the
    // test has no capability, as the runner gives none for a URL.
    const bytes = try std.Io.Dir.cwd().readFileAlloc(t.io, "tests/wasm/hello.wasm", t.allocator, .limited(1 << 20));
    defer t.allocator.free(bytes);
    wasmapp.remote = bytes;
    defer wasmapp.remote = null;
    try t.expectEqual(@as(u32, 0), h.it.capabilities);
    _ = try h.eval("ztk::wasm::run -remote; update");
    // The app works: the click reads the entry and writes the label.
    _ = try h.eval("[ztk::wasm::widget name] insert end Tk; [ztk::wasm::widget greet] invoke; update");
    try t.expectEqualStrings("Hello, Tk, from Go!", try h.eval("[ztk::wasm::widget msg] cget -text"));
    // No command that reaches outside the window is left, for the import
    // `call` and for a script of a widget.
    try t.expectEqualStrings("", try h.eval(
        \\set left {}
        \\foreach c {send interp package zipfs source open file exec socket glob cd pwd encoding clock
        \\    tk_getOpenFile tk_getSaveFile tk_chooseDirectory
        \\    ztk::hotkey ztk::tray ztk::recent ztk::taskbar ztk::dnd ztk::toast ztk::terminal
        \\    ztk::inject ztk::snapshot ztk::debug} {
        \\    if {[llength [info commands $c]]} { lappend left $c }
        \\}
        \\set left
    ));
    try t.expectEqualStrings("", try h.eval("concat [info commands ::ztk::mac::*] [info commands ::ztk::win::*]"));
    try t.expectEqualStrings("invalid command name \"interp\"", try h.evalError("ztk::wasm::tk::call {interp create}"));
    // The clipboard is the store of the app, and the memory has a limit.
    try t.expect(h.app.sandboxed);
    _ = try h.eval("clipboard clear; clipboard append secret");
    try t.expectEqualStrings("secret", try h.eval("clipboard get"));
    try t.expect(h.it.mem_limit <= wasmapp.remote_mem_limit);
    try t.expectEqualStrings("", h.err.items);
}

test "wasm app: run -remote with no module of a URL is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("ztk::wasm::run -remote: the program has no module of a URL", try h.evalError("ztk::wasm::run -remote"));
}
