# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds and runs the Zig, Go, and Rust snippets of the tab groups of the
# docs (<!-- tab: Zig -->, <!-- tab: Go -->, <!-- tab: Rust -->), and
# compares the picture of each with the picture of the Tcl tab of its
# group, so that a snippet does not drift from the bindings or from Tcl
# (ztk#1547). Run it from the top of the repo, after `zig build` and
# `zig build libztk`:
#
#   zig-out/bin/ztk --headless --allow file,channels,exec,env tools/doc-snippets.tcl ?-strict? ?PAGE ...?
#
# The algorithm:
#
# 1. Reads each tab group of each page (<!-- tabs --> to <!-- end tabs -->)
#    and the first ```tcl, ```zig, ```go, or ```rust block of each tab.
#    A line <!-- check: skip --> after the tab line skips the block, and
#    a line <!-- check: build --> builds it and does not run it (a reason
#    can follow the word build). A
#    line <!-- check-setup: CODE --> after the tab line runs CODE before
#    the block, for the names that the text of the page declares.
# 2. A block with a main function is a program: it goes into its own
#    file and makes its own window. Each other block becomes a function
#    that makes a window with the web view on, runs the block, and runs
#    the loop. Zig and Go
#    refuse an unused local, so the check adds a discard for each local
#    that the block declares and does not use again. A Zig block is a
#    namespace, so that the types that it declares are at the top level.
# 3. Builds the Zig file with `zig build doc-snippets -Ddoc-snippets=FILE`,
#    the Go files with `go vet` and `go build` against bindings/go, and
#    the Rust files with `cargo build` against bindings/rust.
# 4. Runs the Tcl block of each group in `ztk --headless` and writes the
#    picture of the main window. Runs each other block of the group with
#    the headless backend: the Zig program with ZTK_SCREENSHOT, and the Go
#    and Rust programs on libztk with ZTK_SCRIPT, the script that writes
#    the picture. A pixel differs when a channel differs by more than 24.
#    The pictures must have the same size, and at most 1% of the pixels
#    may differ. A group with no Tcl block is only built.
#
# With no `go` or no `cargo` on the PATH, the check skips that language.
# -strict makes that a failure. PAGE limits the check to some pages. The
# output has one line for each block: PAGE:LINE LANG ok|FAIL|skip and the
# reason, and the errors of each build that fails, with the page and the
# line of the block of each error. The exit code is 1 when a block fails.

package require Tk
wm withdraw .

set strict 0
set only {}
foreach a $argv {
    if {$a eq "-strict"} { set strict 1 } else { lappend only $a }
}
set top [pwd]
set ztk [info nameofexecutable]
set tmp [file join $top zig-out doc-snippets]
file delete -force $tmp
file mkdir $tmp
set failed 0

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

# The blocks: a list of dicts with lang, page, line, setup, body, and
# group. The Tcl blocks: group -> the dict of its block.
set blocks {}
set tclOf {}
set pages [expr {[llength $only] ? $only : [lsort [glob -nocomplain docs/*.md docs/*/*.md]]}]
set group 0
foreach page $pages {
    set f [open $page]
    set lines [split [read $f] \n]
    close $f
    set n [llength $lines]
    for {set i 0} {$i < $n} {incr i} {
        if {[lindex $lines $i] eq "<!-- tabs -->"} { incr group; continue }
        if {![regexp {^<!-- tab: (Tcl|Zig|Go|Rust) -->$} [lindex $lines $i] -> lang]} { continue }
        set lang [string tolower $lang]
        set skip 0
        set buildOnly 0
        set setup {}
        # The marks and the fence of the block.
        for {incr i} {$i < $n} {incr i} {
            set l [lindex $lines $i]
            if {$l eq "<!-- check: skip -->"} { set skip 1 }
            if {[string match "<!-- check: build*-->" $l]} { set buildOnly 1 }
            if {[regexp {^<!-- check-setup: (.*) -->$} $l -> code]} { lappend setup $code }
            if {$l eq "```$lang" || [string match "<!-- *" $l] && ![string match "<!-- check*" $l]} { break }
        }
        if {$i >= $n || [lindex $lines $i] ne "```$lang"} { incr i -1; continue }
        set start [expr {$i + 2}]
        set body {}
        while {[incr i] < $n && [lindex $lines $i] ne "```"} { lappend body [lindex $lines $i] }
        if {$skip} { continue }
        set b [dict create lang $lang page $page line $start setup [join $setup \n] body [join $body \n] group $group build $buildOnly]
        if {$lang eq "tcl"} { dict set tclOf $group $b } else { lappend blocks $b }
    }
}
# Each block gets a name: s1, s2, ... in the order of the pages.
set k 0
set blocks [lmap b $blocks { dict set b name s[incr k] }]

