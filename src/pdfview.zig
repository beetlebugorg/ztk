//! `ztk::pdfview pathName ?-option value ...?`: the viewer of the pages
//! of a PDF document (`src/library/pdfview.tcl`). The first call
//! evaluates the script of the library, then each call gives its words
//! to `::ztk::priv::pdfview::create`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

const library = @embedFile("library/pdfview.tcl");
const create = "::ztk::priv::pdfview::create";

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::pdfview", cmdPdfView);
}

fn cmdPdfView(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (it.findCommand(create) == null) _ = try it.eval(library);
    const words = try it.alloc().alloc(Value, argv.len);
    words[0] = .{ .str = create };
    @memcpy(words[1..], argv[1..]);
    return it.callWords(words);
}
