# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Measures how much of ztk each language binding covers: the widgets,
# the options of each widget, and the commands of Tk and ztk.
#
# The Tcl side is the build that runs this script: a new widget of each
# class gives its options, as in tools/api-index.tcl. The Zig side is
# the source of the Zig API: each file of src/api/widgets/ names its Tk
# command and has a field for each option. The Go and Rust bindings are
# generated from the Zig API (tools/api-gen.zig), so the script checks
# that each of them has a maker for each kind of the Zig API, and gives
# them the coverage of Zig. An option field `x_y` covers the option
# `-xy`; `a11y` is no Tk option.
#
# Use, from the top of the repository:
#   zig-out/bin/ztk --headless --exit-after-frames 1 --allow exec,webview tools/api-parity.tcl report
#     prints the table of coverage in Markdown
#   zig-out/bin/ztk --headless --exit-after-frames 1 --allow exec,webview tools/api-parity.tcl check
#     compares the counts of gaps with tools/api-parity.txt, and exits
#     with 1 when a count is larger. A smaller count prints the new
#     line to put in the file.

set mode [lindex $argv 0]
if {$mode ni {report check}} {
    puts stderr "usage: api-parity.tcl report|check"
    exit 2
}

proc readfile {path} {
    set f [open $path r]
    fconfigure $f -encoding utf-8
    set s [read $f]
    close $f
    return $s
}

# The widget classes of ztk: the list of tools/api-index.tcl.
set classes {}
set widgets {
    frame label button checkbutton radiobutton entry spinbox scale scrollbar
    listbox canvas labelframe message panedwindow menubutton menu toplevel
    text ttk::frame ttk::label ttk::button ttk::checkbutton
    ttk::radiobutton ttk::entry ttk::combobox ttk::spinbox ttk::scale
    ttk::scrollbar ttk::progressbar ttk::separator ttk::sizegrip
    ttk::labelframe ttk::notebook ttk::panedwindow ttk::menubutton
    ttk::treeview ztk::terminal ztk::badge ztk::webview ztk::chart
}
foreach cmd $widgets {
    if {[llength [info commands $cmd]] == 0} continue
    set w .parity[incr n]
    if {[catch {$cmd $w}]} continue
    set opts {}
    foreach o [$w configure] {
        # An alias such as -bd has two elements.
        if {[llength $o] == 5} { lappend opts [lindex $o 0] }
    }
    dict set classes $cmd [lsort $opts]
    destroy $w
}

# The commands of Tk and ztk that are not widgets. The Tcl core is not
# here: each binding reaches it with Eval.
set tkcmds {
    bell bind bindtags clipboard destroy event focus font grab grid image
    lower option pack place raise selection tk tkwait update winfo wm
    tk_chooseColor tk_chooseDirectory tk_getOpenFile tk_getSaveFile
    tk_messageBox tk_popup ttk::style
}
foreach cmd [lsort [info commands ::ztk::*]] {
    set cmd [string trimleft $cmd :]
    # A widget that a headless app can not create, such as ztk::webview
    # with no web engine, is still a widget, not a command.
    if {![dict exists $classes $cmd] && $cmd ni $widgets} { lappend tkcmds $cmd }
}

