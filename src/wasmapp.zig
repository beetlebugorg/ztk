//! WebAssembly apps: `ztk::wasm::run FILE` runs a module that uses the
//! interface `tk` (src/library/wasm/tk.wit) as a ztk app.
//!
//! The host side of the interface is Tcl over the engine `ztcl::wasm`:
//! `host.tcl` loads the module and routes its events, `glue.tcl` has one
//! proc for each import (written by tools/wasm-tk-gen.py from tk.wit),
//! and `tk.tcl` has each function over the commands of Tk. The three
//! files are in the program. The first call of `ztk::wasm::run` reads
//! them, so an app with no module pays no start time for them. The
//! command then calls `ztk::wasm::start FILE`, which gives the module
//! its imports and calls its export `app_init`.
//!
//! `ztk FILE.wasm` runs the script of `launch_script`: this command with
//! the file of the command line.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

const scripts = [_][]const u8{
    @embedFile("library/wasm/host.tcl"),
    @embedFile("library/wasm/glue.tcl"),
    @embedFile("library/wasm/tk.tcl"),
};

/// The script of `ztk FILE.wasm`: `argv0` is the file.
pub const launch_script = "ztk::wasm::run $argv0\n";

/// True for a path of a WebAssembly module, by its extension.
pub fn isModule(path: []const u8) bool {
    return std.ascii.endsWithIgnoreCase(path, ".wasm");
}

/// `ztk::wasm::run FILE`.
pub fn cmdRun(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("ztk::wasm::run file");
    if (it.findCommand("ztk::wasm::start") == null) {
        for (scripts) |text| _ = try it.eval(text);
    }
    return it.callWords(&.{ .{ .str = "ztk::wasm::start" }, argv[1] });
}

test "isModule reads the extension" {
    try std.testing.expect(isModule("app.wasm") and isModule("/a/b/App.WASM"));
    try std.testing.expect(!isModule("app.tcl") and !isModule("wasm") and !isModule("app.wasm.tcl"));
}
