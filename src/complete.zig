//! The completion provider of the shell of ztk (#783): Tab after the
//! first word of a Tk command. The shell of ztcl calls
//! `::ztk::priv::complete::provide words word` (`Options.provider`) and
//! shows its items before its own candidates.
//!
//! The data is live: the option specs of each widget class (the native
//! command `::ztk::priv::complete::options`), the widget tree, the
//! current values of a widget, the names of fonts, images, text tags and
//! marks, and the lists of the error messages of `pack`, `grid`, and
//! `place`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const options = @import("options.zig");
const Value = ztcl.Value;

/// The command that the shell of ztk calls (`Options.provider`).
pub const provider = "::ztk::priv::complete::provide";

/// `::ztk::priv::complete::options CLASS-OR-PATH`: a list with one item
/// for each option of a widget class (a class command such as `button`,
/// or the path of a widget): its name, its type, its default, and the
/// list of its values when the set is fixed. No synonym.
fn cmdOptions(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::complete::options classOrPath");
    const app = App.of(it);
    const name = try it.str(argv[1]);
    const class = if (name.len > 0 and name[0] == '.')
        (if (app.find(name)) |w| w.class else null)
    else
        app.classes.get(name);
    const c = class orelse return it.fail("no widget class \"{s}\"", .{name});
    const a = it.alloc();
    var out: std.ArrayList(Value) = .empty;
    for (c.specs) |*s| {
        if (s.type == .synonym) continue;
        const words = options.valueWords(s);
        const wv = try a.alloc(Value, words.len);
        for (words, wv) |w, *v| v.* = .{ .str = try a.dupe(u8, w) };
        try out.append(a, try ztcl.value.newList(a, &.{
            .{ .str = try a.dupe(u8, s.name) },
            .{ .str = try a.dupe(u8, @tagName(s.type)) },
            .{ .str = try a.dupe(u8, s.default) },
            try ztcl.value.newList(a, wv),
        }));
    }
    return ztcl.value.newList(a, out.items);
}

const script =
    \\namespace eval ::ztk::priv::complete {
    \\    # The widgets whose path starts with the word, as items.
    \\    proc paths {word} {
    \\        set out {}
    \\        set todo .
    \\        while {[llength $todo]} {
    \\            set w [lindex $todo 0]
    \\            set todo [lrange $todo 1 end]
    \\            if {[string match $word* $w]} { lappend out [list $w widget [winfo class $w]] }
    \\            lappend todo {*}[winfo children $w]
    \\        }
    \\        return $out
    \\    }
    \\    # The options of a class or a widget that start with the word. A
    \\    # widget gives its current values.
    \\    proc opts {src word} {
    \\        set out {}
    \\        foreach o [options $src] {
    \\            lassign $o name type def
    \\            if {![string match $word* $name]} continue
    \\            if {[string index $src 0] eq "." && ![catch {$src cget $name} v]} {
    \\                set d "= $v"
    \\            } else {
    \\                set d "$type, default [expr {$def eq {} ? {{}} : $def}]"
    \\            }
    \\            lappend out [list $name option $d]
    \\        }
    \\        return $out
    \\    }
    \\    # The values of the option opt that start with the word.
    \\    proc values {src opt word} {
    \\        set vals {}
    \\        foreach o [options $src] {
    \\            lassign $o name type def words
    \\            if {$name ne $opt} continue
    \\            switch -- $type {
    \\                font { set vals [concat [font names] [lsort -unique [font families]]] }
    \\                image { set vals [image names] }
    \\                default { set vals $words }
    \\            }
    \\        }
    \\        set out {}
    \\        foreach v $vals { if {[string match $word* $v]} { lappend out [list $v value] } }
    \\        return $out
    \\    }
    \\    # The list of a "must be" message of a script that fails, as items.
    \\    proc mustBe {script word kind} {
    \\        if {![catch {uplevel #0 $script} m] || ![regexp {must be (.*)$} $m -> l]} { return {} }
    \\        # A sentence, such as "a string containing n, e, s, and/or w",
    \\        # is no list.
    \\        if {[regexp {^an? } $l]} { return {} }
    \\        set out {}
    \\        foreach v [split [string map {", or " " " ", " " " " or " " "} $l]] {
    \\            if {$v ne "" && [string match $word* $v]} { lappend out [list $v $kind] }
    \\        }
    \\        return $out
    \\    }
    \\    proc isClass {cmd} { expr {![catch {options $cmd}]} }
    \\    proc provide {words word} {
    \\        set cmd [lindex $words 0]
    \\        set n [llength $words]
    \\        set prev [lindex $words end]
    \\        if {[string index $word 0] eq "."} { return [paths $word] }
    \\        # A class command after its path, or configure and cget of a widget.
    \\        set src {}
    \\        if {$n >= 2 && [string index $cmd 0] ne "." && [isClass $cmd]} {
    \\            set src $cmd
    \\        } elseif {$n >= 2 && [winfo exists $cmd] && [lindex $words 1] in {configure cget}} {
    \\            set src $cmd
    \\        }
    \\        if {$src ne {}} {
    \\            if {[lindex $words 1] eq "cget" || ($n - 2) % 2 == 0} { return [opts $src $word] }
    \\            return [values $src $prev $word]
    \\        }
    \\        # The subcommands of the geometry managers and of wm: with one
    \\        # word they give their usage line, so they get two here.
    \\        if {$cmd in {pack grid place wm} && $n == 1} {
    \\            return [mustBe [list $cmd ztk-no-such x] $word subcommand]
    \\        }
    \\        # The options and the values of pack, grid, and place configure.
    \\        if {$cmd in {pack grid place} && $n >= 3 && [lindex $words 1] eq "configure"} {
    \\            set w [lindex $words 2]
    \\            if {![winfo exists $w]} { return {} }
    \\            if {($n - 3) % 2 == 0} { return [mustBe [list $cmd configure $w -ztk-no-such 1] $word option] }
    \\            return [mustBe [list $cmd configure $w $prev ztk-no-such] $word value]
    \\        }
    \\        # The tags and the marks of a text widget.
    \\        if {[winfo exists $cmd] && [winfo class $cmd] eq "Text" && [lindex $words 1] in {tag mark}} {
    \\            set what [lindex $words 1]
    \\            if {$n == 2} { return [mustBe [list $cmd $what ztk-no-such] $word subcommand] }
    \\            if {$n == 3 && [lindex $words 2] ne "names"} {
    \\                set out {}
    \\                foreach v [$cmd $what names] { if {[string match $word* $v]} { lappend out [list $v value $what] } }
    \\                return $out
    \\            }
    \\        }
    \\        return {}
    \\    }
    \\}
;

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("ztk::priv::complete::options", cmdOptions);
    _ = try it.eval(script);
}
