# The run of a program: a safe child interpreter with only the services
# that the user granted. The child has the commands of a safe interp of
# Tcl (interp create -safe: the Safe Base of Tcl needs the capability
# package, which the board does not give). `display` gives it Tk in a
# frame of the Workshop (safe::loadTk -use). `store` gives it open,
# glob, and file inside the folder of the program; on the board, where
# the store is tclos::store, a file is the key programs/NAME/data/PATH,
# and open gives a channel in memory that writes the key at its close. A service that the user denied, or that the board does not
# have yet, is a command that fails with SVC DENIED or SVC UNAVAILABLE.
#
# An error of the main script, or a background error, ends the run and
# goes to the error callback with the message, the code, and the stack.
# A trial version that runs the trial time with no error is kept.
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::run {
    variable trial_ms 10000
    variable current ""
    # The count of runs: a late call names a run by its count.
    variable gen 0
    variable state
    array set state {}
    variable mem
    array set mem {}
}

# The commands of each service that the Workshop gives through an alias.
proc ::workshop::run::Commands {service} {
    switch -- $service {
        store { return {open glob file} }
        net { return {http::geturl} }
        audio.out - audio.in { return {audio} }
        bt { return {bt} }
        default { return {} }
    }
}

proc ::workshop::run::Svc {code service args} {
    return -code error -errorcode [list SVC $code $service] "the service \"$service\" is [expr {$code eq "DENIED" ? "not granted" : "not on this device"}]"
}

