# The pairing of a phone: the phone types what the setup asks for (the
# password of the Wi-Fi, the key) on its own keyboard, in a page that
# this device serves.
#
# The flow. `secrets` makes a name and a password for the network of the
# setup and a code for the page, each new and random (Bytes). The network name tells nothing of the device. `start` serves
# the page on PORT; the address with the code goes in a QR code. A
# request needs the code, and the first phone with it owns the page: the
# code then works only from the address of that phone. A field of the
# page goes to the callback of the app, with its name and its value;
# a value is never logged or kept here. `stop` closes the server; the
# server also closes after IDLE ms with no request.
#
# The HTTP is the least that a browser needs: a GET of the page with the
# code, and a POST of a form (application/x-www-form-urlencoded) to the
# same address. Each answer closes its connection.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

namespace eval ::workshop::pair {
    variable server ""
    variable code ""
    variable owner ""
    variable fields {}
    variable callback ""
    variable idle 600000
    variable timer ""
    # No 0, O, 1, I, or L: a person may read them from the screen.
    variable alphabet ABCDEFGHJKMNPQRSTUVWXYZ23456789
}

# N random bytes of the system: `ztcl::crypto random` (the capability
# random) where ztcl has it, else /dev/urandom (the capability file). With
# neither, an error: never rand(), whose seed has only 31 bits.
proc ::workshop::pair::Bytes {n} {
    if {![catch {ztcl::crypto random $n} b] && [string length $b] == $n} { return $b }
    set f [open /dev/urandom rb]
    try { set b [read $f $n] } finally { close $f }
    if {[string length $b] != $n} { error "no random source" }
    return $b
}

# N characters of the alphabet from the random bytes of the system.
proc ::workshop::pair::Random {n} {
    variable alphabet
    set k [string length $alphabet]
    set out ""
    # A byte at or past the largest multiple of K is dropped, so each
    # character is as likely as the others.
    set top [expr {256 - 256 % $k}]
    while {[string length $out] < $n} {
        binary scan [Bytes [expr {2 * $n}]] cu* bytes
        foreach b $bytes {
            if {$b < $top && [string length $out] < $n} { append out [string index $alphabet [expr {$b % $k}]] }
        }
    }
    return $out
}

# A dict: ssid (setup-XXXX-XXXX), password (20 characters, about 99 bits),
# and code (8 characters, about 40 bits, for one page).
proc ::workshop::pair::secrets {} {
    dict create ssid "setup-[Random 4]-[Random 4]" password [Random 20] code [Random 8]
}

# Serves the page on PORT for the code CODE. FIELDS is a list of
# {name label kind} (kind text or secret). CALLBACK gets the name and the
# value of each field that the phone sends, and done at the end. Gives
# the port.
proc ::workshop::pair::start {port c fieldlist cb {ms 600000}} {
    variable server; variable code; variable owner; variable fields; variable callback; variable idle
    stop
    set code $c
    set owner ""
    set fields $fieldlist
    set callback $cb
    set idle $ms
    set server [socket -server ::workshop::pair::Accept $port]
    Touch
    lindex [fconfigure $server -sockname] 2
}

proc ::workshop::pair::stop {} {
    variable server; variable timer; variable code
    if {$server ne ""} { catch {close $server} }
    set server ""
    set code ""
    if {$timer ne ""} { after cancel $timer }
    set timer ""
}

proc ::workshop::pair::Touch {} {
    variable timer; variable idle
    if {$timer ne ""} { after cancel $timer }
    set timer [after $idle ::workshop::pair::stop]
}

proc ::workshop::pair::Accept {chan addr port} {
    fconfigure $chan -translation {auto crlf} -encoding utf-8 -blocking 0
    fileevent $chan readable [list ::workshop::pair::Read $chan $addr]
    after 10000 [list catch [list close $chan]]
}

