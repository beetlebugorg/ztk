# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#! The made-up data of the observe mock-up (main.tcl).
#!
#! The model is a fake program, app.tcl with pid 48211: an interpreter
#! tree with threads, an isolate, and a microVM guest, its procs, its event
#! loop, its sockets, its memory, and the frames of its ztk window. The
#! data is not real. A seeded linear congruential generator gives each
#! random step, so the same seed and the same count of ticks give the
#! same values, and a screenshot of `-freeze N` is the same on each run.
#!
#! `model::tick` moves the clock by one sample (200 ms) and adds one
#! snapshot to a ring of 300 snapshots: the numbers of each node and
#! each connection, the memory by kind, the frame stages, and the event
#! loop. The view draws the snapshot at its cursor, so a pause keeps the
#! cursor and the ticks go on, as in the design. The static parts (the
#! tree, the procs, the sources, the traffic) are dicts in this file.

namespace eval model {
    variable seed 20261130
    variable tick 0
    variable ring {}
    variable cap 300
    variable log {}
    variable t0 [expr {(12 * 3600 + 4 * 60) * 1000}]
    variable step 200
    variable state
    variable hist
    variable gcs {}
    variable openconns {sock5 sock7 sock9 sock12}
}

# A random number in [0, 1).
proc model::rnd {} {
    variable seed
    set seed [expr {($seed * 1103515245 + 12345) & 0x7fffffff}]
    expr {$seed / double(0x80000000)}
}
proc model::between {a b} { expr {$a + ($b - $a) * [rnd]} }

# ---- the static parts ----

# The tree: id {parent kind name state caps limit-in-MiB}.
set model::nodes {
    main    {parent {}   kind interp  name main     title "main interpreter" caps {event channels socket file} limit 256 isolation none}
    safe1   {parent main kind interp  name safe1    title "child interp (safe)" caps {} limit 16 isolation none}
    thread2 {parent main kind thread  name fetch    title "thread2 \"fetch\"" caps {channels socket event} limit 64 isolation none}
    thread3 {parent main kind isolate name iso      title "thread3 \"iso\"" caps {} limit 32 isolation process}
    thread4 {parent main kind thread  name indexer  title "thread4 \"indexer\"" caps {event} limit 64 isolation none}
    vm1     {parent main kind guest   name guest    title "vm1 guest" caps {channels socket} limit 512 isolation microvm}
}
set model::order {main safe1 thread2 thread3 thread4 vm1}

# The procs: name {thread file line-of-def tier hot-share calls}.
set model::procs {
    ::ui::tick          {node main    file ui.tcl    def 12 tier interp share 0.38}
    ::ui::render        {node main    file ui.tcl    def 40 tier jit1   share 0.29}
    ::app::onKey        {node main    file app.tcl   def 88 tier interp share 0.11}
    ::net::policyCheck  {node main    file net.tcl   def 3  tier jit1   share 0.08}
    ::app::autosave     {node main    file app.tcl   def 140 tier interp share 0.06}
    ::net::poll         {node thread2 file net.tcl   def 10 tier jit2   share 0.62}
    ::app::fetchAll     {node thread2 file app.tcl   def 28 tier jit1   share 0.21}
    ::json::parse       {node thread2 file json.tcl  def 1  tier jit2   share 0.09}
    ::net::onRead       {node thread2 file net.tcl   def 44 tier jit1   share 0.05}
    ::iso::score        {node thread3 file score.tcl def 5  tier jit2   share 0.71}
    ::iso::wait         {node thread3 file score.tcl def 30 tier interp share 0.18}
    ::index::add        {node thread4 file index.tcl def 8  tier jit2   share 0.54}
    ::index::tokenize   {node thread4 file index.tcl def 31 tier jit1   share 0.33}
    ::guest::serve      {node vm1     file guest.tcl def 4  tier jit1   share 0.66}
    ::guest::handle     {node vm1     file guest.tcl def 20 tier jit1   share 0.24}
    ::safe::eval        {node safe1   file plugin.tcl def 1 tier interp share 0.91}
}

# The call stack of each node, from the innermost frame out.
set model::stacks {
    main    {::ui::tick ::ui::render}
    safe1   {::safe::eval}
    thread2 {::net::poll ::app::fetchAll}
    thread3 {::iso::score}
    thread4 {::index::add ::index::tokenize}
    vm1     {::guest::serve}
}

