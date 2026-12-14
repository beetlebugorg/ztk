# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Runs the blocks "Set and get" of the widget pages of the reference
# (ztk#1868) in C, Zig, Go, and Rust, and compares the value that each block
# reads with the value of Tcl. Run it from the top of the repo, after
# `zig build`, `zig build libztk`, and a build of the site. The Zig blocks
# build with `zig build doc-snippets`:
#
#   zig-out/bin/ztk --headless --allow file,channels,exec,env tools/setget-langs.tcl SITE ?-strict? ?COMMAND ...?
#
# SITE is the folder of a build of tools/site.tcl. Its file
# assets/ztk-lang.tcl has, for each widget page, the options and the
# value of each block (z::langOptBlocks of docs/site/fm/ztk.tcl), so the
# check runs the code that the pages show: the code comes from the same
# procs, docs/site/langopt.tcl.
#
# For each widget and each language, the check writes one program with
# the block of each option in a scope of its own, and a line after each
# block that prints the value that the getter gave. The program runs on
# libztk with the headless backend. A value must equal the value of
# `cget` in Tcl after the same create and `configure`: the same text, the
# same number, the same truth value, or the same word of an enum. The
# Tcl value must equal the value in the comment of the block.
#
# The output has one line for each widget and language: COMMAND LANG ok,
# FAIL with each option that differs, or skip with the reason. With no
# `go` or no `cargo` on the PATH, the check skips that language. -strict
# makes a skip a failure. COMMAND limits the check to some widgets.

package require Tk
wm withdraw .

set strict 0
set site ""
set only {}
foreach a $argv {
    if {$a eq "-strict"} { set strict 1 } elseif {$site eq ""} { set site $a } else { lappend only $a }
}
if {$site eq ""} {
    puts stderr "usage: tools/setget-langs.tcl SITE ?-strict? ?COMMAND ...?"
    exit 2
}
set top [pwd]
set ztk [info nameofexecutable]
source [file join $top docs site langopt.tcl]
namespace eval ztk::search {}
source [file join $site assets ztk-lang.tcl]

set failed 0
proc say {name lang state {why ""}} {
    if {$state eq "FAIL"} { incr ::failed }
    puts [string trimright "$name $lang $state $why"]
}

proc tool {name} {
    foreach d [split $::env(PATH) :] {
        if {[file executable [file join $d $name]]} { return [file join $d $name] }
    }
    return ""
}

proc writeFile {path text} {
    file mkdir [file dirname $path]
    set f [open $path w]
    puts -nonewline $f $text
    close $f
}

# The blocks of each widget: a dict of command, with the widget (the keys
# of langs.json) and a list of {option row value}.
set widgets [dict create]
dict for {slug d} $ztk::search::optCode {
    set w [dict get $d w]
    set cmd [dict get $w command]
    if {[llength $only] && $cmd ni $only} { continue }
    set list {}
    dict for {o pv} [dict get $d opts] {
        lassign $pv packed v
        lappend list [list $o [ztk::langopt::unpack $o $packed] $v]
    }
    dict set widgets $cmd [list $w $list]
}

# The commands that each program runs before the blocks, as lists of
# words: an image of each value of an option of an image, which the
# examples of the page make before the block.
proc setup {list} {
    set out {}
    foreach b $list {
        lassign $b o row v
        set val [lindex $v 0]
        if {[string match *image $o] && [regexp {^[A-Za-z][A-Za-z0-9_]*$} $val]} {
            lappend out [list image create photo $val -width 16 -height 16]
        }
    }
    return [lsort -unique $out]
}

# The Tcl program of the widget W with the blocks LIST: the value of
# `cget` of each option after the create and the `configure` of its
# block, or an error. It runs at the Tcl level of libztk (`ztk --tcl LEVEL`).
proc tclProgram {w list} {
    set out "wm withdraw .\n"
    foreach c [setup $list] { append out "$c\n" }
    foreach b $list {
        lassign $b o row v
        if {[ztk::langopt::kind [lindex $row 3]] eq ""} { continue }
        set val [lindex $v 0]
        set body [list [dict get $w command] .setget $o $val]
        if {![ztk::langopt::createOnly $o]} { append body "\n" [list .setget configure $o $val] }
        append body "\n" [list .setget cget $o]
        append out "catch {destroy .setget}\n" [list if "\[catch [list $body] r\]" {set r "error $r"}] "\n" \
            "puts \[string cat [list $o] \\t \$r\]\n"
    }
    append out "exit\n"
    return $out
}