# Reads a request: the line, the headers, and the body of a POST.
proc ::workshop::pair::Read {chan addr} {
    upvar #0 ::workshop::pair::req($chan) r
    if {![info exists r]} { set r [dict create state line len 0 body ""] }
    while {1} {
        if {[dict get $r state] eq "body"} {
            fconfigure $chan -translation binary
            set need [expr {[dict get $r len] - [string length [dict get $r body]]}]
            if {$need > 0} { dict append r body [read $chan $need] }
            if {[eof $chan] || [string length [dict get $r body]] >= [dict get $r len]} { break }
            return
        }
        if {[gets $chan line] < 0} {
            if {[eof $chan]} { unset r; catch {close $chan} }
            return
        }
        switch [dict get $r state] {
            line { dict set r line $line; dict set r state head }
            head {
                if {$line eq ""} {
                    if {[string match POST* [dict get $r line]] && [dict get $r len] > 0} { dict set r state body; continue }
                    break
                }
                if {[regexp -nocase {^content-length:\s*(\d+)} $line -> n]} { dict set r len [expr {min($n, 65536)}] }
            }
        }
    }
    set req $r
    unset r
    Answer $chan $addr $req
}

proc ::workshop::pair::Answer {chan addr req} {
    variable code; variable owner; variable callback
    lassign [dict get $req line] method target
    set given ""
    regexp {[?&]code=([A-Z0-9]+)} $target -> given
    # The code, from the phone that used it first.
    if {$code eq "" || $given ne $code || ($owner ne "" && $addr ne $owner)} {
        Reply $chan "403 Forbidden" "text/plain" "This page is closed. Scan the code on the screen again."
        return
    }
    set owner $addr
    Touch
    if {$method eq "GET"} {
        Reply $chan "200 OK" "text/html; charset=utf-8" [Page]
        return
    }
    if {$method ne "POST"} {
        Reply $chan "405 Method Not Allowed" "text/plain" ""
        return
    }
    set body [encoding convertfrom utf-8 [dict get $req body]]
    set names [lmap f [set ::workshop::pair::fields] {lindex $f 0}]
    foreach pair [split $body &] {
        lassign [split $pair =] k v
        set k [Decode $k]
        if {$k ni $names} continue
        catch {{*}$callback field $k [Decode $v]}
    }
    Reply $chan "200 OK" "text/html; charset=utf-8" [Done]
    catch {{*}$callback done}
}

proc ::workshop::pair::Decode {s} {
    set s [string map {+ " "} $s]
    encoding convertfrom utf-8 [binary format c* [lmap {m} [regexp -all -inline {%[0-9A-Fa-f]{2}|.} $s] {
        expr {[string index $m 0] eq "%" && [string length $m] == 3 ? "0x[string range $m 1 2]" : [scan $m %c]}
    }]]
}

proc ::workshop::pair::Reply {chan status type body} {
    set data [encoding convertto utf-8 $body]
    fconfigure $chan -translation binary -blocking 1
    puts -nonewline $chan "HTTP/1.1 $status\r\nContent-Type: $type\r\nContent-Length: [string length $data]\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n$data"
    catch {close $chan}
}

proc ::workshop::pair::Html {s} { string map {& &amp; < &lt; > &gt; \" &quot;} $s }

# The page: one field for each of the list, and a button.
proc ::workshop::pair::Page {} {
    variable fields; variable code
    set rows ""
    foreach f $fields {
        lassign $f name label kind
        set type [expr {$kind eq "secret" ? "password" : "text"}]
        append rows "<label>[Html $label]<input name=\"[Html $name]\" type=\"$type\" autocomplete=\"off\" autocapitalize=\"off\" spellcheck=\"false\"></label>\n"
    }
    return "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Setup</title>
<style>body{font:17px system-ui;background:#0c0b0a;color:#e8e4dc;margin:0;padding:24px}h1{font-size:22px}label{display:block;margin:18px 0}input{display:block;width:100%;box-sizing:border-box;margin-top:6px;padding:12px;font-size:17px;border-radius:10px;border:1px solid #3a3631;background:#1a1816;color:#e8e4dc}button{width:100%;padding:14px;font-size:17px;border:0;border-radius:10px;background:#ff9a5a;color:#0c0b0a;font-weight:600}</style></head>
<body><h1>Set up your device</h1><form method=\"post\" action=\"/?code=$code\">
$rows<button>Send to the device</button></form></body></html>"
}

proc ::workshop::pair::Done {} {
    return "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Setup</title></head><body style=\"font:17px system-ui;background:#0c0b0a;color:#e8e4dc;padding:24px\"><h1>Sent.</h1><p>Look at the screen of the device.</p></body></html>"
}
