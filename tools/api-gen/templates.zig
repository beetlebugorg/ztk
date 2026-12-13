//! Renders the files of the bindings from the model (model.zig) with the
//! Handlebars templates of tools/api-gen/templates/ (ztk#2248).
//!
//! An interpreter of ztcl with no capability parses the JSON of the model
//! with `ztcl::json parse` and renders each template with the native
//! renderer of `ztcl::template`, as bindgen of ztcl does
//! (ztcl#1924). A template of a file of each kind or each group of calls
//! renders once for each, with that kind or group as its data. The
//! helpers of the templates are Tcl procs: the forms of a name and the C
//! comments. A partial has no newline at its end, so a tag of it can end
//! a line.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const common = @import("common.zig");
const Gen = common.Gen;

/// The helpers of the templates:
/// - `upper NAME`: NAME in capitals.
/// - `usnake NAME`: "TabState" to "TAB_STATE", "ttk_button" to "TTK_BUTTON".
/// - `snake NAME`: "TabOptions" to "tab_options".
/// - `ccomment TEXT INDENT`: TEXT as a C comment, each line after INDENT.
/// - `cwrap TEXT ...`: the texts as one C comment, with each line broken
///   at the last space before 76 columns.
/// - `camel NAME`: "wrap_length" to "WrapLength".
/// - `lcomment TEXT INDENT MARK`: each line of TEXT after INDENT and MARK,
///   such as "    " and "/// ", with no space at the end of an empty
///   line.
const helpers =
    \\package require ztcl::template
    \\package require ztcl::json
    \\proc upper {name} {string toupper $name}
    \\proc usnake {name} {
    \\    set out ""
    \\    set prev ""
    \\    foreach c [split $name ""] {
    \\        if {[string is upper $c] && $prev ne "" && ![string is upper $prev]} {append out _}
    \\        append out [string toupper $c]
    \\        set prev $c
    \\    }
    \\    return $out
    \\}
    \\proc snake {name} {
    \\    set out ""
    \\    set i 0
    \\    foreach c [split $name ""] {
    \\        if {[string is upper $c]} {
    \\            if {$i > 0} {append out _}
    \\            append out [string tolower $c]
    \\        } else {append out $c}
    \\        incr i
    \\    }
    \\    return $out
    \\}
    \\proc ccomment {text indent} {
    \\    set lines [split $text \n]
    \\    set n [llength $lines]
    \\    set out {}
    \\    set i 0
    \\    foreach line $lines {
    \\        set l $indent[expr {$i == 0 ? "/*" : " *"}]
    \\        if {$line ne ""} {append l " " $line}
    \\        if {$i == $n - 1} {append l " */"}
    \\        lappend out $l
    \\        incr i
    \\    }
    \\    join $out \n
    \\}
    \\proc cwrap {args} {
    \\    set lines [split [join $args ""] \n]
    \\    set n [llength $lines]
    \\    set out {}
    \\    set first 1
    \\    set i 0
    \\    foreach rest $lines {
    \\        set cur ""
    \\        while 1 {
    \\            set cut [string length $rest]
    \\            if {$cut > 74} {
    \\                set p [string last " " [string range $rest 0 73]]
    \\                if {$p >= 0} {set cut $p}
    \\            }
    \\            append cur [expr {$first ? "/*" : " *"}]
    \\            set first 0
    \\            if {$cut > 0} {append cur " " [string range $rest 0 [expr {$cut - 1}]]}
    \\            set rest [expr {$cut < [string length $rest] ? [string range $rest [expr {$cut + 1}] end] : ""}]
    \\            if {$rest eq ""} break
    \\            append cur \n
    \\        }
    \\        if {$i == $n - 1} {append cur " */"}
    \\        lappend out $cur
    \\        incr i
    \\    }
    \\    join $out \n
    \\}
    \\proc camel {name} {
    \\    set out ""
    \\    foreach w [split $name _] {append out [string toupper $w 0 0]}
    \\    return $out
    \\}
    \\proc lowerfirst {name} {string tolower $name 0 0}
    \\proc lcomment {text indent mark} {
    \\    set out {}
    \\    foreach line [split $text \n] {
    \\        if {$line eq ""} {lappend out $indent[string trimright $mark]} else {lappend out $indent$mark$line}
    \\    }
    \\    join $out \n
    \\}
    \\foreach h {upper usnake snake ccomment cwrap camel lcomment lowerfirst} {ztcl::template helper $h $h}
    \\set model [ztcl::json parse $modelJson]
;

/// The partials: each one by its name, from its file in the templates.
const partials = [_]struct { []const u8, []const u8 }{
    .{ "nargs", "c/nargs.hbs" },
    .{ "gargs", "c/gargs.hbs" },
    .{ "rssig", "rust/rssig.hbs" },
    .{ "rcparams", "rust/rcparams.hbs" },
    .{ "rcargs", "rust/rcargs.hbs" },
    .{ "gcparams", "go/gcparams.hbs" },
    .{ "gcwords", "go/gcwords.hbs" },
    .{ "gcres", "go/gcres.hbs" },
    .{ "gccall", "go/gccall.hbs" },
    .{ "gkres", "go/gkres.hbs" },
    .{ "gnparams", "go/gnparams.hbs" },
};