# The names that a block declares: Zig `const x` and `var x`, Go `x, y :=`
# and `var x`, at the start of a line of the block itself.
proc declared {lang body} {
    set names {}
    foreach l [split $body \n] {
        if {$lang eq "zig"} {
            if {[regexp {^ *(?:const|var) ([A-Za-z_][A-Za-z0-9_]*)} $l -> x]} { lappend names $x }
        } else {
            if {[regexp {^([A-Za-z_][A-Za-z0-9_]*(?:, *[A-Za-z_][A-Za-z0-9_]*)*) *:=} $l -> xs]} {
                foreach x [split $xs ,] { lappend names [string trim $x] }
            } elseif {[regexp {^var ([A-Za-z_][A-Za-z0-9_]*)} $l -> x]} { lappend names $x }
        }
    }
    return [lsearch -all -inline -not -exact $names _]
}

# The discards of the locals of a block. Zig refuses a discard of a local
# that the block uses again, and Go accepts one.
proc discards {lang body} {
    set out ""
    foreach x [declared $lang $body] {
        set uses [llength [regexp -all -inline "\\m$x\\M" $body]]
        if {$lang eq "go"} {
            append out "\t_ = $x\n"
        } elseif {$uses < 2} {
            append out "    _ = &$x;\n"
        }
    }
    return $out
}

