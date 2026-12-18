# The store of the Workshop: the settings and the programs. Each value
# is a file with a name relative to the store, and each value file is a
# Tcl dict:
#
#   settings                      key, model, boot
#   programs/NAME/state           good, trial, grants, prompt, pinned
#   programs/NAME/vN/manifest.json and main.tcl
#
# On a desktop the store is a folder of the host; on TclOS it is the
# command tclos::store of the board (names, get, put, delete), where a
# put replaces a file at once. The key is in the settings only: in a
# folder the file has the mode 0600, and no proc of the Workshop writes
# the key to a log or to the screen.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::store {
    variable dir ""
    # files (a folder of the host) or tclos (tclos::store of the board).
    variable kind files
}

# Opens the store: a folder, or the store of the board with -tclos.
proc ::workshop::store::init {folder} {
    variable dir
    variable kind
    if {$folder eq "-tclos"} {
        set kind tclos
        set dir ""
        return
    }
    set kind files
    set dir [file normalize $folder]
    file mkdir [file join $dir programs]
}

# The few operations of a backend, on names relative to the store.
proc ::workshop::store::Get {name} {
    variable dir
    variable kind
    if {$kind eq "tclos"} {
        if {[catch {tclos::store get $name} d]} { return "" }
        return [encoding convertfrom utf-8 $d]
    }
    set path [file join $dir $name]
    if {![file exists $path]} { return "" }
    set f [open $path r]
    fconfigure $f -encoding utf-8
    set d [read $f]
    close $f
    return $d
}

proc ::workshop::store::Has {name} {
    variable dir
    variable kind
    if {$kind eq "tclos"} { return [expr {$name in [tclos::store names $name]}] }
    file exists [file join $dir $name]
}

# Writes a file. In a folder it goes through a new file and a rename,
# so a cut of the power leaves the old file or the new one.
proc ::workshop::store::Put {name data {private 0}} {
    variable dir
    variable kind
    if {$kind eq "tclos"} {
        tclos::store put $name [encoding convertto utf-8 $data]
        return
    }
    set path [file join $dir $name]
    file mkdir [file dirname $path]
    set tmp $path.new
    set f [open $tmp w]
    fconfigure $f -encoding utf-8
    if {$private} { catch {file attributes $tmp -permissions 0600} }
    puts -nonewline $f $data
    close $f
    file rename -force $tmp $path
}

# The names of the folders just below the folder PREFIX.
proc ::workshop::store::Dirs {prefix} {
    variable dir
    variable kind
    if {$kind eq "tclos"} {
        set out {}
        foreach n [tclos::store names $prefix/] {
            set rest [string range $n [string length $prefix/] end]
            set i [string first / $rest]
            if {$i > 0} { lappend out [string range $rest 0 [expr {$i - 1}]] }
        }
        return [lsort -unique $out]
    }
    lsort [lmap d [glob -nocomplain -type d -directory [file join $dir $prefix] *] {file tail $d}]
}

# Deletes the folder PREFIX and each file in it.
proc ::workshop::store::DeleteAll {prefix} {
    variable dir
    variable kind
    if {$kind eq "tclos"} {
        foreach n [tclos::store names $prefix/] { tclos::store delete $n }
        return
    }
    file delete -force [file join $dir $prefix]
}

proc ::workshop::store::ReadDict {name} {
    set d [Get $name]
    if {[catch {dict size $d}]} { return {} }
    return $d
}

proc ::workshop::store::settings {} { ReadDict settings }

proc ::workshop::store::setting {key {default ""}} {
    set s [settings]
    if {[dict exists $s $key]} { return [dict get $s $key] }
    return $default
}

proc ::workshop::store::setSettings {args} {
    Put settings [dict merge [settings] $args] 1
}

# The first run needs a key and a model.
proc ::workshop::store::configured {} {
    expr {[setting key] ne "" && [setting model] ne ""}
}

# The folder of the data of a program, for its store service. On the
# board, files.zig gives each program its own root.
proc ::workshop::store::ProgDir {name} {
    variable dir
    return [file join $dir programs $name]
}

proc ::workshop::store::programs {} {
    set out {}
    foreach n [Dirs programs] {
        if {[good $n] ne "" || [state $n trial] ne ""} { lappend out $n }
    }
    return $out
}

proc ::workshop::store::state {name {key ""}} {
    set s [ReadDict programs/$name/state]
    if {$key eq ""} { return $s }
    if {[dict exists $s $key]} { return [dict get $s $key] }
    return ""
}

proc ::workshop::store::setState {name args} {
    Put programs/$name/state [dict merge [state $name] $args]
}

proc ::workshop::store::good {name} { state $name good }

# Adds a version of a program from a parsed answer, as the trial
# version, and gives its number.
proc ::workshop::store::addVersion {name answer prompt} {
    set n 1
    while {[Has programs/$name/v$n/main.tcl]} { incr n }
    Put programs/$name/v$n/manifest.json [dict get $answer json]
    Put programs/$name/v$n/main.tcl [dict get $answer main]
    setState $name trial $n prompt $prompt
    return $n
}

proc ::workshop::store::version {name n} {
    set js [Get programs/$name/v$n/manifest.json]
    return [dict create manifest [json::json2dict $js] json $js main [Get programs/$name/v$n/main.tcl]]
}

# The trial version ran with no error: it is the good version now.
proc ::workshop::store::keep {name n} {
    setState $name good $n trial ""
}

# The trial version failed: the last good version stays.
proc ::workshop::store::drop {name n} {
    if {[state $name trial] eq $n} { setState $name trial "" }
}

proc ::workshop::store::delete {name} {
    DeleteAll programs/$name
    if {[setting boot] eq $name} { setSettings boot "" }
}