# The source of a few procs. Other procs show the first lines of a stub.
set model::sources {
    ::net::poll {
        "proc ::net::poll {s} {"
        "    variable buf"
        "    if {[chan eof \$s]} {"
        "        return [close \$s]"
        "    }"
        "    set n [chan read \$s 65536]"
        "    append buf(\$s) \$n"
        "    while {[set i [string first \\n\\n \$buf(\$s)]] >= 0} {"
        "        set head [string range \$buf(\$s) 0 \$i]"
        "        ::app::onResponse \$s \$head"
        "        set buf(\$s) [string range \$buf(\$s) \$i+2 end]"
        "    }"
        "    ::net::policyCheck \$s"
        "    after idle [list ::net::poll \$s]"
        "}"
    }
    ::app::fetchAll {
        "proc ::app::fetchAll {urls} {"
        "    set out {}"
        "    foreach u \$urls {"
        "        set s [::net::open \$u]"
        "        chan configure \$s -blocking 0 -translation binary"
        "        puts \$s \"GET [::net::path \$u] HTTP/1.1\""
        "        lappend out [::net::poll \$s]"
        "    }"
        "    return \$out"
        "}"
    }
    ::ui::tick {
        "proc ::ui::tick {} {"
        "    variable frame"
        "    incr frame"
        "    ::ui::render .main.list"
        "    after 16 ::ui::tick"
        "}"
    }
    ::iso::score {
        "proc ::iso::score {doc} {"
        "    set total 0"
        "    foreach w [split \$doc] {"
        "        incr total [string length \$w]"
        "    }"
        "    expr {\$total / max(1, [llength \$doc])}"
        "}"
    }
}

# The running line of each proc moves among these lines.
set model::hotlines {
    ::net::poll {6 7 8 9} ::app::fetchAll {7} ::ui::tick {4 5}
    ::iso::score {4} ::index::add {3 4} ::guest::serve {2 3}
}

# The connections: id {node local peer host rule tls proto}.
set model::conns {
    sock5  {node thread2 local 10.0.0.2:51544 peer 10.0.0.4:443 host api.example.test rule "allow 10.0.0.0/8:443" tls "TLS 1.3" proto HTTP/1.1 kind client}
    sock7  {node main    local 127.0.0.1:8080 peer 127.0.0.1:5521 host localhost rule loopback tls - proto HTTP/1.1 kind server}
    sock9  {node vm1     local 10.0.0.9:40112 peer 10.0.0.7:80 host files.example.test rule "allow 10.0.0.7:80" tls - proto HTTP/1.1 kind client}
    sock11 {node thread2 local 10.0.0.2:51602 peer 10.0.0.12:443 host cdn.example.test rule "allow 10.0.0.0/8:443" tls "TLS 1.3" proto HTTP/2 kind client}
    sock12 {node thread4 local 10.0.0.2:51590 peer 10.0.0.4:443 host api.example.test rule "allow 10.0.0.0/8:443" tls "TLS 1.3" proto WebSocket kind client}
}
set model::connorder {sock5 sock7 sock9 sock11 sock12}

