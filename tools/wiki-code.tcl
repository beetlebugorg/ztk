# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Prints one code block of a page of the Tcler's Wiki.
#
# Use: tclsh tools/wiki-code.tcl PAGE.html N
#      tclsh tools/wiki-code.tcl --self-test
#
# PAGE.html is the HTML of a page of wiki.tcl-lang.org. The wiki puts each
# code block in an element `<pre id='mkup_code_N' ...>`, with the words of
# the code in `<span>` elements for the colors. This tool reads block N,
# counted from 0, drops each tag, turns each character entity back into
# its character, and prints the code with a newline at the end.
# tools/fetch-apps.tcl uses it for an app of tests/apps/pins.txt whose code
# is on a page of the wiki, and checks the SHA-256 of the result.
# The entity table has the named entities that the wiki uses. The
# numeric entities work for each character.

array set entity {
    lt < gt > amp & quot \" apos ' nbsp   copy © reg ®
    hellip … ndash – mdash — lsquo ‘ rsquo ’
    ldquo “ rdquo ” bull • times × deg °
}

proc unescape {s} {
    global entity
    set out ""
    while {[regexp -indices {&(#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);?} $s m g]} {
        lassign $m a b
        lassign $g ga gb
        set name [string range $s $ga $gb]
        set full [string range $s $a $b]
        append out [string range $s 0 [expr {$a - 1}]]
        if {[string index $name 0] eq "#"} {
            if {[string tolower [string index $name 1]] eq "x"} {
                set cp [scan [string range $name 2 end] %x]
            } else {
                scan [string range $name 1 end] %d cp
            }
            append out [format %c $cp]
        } elseif {[info exists entity($name)] && [string index $full end] eq ";"} {
            append out $entity($name)
        } else {
            append out $full
        }
        set s [string range $s [expr {$b + 1}] end]
    }
    append out $s
    return $out
}

# The code of block n of the HTML of a page. It fails when the block does
# not exist.
proc block {page n} {
    if {![regexp -- "<pre id='mkup_code_$n'\[^>\]*?>(.*?)</pre>" $page -> body]} {
        error "the page has no code block $n"
    }
    set code [unescape [regsub -all -- {<[^>]+>} $body {}]]
    return "[string trimright $code \n]\n"
}

proc selfTest {} {
    set page "<p>text</p><pre id='mkup_code_0' class='sh_tcl'><span class='sh_keyword'>set</span> a &lt;b&gt; &amp;\n</pre><pre id='mkup_code_1' class='sh_tcl'>puts &quot;x&quot;</pre>"
    if {[block $page 0] ne "set a <b> &\n"} {error "block 0: [block $page 0]"}
    if {[block $page 1] ne "puts \"x\"\n"} {error "block 1: [block $page 1]"}
    if {![catch {block $page 2}]} {error "block 2 does not exist"}
    puts "ok: wiki-code self test"
}

if {$argv eq "--self-test"} {
    selfTest
    exit 0
}
if {[llength $argv] != 2} {
    puts stderr "use: wiki-code.tcl PAGE.html N | --self-test"
    exit 2
}
set ch [open [lindex $argv 0] r]
fconfigure $ch -encoding utf-8
set page [read $ch]
close $ch
if {[catch {block $page [expr {[lindex $argv 1]}]} code]} {
    puts stderr "wiki-code: $code"
    exit 1
}
fconfigure stdout -encoding utf-8
puts -nonewline $code