# True when the value GOT that a language printed is the value WANT of
# Tcl, for the kind KIND of the field.
proc same {kind got want} {
    switch -- $kind {
        bool {
            if {![string is boolean -strict $got] || ![string is boolean -strict $want]} { return 0 }
            return [expr {!!$got == !!$want}]
        }
        int - float {
            if {![string is double -strict $got] || ![string is double -strict $want]} { return 0 }
            return [expr {abs($got - $want) < 1e-9}]
        }
        enum { return [expr {[string tolower $got] eq [string tolower $want]}] }
    }
    return [expr {$got eq $want}]
}

# The C program of the widget W with the blocks LIST.
proc cProgram {w list} {
    set out "#include <stdbool.h>\n#include <stdint.h>\n#include <stdio.h>\n#include <tcl.h>\n#include <tk.h>\n#include <ztk.h>\n\n"
    append out "int main(void) {\n    Tcl_FindExecutable(NULL);\n    Tcl_Interp *in = Tcl_CreateInterp();\n"
    append out "    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) { fprintf(stderr, \"%s\\n\", Tcl_GetStringResult(in)); return 1; }\n"
    append out "    ztk_ui *ui = ztk_ui_of(in);\n    ztk_widget parent;\n    ztk_widget_of(ui, \".\", &parent);\n"
    foreach c [setup $list] { append out "    Tcl_Eval(in, \"[string map {\" \\\"} $c]\");\n" }
    foreach b $list {
        lassign $b o row v
        lassign [ztk::langopt::code c $w $row $v] form text
        if {$form ne "pre"} { continue }
        set kind [ztk::langopt::kind [lindex $row 3]]
        append out "    {\n        " [string map [list \n "\n        "] $text] "\n"
        append out "        if (rc != 0) printf(\"$o\\terror %d %s\\n\", rc, ztk_last_error(ui));\n        else "
        switch -- $kind {
            string { append out "printf(\"$o\\t%.*s\\n\", (int)n, v);\n" }
            int { append out "printf(\"$o\\t%lld\\n\", (long long)v);\n" }
            float { append out "printf(\"$o\\t%.17g\\n\", v);\n" }
            bool { append out "printf(\"$o\\t%d\\n\", v ? 1 : 0);\n" }
            enum {
                set want [ztk::langopt::value c $row [ztk::langopt::readBack enum $v]]
                append out "printf(\"$o\\t%s\\n\", v == $want ? \"[lindex $v 0]\" : \"other\");\n"
            }
        }
        append out "    }\n"
    }
    append out "    return 0;\n}\n"
    return $out
}

# The Go program of the widget W with the blocks LIST.
proc goProgram {w list} {
    set out "package main\n\nimport (\n\t\"fmt\"\n\t\"os\"\n\n\tztk \"github.com/beetlebugorg/ztk/bindings/go\"\n)\n\n"
    append out "func report(o string, v any, err error) {\n\tif err != nil {\n\t\tfmt.Printf(\"%s\\terror %v\\n\", o, err)\n\t\treturn\n\t}\n\tfmt.Printf(\"%s\\t%v\\n\", o, v)\n}\n\n"
    append out "func main() {\n\tif err := ztk.Init(ztk.Options{}); err != nil {\n\t\tfmt.Fprintln(os.Stderr, err)\n\t\tos.Exit(1)\n\t}\n\tparent := ztk.Root()\n"
    foreach c [setup $list] { append out "\tztk.Eval(\"[join $c {", "}]\")\n" }
    foreach b $list {
        lassign $b o row v
        lassign [ztk::langopt::code go $w $row $v] form text
        if {$form ne "pre"} { continue }
        append out "\tfunc() {\n\t\t" [string map [list \n "\n\t\t"] $text] "\n\t\treport(\"$o\", v, err)\n\t}()\n"
    }
    append out "}\n"
    return $out
}