# The captured traffic of each connection (the traffic view). The view
# masks the values of the secret headers.
set model::traffic {
    sock5 {
        method GET url https://api.example.test/v2/items?page=3
        req {{Host api.example.test} {User-Agent ztcl-http/1.0} {Accept application/json} {Authorization {Bearer eyJhbGciOiJIUzI1NiJ9.c2VjcmV0}} {Cookie session=8f2c1b7e}}
        status "200 OK" ms 41
        resp {{Content-Type application/json} {Content-Length 2310} {Cache-Control no-store} {Set-Cookie session=9a1f3; HttpOnly}}
        body "{\n  \"page\": 3,\n  \"items\": [\n    {\"id\": 301, \"name\": \"alpha\", \"size\": 120},\n    {\"id\": 302, \"name\": \"beta\", \"size\": 98},\n    {\"id\": 303, \"name\": \"gamma\", \"size\": 431}\n  ],\n  \"next\": \"/v2/items?page=4\"\n}"
    }
    sock7 {
        method POST url http://127.0.0.1:8080/rpc
        req {{Host 127.0.0.1:8080} {Content-Type application/json} {Content-Length 64}}
        status "200 OK" ms 2
        resp {{Content-Type application/json} {Content-Length 17}}
        body "{\"ok\": true, \"n\": 7}"
    }
    sock9 {
        method GET url http://files.example.test/blobs/7c1e
        req {{Host files.example.test} {Range bytes=0-65535} {Proxy-Authorization {Basic dXNlcjpwYXNz}}}
        status "206 Partial Content" ms 12
        resp {{Content-Type application/octet-stream} {Content-Range bytes 0-65535/1048576}}
        body "00000000  89 50 4e 47 0d 0a 1a 0a  00 00 00 0d 49 48 44 52  |.PNG........IHDR|\n00000010  00 00 02 00 00 00 01 80  08 06 00 00 00 f4 78 d4  |..............x.|"
    }
    sock11 {
        method GET url https://cdn.example.test/assets/app.js
        req {{:authority cdn.example.test} {:path /assets/app.js} {accept-encoding gzip}}
        status "200" ms 18
        resp {{content-type text/javascript} {content-length 18211} {etag {"a91f"}}}
        body "(function(){\"use strict\";var e=document.querySelector(\"#app\");e.dataset.v=\"3.4.1\"})();\n//# sourceMappingURL=app.js.map"
    }
    sock12 {
        method GET url wss://api.example.test/v2/stream
        req {{Upgrade websocket} {Sec-WebSocket-Key dGhlIHNhbXBsZSBub25jZQ==} {Authorization {Bearer eyJ0eXAiOiJKV1QifQ.c3RyZWFt}}}
        status "101 Switching Protocols" ms 9
        resp {{Upgrade websocket} {Connection Upgrade}}
        body "<- text  {\"op\":\"index\",\"doc\":8812,\"words\":412}\n-> text  {\"op\":\"ack\",\"doc\":8812}\n<- text  {\"op\":\"index\",\"doc\":8813,\"words\":96}"
    }
}

set model::dns {
    {api.example.test 10.0.0.4 2 ok}
    {cdn.example.test 10.0.0.12 3 ok}
    {files.example.test 10.0.0.7 1 ok}
    {8.8.8.8:53 - 0 denied}
}

set model::kinds {strings lists dicts bytecode jit channels other}

# The widget tree of the ztk window: {depth path class count}.
set model::widgets {
    {0 . Toplevel 1}
    {1 .bar Frame 6}
    {2 .bar.search Entry 1}
    {1 .main Frame 3}
    {2 .main.list Canvas 2400}
    {2 .main.detail Text 1}
    {2 .main.chart Canvas 180}
    {1 .status Label 1}
}

# ---- the state that moves ----

proc model::init {} {
    variable state
    variable nodes
    foreach id $::model::order {
        set state($id,cu) 0
        set state($id,mem) [expr {[dict get $nodes $id limit] * 0.3}]
        set state($id,state) idle
        set state($id,line) 0
    }
    set state(main,mem) 40.0
    set state(thread2,mem) 18.0
    set state(thread3,mem) 9.0
    set state(thread4,mem) 22.0
    set state(vm1,mem) 120.0
    set state(safe1,mem) 2.0
    foreach c $::model::connorder {
        set state($c,in) [expr {int([between 4e4 2e6])}]
        set state($c,out) [expr {int([between 2e3 4e5])}]
    }
    set state(gcruns) 160
    set state(frame) 18190
    set state(hist) {0 0 0 0 0 0 0}
    set state(ev) 0
    variable cap
    for {set i 0} {$i < 120} {incr i} { tick }
}

