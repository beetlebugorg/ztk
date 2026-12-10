//! `ztk::scene`: a canvas for a scene that stays cheap: a backdrop that
//! becomes one image, and animations with a frame rate, an end, and a
//! budget (docs/commands/scene.md). The command is Tcl in
//! `library/scene.tcl`; this file loads it at the first call in each
//! interpreter and gives it the words of the call.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

const library = @embedFile("library/scene.tcl");

pub fn cmdScene(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const loaded = try it.eval("namespace exists ::ztk::priv::scene");
    if (!std.mem.eql(u8, try it.str(loaded), "1")) _ = try it.eval(library);
    const words = try it.alloc().alloc(Value, argv.len);
    words[0] = .{ .str = "::ztk::priv::scene::cmd" };
    @memcpy(words[1..], argv[1..]);
    return it.callWords(words);
}
