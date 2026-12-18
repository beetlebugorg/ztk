# The run of a program: a safe child interpreter with only the services
# that the user granted. The child has the commands of a safe interp of
# Tcl. `display` gives it Tk in a frame of the Workshop (safe::loadTk
# -use). `store` gives it open, glob, and file inside the folder of the
# program. A service that the user denied, or that the board does not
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
    # The count of runs: safe::interpCreate gives a name again after a
    # delete, so a late call names a run by its count.
    variable gen 0
    variable state
    array set state {}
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
    set c [safe::interpCreate]
    set current $c
    incr gen
    array unset state
    array set state [list name $name n $n done $done ended 0 gen $gen]
    set root [file normalize [file join [::workshop::store::ProgDir $name] data]]
    file mkdir $root
    set wanted [dict keys [dict get $m services]]
    foreach s {store net audio.out audio.in bt} {
        set granted [expr {$s in $wanted && [dict exists $grants $s] && [dict get $grants $s]}]
        foreach cmd [Commands $s] {
            if {!$granted} {
                interp alias $c $cmd {} ::workshop::run::Svc DENIED $s
            } elseif {$s eq "store"} {
                switch -- $cmd {
                    open { interp alias $c open {} ::workshop::run::Open $c $root }
                    glob { interp alias $c glob {} ::workshop::run::Glob $root }
                    file { interp alias $c file {} ::workshop::run::File $root }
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
    catch {safe::interpDelete $current}
    set current ""
}

proc ::workshop::run::running {} {
    variable current
    return $current
}
