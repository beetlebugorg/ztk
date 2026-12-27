# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The size of ztk.wasm, the module that each page of the web build loads
# (ztk#845): the file, with gzip at level 9, and with brotli at level 11
# when `node` is on the path. The page downloads one of the last two.
#
# Use, from the top of the repository, after `zig build wasm`:
#   zig-out/bin/ztk --headless --allow file,channels,exec tools/wasm-size.tcl report ?FILE ...?
#     prints the sizes in bytes
#   zig-out/bin/ztk --headless --allow file,channels,exec tools/wasm-size.tcl check ?FILE?
#     exits with 1 when the file or its gzip is larger than the budget in
#     tools/wasm-size.txt. A change that needs more bytes raises the
#     budget in its own commit, so that the growth is a decision. From 98%
#     of the budget on, it prints a warning and exits 0, so the growth
#     shows before it fails; in GitHub Actions the warning is yellow.
#
# The check web of tools/land.tcl runs `check` after its own build of the
# module, and the night run of ci.yml runs it each night.

set mode [lindex $argv 0]
set files [lrange $argv 1 end]
if {$mode ni {report check} || ($mode eq "check" && [llength $files] > 1)} {
    puts stderr "usage: wasm-size.tcl report ?FILE ...? | check ?FILE?"
    exit 2
}
if {$files eq ""} { set files zig-out/web/ztk.wasm }

# The sizes of the file PATH: raw and gzip.
proc sizes {path} {
    set f [open $path rb]
    set data [read $f]
    close $f
    list [string length $data] [string length [zlib gzip $data -level 9]]
}

# The size with brotli, or "-" with no node.
proc brotli {path} {
    set js {const z = require("zlib"), b = require("fs").readFileSync(process.argv[1]); console.log(z.brotliCompressSync(b, { params: { [z.constants.BROTLI_PARAM_SIZE_HINT]: b.length } }).length)}
    if {[catch {exec node -e $js $path} n]} { return - }
    return $n
}

if {$mode eq "report"} {
    puts [format "%12s %12s %12s  %s" raw gzip brotli file]
    foreach path $files {
        lassign [sizes $path] raw gz
        puts [format "%12s %12s %12s  %s" $raw $gz [brotli $path] $path]
    }
    exit 0
}

set f [open tools/wasm-size.txt]
set budget [read $f]
close $f
set bad 0
foreach have [sizes [lindex $files 0]] {name most} $budget {
    if {$have > $most} {
        puts "FAIL: $name: $have bytes, over the budget of $most in tools/wasm-size.txt"
        set bad 1
    } elseif {$have * 100 >= $most * 98} {
        set line "$name: $have bytes, [expr {$have * 100 / $most}]% of the budget of $most in tools/wasm-size.txt"
        puts "WARN: $line"
        if {[info exists ::env(GITHUB_ACTIONS)]} { puts "::warning title=ztk.wasm::$line" }
    } else {
        puts "ok: $name: $have bytes, budget $most"
    }
}
exit $bad
