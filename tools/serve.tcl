# Serves a folder over HTTP/1.1 on 127.0.0.1 for the browser tests,
# quietly, as tools/serve.py did: GET and HEAD only, and a folder
# serves its index.html. Each reply copies its file with fcopy in the
# background, so many clients are served at once, and one slow client
# does not stop the others. Each reply ends its connection.
#
#   zig-out/bin/ztk --headless --allow socket,event tools/serve.tcl PORT DIR
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set port [lindex $argv 0]
set dir [file normalize [lindex $argv 1]]

# The Content-Type of an extension, and the default for none of them.
array set mime {
    html text/html
    js   text/javascript
    mjs  text/javascript
    css  text/css
    json application/json
    wasm application/wasm
    svg  image/svg+xml
    png  image/png
    jpg  image/jpeg
    jpeg image/jpeg
    woff2 font/woff2
    ttf  font/ttf
    txt  text/plain
    tcl  text/plain
}
set default-type application/octet-stream

# Turns the %XX of a path into the bytes they stand for. The path is
# bytes all along, so an odd name survives.
proc urldecode {path} {
    set out {}
    set n [string length $path]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $path $i]
        if {$c eq "%" && $i + 2 < $n} {
            set hex [string range $path $i+1 $i+2]
            if {[scan $hex %x v] == 1 && $v <= 255} {
                append out [format %c $v]
                incr i 2
                continue
            }
        }
        append out $c
    }
    return $out
}

# Sends the head of a reply, and with it the short body of an error.
proc reply {chan code reason type len {body ""}} {
    fconfigure $chan -translation binary -buffering none
    catch {
        puts -nonewline $chan "HTTP/1.1 $code $reason\r\n"
        puts -nonewline $chan "Content-Type: $type\r\n"
        puts -nonewline $chan "Content-Length: $len\r\n"
        puts -nonewline $chan "Connection: close\r\n\r\n"
        if {$body ne ""} {
            puts -nonewline $chan $body
        }
    }
}

# Ends a reply that has no body of its own.
proc fail {chan code reason} {
    set body "$code $reason\r\n"
    reply $chan $code $reason text/plain [string length $body] $body
    catch {close $chan}
}

# Serves one request, given its request line.
proc serve-request {chan line} {
    global dir mime default-type
    if {![regexp {^(\w+)\s+(\S+)\s+HTTP/1\.[01]\r?$} $line -> method raw]} {
        catch {close $chan}
        return
    }
    if {$method ni {GET HEAD}} {
        fail $chan 405 "Method Not Allowed"
        return
    }
    set rel [urldecode [lindex [split $raw "?"] 0]]
    foreach part [split $rel "/"] {
        if {$part eq ".."} {
            fail $chan 403 "Forbidden"
            return
        }
    }
    set file [file join $dir [string trimleft $rel /]]
    if {[file isdirectory $file]} {
        set file [file join $file index.html]
    }
    if {![file isfile $file]} {
        fail $chan 404 "Not Found"
        return
    }
    set ext [string trimleft [file extension $file] .]
    if {[info exists mime($ext)]} {
        set type $mime($ext)
    } else {
        set type $default-type
    }
    reply $chan 200 OK $type [file size $file]
    if {$method eq "GET"} {
        set fp [open $file rb]
        fconfigure $fp -translation binary
        # fcopy with -command runs in the background, so a slow client
        # only pauses its own copy.
        fcopy $fp $chan -command [list ::copy-done $chan $fp]
    } else {
        catch {close $chan}
    }
}

# The copy is done, or the client went away.
proc copy-done {chan fp args} {
    catch {close $fp}
    catch {close $chan}
}

# Reads the request line. The server reads no header: each reply ends
# the connection.
proc accept {chan addr port} {
    fconfigure $chan -translation binary -buffering none
    fileevent $chan readable [list ::read-line $chan]
}

proc read-line {chan} {
    if {[catch {gets $chan line} n] || $n <= 0} {
        catch {close $chan}
        return
    }
    fileevent $chan readable {}
    serve-request $chan $line
}

socket -server accept -myaddr 127.0.0.1 $port
vwait forever