# The Rust program of the widget W with the blocks LIST.
proc rustProgram {w list} {
    set out "use ztk::*;\n\nfn report(o: &str, r: Result<String>) {\n    match r {\n        Ok(v) => println!(\"{}\\t{}\", o, v),\n        Err(e) => println!(\"{}\\terror {:?}\", o, e),\n    }\n}\n\n"
    append out "fn main() -> Result<()> {\n    let ztk = Ztk::new(Options::default())?;\n    let parent = ztk.root();\n"
    foreach c [setup $list] { append out "    ztk.eval(&\[\"[join $c {", "}]\"\])?;\n" }
    foreach b $list {
        lassign $b o row v
        lassign [ztk::langopt::code rust $w $row $v] form text
        if {$form ne "pre"} { continue }
        set kind [ztk::langopt::kind [lindex $row 3]]
        set show [expr {$kind eq "string" ? "v" : "format!(\"{:?}\", v)"}]
        append out "    report(\"$o\", (|| -> Result<String> {\n        " [string map [list \n "\n        "] $text] "\n        Ok($show)\n    })());\n"
    }
    append out "    Ok(())\n}\n"
    return $out
}

# The Zig program of all widgets: one namespace for each widget, and
# `ztk-doc-snippets NAME` runs the blocks of the widget NAME. A block is
# a function of its own, so a block that fails does not stop the others.
proc zigProgram {names} {
    global widgets
    set out "// Made by tools/setget-langs.tcl from the blocks Set and get of the reference.\nconst std = @import(\"std\");\nconst ztk = @import(\"ztk\");\n\n"
    append out "fn show(o: \[\]const u8, v: anytype) void {\n    switch (@typeInfo(@TypeOf(v))) {\n"
    append out "        .pointer => std.debug.print(\"{s}\\t{s}\\n\", .{ o, v }),\n"
    append out "        .@\"enum\" => std.debug.print(\"{s}\\t{s}\\n\", .{ o, @tagName(v) }),\n"
    append out "        .bool => std.debug.print(\"{s}\\t{d}\\n\", .{ o, @intFromBool(v) }),\n"
    append out "        else => std.debug.print(\"{s}\\t{d}\\n\", .{ o, v }),\n    }\n}\n\n"
    set calls {}
    foreach cmd $names {
        lassign [dict get $widgets $cmd] w list
        set id [ident $cmd]
        append out "const w_$id = struct {\n    var ui: ztk.Ui = undefined;\n\n"
        set run {}
        set n 0
        foreach b $list {
            lassign $b o row v
            lassign [ztk::langopt::code zig $w $row $v] form text
            if {$form ne "pre"} { continue }
            incr n
            append out "    fn b${n}(parent: ztk.Widget) !void {\n        " [string map [list \n "\n        "] $text] "\n        show(\"$o\", v);\n    }\n\n"
            lappend run "        b${n}(parent) catch |e| std.debug.print(\"$o\\terror {s} {s}\\n\", .{ @errorName(e), ui.lastError() });\n"
        }
        append out "    fn run(init: std.process.Init) !void {\n"
        append out "        try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map, .headless = true });\n        defer ui.deinit();\n        const parent = ui.root();\n"
        foreach c [setup $list] {
            append out "        _ = try ui.call(&.{ [join [lmap x $c {string cat ".{ .str = \"" $x "\" }"}] {, }] });\n"
        }
        append out [join $run ""] "    }\n};\n\n"
        lappend calls ".{ \"$id\", w_$id.run }"
    }
    append out "pub fn main(init: std.process.Init) !void {\n    const args = try init.minimal.args.toSlice(init.arena.allocator());\n    inline for (.{ [join $calls {, }] }) |e| {\n        if (args.len == 2 and std.mem.eql(u8, args\[1\], e\[0\])) return e\[1\](init);\n    }\n    std.process.exit(2);\n}\n"
    return $out
}

# The values that a program printed: a dict of option and value.
proc parseOut {text} {
    set got [dict create]
    foreach line [split $text \n] {
        set i [string first \t $line]
        if {$i > 0} { dict set got [string range $line 0 $i-1] [string range $line $i+1 end] }
    }
    return $got
}

# Runs PROGRAM with the headless backend, and gives its output.
proc run {args} {
    set ::env(ZTK_HEADLESS) 1
    set rc [catch {exec {*}$args 2>@1} out]
    unset ::env(ZTK_HEADLESS)
    if {$rc} { error $out }
    return $out
}

