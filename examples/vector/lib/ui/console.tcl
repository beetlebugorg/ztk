# The console: Tcl that draws, in a child interpreter with a compute
# limit and a memory limit, so a script with no end gives an error and
# the app goes on. The child has the commands of ztcl and a few aliases
# to the drawing; it has no `exit` and no file of the host.
namespace eval vector::console {
    variable lines {}      ;# the last 200 lines of the output
    variable history {}    ;# the scripts, oldest first
    variable pos 0         ;# the place in the history of Up and Down
    variable line ""       ;# the text of the entry
    variable samples {
        {for {set i 0} {$i < 48} {incr i} {set a [expr {$i * 0.4}]; set r [expr {14 + $i * 3.2}]; shape oval [expr {320 + $r * cos($a) - 9}] [expr {220 + $r * sin($a) - 9}] 18 18 -fill [format #%02x%02x%02x [expr {250 - $i * 4}] [expr {90 + $i * 3}] 220] -width 0}}
        {for {set y 0} {$y < 4} {incr y} {for {set x 0} {$x < 6} {incr x} {shape rect [expr {40 + $x * 50}] [expr {40 + $y * 50}] 40 40 -fill [lindex {#f87171 #fbbf24 #34d399 #60a5fa} $y]}}}
        {each s {if {[shape get $s type] eq "oval"} {shape config $s -opacity 0.6}}}
    }
}

proc vector::console::create {w} {
    variable history
    variable samples
    variable pos
    ttk::frame $w -padding {12 6}
    ztk::class $w add console
    text $w.out -height 3 -wrap word -state disabled -takefocus 0 -highlightthickness 0
    ztk::class $w.out add conout
    ttk::label $w.p -text %
    ztk::class $w.p add muted
    ttk::entry $w.e -textvariable ::vector::console::line
    grid $w.out - -sticky ew
    grid $w.p $w.e -sticky ew -pady {4 0}
    grid columnconfigure $w 1 -weight 1
    bind $w.e <Return> [list vector::console::enter]
    bind $w.e <Up> {vector::console::recall -1; break}
    bind $w.e <Down> {vector::console::recall 1; break}
    set history $samples
    set pos [llength $history]
    child
    log "Console: Tcl in a child interpreter with a compute limit. Up gives sample scripts."
    log "Commands: shape rect|oval|line|polygon|text|list|get|config|delete, select, move, each, clear."
    return $w
}

proc vector::console::log {text} {
    variable lines
    lappend lines {*}[split $text \n]
    set lines [lrange $lines end-199 end]
    set out $::vector::window::console.out
    $out configure -state normal
    $out delete 1.0 end
    $out insert end [join $lines \n]
    $out configure -state disabled
    $out see end
}

# The child interpreter and its aliases.
proc vector::console::child {} {
    catch {interp delete vector-con}
    interp create vector-con
    interp hide vector-con exit
    foreach cmd {shape select move clear puts} {
        interp alias vector-con $cmd {} vector::console::$cmd
    }
    interp eval vector-con {
        proc each {var body} {
            upvar 1 $var v
            foreach v [shape list] { uplevel 1 $body }
        }
    }
}

# Runs SCRIPT in the child as one step of the history.
proc vector::console::run {script} {
    variable history
    variable pos
    if {[string trim $script] eq ""} return
    log "% $script"
    set code [catch {ztk::limit -compute 200000 -memory 16000000 [list interp eval vector-con $script]} r]
    if {$code} { log "error: $r" } elseif {$r ne ""} { log $r }
    $::vector::c history mark Console
    vector::panel::sync
    if {[lindex $history end] ne $script} { lappend history $script }
    set pos [llength $history]
    return -code $code $r
}

proc vector::console::enter {} {
    variable line
    catch {run $line}
    set line ""
}

proc vector::console::recall {d} {
    variable history
    variable pos
    variable line
    set pos [expr {max(0, min([llength $history], $pos + $d))}]
    set line [lindex $history $pos]
    $::vector::window::console.e icursor end
}

# ---- The aliases of the child ----

# `shape TYPE X Y W H ?options?` for rect and oval, `shape TYPE X Y ...`
# for line and polygon, `shape text X Y TEXT ?options?`, and `shape
# list|get|config|delete`. The options are those of the canvas item.
proc vector::console::shape {sub args} {
    set c $::vector::c
    set panel [vector::panel::style]
    switch -- $sub {
        rect - oval {
            set opts [lassign $args x y w h]
            if {$h eq ""} { error "wrong # args: should be \"shape $sub x y w h ?-option value ...?\"" }
            set id [vector::doc::add $c [expr {$sub eq "rect" ? "rect" : "ellipse"}] [list $x $y [expr {$x + $w}] [expr {$y + $h}]] $panel]
        }
        line - polygon {
            set i [lsearch -glob $args -*]
            if {$i < 0} { set i [llength $args] }
            set xy [lrange $args 0 $i-1]
            if {[llength $xy] < 4 || [llength $xy] % 2} { error "shape $sub needs pairs of coordinates" }
            set opts [lrange $args $i end]
            set id [vector::doc::add $c [expr {$sub eq "line" ? "polyline" : "polygon"}] $xy $panel]
        }
        text {
            set opts [lassign $args x y text]
            set id [vector::doc::add $c text [list $x $y] $panel $text]
        }
        list { return [$c find withtag shape] }
        get {
            lassign $args id key
            known $id
            if {$key eq "type"} { return [$c type $id] }
            if {$key eq "coords"} { return [$c coords $id] }
            return [$c itemcget $id -[string trimleft $key -]]
        }
        config - configure {
            set opts [lassign $args id]
            known $id
            $c itemconfigure $id {*}$opts
            return
        }
        delete { foreach id $args { known $id }; $c delete {*}$args; return }
        default { error "bad option \"$sub\": must be config, delete, get, line, list, oval, polygon, rect, or text" }
    }
    if {[llength $opts]} { $c itemconfigure $id {*}$opts }
    return $id
}

proc vector::console::known {id} {
    if {$id ni [$::vector::c find withtag shape]} { error "no shape \"$id\"" }
}

proc vector::console::select {args} {
    set c $::vector::c
    if {[llength $args]} {
        set ids [concat {*}$args]
        foreach id $ids { known $id }
        ztk::canvas selection $c set $ids
    }
    return [ztk::canvas selection $c]
}

proc vector::console::move {ids dx dy} {
    set c $::vector::c
    if {$ids eq "selection"} { set ids [ztk::canvas selection $c] }
    foreach id $ids { known $id; $c move $id $dx $dy }
}

proc vector::console::clear {} { $::vector::c delete shape }

proc vector::console::puts {args} { log [lindex $args end] }