proc isProgram {lang body} {
    switch -- $lang {
        zig { return [regexp {(?n)^pub fn main\(} $body] }
        go { return [regexp {(?n)^package main$} $body] }
        rust { return [regexp {(?n)^fn main\(} $body] }
    }
}

proc where {b} { return "[dict get $b page]:[dict get $b line]" }

# The map from the lines of a generated file to the blocks, for the
# errors: FILE -> a list of {first-line where}, and FILE:text.
proc emit {mapVar file text {b {}}} {
    upvar $mapVar map
    set old [expr {[dict exists $map $file:text] ? [dict get $map $file:text] : ""}]
    set first [llength [split $old \n]]
    dict set map $file:text $old$text
    dict lappend map $file [list $first [expr {$b eq "" ? "" : [where $b]}]]
}

# Puts the page and the line of the block beside each error line.
proc explain {out map} {
    set res {}
    foreach l [split $out \n] {
        if {[string match "failed command:*" $l]} { continue }
        if {[regexp {([A-Za-z0-9_]+\.(?:zig|go|rs)):([0-9]+)} $l -> file line] && [dict exists $map $file]} {
            set at ""
            foreach e [dict get $map $file] {
                if {[lindex $e 0] <= $line} { set at [lindex $e 1] }
            }
            if {$at ne ""} { set l "$l (block at $at)" }
        }
        lappend res $l
    }
    return [join [lrange $res 0 40] \n]
}

# Writes the file of a program block, and records it in the map.
proc program {mapVar path file b} {
    upvar $mapVar map
    set one {}
    emit one $file [dict get $b body] $b
    writeFile $path [dict get $one $file:text]
    dict set map $file [dict get $one $file]
}

# Zig: one program. Each block is a namespace with a function `run`, and
# `ztk-doc-snippets NAME` runs the block NAME.
proc buildZig {bs} {
    global tmp
    set map {}
    set file snippets.zig
    emit map $file "// Made by tools/doc-snippets.tcl from the tab groups of the docs.\nconst std = @import(\"std\");\nconst ztk = @import(\"ztk\");\n\n"
    set names {}
    foreach b $bs {
        set name [dict get $b name]
        set body [dict get $b body]
        if {[isProgram zig $body]} {
            program map [file join $tmp zig $name.zig] $name.zig $b
            emit map $file "const $name = struct \{\n    const run = @import(\"$name.zig\").main;\n\};\n\n"
        } else {
            # The declarations of types go to the top of the namespace.
            set types ""
            set rest ""
            set inType 0
            foreach l [split "[dict get $b setup]\n$body" \n] {
                if {!$inType && [regexp {^const [A-Z][A-Za-z0-9_]* = struct} $l]} { set inType 1 }
                if {$inType} {
                    append types $l\n
                    if {$l eq "\};" || [regexp {^const .*\};$} $l]} { set inType 0 }
                } else {
                    append rest $l\n
                }
            }
            emit map $file "const $name = struct \{\n$types" $b
            emit map $file "fn run(init: std.process.Init) !void \{\n    var ui: ztk.Ui = undefined;\n    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map, .webview = true });\n    defer ui.deinit();\n$rest[discards zig $rest]    try ui.run();\n\}\n\};\n\n" $b
        }
        lappend names $name
    }
    set list [join [lmap n $names { string cat ".{ \"$n\", $n.run }" }] ", "]
    emit map $file "pub fn main(init: std.process.Init) !void \{\n    const args = try init.minimal.args.toSlice(init.arena.allocator());\n    inline for (.{ $list }) |e| \{\n        if (args.len == 2 and std.mem.eql(u8, args\[1\], e\[0\])) return e\[1\](init);\n    \}\n    std.process.exit(2);\n\}\n"
    writeFile [file join $tmp zig $file] [dict get $map $file:text]
    set zig [expr {[info exists ::env(ZIG)] ? $::env(ZIG) : "zig"}]
    if {[catch {exec sh -c "$zig build doc-snippets -Ddoc-snippets=[file join $tmp zig $file] 2>&1"} out]} {
        return [explain $out $map]
    }
    return ""
}

# The program that runs the block B of LANG, as a list.
proc runner {lang b} {
    global tmp top
    set name [dict get $b name]
    switch -- $lang {
        zig { return [list [file join $top zig-out bin ztk-doc-snippets] $name] }
        go { return [list [file join $tmp go-bin [expr {[isProgram go [dict get $b body]] ? $name : "snippets"}]] $name] }
        rust { return [list [file join $tmp cargo debug [expr {[isProgram rust [dict get $b body]] ? $name : "snippets"}]] $name] }
    }
}

# Go: a package for each program, and one package for the other blocks.
proc buildGo {bs} {
    global tmp top
    set dir [file join $tmp go]
    writeFile [file join $dir go.mod] "module ztk.local/docsnippets\n\ngo 1.22\n\nrequire github.com/beetlebugorg/ztk/bindings/go v0.0.0\n\nreplace github.com/beetlebugorg/ztk/bindings/go => [file join $top bindings go]\n"
    set map {}
    set file snippets.go
    emit map $file "// Made by tools/doc-snippets.tcl from the tab groups of the docs.\npackage main\n\nimport (\n\t\"errors\"\n\t\"fmt\"\n\t\"os\"\n\n\tztk \"github.com/beetlebugorg/ztk/bindings/go\"\n)\n\nvar _ = errors.New\nvar _ = fmt.Println\n\n"
    set names {}
    foreach b $bs {
        set name [dict get $b name]
        if {[isProgram go [dict get $b body]]} {
            program map [file join $dir $name $name.go] $name.go $b
            continue
        }
        set body "[dict get $b setup]\n[dict get $b body]"
        emit map $file "func ${name}() \{\n$body\n[discards go $body]\}\n\n" $b
        lappend names $name
    }
    set cases [join [lmap n $names { string cat "\tcase \"$n\":\n\t\t${n}()\n" }] ""]
    emit map $file "func main() \{\n\tif err := ztk.Init(ztk.Options{Webview: true}); err != nil \{\n\t\tpanic(err)\n\t\}\n\tdefer ztk.Close()\n\tswitch os.Args\[1\] \{\n$cases\tdefault:\n\t\tos.Exit(2)\n\t\}\n\tztk.Run()\n\}\n"
    writeFile [file join $dir snippets $file] [dict get $map $file:text]
    set ::env(PKG_CONFIG_PATH) [file join $top zig-out lib pkgconfig]
    if {[catch {exec sh -c "cd $dir && go vet ./... 2>&1 && go build -o [file join $tmp go-bin]/ ./... 2>&1"} out]} {
        return [explain $out $map]
    }
    return ""
}

# Rust: a program in src/bin for each program, and one program for the
# other blocks, each a function with the window as its argument.
proc buildRust {bs} {
    global tmp top
    set dir [file join $tmp rust]
    writeFile [file join $dir Cargo.toml] "\[package\]\nname = \"doc-snippets\"\nversion = \"0.1.0\"\nedition = \"2021\"\npublish = false\n\n\[dependencies\]\nztk = { path = \"[file join $top bindings rust]\" }\n"
    set map {}
    set file snippets.rs
    emit map $file "// Made by tools/doc-snippets.tcl from the tab groups of the docs.\n#!\[allow(unused)\]\nuse ztk::*;\n\n"
    set names {}
    foreach b $bs {
        set name [dict get $b name]
        if {[isProgram rust [dict get $b body]]} {
            program map [file join $dir src bin $name.rs] $name.rs $b
            continue
        }
        emit map $file "fn ${name}(ztk: &std::rc::Rc<Ztk>) -> Result<()> \{\n[dict get $b setup]\n[dict get $b body]\n    Ok(())\n\}\n\n" $b
        lappend names $name
    }
    set cases [join [lmap n $names { string cat "        \"$n\" => ${n}(&ztk)?,\n" }] ""]
    emit map $file "fn main() -> Result<()> \{\n    let ztk = std::rc::Rc::new(Ztk::new(Options { webview: true, ..Default::default() })?);\n    match std::env::args().nth(1).unwrap_or_default().as_str() \{\n$cases        _ => std::process::exit(2),\n    \}\n    ztk.run();\n    Ok(())\n\}\n"
    writeFile [file join $dir src bin $file] [dict get $map $file:text]
    set lib [file join $top zig-out lib]
    set ::env(ZTK_LIB_DIR) $lib
    set ::env(CARGO_TARGET_DIR) [file join $tmp cargo]
    set ::env(RUSTFLAGS) "-C link-arg=-Wl,-rpath,$lib"
    if {[catch {exec sh -c "cd $dir && cargo build -q --bins 2>&1"} out]} {
        return [explain $out $map]
    }
    return ""
}

# Writes the picture of the main window to $env(ZTK_SHOT) and exits: the
# script of ZTK_SCRIPT for libztk, and the end of the Tcl block.
set shotScript {
    update
    set f [open $env(ZTK_SHOT) wb]
    puts -nonewline $f [binary decode base64 [ztk::snapshot .]]
    close $f
    exit
}
writeFile [file join $tmp shot.tcl] $shotScript

# Runs PROGRAM with the headless backend and the environment of the dict
# ENV. Gives the empty string, or the reason of a failure.
proc runShot {env args} {
    set keep [array get ::env]
    set ::env(ZTK_HEADLESS) 1
    dict for {k v} $env { set ::env($k) $v }
    set rc [catch {exec {*}$args 2>@1} out]
    array unset ::env
    array set ::env $keep
    if {$rc} { return "the run failed: [string range $out 0 400]" }
    return ""
}

# Compares two PNG files. Gives the empty string, or the reason of a
# difference.
proc compare {a b} {
    foreach v {ia ib} file [list $a $b] {
        if {![file exists $file]} { return "no picture" }
        set $v [image create photo -file $file]
    }
    set wa [image width $ia]; set ha [image height $ia]
    set wb [image width $ib]; set hb [image height $ib]
    if {$wa != $wb || $ha != $hb} {
        image delete $ia $ib
        return "the size is ${wb}x$hb, the Tcl block ${wa}x$ha"
    }
    set bad 0
    foreach ra [$ia data] rb [$ib data] {
        if {$ra eq $rb} { continue }
        foreach pa $ra pb $rb {
            if {$pa eq $pb} { continue }
            scan $pa #%2x%2x%2x r1 g1 b1
            scan $pb #%2x%2x%2x r2 g2 b2
            if {abs($r1 - $r2) > 24 || abs($g1 - $g2) > 24 || abs($b1 - $b2) > 24} { incr bad }
        }
    }
    image delete $ia $ib
    set share [expr {100.0 * $bad / ($wa * $ha)}]
    if {$share > 1.0} { return [format "%.2f%% of the pixels differ" $share] }
    return ""
}

proc say {b state {why ""}} {
    puts [string trimright "[where $b] [dict get $b lang] $state $why"]
    if {$state eq "FAIL"} { set ::failed 1 }
}

# The pictures of the Tcl blocks: group -> the file.
set refs {}
dict for {g b} $tclOf {
    set ref [file join $tmp tcl-$g.png]
    writeFile [file join $tmp tcl-$g.tcl] "[dict get $b setup]\n[dict get $b body]\n$shotScript"
    set why [runShot [list ZTK_SHOT $ref] $ztk --headless --allow file,channels,env,webview [file join $tmp tcl-$g.tcl]]
    if {$why ne ""} { say $b FAIL $why; continue }
    dict set refs $g $ref
}

foreach lang {zig go rust} {
    set bs [lmap b $blocks { expr {[dict get $b lang] eq $lang ? $b : [continue]} }]
    if {![llength $bs]} { continue }
    set exe [expr {$lang eq "rust" ? "cargo" : $lang}]
    if {$lang ne "zig" && [tool $exe] eq ""} {
        foreach b $bs { say $b [expr {$strict ? "FAIL" : "skip"}] "no $exe on the PATH" }
        continue
    }
    set err [build[string totitle $lang] $bs]
    if {$err ne ""} {
        puts "$lang build FAIL\n$err"
        foreach b $bs { say $b FAIL "the build failed" }
        continue
    }
    foreach b $bs {
        set g [dict get $b group]
        if {[dict get $b build]} {
            say $b ok "built; the page asks for no run"
            continue
        }
        if {![dict exists $refs $g]} {
            say $b ok "built; no Tcl block to compare"
            continue
        }
        set shot [file join $tmp $lang-[dict get $b name].png]
        if {$lang eq "zig"} {
            set extra [list ZTK_SCREENSHOT $shot]
        } else {
            set extra [list ZTK_SHOT $shot ZTK_SCRIPT [file join $tmp shot.tcl]]
        }
        set why [runShot $extra {*}[runner $lang $b]]
        if {$why eq ""} { set why [compare [dict get $refs $g] $shot] }
        say $b [expr {$why eq "" ? "ok" : "FAIL"}] $why
    }
}
exit $failed