# The Zig API: the Tk command and the option fields of each kind.
set zig {}
foreach file [lsort [glob src/api/widgets/*.zig]] {
    set src [readfile $file]
    if {![regexp {(?:Handle|Base\(@This\(\),)\s*\(?"([^"]+)"} $src -> cmd]} continue
    # spec.Options gives a kind each option of its class: the fields are
    # those of the options struct of the generated Rust file.
    set rs bindings/rust/src/widgets/[file rootname [file tail $file]].rs
    if {[file exists $rs]} { set src [readfile $rs] }
    set opts {}
    foreach {-> name} [regexp -all -inline -line {^\s+(?:pub )?([a-z_0-9]+): [^=,]+[=,]} $src] {
        if {$name in {a11y widget}} continue
        lappend opts -[string map {_ {}} $name]
    }
    dict set zig $cmd [lsort -unique $opts]
}

# The functions of the Zig API on the UI and on a widget, and the Tk
# command that each one covers.
set zigfns {}
foreach file {src/api/Ui.zig src/api/Widget.zig} {
    foreach {-> name} [regexp -all -inline -line {^\s*pub fn ([a-zA-Z0-9_]+)\(} [readfile $file]] {
        lappend zigfns $name
    }
}
set covers {
    pack pack grid grid place place bind bind eventGenerate event focus focus grabSet grab
    raise raise lower lower bell bell clipboardGet clipboard winfoWidth winfo destroy destroy update update title wm
    accessible ztk::accessible announce ztk::announce toast ztk::toast has ztk::has getPackage ztk::get platformOs ztk::platform
    tooltip ztk::tooltip popup tk_popup messageBox tk_messageBox chooseColor tk_chooseColor
    getOpenFile tk_getOpenFile getSaveFile tk_getSaveFile chooseDirectory tk_chooseDirectory
    styleAdd ztk::style classAdd ztk::class ttkStyleSet ttk::style
    bindtagsGet bindtags fontCreate font imageCreatePhoto image optionAdd option
    selectionGet selection tkGetAppname tk tkwaitVariable tkwait
    clockGet ztk::clock keyboardShow ztk::keyboard snapshot ztk::snapshot tree ztk::tree recentAdd ztk::recent
    taskbarSetProgress ztk::taskbar hotkeyAdd ztk::hotkey shortcutAdd ztk::shortcut limitCompute ztk::limit
    injectPress ztk::inject photoResize ztk::photo animate ztk::animate flexContainer ztk::flex
    trayCreate ztk::tray dndDrag ztk::dnd titlebar ztk::titlebar
    debugWhy ztk::debug gameLoop ztk::game sceneCreate ztk::scene drawCreate ztk::draw
    canvasEditorSelect ztk::canvas lamplightSet ztk::lamplight documentCreate ztk::document documentsOpen ztk::documents
    pdfview ztk::pdfview
}
set zigcmds {}
foreach {fn cmd} $covers {
    if {$fn in $zigfns} { lappend zigcmds $cmd }
}

# The makers of the Go and Rust bindings.
set gosrc ""
foreach f [glob -nocomplain bindings/go/*.go] { append gosrc [readfile $f] }
set rssrc ""
foreach f [glob -nocomplain bindings/rust/src/*.rs bindings/rust/src/widgets/*.rs bindings/rust/src/calls/*.rs] { append rssrc [readfile $f] }
proc kindName {cmd} {
    set base [lindex [split $cmd :] end]
    return [string totitle $base]
}

# The gaps.
set rows {}
set miss_widgets 0
set miss_options 0
set all_options 0
foreach cmd [dict keys $classes] {
    set tk [dict get $classes $cmd]
    incr all_options [llength $tk]
    if {[dict exists $zig $cmd]} {
        set have [dict get $zig $cmd]
        set n 0
        foreach o $tk { if {$o in $have} { incr n } }
        set k [kindName $cmd]
        set go [expr {[string first "func (u *App) ${k}(" $gosrc] >= 0 ? "yes" : "no"}]
        set rs [expr {[string first "pub fn [string tolower $k](" $rssrc] >= 0 ? "yes" : "no"}]
        incr miss_options [expr {[llength $tk] - $n}]
        lappend rows [list $cmd yes $go $rs "$n of [llength $tk]"]
    } else {
        incr miss_widgets
        incr miss_options [llength $tk]
        lappend rows [list $cmd no no no "0 of [llength $tk]"]
    }
}
set miss_cmds {}
foreach c $tkcmds {
    if {$c ni $zigcmds} { lappend miss_cmds $c }
}

# The tab groups of the docs (`<!-- tabs -->` to `<!-- end tabs -->`)
# with an example in Zig, Go, or Rust: each one needs all three, and
# Tcl. A group with only other tabs, such as the platforms, is not one.
# A line `<!-- tabs for: A, B -->` right before a group gives the
# languages of a topic that only they have, such as the Tcl of a Go or
# Rust app, or the languages of a WebAssembly module: the group needs
# those.
set langs {Tcl Zig Go Rust}
set miss_tabs {}
foreach file [lsort [split [exec git ls-files -- docs/*.md] \n]] {
    set ln 0
    if {[string match docs/dev/* $file]} continue
    set lines [split [readfile $file] \n]
    set in 0
    set scope {}
    foreach l $lines {
        incr ln
        if {[regexp {^<!-- tabs for: (.+?) -->$} [string trim $l] -> names]} {
            set scope [lmap n [split $names ,] {string trim $n}]
            continue
        }
        if {[string trim $l] eq "<!-- tabs -->"} { set in 1; set tabs {}; set start $ln; set need [expr {[llength $scope] ? $scope : $langs}]; set scope {}; continue }
        if {[string trim $l] ne ""} { set scope {} }
        if {!$in} continue
        if {[regexp {^<!-- tab: (.+?) -->} $l -> name]} { lappend tabs $name }
        if {[string trim $l] eq "<!-- end tabs -->"} {
            set in 0
            if {[llength [lmap t $tabs {expr {$t in {Zig Go Rust} ? $t : [continue]}}]] == 0} continue
            set lack [lmap t $need {expr {$t ni $tabs ? $t : [continue]}}]
            if {[llength $lack]} { lappend miss_tabs "$file:$start: no [join $lack {, }]" }
        }
    }

}

# The ztk:: commands that are a Tcl proc. The owner rule of ztk#1547:
# each ztk:: command has a Zig implementation, and Tcl is the thin
# layer, so this count only falls.
set tclprocs {}
foreach c [lsort [info commands ::ztk::*]] {
    if {[info procs $c] ne ""} { lappend tclprocs [string range $c 2 end] }
}

set counts [list widgets $miss_widgets options $miss_options commands [llength $miss_cmds] tabs [llength $miss_tabs] procs [llength $tclprocs]]

if {$mode eq "report"} {
    puts "| Widget | Zig | Go | Rust | Options in Zig, Go, and Rust |"
    puts "|---|---|---|---|---|"
    foreach r $rows { puts "| `[lindex $r 0]` | [join [lrange $r 1 end] { | }] |" }
    puts ""
    puts "Widgets: [expr {[dict size $classes] - $miss_widgets}] of [dict size $classes]. Options: [expr {$all_options - $miss_options}] of $all_options. Commands: [expr {[llength $tkcmds] - [llength $miss_cmds]}] of [llength $tkcmds]."
    puts ""
    if {[llength $miss_cmds]} {
        puts "Commands with no form in Zig, Go, or Rust: [join [lmap c $miss_cmds {format `%s` $c}] {, }]."
    } else {
        puts "Each command has a form in Zig, Go, and Rust."
    }
    puts ""
    puts "Tab groups of the docs with no example in a language:"
    puts ""
    foreach m $miss_tabs { puts "- $m" }
    puts ""
    puts "The ztk:: commands that are a Tcl proc ([llength $tclprocs]): [join [lmap c $tclprocs {format `%s` $c}] {, }]."
    exit 0
}

set old [dict create {*}[readfile tools/api-parity.txt]]
set bad 0
dict for {k v} $counts {
    if {![dict exists $old $k]} { puts "FAIL: tools/api-parity.txt has no count of $k"; set bad 1; continue }
    set was [dict get $old $k]
    if {$v > $was} {
        if {$k eq "procs"} {
            puts "FAIL: the ztk:: commands that are a Tcl proc grew from $was to $v: write the new command in Zig (ztk#1547)"
        } else {
            puts "FAIL: the gaps of $k grew from $was to $v: give the new $k a form in Zig, Go, and Rust (ztk#1547)"
        }
        set bad 1
    } elseif {$v < $was} {
        puts "the gaps of $k fell from $was to $v: write $counts in tools/api-parity.txt"
    }
}
if {!$bad} { puts "ok: gaps $counts" }
exit $bad