# Moves the clock one sample. Each node follows its own pattern: main is
# mostly idle with short bursts, fetch is busy, iso wakes up now and then,
# indexer works in phases, and the guest is steady.
proc model::tick {} {
    variable tick
    variable state
    variable step
    variable t0
    variable openconns
    incr tick
    set t [expr {$t0 + $tick * $step}]
    set ph [expr {$tick / 10.0}]
    # Compute units per second and state of each node.
    set burst [expr {($tick % 23) < 3}]
    set state(main,cu) [expr {int(($burst ? 380e3 : 12e3) * [between 0.8 1.2])}]
    set state(main,state) [expr {$burst ? "busy" : "idle"}]
    set state(safe1,cu) [expr {($tick % 37) < 2 ? int([between 2e4 6e4]) : 0}]
    set state(safe1,state) [expr {$state(safe1,cu) > 0 ? "busy" : "idle"}]
    set state(thread2,cu) [expr {int(1.2e6 * (0.75 + 0.25 * sin($ph)) * [between 0.85 1.15])}]
    set state(thread2,state) busy
    if {($tick % 61) < 2} { set state(thread2,cu) [expr {int($state(thread2,cu) * 2.6)}] }
    set wake [expr {($tick % 47) >= 40}]
    set state(thread3,cu) [expr {$wake ? int([between 5e5 9e5]) : 0}]
    set state(thread3,state) [expr {$wake ? "busy" : "wait"}]
    set phase [expr {($tick / 30) % 2}]
    set state(thread4,cu) [expr {$phase ? int([between 4e5 7e5]) : int([between 0 2e4])}]
    set state(thread4,state) [expr {$phase ? "busy" : "idle"}]
    set state(vm1,cu) [expr {int(3e5 * [between 0.9 1.1])}]
    set state(vm1,state) run
    # Memory: each node grows and the collector cuts it back.
    foreach id $::model::order {
        set lim [dict get $::model::nodes $id limit]
        set grow [expr {$state($id,cu) / 1e6 * 0.35 + [between 0 0.08]}]
        set state($id,mem) [expr {$state($id,mem) + $grow}]
        if {$state($id,mem) > $lim * 0.42 && [rnd] < 0.25} {
            set freed [expr {$state($id,mem) * [between 0.18 0.3]}]
            set state($id,mem) [expr {$state($id,mem) - $freed}]
            incr state(gcruns)
            set pause [expr {[between 0.1 1.4]}]
            gc $t $id $freed $pause
        }
        set state($id,line) [expr {int([rnd] * 4)}]
    }
    # Connections: sock11 opens and closes, the others stream.
    if {$tick % 40 == 5} {
        if {"sock11" ni $openconns} { lappend openconns sock11; set state(sock11,in) 0; set state(sock11,out) 0; logline $t info thread2 "sock11 open 10.0.0.12:443 (allow 10.0.0.0/8:443), TLS 1.3 in 14 ms" }
    }
    if {$tick % 40 == 25} {
        if {[set i [lsearch $openconns sock11]] >= 0} { set openconns [lreplace $openconns $i $i]; logline $t info thread2 "sock11 closed by peer after 4.0 s, in 1.4 MiB" }
    }
    if {$tick % 53 == 17} { logline $t warn main "DNS 8.8.8.8:53 denied: no rule matches (policy loopback + allowlist)" }
    if {$tick % 29 == 11} { logline $t info main "after#[expr {14 + $tick / 29}] ::app::autosave ran in 3.2 ms" }
    foreach c $::model::connorder {
        set open [expr {$c in $openconns}]
        switch $c {
            sock5 { set rin [expr {2.1e6 * (0.6 + 0.4 * sin($ph * 0.7)) * [between 0.7 1.2]}]; set rout [expr {4e4 * [between 0.6 1.3]}] }
            sock7 { set rin [expr {1.2e4 * [between 0.3 1.5]}]; set rout [expr {3.8e5 * (0.5 + 0.5 * cos($ph * 0.5)) * [between 0.7 1.1]}] }
            sock9 { set rin [expr {6e4 * [between 0.8 1.2]}]; set rout [expr {1.2e4 * [between 0.8 1.2]}] }
            sock11 { set rin [expr {3.4e5 * [between 0.5 1.5]}]; set rout [expr {6e3 * [between 0.5 1.5]}] }
            sock12 { set rin [expr {8e3 * [between 0.2 1.8]}]; set rout [expr {2e3 * [between 0.2 1.8]}] }
        }
        if {!$open} { set rin 0; set rout 0 }
        set state($c,rin) [expr {int($rin)}]
        set state($c,rout) [expr {int($rout)}]
        set state($c,in) [expr {$state($c,in) + int($rin * $step / 1000.0)}]
        set state($c,out) [expr {$state($c,out) + int($rout * $step / 1000.0)}]
    }
    # The frames of the ztk window: three frames in each sample; the view
    # keeps the last one. A slow frame comes now and then.
    incr state(frame) 12
    set slow [expr {($tick % 34) == 9}]
    set fr [list \
        [expr {[between 0.2 0.5]}] \
        [expr {[between 0.6 1.0]}] \
        [expr {$slow ? [between 11.5 14.5] : [between 1.2 2.4]}] \
        [expr {[between 1.4 2.6]}] \
        [expr {[between 2.2 3.4]}]]
    if {$slow} { logline $t warn main "slow frame [expr {$state(frame)}]: layout [format %.1f [lindex $fr 2]] ms, dirty .main.list (2,400 rows)" }
    # The event loop: the length of each callback goes into a histogram.
    set h $state(hist)
    for {set k 0} {$k < 6} {incr k} {
        set d [expr {pow([rnd], 5) * 14}]
        set b [expr {$d < 0.1 ? 0 : $d < 0.5 ? 1 : $d < 1 ? 2 : $d < 2 ? 3 : $d < 5 ? 4 : $d < 10 ? 5 : 6}]
        lset h $b [expr {[lindex $h $b] + 1}]
    }
    set state(hist) $h
    set due [expr {int([rnd] * 3)}]
    set pending [expr {int([rnd] * 5)}]
    # Memory by kind, in MiB, for the whole program.
    set total 0.0
    foreach id $::model::order { set total [expr {$total + $state($id,mem)}] }
    set split {0.31 0.22 0.12 0.09 0.05 0.08 0.13}
    set kinds {}
    foreach k $::model::kinds f $split {
        lappend kinds [expr {$total * $f * [between 0.94 1.06]}]
    }
    # The snapshot.
    set nd {}
    foreach id $::model::order {
        dict set nd $id [list $state($id,state) $state($id,cu) $state($id,mem) $state($id,line)]
    }
    set cd {}
    foreach c $::model::connorder {
        dict set cd $c [list [expr {$c in $openconns}] $state($c,in) $state($c,out) $state($c,rin) $state($c,rout)]
    }
    set snap [dict create t $t tick $tick nodes $nd conns $cd frame [list $state(frame) {*}$fr] \
        hist $state(hist) due $due pending $pending kinds $kinds gcruns $state(gcruns)]
    variable ring
    variable cap
    lappend ring $snap
    if {[llength $ring] > $cap} { set ring [lrange $ring end-[expr {$cap - 1}] end] }
}