/// A template and its file. `each` names a list of the model: the
/// template renders once for each element, and `%s` in the file is the
/// name of the element.
const Output = struct { tpl: []const u8, file: []const u8, each: []const u8 = "" };

const outputs = [_]Output{
    // First: go/default_gen.go wraps the makers in the order of the files.
    .{ .tpl = "go/abi_gen.go.hbs", .file = "go/abi_gen.go" },
    .{ .tpl = "go/kind_gen.go.hbs", .file = "go/%s_gen.go", .each = "kinds" },
    .{ .tpl = "c/ztk.h.hbs", .file = "c/ztk.h" },
    .{ .tpl = "c/core.h.hbs", .file = "c/ztk/core.h" },
    .{ .tpl = "c/kind.h.hbs", .file = "c/ztk/%s.h", .each = "kinds" },
    .{ .tpl = "c/group.h.hbs", .file = "c/ztk/%s.h", .each = "groups" },
    .{ .tpl = "c/batch.h.hbs", .file = "c/ztk/batch.h" },
    .{ .tpl = "rust/enums.rs.hbs", .file = "rust/src/enums.rs" },
    .{ .tpl = "rust/abi_gen.rs.hbs", .file = "rust/src/abi_gen.rs" },
    .{ .tpl = "rust/mod.rs.hbs", .file = "rust/src/widgets/mod.rs" },
    .{ .tpl = "rust/kind.rs.hbs", .file = "rust/src/widgets/%s.rs", .each = "kinds" },
    .{ .tpl = "go/enums_gen.go.hbs", .file = "go/enums_gen.go" },
    .{ .tpl = "go/batch_gen.go.hbs", .file = "go/batch_gen.go" },
    .{ .tpl = "go/tk.go.hbs", .file = "go/tk/tk.go" },
    .{ .tpl = "go/group_gen.go.hbs", .file = "go/%s_gen.go", .each = "groups" },
    .{ .tpl = "langs.json.hbs", .file = "langs.json" },
    .{ .tpl = "go/ztkgo.h.hbs", .file = "go/ztkgo.h" },
    .{ .tpl = "rust/batch_gen.rs.hbs", .file = "rust/src/batch_gen.rs" },
    .{ .tpl = "rust/calls_mod.rs.hbs", .file = "rust/src/calls/mod.rs" },
    .{ .tpl = "rust/group.rs.hbs", .file = "rust/src/calls/%s.rs", .each = "groups" },
};

/// Renders each template of `dir` with the model `json` into the files
/// of `g`.
pub fn render(g: *Gen, gpa: std.mem.Allocator, io: std.Io, dir: std.Io.Dir, json: []const u8) !void {
    const a = g.arena;
    var it: ztcl.Interp = undefined;
    try it.init(gpa);
    defer it.deinit();
    try it.setVar("modelJson", .{ .str = json });
    _ = try evalOrDie(&it, helpers);
    for (partials) |p| {
        const text = try dir.readFileAlloc(io, p[1], a, .limited(1 << 20));
        try it.setVar("tpl", .{ .str = std.mem.trimEnd(u8, text, "\n") });
        try it.setVar("tname", .{ .str = p[0] });
        _ = try evalOrDie(&it, "ztcl::template partial $tname $tpl");
    }
    for (outputs) |o| {
        try it.setVar("tpl", .{ .str = try dir.readFileAlloc(io, o.tpl, a, .limited(1 << 20)) });
        if (o.each.len == 0) {
            const text = try evalOrDie(&it, "ztcl::template render $tpl $model");
            try (try g.file("{s}", .{o.file})).writeAll(try a.dupe(u8, text));
            continue;
        }
        try it.setVar("each", .{ .str = o.each });
        const n = try std.fmt.parseInt(usize, try evalOrDie(&it, "llength [dict get $model $each]"), 10);
        for (0..n) |i| {
            try it.setVar("i", .{ .int = @intCast(i) });
            _ = try evalOrDie(&it, "set el [lindex [dict get $model $each] $i]");
            const name = try a.dupe(u8, try evalOrDie(&it, "dict get $el name"));
            const text = try evalOrDie(&it, "ztcl::template render $tpl $el");
            const at = std.mem.indexOf(u8, o.file, "%s").?;
            try (try g.file("{s}{s}{s}", .{ o.file[0..at], name, o.file[at + 2 ..] })).writeAll(try a.dupe(u8, text));
        }
    }
}

fn evalOrDie(it: *ztcl.Interp, script: []const u8) ![]const u8 {
    const v = it.eval(script) catch |e| {
        const msg = if (e == error.TclError) try it.str(it.result) else @errorName(e);
        std.debug.print("api-gen: {s}\n", .{msg});
        std.process.exit(1);
    };
    return it.str(v);
}
