# The store of the Workshop: the settings and the programs, in a folder
# that the host gives. Each value file is a Tcl dict.
#
#   DIR/settings      key, model
#   DIR/programs/NAME/state       good, trial, grants, prompt, pinned
#   DIR/programs/NAME/vN/manifest.json and main.tcl
#
# The key is in the settings file only: the file has the mode 0600, and
# no proc of the Workshop writes the key to a log or to the screen.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::store {
    variable dir ""
}

proc ::workshop::store::init {folder} {
    variable dir
    set dir [file normalize $folder]
    file mkdir [file join $dir programs]
}

proc ::workshop::store::ReadDict {path} {
    if {![file exists $path]} { return {} }
    set f [open $path r]
    fconfigure $f -encoding utf-8
    set d [read $f]
    close $f
    if {[catch {dict size $d}]} { return {} }
    return $d
}

# Writes a file through a new file and a rename, so a cut of the power
# leaves the old file or the new one.
proc ::workshop::store::WriteFile {path data {private 0}} {
    set tmp $path.new
    set f [open $tmp w]
    fconfigure $f -encoding utf-8
    if {$private} { catch {file attributes $tmp -permissions 0600} }
    puts -nonewline $f $data
    close $f
    file rename -force $tmp $path
}

proc ::workshop::store::settings {} {
    variable dir
    return [ReadDict [file join $dir settings]]
}

proc ::workshop::store::setting {key {default ""}} {
    set s [settings]
    if {[dict exists $s $key]} { return [dict get $s $key] }
    return $default
}

proc ::workshop::store::setSettings {args} {
    variable dir
    set s [dict merge [settings] $args]
    WriteFile [file join $dir settings] $s 1
}

# The first run needs a key and a model.
proc ::workshop::store::configured {} {
    expr {[setting key] ne "" && [setting model] ne ""}
}

proc ::workshop::store::ProgDir {name} {
    variable dir
    return [file join $dir programs $name]
}

proc ::workshop::store::programs {} {
    variable dir
    set out {}
    foreach d [lsort [glob -nocomplain -type d -directory [file join $dir programs] *]] {
        set n [file tail $d]
        if {[good $n] ne "" || [state $n trial] ne ""} { lappend out $n }
    }
    return $out
}

proc ::workshop::store::state {name {key ""}} {
    set s [ReadDict [file join [ProgDir $name] state]]
    if {$key eq ""} { return $s }
    if {[dict exists $s $key]} { return [dict get $s $key] }
    return ""
}

proc ::workshop::store::setState {name args} {
    set s [dict merge [state $name] $args]
    WriteFile [file join [ProgDir $name] state] $s
}

proc ::workshop::store::good {name} { state $name good }

# Adds a version of a program from a parsed answer, as the trial
# version, and gives its number.
proc ::workshop::store::addVersion {name answer prompt} {
    set pd [ProgDir $name]
    file mkdir $pd
    set n 1
    while {[file exists [file join $pd v$n]]} { incr n }
    set vd [file join $pd v$n]
    file mkdir $vd
    WriteFile [file join $vd manifest.json] [dict get $answer json]
    WriteFile [file join $vd main.tcl] [dict get $answer main]
    setState $name trial $n prompt $prompt
    return $n
}

proc ::workshop::store::version {name n} {
    set vd [file join [ProgDir $name] v$n]
    set f [open [file join $vd main.tcl] r]; fconfigure $f -encoding utf-8; set main [read $f]; close $f
    set f [open [file join $vd manifest.json] r]; fconfigure $f -encoding utf-8; set js [read $f]; close $f
    return [dict create manifest [json::json2dict $js] json $js main $main]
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
    file delete -force [ProgDir $name]
    if {[setting boot] eq $name} { setSettings boot "" }
}