proc model::gc {t id freed pause} {
    variable gcs
    lappend gcs [list $t $id $freed $pause]
    if {[llength $gcs] > 200} { set gcs [lrange $gcs end-199 end] }
    if {$pause > 1.1} { logline $t info $id "collection in $id: freed [format %.1f $freed] MiB, pause [format %.1f $pause] ms" }
}

proc model::logline {t level node text} {
    variable log
    lappend log [list $t $level $node $text]
    if {[llength $log] > 400} { set log [lrange $log end-399 end] }
}

# The snapshot at an offset back from the newest one (0 = newest).
proc model::at {back} {
    variable ring
    lindex $ring end-$back
}

# The last N values of a field, up to the snapshot `back`. GETTER is a
# lambda that gets one snapshot.
proc model::series {back n getter} {
    variable ring
    set end [expr {[llength $ring] - 1 - $back}]
    set from [expr {max(0, $end - $n + 1)}]
    lmap s [lrange $ring $from $end] { apply $getter $s }
}

proc model::count {} { llength $::model::ring }

# Text of a time in ms after midnight: 12:04:31.200.
proc model::clock {t} {
    set ms [expr {$t % 1000}]
    set s [expr {$t / 1000}]
    format %02d:%02d:%02d.%03d [expr {$s / 3600}] [expr {($s / 60) % 60}] [expr {$s % 60}] $ms
}

# ---- formats ----

namespace eval fmt {}

proc fmt::si {n} {
    set n [expr {double($n)}]
    if {$n >= 1e6} { return [format %.1fM [expr {$n / 1e6}]] }
    if {$n >= 1e3} { return [format %.0fK [expr {$n / 1e3}]] }
    return [format %.0f $n]
}
proc fmt::bytes {n} {
    set n [expr {double($n)}]
    if {$n >= 1048576 * 1024} { return [format "%.1f GiB" [expr {$n / 1073741824}]] }
    if {$n >= 1048576} { return [format "%.1f MiB" [expr {$n / 1048576}]] }
    if {$n >= 1024} { return [format "%.0f KiB" [expr {$n / 1024}]] }
    return [format "%.0f B" $n]
}
proc fmt::rate {n} { return "[bytes $n]/s" }
proc fmt::mib {n} { format %.0f $n }
