# SPDX-License-Identifier: BSD-2-Clause
#! The sound of the app: the microphone, or a WAV file in its place.
#!
#! audio::start COMMAND ?DEVICE? opens the source and runs COMMAND with
#! two words appended for each block of about 20 ms: the samples (16 kHz
#! mono, from -1 to 1) and the level of the block from 0 to 1. The level
#! is the RMS in decibels, from -60 dB (0) to -12 dB (1), so a quiet room
#! is near 0 and a voice at arm's length fills most of the range.
#!
#! With `-wav FILE` (audio::useWav) the blocks come from the file at the
#! speed of the audio, by the clock, then silence until audio::stop, as
#! a quiet room gives after the speech. The tests and the headless check
#! use it: a headless ztk gets no blocks from the microphone. The file is
#! 16-bit PCM, mono, at 16 kHz, as `say -o F --data-format=LEI16@16000`
#! writes it on macOS.

namespace eval audio {
    variable wav ""        ;# the samples of the WAV file, or "" for the mic
    variable mic ""        ;# the input of ztcl::audio listen
    variable job ""        ;# the timer of the WAV source
    variable pos 0
    variable t0 0
    variable command ""
    variable peak 0.0      ;# the largest sample since start: 0 is a muted mic
}

proc audio::useWav {path} {
    variable wav
    set f [open $path rb]
    set data [read $f]
    close $f
    if {[string range $data 0 3] ne "RIFF" || [string range $data 8 11] ne "WAVE"} {
        error "$path is not a WAV file"
    }
    # The chunks after the header: fmt gives the form, data the samples.
    set i 12
    set fmt {}
    while {$i + 8 <= [string length $data]} {
        binary scan [string range $data $i $i+7] a4iu id size
        set body [string range $data $i+8 [expr {$i + 7 + $size}]]
        if {$id eq "fmt "} {
            binary scan $body susuiu format channels rate
            binary scan [string range $body 14 15] su bits
            set fmt [list $format $channels $rate $bits]
        } elseif {$id eq "data"} {
            if {$fmt ne {1 1 16000 16}} {
                error "$path must be 16-bit PCM, mono, at 16 kHz"
            }
            binary scan $body s* ints
            set wav {}
            foreach v $ints { lappend wav [expr {$v / 32768.0}] }
            return
        }
        incr i [expr {8 + $size + ($size & 1)}]
    }
    error "$path has no samples"
}

proc audio::start {cmd {device ""}} {
    variable wav
    variable mic
    variable command $cmd
    variable peak 0.0
    stop
    set command $cmd
    if {$wav ne ""} {
        variable pos 0
        variable t0 [clock milliseconds]
        tick
        return
    }
    set opts [list -rate 16000 -command [namespace code block]]
    if {$device ne "" && $device ne "default"} { lappend opts -device $device }
    set mic [ztcl::audio listen {*}$opts]
}

proc audio::stop {} {
    variable mic
    variable job
    variable command ""
    if {$mic ne ""} { catch {ztcl::audio stop $mic}; set mic "" }
    after cancel $job
    set job ""
}

proc audio::running {} {
    variable mic
    variable job
    expr {$mic ne "" || $job ne ""}
}

# The names of the inputs, with default first.
proc audio::inputs {} {
    variable wav
    if {$wav ne ""} { return {default} }
    set out {default}
    catch { lappend out {*}[ztcl::audio inputs] }
    return $out
}

# The blocks of the WAV source that the clock says are due.
proc audio::tick {} {
    variable wav
    variable pos
    variable t0
    variable job
    set due [expr {([clock milliseconds] - $t0) * 16}]
    while {$pos + 320 <= $due} {
        set b [lrange $wav $pos [expr {$pos + 319}]]
        if {[llength $b] < 320} { lappend b {*}[lrepeat [expr {320 - [llength $b]}] 0.0] }
        incr pos 320
        block $b
        if {[running] == 0} return
    }
    set job [after 10 [namespace code tick]]
}

proc audio::block {samples} {
    variable command
    variable peak
    set sum 0.0
    foreach s $samples {
        set sum [expr {$sum + $s * $s}]
        if {abs($s) > $peak} { set peak [expr {abs($s)}] }
    }
    set n [llength $samples]
    set rms [expr {$n ? sqrt($sum / $n) : 0.0}]
    set db [expr {$rms > 1e-6 ? 20.0 * log10($rms) : -120.0}]
    set level [expr {min(1.0, max(0.0, ($db + 60.0) / 48.0))}]
    if {$command ne ""} { uplevel #0 [list {*}$command $samples $level] }
}
