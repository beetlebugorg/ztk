# The conversation with the model, and the loop of a build: the request,
# the answer, the parse, the grants, the run, and the errors back to the
# model. A bad answer or an error of the run goes back to the model as
# the next user message, at most `retries` times for one request.
#
# The view gives the callbacks in ::workshop::session::view:
#   chunk TEXT            a piece of the answer as it streams
#   answer TEXT           the whole answer
#   status TEXT           a line for the user
#   grant NAME SERVICES SPEC   asks the user (SPEC: the services of
#                         the manifest, with the `why` of each); the view calls `granted` after
#   ran NAME N ok|error MSG
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::session {
    variable messages {}
    variable retries 3
    variable tries 0
    variable prompt ""
    variable services_md ""
    variable host ""
    variable view ""
    variable busy 0
    # The time with no answer that ends a call, in ms; the count of
    # calls, so a late answer of a call that ended is dropped; the id of
    # the stream; the timer.
    variable timeout_ms 60000
    variable call 0
    variable stream ""
    variable timer ""
}

proc ::workshop::session::Tell {args} {
    variable view
    if {$view ne ""} { uplevel #0 [list {*}$view {*}$args] }
}

proc ::workshop::session::reset {} {
    variable messages {}
    variable tries 0
}

# A new request of the user.
proc ::workshop::session::ask {text} {
    variable messages
    variable tries 0
    variable prompt $text
    lappend messages [dict create role user content $text]
    Send
}

proc ::workshop::session::Send {} {
    variable messages
    variable services_md
    variable busy 1
    variable call
    variable stream
    Tell status "The model is writing…"
    set n [incr call]
    # A message of ztcl::ai is a list of its role and its text.
    set msgs [lmap m $messages {list [dict get $m role] [dict get $m content]}]
    if {[catch {
        ztcl::ai::stream -key [::workshop::store::setting key] -model [::workshop::store::setting model] \
            -system [::workshop::proto::system $services_md] -command [list ::workshop::session::Got $n] $msgs
    } id opts]} {
        Got $n error [dict get $opts -errorcode] $id
        return
    }
    set stream $id
    Wait $n
}

# Starts again the time that call N may wait for its next piece.
proc ::workshop::session::Wait {n} {
    variable timer
    variable timeout_ms
    after cancel $timer
    set timer [after $timeout_ms [list ::workshop::session::Timeout $n]]
}

proc ::workshop::session::Timeout {n} {
    variable stream
    variable call
    if {$n != $call} { return }
    catch {ztcl::ai::cancel $stream}
    Got $n error {AI TIMEOUT} "no answer in time"
}

# Sends the last request again after a failure.
proc ::workshop::session::again {} {
    variable busy
    variable messages
    if {$busy || ![llength $messages]} { return }
    Send
}

proc ::workshop::session::Got {n kind args} {
    variable messages
    variable busy
    variable call
    variable timer
    if {$n != $call} { return }
    switch -- $kind {
        text { Wait $n; Tell chunk [lindex $args 0] }
        error {
            after cancel $timer
            incr call
            set busy 0
            # ztcl::ai gives the code and the message.
            if {[llength $args] == 1} { set args [list {} [lindex $args 0]] }
            lassign [::workshop::proto::failure [lindex $args 0] [lindex $args 1] [::workshop::store::setting key]] what text
            Tell failure $what $text
        }
        done {
            after cancel $timer
            incr call
            set busy 0
            set text [lindex $args 0]
            lappend messages [dict create role assistant content $text]
            Tell answer $text
            Answer $text
        }
    }
}

# Sends an error back to the model, or stops after the retries.
proc ::workshop::session::Retry {text} {
    variable messages
    variable tries
    variable retries
    if {$tries >= $retries} {
        Tell status "The program still fails after $retries tries. Change the request and send it again."
        return
    }
    incr tries
    lappend messages [dict create role user content $text]
    Send
}

proc ::workshop::session::Answer {text} {
    variable prompt
    if {[catch {::workshop::proto::parse $text} a]} {
        Retry "Your answer cannot be used: $a"
        return
    }
    set name [dict get $a manifest name]
    set n [::workshop::store::addVersion $name $a $prompt]
    set wanted [dict keys [dict get $a manifest services]]
    set grants [::workshop::store::state $name grants]
    set ask {}
    foreach s $wanted { if {![dict exists $grants $s]} { lappend ask $s } }
    if {[llength $ask]} {
        Tell grant $name $ask [dict get $a manifest services]
        return
    }
    Run $name $n
}

# The answer of the grant screen: a dict of service and 0 or 1.
proc ::workshop::session::granted {name answers} {
    set grants [dict merge [::workshop::store::state $name grants] $answers]
    ::workshop::store::setState $name grants $grants
    Run $name [::workshop::store::state $name trial]
}

proc ::workshop::session::Run {name n} {
    variable host
    Tell status "Running $name, version $n…"
    ::workshop::run::start $name $n $host ::workshop::session::Ran
}

proc ::workshop::session::Ran {how name n args} {
    if {$how eq "ok"} {
        Tell ran $name $n ok ""
        Tell status "$name version $n works and is kept."
        return
    }
    lassign $args msg code stack
    Tell ran $name $n error $msg
    Retry [::workshop::proto::errorMessage $msg $code $stack]
}