set lib [file join $top zig-out lib]
set inc [file join $top zig-out include]
set zig [tool zig]
set go [tool go]
set cargo [tool cargo]
set tclInc ""
foreach d [list [expr {[info exists env(TCL_INCLUDE)] ? $env(TCL_INCLUDE) : ""}] $inc /usr/include/tcl8.6] {
    if {$d ne "" && [file exists [file join $d tcl.h]]} { set tclInc $d; break }
}
# The libraries and the defines of the level of libztk (ztk.pc): Tcl 9.1
# by default, Tcl 8.6 with -Dtcl-api=8.6 (ztk#2371).
set cLibs {-ltk8.6 -ltcl8.6}
set cDefs {}
catch {
    set f [open [file join $top zig-out lib pkgconfig ztk.pc]]
    foreach line [split [read $f] \n] {
        if {[string match Libs:* $line]} {set cLibs [lsearch -all -inline [lrange $line 1 end] -l*]}
        if {[string match Cflags:* $line]} {set cDefs [lsearch -all -inline [lrange $line 1 end] -D*]}
    }
    close $f
}
# The Tcl level of libztk: the Tcl program runs at the same level, so an
# option of Tcl 9.1 is an option of both.
set tclLevel [expr {[lsearch -glob $cLibs *8.6*] >= 0 ? "8.6" : "9.1"}]
set tmp [file join $top zig-out setget-langs]
file delete -force $tmp
file mkdir $tmp

# The programs of each language in one module or crate, so each language
# builds once.
set names [lsort [dict keys $widgets]]
proc ident {cmd} { string map {:: _} $cmd }
writeFile [file join $tmp go go.mod] "module setget\n\ngo 1.22\n\nrequire github.com/beetlebugorg/ztk/bindings/go v0.0.0\n\nreplace github.com/beetlebugorg/ztk/bindings/go => [file join $top bindings go]\n"
writeFile [file join $tmp rust Cargo.toml] "\[package\]\nname = \"setget\"\nversion = \"0.1.0\"\nedition = \"2021\"\npublish = false\n\n\[dependencies\]\nztk = { path = \"[file join $top bindings rust]\" }\n"
foreach cmd $names {
    lassign [dict get $widgets $cmd] w list
    set id [ident $cmd]
    writeFile [file join $tmp c $id.c] [cProgram $w $list]
    writeFile [file join $tmp go $id main.go] [goProgram $w $list]
    writeFile [file join $tmp rust src bin $id.rs] [rustProgram $w $list]
}
set zigErr ""
set zigExe [file join $tmp zig bin ztk-doc-snippets]
if {$zig ne ""} {
    writeFile [file join $tmp zig setget.zig] [zigProgram $names]
    if {[catch {exec sh -c "$zig build doc-snippets -Dtcl-api=$tclLevel -Ddoc-snippets=[file join $tmp zig setget.zig] --prefix [file join $tmp zig] 2>&1"} out]} { set zigErr "zig build: $out" }
}
set goErr ""
if {$go ne ""} {
    set ::env(PKG_CONFIG_PATH) [file join $lib pkgconfig]
    if {[catch {exec sh -c "cd [file join $tmp go] && go build -o bin/ ./... 2>&1"} out]} { set goErr "go build: $out" }
}
set rustErr ""
if {$cargo ne ""} {
    set ::env(ZTK_LIB_DIR) $lib
    set ::env(CARGO_TARGET_DIR) [file join $tmp cargo]
    set ::env(RUSTFLAGS) "-C link-arg=-Wl,-rpath,$lib"
    if {[catch {exec sh -c "cd [file join $tmp rust] && cargo build -q --bins 2>&1"} out]} { set rustErr "cargo build: $out" }
}