# A path of the child inside the folder of the program, or an error.
proc ::workshop::run::Inside {root path} {
    set full [file normalize [file join $root $path]]
    if {$full ne $root && ![string match $root/* $full]} {
        return -code error -errorcode [list POSIX EACCES] "\"$path\" is outside the folder of the program"
    }
    return $full
}

proc ::workshop::run::Open {c root path {mode r} args} {
    set f [open [Inside $root $path] $mode {*}$args]
    interp transfer {} $f $c
    return $f
}

# The store of the board: the path of a file in the folder of the
# program, as a key. A path has no part "..", ".", or empty.
proc ::workshop::run::Key {root path} {
    set parts [split $path /]
    if {$path eq "" || [string index $path 0] eq "/" || [lsearch -exact $parts ..] >= 0 || [lsearch -exact $parts .] >= 0 || [lsearch -exact $parts ""] >= 0} {
        return -code error -errorcode [list POSIX EACCES] "\"$path\" is outside the folder of the program"
    }
    return $root/$path
}

proc ::workshop::run::KeyOpen {c root path {mode r} args} {
    set key [Key $root $path]
    set m [string index $mode 0]
    switch -- $m {
        r { if {![::workshop::store::Has $key]} { return -code error -errorcode {POSIX ENOENT} "couldn't open \"$path\": no such file or directory" } }
        w - a {}
        default { return -code error "bad access mode \"$mode\"" }
    }
    # The channel moves bytes: the text of the store in UTF-8.
    set data [expr {$m ne "w" && [::workshop::store::Has $key] ? [encoding convertto utf-8 [::workshop::store::Get $key]] : ""}]
    set ch [chan create [expr {$m eq "r" ? "read" : "write"}] ::workshop::run::Mem]
    variable mem
    set mem($ch) [list key $key data [expr {$m eq "r" ? $data : ""}] keep [expr {$m eq "a" ? $data : ""}] write [expr {$m ne "r"}]]
    interp transfer {} $ch $c
    return $ch
}

# The handler of a channel in memory: it reads its data, or keeps what
# is written and puts it in the store at the close.
proc ::workshop::run::Mem {cmd ch args} {
    variable mem
    switch -- $cmd {
        initialize { return {initialize finalize watch read write} }
        watch { return }
        read {
            set n [lindex $args 0]
            set d [dict get $mem($ch) data]
            dict set mem($ch) data [string range $d $n end]
            return [string range $d 0 [expr {$n - 1}]]
        }
        write {
            set d [lindex $args 0]
            dict append mem($ch) keep $d
            return [string length $d]
        }
        finalize {
            if {[info exists mem($ch)]} {
                if {[dict get $mem($ch) write]} { ::workshop::store::Put [dict get $mem($ch) key] [encoding convertfrom utf-8 [dict get $mem($ch) keep]] }
                unset mem($ch)
            }
            return
        }
    }
}

proc ::workshop::run::KeyNames {root} {
    set out {}
    foreach k [tclos::store names $root/] { lappend out [string range $k [string length $root/] end] }
    return $out
}

proc ::workshop::run::KeyGlob {root args} {
    set pats {}
    foreach a $args { if {![string match -* $a] && $a ni {f d}} { lappend pats $a } }
    set out {}
    foreach f [KeyNames $root] {
        foreach p $pats { if {[string match $p $f]} { lappend out $f; break } }
    }
    return [lsort -unique $out]
}

proc ::workshop::run::KeyFile {root sub args} {
    switch -- $sub {
        exists - isfile { return [::workshop::store::Has [Key $root [lindex $args end]]] }
        isdirectory {
            set p [lindex $args end]
            Key $root $p
            foreach f [KeyNames $root] { if {[string match $p/* $f]} { return 1 } }
            return 0
        }
        size {
            set k [Key $root [lindex $args end]]
            if {![::workshop::store::Has $k]} { return -code error -errorcode {POSIX ENOENT} "could not read \"[lindex $args end]\": no such file or directory" }
            return [string length [encoding convertto utf-8 [::workshop::store::Get $k]]]
        }
        mtime { return 0 }
        mkdir { foreach a $args { Key $root $a }; return }
        delete {
            foreach a $args {
                if {[string match -* $a]} { continue }
                set k [Key $root $a]
                foreach n [tclos::store names $k] { if {$n eq $k || [string match $k/* $n]} { tclos::store delete $n } }
            }
            return
        }
        join - tail - dirname - extension - rootname - split { return [file $sub {*}$args] }
        default {
            return -code error -errorcode [list SVC DENIED store] "file $sub is not in the service store"
        }
    }
}

proc ::workshop::run::Glob {root args} {
    set pats {}
    set opts {}
    foreach a $args {
        if {[string match -* $a]} { lappend opts $a } else { lappend pats $a }
    }
    set out {}
    foreach p $pats {
        foreach f [glob -nocomplain -directory $root -tails {*}[lsearch -all -inline -exact $opts -type] $p] {
            lappend out $f
        }
    }
    return [lsort $out]
}

proc ::workshop::run::File {root sub args} {
    switch -- $sub {
        exists - isfile - isdirectory - size - mtime - delete - mkdir {
            set paths {}
            foreach a $args { if {[string match -* $a]} { lappend paths $a } else { lappend paths [Inside $root $a] } }
            return [file $sub {*}$paths]
        }
        join - tail - dirname - extension - rootname - split { return [file $sub {*}$args] }
        default {
            return -code error -errorcode [list SVC DENIED store] "file $sub is not in the service store"
        }
    }
}

# Starts version N of program NAME. HOST is the frame for the display.
# DONE is a command prefix that gets: ok NAME N, or error NAME N MSG CODE
# STACK.
proc ::workshop::run::start {name n host done} {
    variable current
    variable state
    variable trial_ms
    stop
    set v [::workshop::store::version $name $n]
    set m [dict get $v manifest]
    set grants [::workshop::store::state $name grants]
    variable gen
    set c [interp create -safe]
    set current $c
    incr gen
    array unset state
    array set state [list name $name n $n done $done ended 0 gen $gen]
    set board [expr {$::workshop::store::kind eq "tclos"}]
    if {$board} {
        set root programs/$name/data
    } else {
        set root [file normalize [file join [::workshop::store::ProgDir $name] data]]
        file mkdir $root
    }
    set wanted [dict keys [dict get $m services]]
    foreach s {store net audio.out audio.in bt} {
        set granted [expr {$s in $wanted && [dict exists $grants $s] && [dict get $grants $s]}]
        foreach cmd [Commands $s] {
            if {!$granted} {
                interp alias $c $cmd {} ::workshop::run::Svc DENIED $s
            } elseif {$s eq "store"} {
                set p [expr {$board ? "Key" : ""}]
                switch -- $cmd {
                    open { interp alias $c open {} ::workshop::run::${p}Open $c $root }
                    glob { interp alias $c glob {} ::workshop::run::${p}Glob $root }
                    file { interp alias $c file {} ::workshop::run::${p}File $root }
                }
            } else {
                interp alias $c $cmd {} ::workshop::run::Svc UNAVAILABLE $s
            }
        }
    }
    if {"display" in $wanted && [dict exists $grants display] && [dict get $grants display]} {
        safe::loadTk $c -use [winfo id $host]
    }
    interp bgerror $c [list ::workshop::run::BgError $gen]
    if {[catch {$c eval [dict get $v main]} msg opts]} {
        End $gen error $msg [dict get $opts -errorcode] [dict get $opts -errorinfo]
        return
    }
    set state(timer) [after $trial_ms [list ::workshop::run::End $gen ok]]
}

proc ::workshop::run::BgError {g msg opts} {
    End $g error $msg [dict get $opts -errorcode] [dict get $opts -errorinfo]
}

# Ends the trial of run G: ok keeps the version; error drops it and
# stops the child.
proc ::workshop::run::End {g how args} {
    variable current
    variable state
    if {$current eq "" || $g != $state(gen) || $state(ended)} { return }
    set state(ended) 1
    catch {after cancel $state(timer)}
    set name $state(name)
    set n $state(n)
    if {$how eq "ok"} {
        if {[::workshop::store::state $name trial] eq $n} { ::workshop::store::keep $name $n }
        uplevel #0 [list {*}$state(done) ok $name $n]
        return
    }
    ::workshop::store::drop $name $n
    after idle [list ::workshop::run::stop $g]
    uplevel #0 [list {*}$state(done) error $name $n {*}$args]
}

# Stops the running program, or only the run G.
proc ::workshop::run::stop {{g ""}} {
    variable current
    variable state
    if {$current eq "" || ($g ne "" && $g != $state(gen))} { return }
    catch {after cancel $state(timer)}
    catch {interp delete $current}
    set current ""
}

proc ::workshop::run::running {} {
    variable current
    return $current
}
