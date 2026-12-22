//! The parts of the web build that load at their first use (ztk#845).
//! tools/wasm-split.zig moves the code and the data of a part out of
//! ztk.wasm, and the page loads its file when the module asks for it.
//! The command that starts a part asks first, so a call that cannot wait
//! gives an error of Tcl. A native build has each part in the program and
//! no loader.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");
const App = @import("app.zig").App;

/// The parts, in the order of tools/wasm-parts.txt.
pub const Part = enum(u32) { terminal = 0 };

/// Loads a part, or returns at once when the module has it.
pub const Loader = *const fn (Part) error{PartNotLoaded}!void;

/// COMMAND, after its part is there.
pub fn command(comptime part: Part, comptime inner: ztcl.interp.NativeFn) ztcl.interp.NativeFn {
    return struct {
        fn call(it: *ztcl.Interp, argv: []const ztcl.Value, site: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
            if (App.of(it).part_loader) |load| load(part) catch
                return it.fail("the part \"" ++ @tagName(part) ++ "\" of ztk.wasm has not loaded: call it from evalAsync or from an event", .{});
            return @call(.never_inline, inner, .{ it, argv, site });
        }
    }.call;
}