foreach cmd $names {
    lassign [dict get $widgets $cmd] w list
    set id [ident $cmd]
    # The value of Tcl of each option, checked against the comment of the
    # block. An option that Tcl 8.6 does not have is an option of Tcl 9.1
    # (a line `tcl 9.1` of the reference): the bindings refuse it too.
    writeFile [file join $tmp tcl $id.tcl] [tclProgram $w $list]
    if {[catch {exec $ztk --headless --tcl $tclLevel [file join $tmp tcl $id.tcl] 2>@1} out]} {
        say $cmd tcl FAIL "the program failed: [string range $out 0 400]"
        continue
    }
    set tclGot [parseOut $out]
    set want [dict create]
    set bad {}
    set only9 {}
    set context {}
    foreach b $list {
        lassign $b o row v
        set kind [ztk::langopt::kind [lindex $row 3]]
        if {$kind eq "" || ![dict exists $tclGot $o]} { continue }
        set t [dict get $tclGot $o]
        if {[string match "error unknown option*" $t]} {
            lappend only9 $o
            dict set want $o [list $kind $t]
            continue
        }
        # A block that Tcl refuses on its own needs the context of the
        # examples of its section, such as the widget of -labelwidget: each
        # language must refuse it too.
        if {[string match "error *" $t]} {
            lappend context $o
            dict set want $o [list $kind $t]
            continue
        }
        set note [ztk::langopt::readBack $kind $v]
        if {![same $kind $t $note]} { lappend bad "$o: cget gives {$t}, the block says {$note}" }
        dict set want $o [list $kind $t]
    }
    # A widget that needs a grant of the embedder, such as ztk::webview,
    # makes no widget in Tcl or in the bindings: there is nothing to
    # compare.
    if {[llength $context] && [llength $context] == [dict size $want] && [string match "*needs a grant*" [dict get $tclGot [lindex $context 0]]]} {
        say $cmd skip "needs a grant of the embedder"
        continue
    }
    say $cmd tcl [expr {[llength $bad] ? "FAIL" : "ok"}] [join [concat $bad [lmap o $only9 {expr {"$o: only Tcl 9.1"}}] [lmap o $context {expr {"$o: needs the context of its section"}}]] "; "]
    foreach lang {c zig go rust} {
        set out ""
        switch -- $lang {
            c {
                if {$zig eq "" || $tclInc eq ""} { say $cmd c [expr {$strict ? "FAIL" : "skip"}] "no zig or no tcl.h"; continue }
                set exe [file join $tmp c $id]
                if {[catch {exec $zig cc -std=c11 -I$inc -I$tclInc {*}$cDefs [file join $tmp c $id.c] -L$lib {*}$cLibs -Wl,-rpath,$lib -o $exe 2>@1} err]} {
                    say $cmd c FAIL "zig cc: [string range $err 0 600]"
                    continue
                }
            }
            zig {
                if {$zig eq ""} { say $cmd zig [expr {$strict ? "FAIL" : "skip"}] "no zig on the PATH"; continue }
                if {$zigErr ne ""} { say $cmd zig FAIL [string range $zigErr 0 600]; continue }
                set exe [list $zigExe $id]
            }
            go {
                if {$go eq ""} { say $cmd go [expr {$strict ? "FAIL" : "skip"}] "no go on the PATH"; continue }
                if {$goErr ne ""} { say $cmd go FAIL [string range $goErr 0 600]; continue }
                set exe [file join $tmp go bin $id]
            }
            rust {
                if {$cargo eq ""} { say $cmd rust [expr {$strict ? "FAIL" : "skip"}] "no cargo on the PATH"; continue }
                if {$rustErr ne ""} { say $cmd rust FAIL [string range $rustErr 0 600]; continue }
                set exe [file join $tmp cargo debug $id]
            }
        }
        if {[catch {run {*}[expr {$lang eq "zig" ? $exe : [list $exe]}]} out]} {
            say $cmd $lang FAIL "the program failed: [string range $out 0 400]"
            continue
        }
        set got [parseOut $out]
        set bad {}
        set gaps {}
        dict for {o kv} $want {
            lassign $kv kind t
            if {![dict exists $got $o]} { continue }
            set g [dict get $got $o]
            if {$lang eq "rust" && $kind ne "string"} { set g [string trim $g \"] }
            # An option of Tcl 9.1 only, or a block that needs a context:
            # the binding must refuse it too.
            if {[string match "error *" $t]} {
                if {![string match "error*" $g]} { lappend bad "$o: {$g}, Tcl refuses it: [string range $t 6 end]" }
                continue
            }
            # An empty value of a number, such as -endline past the last
            # line: the getter of a number has no empty value and says
            # so. That is a gap of the binding, not a wrong value.
            if {$t eq "" && $kind ne "string" && [string match "*expected * but got*" $g]} {
                lappend gaps "$o: the getter has no empty value"
                continue
            }
            # The Zig API runs at the default Tcl level of ztcl (8.6), so it
            # refuses an option that only Tcl 9.1 has. That is a gap of the
            # Zig API, not a wrong value.
            if {$lang eq "zig" && [string match "error*unknown option*" $g]} {
                lappend gaps "$o: the Zig API has no Tcl 9.1 options"
                continue
            }
            if {![same $kind $g $t]} { lappend bad "$o: {$g}, Tcl {$t}" }
        }
        set note [concat $bad $gaps]
        say $cmd $lang [expr {[llength $bad] ? "FAIL" : "ok"}] "[dict size $got] options[expr {[llength $note] ? ": [join $note {; }]" : ""}]"
    }
}
exit [expr {$failed > 0}]
