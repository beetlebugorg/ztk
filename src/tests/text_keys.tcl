# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# The keys, the drags, and the undo stack of a text, with the results of
# wish 8.6.16 and 9.1.0 on X11 (ztk#2522, ztk#2524). The file runs in
# wish too: it prints one line for each case with another result, and its
# result is the count of these cases (src/tests/textkeys.zig).
set ::failed 0
set ::nine [string match 9.* [info tclversion]]
set ::tm 1000

# Runs SCRIPT on a new text .t and compares its result. WANT9 is the
# result with Tcl 9, when it differs.
proc case {name script want args} {
    if {$::nine && [llength $args]} {set want [lindex $args 0]}
    destroy .t
    text .t -width 30 -height 6 -wrap none -undo 1
    pack .t; update; focus -force .t; update
    if {[catch {uplevel #0 $script} got]} {set got "error: $got"}
    set got [string map {\n \\n} $got]
    if {$got ne $want} {puts "FAIL $name: got {$got}, want {$want}"; incr ::failed}
}
proc fill {s} {.t delete 1.0 end; .t insert end $s; .t edit reset; .t mark set insert 1.0; update}
proc at {i args} {.t mark set insert $i; if {[llength $args]} {.t tag add sel {*}$args}}
proc key {args} {foreach k $args {event generate .t <$k>}; st}
proc st {} {list [.t index insert] [.t tag ranges sel]}
# The middle row of the character at I, at its left edge or on its last pixel.
proc xy {i right} {lassign [.t bbox $i] x y w h; list [expr {$x + $right * ($w - 1)}] [expr {$y + $h / 2}]}
proc press {n i {right 1} {mods {}}} {
    lassign [xy $i $right] x y; incr ::tm 5000
    for {set k 0} {$k < $n} {incr k} {
        event generate .t <${mods}ButtonPress-1> -x $x -y $y -time $::tm; incr ::tm 20
        if {$k < $n - 1} {event generate .t <ButtonRelease-1> -x $x -y $y -time $::tm; incr ::tm 20}
    }
    st
}
proc motion {i {right 0}} {
    lassign [xy $i $right] x y
    event generate .t <B1-Motion> -x $x -y $y -time [incr ::tm 50]
    st
}

# The places of the keys by a word: a text, the places of its embedded
# windows, the range of its elided text, the caret, then the caret after
# Control-Left, after Control-Right in Tk 8.6 and in Tk 9.1, and the
# selection of Shift-Control-Right.
set words {
    {12 __-),c. } {} {} 1.2 1.0 1.5 1.8 {1.2 1.5}
    {語don't 12  } {} {} 1.8 1.5 1.9 1.11 {1.8 1.9}
    {... é  -\né	é 語.-  } {} {} 1.2 1.0 1.5 2.0 {1.2 1.5}
    {語  -- x1日本\nñandú,} {} {} 1.4 1.0 1.10 2.0 {1.4 1.10}
    {don't\n\n \n\n__ --} {} {} 5.0 1.4 5.2 5.5 {5.0 5.2}
    {ñandú  don't3.5,(	ñandú .} {} {} 1.8 1.0 1.10 1.11 {1.8 1.10}
    {日本,)\n\n日本 } {} {} 3.1 1.0 3.2 3.3 {3.1 3.2}
    {.  _don't\nx1. .,-  _  } {} {} 1.9 1.3 2.2 2.9 {1.9 2.2}
    {3.5.---_語\n\n(\né-ñandú} {} {} 4.7 4.2 4.7 4.7 {4.7 5.0}
    {cñandú-日本 _	} {} {} 1.2 1.0 1.6 1.7 {1.2 1.6}
    {,-  3.5 ---} {} {} 1.11 1.6 1.11 1.11 {1.11 2.0}
    {ab---\n\nc.,,} {} {} 3.0 1.0 3.1 3.4 {3.0 3.1}
    {3.5	...-foo_bar-)	12\n.\n\n} {} {} 1.4 1.2 1.15 1.18 {1.4 1.15}
    { \n\n))---  é} {} {} 3.6 1.0 3.8 3.8 {3.6 3.8}
    {foo_bar	x1-__ 日本,..)\n   __ } {} {} 1.3 1.0 1.7 1.8 {1.3 1.7}
    {3.5.-12	( x1-,\n\nab\n} {} {} 4.0 3.0 4.0 4.0 {4.0 5.0}
    {ab ab foo_bar} {} {} 1.11 1.6 1.13 1.13 {1.11 1.13}
    {__ab\n--\n\n)  , 3.5	日本 } {} {} 1.0 1.0 1.4 4.5 {1.0 1.4}
    {.,,\n\n,  _foo_bar	_é _ } {} {} 3.9 3.3 3.11 3.12 {3.9 3.11}
    {日本  ...._-日本.\n--\n\n} {} {} 1.4 1.0 1.9 1.10 {1.4 1.9}
    {(	x1-.\nx1 } {} {} 1.5 1.2 2.2 2.3 {1.5 2.2}
    {é\né,--\nx1ñandú} {} {} 3.2 3.0 3.7 3.7 {3.2 3.7}
    {__ (  ñandú\n3.5é\n\n__,---} {} {} 2.3 2.0 2.4 4.0 {2.3 2.4}
    {語-__\n\n)  )	} {} {} 2.0 1.2 3.5 3.5 {2.0 4.0}
    {don't x1\n\n(_} {} {} 1.8 1.6 3.2 3.2 {1.8 3.2}
    {)don't.3.5  日本 --.don't } {} {} 1.0 1.0 1.4 1.5 {1.0 1.4}
    {ñandú	foo_bar,don't	é\n__-)  ..} {} {} 1.5 1.0 1.13 1.14 {1.5 1.13}
    {x1.don't	(  語__,.} {} {} 1.3 1.0 1.6 1.7 {1.3 1.6}
    {x1don't-é\n\n _-} {} {} 3.0 1.8 3.2 3.3 {3.0 3.2}
    {12-don't _\n\nñandú,___ } {} {} 3.8 3.6 3.9 3.10 {3.8 3.9}
    {x1\n\nñandú\n \n\n__\n\né} {} {} 3.1 1.0 3.5 6.0 {3.1 3.5}
    {foo_bar-語 語\n} {} {} 1.11 1.8 2.0 2.0 {1.11 3.0}
    {...) don't  __\nfoo_bar} {} {} 1.14 1.12 2.7 2.7 {1.14 2.7}
    {, -(語.é\n\n} {} {} 3.0 1.6 3.0 3.0 {3.0 4.0}
    {--.ab) ... é日本	ñandú.} {} {} 1.11 1.3 1.14 1.15 {1.11 1.14}
    {c,)\n)-...\n日本	} {} {} 1.3 1.0 3.2 3.3 {1.3 3.2}
    {cfoo_bar 語 don't,...x1 } {} {} 1.4 1.0 1.8 1.9 {1.4 1.8}
    {ab.,.3.5\n\nfoo_bar é... ...,don't\n} {} {} 3.16 3.8 3.20 3.21 {3.16 3.20}
    {3.5	(.é\n--...\n日本--\n\né} {} {} 2.3 1.6 3.2 5.0 {2.3 3.2}
    {don't	__\n, __ } {} {} 1.5 1.0 1.8 2.2 {1.5 1.8}
    {日本,(.ab\n\nx1  } {3.0 3.3} {} 3.1 1.5 3.4 3.6 {3.1 3.4}
    {3.5\n, __ab  3.5  日本\n\nfoo_bar} {1.0 2.5} {} 2.4 2.2 2.7 2.9 {2.4 2.7}
    {é\n\n12don't  x1\n\nc-12\n\n語\n\n} 1.0 {} 3.1 1.1 3.5 3.6 {3.1 3.5}
    {12 (	ab- -_\n} {1.1 1.10 1.11} {} 1.1 1.0 1.3 1.6 {1.1 1.3}
    {3.5	日本, ,	日本 _\n.-} {1.0 1.11} {} 1.2 1.0 1.4 1.5 {1.2 1.4}
    {__ foo_bar  } {1.4 1.8 1.13} {} 1.4 1.0 1.12 1.15 {1.4 1.12}
    {12	c  foo_bar\n\nfoo_barñandú	x1 日本-} {1.9 3.4 3.14} {} 3.3 3.0 3.13 3.15 {3.3 3.13}
    {....3.5.-,foo_bar-_,ñandú} 1.17 {} 1.25 1.21 1.26 1.26 {1.25 1.26}
    {x1	_.don't\n\n...-.-( .} 1.3 {} 1.0 1.0 1.2 1.4 {1.0 1.2}
    {)\n  ...  ...,(\n\nfoo_bar\n} {4.5 4.7 5.0} {} 1.1 1.0 4.9 5.1 {1.1 4.9}
    {日本__\ndon't	...	-\n語\n...,	} {2.5 2.11} {} 2.5 2.0 3.1 4.5 {2.5 3.1}
    {x1\n_ (..  } 1.0 {} 2.3 2.0 2.7 2.7 {2.3 3.0}
    {, __ c-ab 12é  x1 } 1.11 {} 1.1 1.0 1.4 1.5 {1.1 1.4}
    {日本.-\n\n_-ñandú.--)\n\n} {3.8 3.11} {} 3.10 3.2 5.0 5.0 {3.10 6.0}
    {)  foo_bar,\n--  _ x1  } {1.0 1.10 2.5} {} 1.12 1.4 2.6 2.7 {1.12 2.6}
    {x1	__  é	日本  } {1.0 1.13} {} 1.10 1.8 1.12 1.15 {1.10 1.12}
    {.....,_don't3.53.5 ñandú-} 1.1 {} 1.8 1.0 1.11 1.12 {1.8 1.11}
    {3.5-x1,__  } {1.3 1.4} {} 1.1 1.0 1.5 1.6 {1.1 1.5}
    {don't\n_  don't --,x1 ab } {2.10 2.13} {} 2.7 2.3 2.8 2.14 {2.7 2.8}
    {,foo_bar	ñandú  3.5...} {1.9 1.16 1.21} {} 1.12 1.10 1.15 1.18 {1.12 1.15}
    { ,foo_bar  )\nx1	語  (\n日本\n\n} {1.1 1.2 2.4} {} 1.9 1.4 1.11 2.0 {1.9 1.11}
    {c	語	foo_bar\n\n--	} 1.9 {} 1.0 1.0 1.1 1.2 {1.0 1.1}
    {. é\n_.日本\n\n} {1.0 2.3 2.5} {} 1.3 1.0 1.4 2.0 {1.3 1.4}
    {--)...	é 12.12 } 1.1 {} 1.7 1.0 1.9 1.10 {1.7 1.9}
    {  ...	)\n\n_ c x1	,	__ } {1.6 3.4} {} 1.5 1.0 3.1 3.2 {1.5 3.1}
    {_.(,foo_bar ,._ 語-_ 12} {1.15 1.16 1.20} {} 1.4 1.0 1.11 1.14 {1.4 1.11}
    {ñandú-3.5é.don't  foo_bar .12} 1.23 {} 1.28 1.18 1.30 1.30 {1.28 1.30}
    { ,x112\n\n- c,語,x1 don't} 3.14 {} 3.9 3.6 3.12 3.13 {3.9 3.12}
    {foo_bardon't 日本	} {1.1 1.8 1.11} {} 1.7 1.0 1.13 1.14 {1.7 1.13}
    {12-(.)---\n\n語\nc } {1.4 1.8 2.0} {} 2.1 1.0 3.1 4.0 {2.1 3.1}
    {ñandú\n.\nñandú } 3.0 {} 3.5 3.1 3.6 3.7 {3.5 3.6}
    {3.5ab,x1\n\n} {1.0 1.8 1.9} {} 1.7 1.3 1.11 3.0 {1.7 1.11}
    {x1\n\n3.5	3.5	é\nñandú   don't} {3.3 4.7} {} 4.6 4.0 4.12 4.13 {4.6 4.12}
    {...----)  c __\n} {1.7 1.9} {} 1.0 1.0 1.13 1.14 {1.0 1.13}
    {ñandú_(,.ñandú語  .} 1.2 {} 1.5 1.0 1.7 1.10 {1.5 1.7}
    {)-) 語\n\n)  (\n\n} {1.1 3.1 4.0} {} 1.6 1.0 5.0 5.0 {1.6 6.0}
    {12  _\n\né語-foo_bar  } {3.2 3.12} {} 3.9 3.4 3.11 3.14 {3.9 3.11}
    {ab  .-) é ....} {1.2 1.4} {} 1.6 1.0 1.11 1.16 {1.6 1.11}
    {__-)c\n) --\n- foo_bar,don't\n\n} 1.4 {} 1.6 1.0 3.9 3.10 {1.6 3.9}
    {語-.	12\n--.é  foo_bar } {2.0 2.13 2.14} {} 1.5 1.0 1.6 2.4 {1.5 1.6}
    {... ab,--.  x1  x1\n--c  ...-} {} {1.17 2.4} 1.0 1.0 1.6 1.12 {1.0 1.6}
    {.-...-c\nab,...\nx1.  don't\n\n} {} {1.4 1.5} 1.0 1.0 1.7 2.0 {1.0 1.7}
    {x1  .  foo_barc foo_bar\n-,ab  don't  ...\n\n} {} {2.1 2.3} 1.7 1.0 1.15 1.16 {1.7 1.15}
    {don't\n\n...\nfoo_bar\n\n} 3.0 {3.1 3.2} 4.4 4.0 4.7 6.0 {4.4 4.7}
    {...-... ab-...- ab\n\nc,} 3.0 {1.7 1.12} 3.1 1.16 3.2 3.3 {3.1 3.2}
    {.-c-- ...\n\nab\n.foo_bar\n\nx1  ab  } {} {1.9 2.0} 4.0 3.0 4.8 6.0 {4.0 4.8}
    {foo_bar\n\nc\nab,ab-ab\n...-foo_bar,don't\n} {} {1.5 4.0} 4.6 4.3 4.8 5.4 {4.6 4.8}
    {x1\n\nfoo_barx1\n-} 1.0 {3.0 3.5} 3.6 1.1 3.9 4.1 {3.6 3.9}
    {c,-\nx1- ...-don't\nc ...\n\n} {} {3.5 6.0} 2.13 2.8 3.1 5.0 {2.13 3.1}
    {don't-...\nc\nfoo_barfoo_bar } {} {3.10 3.12} 3.2 3.0 3.14 3.15 {3.2 3.14}
    {foo_bar  .\n...,} {} {1.0 1.1} 1.5 1.1 1.7 2.4 {1.5 1.7}
    {don'tc,... -foo_bar .  c  } 1.7 {1.26 1.27} 1.8 1.4 1.20 1.24 {1.8 1.20}
    {c\nc\n.,foo_bar\n\nc  .,.\nfoo_bar,} {} {6.0 6.3} 5.1 3.2 6.7 6.8 {5.1 6.7}
    {...,ab\n.  c-.-c-} 1.4 {2.6 2.7} 2.6 2.3 2.8 2.9 {2.6 2.8}
    {don't  -\n\n...  don't  don't\n} 1.4 {3.17 5.0} 3.14 3.12 3.15 3.16 {3.14 3.15}
    {don't\n\nab\nfoo_bar  x1\n\nc\n\n- .-x1} 4.7 {1.4 3.2} 4.3 4.0 4.8 4.10 {4.3 4.8}
    {...-don't  -foo_bar foo_bar don't,ab,.\n\ndon't-} 1.19 {1.13 1.16} 1.22 1.12 1.28 1.29 {1.22 1.28}
    {foo_bar  cx1  c\n\nc  - c  } 1.0 {1.3 1.4} 3.6 3.0 3.8 3.8 {3.6 4.0}
    {.\n\nab foo_bar  -  ab,foo_bar\nx1\nx1-} {} {5.2 6.0} 3.20 3.18 3.25 4.0 {3.20 3.25}
    {c  foo_bar\nfoo_bar ...-x1\nfoo_bar  ...-} {} {2.9 2.12} 2.11 2.0 2.14 3.0 {2.11 2.14}
    {don't  .-x1  don't...,.--  ...-c } {} {1.12 1.18} 1.1 1.0 1.3 1.4 {1.1 1.3}
    {don't  foo_bar .\nab,foo_bar,} {} {1.16 2.3} 2.7 2.3 2.10 2.11 {2.7 2.10}
    {ab,.-foo_bar\nx1\nab\n\nc\n\n.\n\n} {} {2.1 5.0} 1.8 1.5 1.12 2.0 {1.8 1.12}
    {...\n...-...} {} {2.4 3.0} 2.6 1.0 2.7 2.7 {2.6 3.0}
    {.,-\nx1\ndon't x1  -\nx1 x1,} 4.5 {3.2 3.4} 4.3 4.0 4.6 4.7 {4.3 4.6}
    {x1,c...-...,foo_bar} {} {1.7 1.10} 1.17 1.12 1.19 1.19 {1.17 1.19}
    {--...foo_bar--\n...\nabab  -,c,} {} {1.8 1.10} 1.9 1.5 1.12 3.0 {1.9 1.12}
    {x1-x1\nfoo_bar ab--... ab don't .\n\n} 2.18 {1.1 1.4} 2.16 2.8 2.19 2.20 {2.16 2.19}
    {foo_bar,foo_bar  don't\nc,} {} {1.7 1.12} 1.4 1.0 1.15 1.17 {1.4 1.15}
    {foo_bar\n\nab ab} {} {3.0 3.3} 2.0 1.0 3.5 3.5 {2.0 3.5}
    {ab\n.,c\n\nx1-} {} {1.1 2.2} 4.1 2.2 4.2 4.3 {4.1 4.2}
    {foo_bar,don't\n\nfoo_bar\n-  } {} {4.0 4.2} 1.4 1.0 1.7 1.8 {1.4 1.7}
    {don't\n\nfoo_bar-ab,... -,don't,ab---} {} {1.3 3.0} 3.1 1.0 3.7 3.8 {3.1 3.7}
    {...,.,.  - ab  don't  ab\n\nab\n\ndon't  } {} {1.11 1.17} 1.3 1.0 1.18 1.19 {1.3 1.18}
    {. ab-c\n\ndon't } {} {2.0 3.4} 1.1 1.0 1.4 1.5 {1.1 1.4}
    {c\n\ndon'tdon't .\n.,... x1\n\nc  } 4.7 {6.2 7.0} 4.1 3.9 4.9 6.0 {4.1 4.9}
    {foo_bar  ab...-x1-ab,c\nab-x1\ndon't\n} {} {1.18 1.22} 2.3 2.0 2.5 3.0 {2.3 2.5}
    {c,foo_bar,c,don't--,c c  } {} {1.2 1.7} 1.9 1.7 1.11 1.12 {1.9 1.11}
    {x1  c\nab\n\n} {} {1.1 2.0} 1.3 1.0 2.2 4.0 {1.3 2.2}
    {don't\n\nc  don't} {} {3.5 4.0} 1.5 1.0 3.1 3.3 {1.5 3.1}
}
text .t; pack .t; .t tag configure e -elide 1; focus -force .t; update
foreach {s wins elide at prev next next9 sel} $words {
    foreach w [winfo children .t] {destroy $w}
    .t delete 1.0 end; .t insert end [subst -nocommands -novariables $s]
    set n 0
    foreach w $wins {.t window create $w -window [frame .t.f[incr n] -width 4 -height 4]}
    if {$elide ne ""} {.t tag add e {*}$elide}
    set got {}
    foreach e {PrevWord NextWord SelectPrevWord SelectNextWord} {
        .t tag remove sel 1.0 end; .t mark set insert $at
        event generate .t <<$e>>
        lappend got [.t index insert] [.t tag ranges sel]
    }
    # A selection to `end` has the last newline, and the caret stays before it.
    if {$sel eq {}} {set to $at} else {set to [lindex $sel 1]}
    if {$to eq [.t index end]} {set to [.t index end-1c]}
    if {$::nine} {set next $next9}
    set back [list $prev $at]
    if {$prev eq $at} {set back {}}
    set want [list $prev {} $next {} $prev $back $to $sel]
    if {$got ne $want} {puts "FAIL words {$s} {$wins} {$elide} $at: got {$got}, want {$want}"; incr ::failed}
}

# The drag after a double and a triple click starts at the place of the
# click, which moves with the text.
case drag-word {fill "hello world foo"; press 2 1.8; .t delete 1.8 end; update; motion 1.0} {1.0 {1.0 1.8}}
case drag-word-back {fill "hello world foo"; list [press 2 1.8] [motion 1.2] [motion 1.13]} {{1.6 {1.6 1.11}} {1.2 {1.0 1.11}} {1.13 {1.6 1.15}}}
case drag-word-insert {fill "hello world foo"; press 2 1.8; .t insert 1.0 "zz "; update; motion 1.1} {1.1 {1.0 1.14}}
case drag-line {fill "one\ntwo\nthree"; press 3 2.1; .t insert 1.0 "x\n"; update; list [motion 4.2] [motion 1.0]} {{4.2 {3.0 5.0}} {1.0 {1.0 4.0}}}
case drag-empty-line {fill "ab\n\n\ncd"; press 1 1.0; list [motion 2.0] [motion 3.0] [motion 4.0]} {{2.0 {1.1 2.0}} {3.0 {1.1 3.0}} {4.0 {1.1 4.0}}}
case drag-word-empty-line {fill "ab cd\n\nef"; press 2 1.0; list [motion 2.0] [motion 3.0]} {{2.0 {1.0 3.0}} {3.0 {1.0 3.0}}}
case double-empty-lines {fill "ab\n\n\ncd"; list [press 2 1.0] [press 2 2.0 0] [press 2 3.0 0] [press 2 4.1]} {{1.0 {1.0 1.2}} {1.2 {1.2 4.0}} {1.2 {1.2 4.0}} {4.0 {4.0 4.2}}}
case click-half {fill "abcdef"; list [press 1 1.2 0] [press 1 1.2 1]} {{1.2 {}} {1.3 {}}}
case shift-click {fill "hello world foo"; press 1 1.4; list [press 1 1.9 1 Shift-] [press 1 1.1 1 Shift-] [press 1 1.7 1 Shift-]} {{1.10 {1.5 1.10}} {1.2 {1.2 1.10}} {1.8 {1.2 1.8}}}
case shift-click-set {fill "hello world foo"; press 1 1.4; .t mark set insert 1.8; press 1 1.12 1 Shift-} {1.13 {1.5 1.13}}

# The keys.
case shift-start {fill "abcdef\nghi"; press 1 1.4; at 1.1; key Shift-Right Shift-Right} {1.3 {1.1 1.3}}
case up-goal {fill "abcdef\nghijkl\nmn"; at 1.5; key Down Down Down; at 1.1; key Down} {2.1 {}}
case up-first {fill "abcdef\nghi"; at 1.3; list [key Up] [key Shift-Down]} {{1.0 {}} {2.0 {1.0 2.0}}}
case down-last {fill "abcdef\nghi"; at 2.1; key Down} {2.3 {}}
case down-last-select {fill "abcdef\nghi"; at 2.1; list [key Shift-Down] [key Shift-Down] [key Shift-Right]} {{2.3 {2.1 2.3}} {2.3 {2.1 2.3}} {2.3 {2.1 3.0}}}
case right-last {fill "abc"; at 1.2; list [key Right Right Right] [key Shift-Right]} {{1.3 {}} {1.3 {1.3 2.0}}}
case shift-click-middle {fill "hello world foo"; at 1.0 1.6 1.11; press 1 1.7 1 Shift-} {1.8 {1.8 1.11}}
case page-fits {fill "a\nb\nc"; at 2.0; list [key Next] [key Prior] [key Shift-Next]} {{2.0 {}} {2.0 {}} {2.0 {}}}
case page {fill [string repeat "line\n" 20]; at 2.2; list [key Next] [key Next] [key Shift-Prior] [.t index @0,0]} {{6.2 {}} {10.2 {}} {6.2 {6.2 10.2}} 5.0}
case page-side {fill [string repeat abcdefghij 9]; at 1.2 1.3 1.5; key Control-Next} {1.2 {1.3 1.5}}
case para {fill "ab\ncd\n\n  ef\ngh\n\nij"; at 1.1; list [key Control-Down] [key Control-Down] [key Control-Down] [key Control-Up] [key Control-Shift-Up]} {{4.2 {}} {7.0 {}} {7.2 {}} {7.0 {}} {4.2 {4.2 7.0}}}
case delete-last {fill "ab\n"; at 2.0; key Delete; .t get 1.0 end} {ab\n\n}
case tab-back {fill "ab"; at 1.1; key Shift-Tab; .t get 1.0 end-1c} {ab}

# The undo stack.
proc undos {{op undo}} {set r {}; while {![catch {.t edit $op}]} {lappend r [.t get 1.0 end-1c]}; return $r}
case replace-run {fill abcdef; .t replace 1.0 1.1 X; .t replace 1.1 1.2 Y; .t insert end Z; list [.t get 1.0 end-1c] [undos] [undos redo]} {XYcdefZ {XYcdef abcdef} {XYcdef XYcdefZ}}
case join-after-undo {.t configure -autoseparators 0; .t insert end ab; .t edit separator; .t insert end cd; .t edit undo; .t insert end ef; undos} {{}}
case redo-separates {.t configure -autoseparators 0; .t insert end ab; catch {.t edit redo}; .t insert end cd; undos} {ab {}}
case undo-redo-undo {.t configure -autoseparators 0; foreach x {a b c} {.t insert end $x; .t edit separator}; .t edit undo; .t edit redo; undos} {ab a {}}
case maxundo {.t configure -maxundo 2; foreach x {a b c d} {.t insert end $x; .t edit separator}; undos} {abc ab}
case maxundo-redo {.t configure -maxundo 2; .t insert end a; .t delete 1.0; .t insert end b; catch {.t edit redo}; .t delete 1.0; catch {.t edit redo}; .t insert end c; undos} {{} b}
case disabled {.t insert end ab; .t edit separator; .t insert end cd; .t configure -state disabled; event generate .t <<Undo>>; list [.t get 1.0 end-1c] [.t index insert] [.t edit canundo][.t edit canredo]} {abcd 1.2 11}
case disabled-redo {.t insert end ab; .t edit separator; .t insert end cd; .t edit undo; .t configure -state disabled; event generate .t <<Redo>>; list [.t get 1.0 end-1c] [.t edit canundo][.t edit canredo]} {ab 10}
case disabled-script {.t insert end ab; .t configure -state disabled; list [.t edit undo] [.t get 1.0 end-1c]} {{} ab} {{1.0 1.2} ab}
case ranges {fill "abc def"; .t delete 1.0 1.2; .t insert end XY; set r [list [.t edit undo] [.t edit undo] [.t edit redo]]; list $r [lsearch [.t mark names] tk::undoMark*]} {{{} {} {}} -1} {{{1.5 1.5} {1.0 1.2} {1.0 1.2}} -1}
case ranges-key {fill "abc def"; .t insert end XY; .t insert 1.0 Q; event generate .t <<Undo>>; list [lsearch [.t mark names] tk::undoMark*] [.t edit redo]} {-1 {}} {-1 {1.0 1.1 1.8 1.10}}

# The keys of Tk on X11: the clipboard keys, and the keys of Emacs.
if {[tk windowingsystem] eq "x11" && $::tcl_platform(os) eq "Linux"} {
    proc clip {} {if {[catch {clipboard get} s]} {return none}; return $s}
    case cut {fill "abcdef"; clipboard clear; at 1.2; key Shift-Delete; set a [.t get 1.0 end-1c]; at 1.2 1.1 1.3; key Shift-Delete; list $a [.t get 1.0 end-1c] [clip]} {abcdef adef bc}
    case copy-paste {fill "abcdef"; clipboard clear; at 1.2 1.1 1.3; key Control-Insert; .t tag remove sel 1.0 end; at 1.6; key Shift-Insert; list [.t get 1.0 end-1c] [clip]} {abcdefbc bc}
    case primary {fill "abcdef"; at 1.6 1.0 1.2; key Insert; .t get 1.0 end-1c} {abcdefab}
    foreach {k i want want9} {
        Control-b 1.2 {{ab cd ef\nghi jk} 1.1} {}
        Control-f 1.2 {{ab cd ef\nghi jk} 1.3} {}
        Control-n 1.2 {{ab cd ef\nghi jk} 2.2} {}
        Control-p 2.1 {{ab cd ef\nghi jk} 1.1} {}
        Control-h 1.2 {{a cd ef\nghi jk} 1.1} {}
        Control-h 1.0 {{ab cd ef\nghi jk} 1.0} {}
        Control-d 1.2 {{abcd ef\nghi jk} 1.2} {}
        Control-k 1.2 {{ab\nghi jk} 1.2} {}
        Control-k 1.8 {{ab cd efghi jk} 1.8} {}
        Control-o 1.2 {{ab\n cd ef\nghi jk} 1.2} {}
        Control-t 1.2 {{a bcd ef\nghi jk} 1.3} {}
        Control-t 1.8 {{ab cd fe\nghi jk} 1.8} {}
        Control-t 1.0 {{ab cd ef\nghi jk} 1.0} {}
        Meta-b 1.5 {{ab cd ef\nghi jk} 1.3} {}
        Meta-f 1.1 {{ab cd ef\nghi jk} 1.2} {{ab cd ef\nghi jk} 1.3}
        Meta-less 1.5 {{ab cd ef\nghi jk} 1.0} {}
        Meta-greater 1.1 {{ab cd ef\nghi jk} 2.6} {}
        Meta-d 1.1 {{a cd ef\nghi jk} 1.1} {{acd ef\nghi jk} 1.1}
        Meta-BackSpace 1.7 {{ab f\nghi jk} 1.3} {}
        Meta-Delete 1.7 {{ab f\nghi jk} 1.3} {}
    } {
        if {$want9 eq {}} {set want9 $want}
        case "$k $i" "fill {ab cd ef\nghi jk}; at $i; key $k; list \[.t get 1.0 end-1c\] \[.t index insert\]" $want $want9
    }
}
destroy .t
set ::failed
