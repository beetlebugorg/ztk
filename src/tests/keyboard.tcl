# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Checks the on-screen keyboard (src/osk/keyboard.zig) in ztk --headless:
# for each shipped layout, a touch at each key of each level types its
# character in a focused entry; a long press types a variant; the dead
# key of fr joins; the keyboard shows on focus and hides on focus out
# and gives the window the inset. It prints one line for each failed
# check, and its result is 1 when a check fails (src/tests/keyboard.zig).
set ::failed 0
proc ok {name cond} { if {![uplevel 1 [list expr $cond]]} { puts "FAIL: $name"; set ::failed 1 } }
wm geometry . 800x480
entry .e
pack .e -side top -fill x
button .b -text x
pack .b -side bottom
ztk::keyboard configure -mode on
update
ok hidden-at-start {[lindex [ztk::keyboard state] 1] == 0}
focus -force .e
update
ok shown-on-focus {[lindex [ztk::keyboard state] 1] == 1}
ok inset {[lindex [tk insets .] 9] == [dict get [ztk::keyboard state] height]}
focus .b
update
ok inset-gone {[lindex [tk insets .] 9] == 0}
ok hidden-on-focus-out {[lindex [ztk::keyboard state] 1] == 0}
focus -force .e
update

proc tap {x y} {
    ztk::inject . touch down 1 $x $y
    ztk::inject . touch up 1 $x $y
    update
}
proc center {k} { lassign $k kind text x y w h; list [expr {$x + $w/2}] [expr {$y + $h/2}] }

foreach name [ztk::keyboard layouts] {
    ztk::keyboard language $name
    foreach level {base shift} {
        ztk::keyboard level $level
        foreach k [ztk::keyboard keys] {
            ztk::keyboard level $level
            if {[lindex $k 0] ne "text"} continue
            .e delete 0 end
            lassign [center $k] cx cy
            tap $cx $cy
            # A vowel of ja types its hiragana.
            set want [lindex $k 1]
            if {$name eq "ja"} { set want [string map {a あ i い u う e え o お} $want] }
            ok "$name $level [lindex $k 1]" {[.e get] eq $want}
        }
    }
}
ztk::keyboard level base

# Backspace and return keys, shift, and the globe.
ztk::keyboard language en-US
.e delete 0 end
.e insert 0 ab
foreach k [ztk::keyboard keys] {
    if {[lindex $k 0] eq "backspace"} { tap {*}[center $k] }
}
ok backspace {[.e get] eq "a"}
foreach k [ztk::keyboard keys] {
    if {[lindex $k 0] eq "shift"} { tap {*}[center $k] }
}
ok shift-level {[ztk::keyboard level] eq "shift"}

# Two thumbs: the second key comes down before the first one is up, and
# each key types its letter, in the order of the presses.
ztk::keyboard level base
.e delete 0 end
proc keyOf {t} { foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq $t} { return [center $k] } } }
lassign [keyOf h] hx hy
lassign [keyOf i] ix iy
ztk::inject . touch down 1 $hx $hy
ztk::inject . touch down 2 $ix $iy
ztk::inject . touch up 1 $hx $hy
ztk::inject . touch up 2 $ix $iy
update
ok two-thumbs {[.e get] eq "hi"}
.e delete 0 end

# A dead key and the next letter.
ztk::keyboard language fr
ztk::keyboard level base
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "dead"} { tap {*}[center $k]; break } }
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "e"} { tap {*}[center $k]; break } }
ok dead-key {[.e get] eq "ê"}
# The dead key joins with a capital too (ztk#2579).
ztk::keyboard language es
ztk::keyboard level base
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "dead"} { tap {*}[center $k]; break } }
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "shift"} { tap {*}[center $k]; break } }
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "E"} { tap {*}[center $k]; break } }
ok dead-key-capital {[.e get] eq "É"}
# The shift of one letter ends with the dead key ¨ of the shift level, and
# caps lock stays (ztk#2579).
foreach {taps letter want} {1 u ü 2 U Ü} {
    ztk::keyboard level base
    .e delete 0 end
    ztk::clock set [expr {[ztk::clock get] + 1000}]
    for {set i 0} {$i < $taps} {incr i} {
        foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "shift"} { tap {*}[center $k]; break } }
    }
    foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "¨"} { tap {*}[center $k]; break } }
    foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq $letter} { tap {*}[center $k]; break } }
    ok "dead-key-shift $want" {[.e get] eq $want}
}
ztk::keyboard level base

# The globe key is there only with another language to go to, and the
# space bar takes its room (ztk#2580).
proc widthOf {kind} { foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq $kind} { return [lindex $k 4] } }; return 0 }
ztk::keyboard configure -languages {fr de}
set narrow [widthOf space]
ok globe-two {[widthOf globe] > 0}
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "globe"} { tap {*}[center $k]; break } }
ok globe-next {[ztk::keyboard language] eq "de"}
foreach list {fr {fr fr} {en-US en_AU}} {
    ztk::keyboard configure -languages $list
    ok "globe-one $list" {[widthOf globe] == 0 && [widthOf space] > $narrow}
}

proc tapText {t} { foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "text" && [lindex $k 1] eq $t} { tap {*}[center $k]; return } } }

# The jamo of ko join into syllables, and backspace removes one jamo.
ztk::keyboard language ko
ztk::keyboard level base
.e delete 0 end
foreach j {ㅎ ㅏ ㄴ ㄱ ㅜ ㄱ ㅇ ㅓ} { tapText $j }
ok hangul {[.e get] eq "한국어"}
.e delete 0 end
foreach j {ㄷ ㅏ ㄹ ㄱ} { tapText $j }
ok hangul-final-pair {[.e get] eq "닭"}
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "backspace"} { tap {*}[center $k] } }
ok hangul-backspace {[.e get] eq "달"}
tapText ㅏ
ok hangul-final-moves {[.e get] eq "다라"}

# The letters of zh make a reading of pinyin; its candidates show over the
# keys, and a tap on one, or space for the first, puts it.
proc cands {} { dict get [ztk::keyboard feedback] candidates }
ztk::keyboard language zh
ztk::keyboard level base
.e delete 0 end
foreach c {z h o n g} { tapText $c }
ok pinyin-reading {[.e get] eq "zhong"}
set zc {}
foreach c [cands] { if {[lindex $c 0] eq "中"} { set zc $c } }
ok pinyin-candidate {$zc ne ""}
lassign $zc t cx cy cw ch
tap [expr {$cx + $cw/2}] [expr {$cy + $ch/2}]
ok pinyin-pick {[.e get] eq "中"}
ok pinyin-done {[llength [cands]] == 0}
.e delete 0 end
foreach c {n i h a o} { tapText $c }
set first [lindex [cands] 0 0]
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "space"} { tap {*}[center $k] } }
ok pinyin-space {[.e get] eq "${first}hao"}
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "backspace"} { tap {*}[center $k] } }
ok pinyin-backspace {[.e get] eq "${first}ha" && [llength [cands]] > 0}

# The romaji of ja gives hiragana as it is typed, and its words, its
# katakana, and its hiragana are the candidates.
ztk::keyboard language ja
.e delete 0 end
foreach c {n i h o n g o} { tapText $c }
ok kana-reading {[.e get] eq "にほんご"}
set jc {}
foreach c [cands] { if {[lindex $c 0] eq "日本語"} { set jc $c } }
ok kana-candidate {$jc ne "" && [lindex [cands] end 0] eq "にほんご" && [lindex [cands] end-1 0] eq "ニホンゴ"}
lassign $jc t cx cy cw ch
tap [expr {$cx + $cw/2}] [expr {$cy + $ch/2}]
ok kana-pick {[.e get] eq "日本語"}
.e delete 0 end
foreach c {k y o u} { tapText $c }
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "space"} { tap {*}[center $k] } }
ok kana-space {[.e get] eq "今日"}
.e delete 0 end
foreach c {k y o u} { tapText $c }
foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq "backspace"} { tap {*}[center $k] } }
ok kana-backspace {[.e get] eq "きょ"}
ztk::keyboard language en-US

# A long press on e of en-US, and a release on its first variant.
ztk::keyboard language en-US
ztk::keyboard level base
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "e"} { set ek $k; break } }
lassign [center $ek] cx cy
ztk::inject . touch down 1 $cx $cy
ztk::clock set [expr {[ztk::clock get] + 600}]
ztk::inject . touch move 1 $cx [expr {$cy - 1}]
update
set vs [ztk::keyboard variants]
ok variants-show {[llength $vs] == 4}
lassign [lindex $vs 0] vt vx vy vw vh
ztk::inject . touch up 1 [expr {$vx + $vw/2}] [expr {$vy + $vh/2}]
update
ok long-press {[.e get] eq "é"}

# A long press on a capital types the capital with its accent (ztk#2579).
ztk::keyboard language es
ztk::keyboard level shift
.e delete 0 end
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "A"} { set ek $k; break } }
lassign [center $ek] cx cy
ztk::inject . touch down 1 $cx $cy
ztk::clock set [expr {[ztk::clock get] + 600}]
ztk::inject . touch move 1 $cx [expr {$cy - 1}]
update
set vs [ztk::keyboard variants]
if {[llength $vs]} {
    lassign [lindex $vs 0] vt vx vy vw vh
    ztk::inject . touch up 1 [expr {$vx + $vw/2}] [expr {$vy + $vh/2}]
} else { ztk::inject . touch up 1 2 2 }
update
ok long-press-capital {[.e get] eq "Á"}
ztk::keyboard language en-US

# The forms of ztk#2429 follow the size of the window.
proc form {} { dict get [ztk::keyboard state] form }
# 800x480 has a short side under 600: the phone in landscape.
ok form-800x480 {[form] eq "phone-landscape"}
foreach {size want} {390x844 phone 844x390 phone-landscape 820x1180 tablet 1180x820 tablet-landscape} {
    wm geometry . $size
    update
    ok "form $size" {[form] eq $want}
    ok "inset $size" {[lindex [tk insets .] 9] == [dict get [ztk::keyboard state] height]}
    # Each key is inside the window, and no two keys of a row overlap.
    lassign [split $size x] ww wh
    set prev {}
    foreach k [ztk::keyboard keys] {
        lassign $k kind text x y w h
        ok "$size inside $text" {$x >= 0 && $x + $w <= $ww && $y + $h <= $wh && $w > 0}
        if {$prev ne "" && [lindex $prev 3] == $y} { ok "$size order $text" {[lindex $prev 2] + [lindex $prev 4] <= $x} }
        set prev $k
    }
}
# A phone key is at least 30 wide, and a tablet in portrait has the number row.
wm geometry . 390x844
update
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "q"} { ok phone-key-width {[lindex $k 4] >= 30 && [lindex $k 5] >= 44} } }
wm geometry . 820x1180
update
set ks [ztk::keyboard keys]
ok tablet-number-row {[lindex $ks 0 1] eq "1" && [lindex $ks 9 1] eq "0"}
.e delete 0 end
tap {*}[center [lindex $ks 0]]
ok tablet-number-key {[.e get] eq "1"}
ztk::keyboard configure -split 1
set ks [ztk::keyboard keys]
ok split-gap {[lindex $ks 5 2] - ([lindex $ks 4 2] + [lindex $ks 4 4]) > 150}
ztk::keyboard configure -split 0

# The pages 123 and #+=, on the phone form.
wm geometry . 390x844
update
proc tapKind {kind} { foreach k [ztk::keyboard keys] { if {[lindex $k 0] eq $kind} { tap {*}[center $k]; return } } }
.e delete 0 end
tapKind symbols
ok page-123 {[ztk::keyboard page] eq "123"}
tapText 7
tapText @
tapKind more
ok page-sym {[ztk::keyboard page] eq "#+="}
tapText €
tapText \{
tapKind numbers
ok page-back-123 {[ztk::keyboard page] eq "123"}
tapKind abc
ok page-letters {[ztk::keyboard page] eq "letters"}
ok page-text {[.e get] eq "7@€\{"}

# Shift: one letter, then caps lock with two taps.
.e delete 0 end
tapKind shift
ok shift-once {[ztk::keyboard level] eq "shift"}
tapText Q
tapText w
ok shift-one-letter {[.e get] eq "Qw" && [ztk::keyboard level] eq "base"}
tapKind shift
tapKind shift
ok caps-lock {[ztk::keyboard level] eq "caps"}
tapText E
tapText R
ok caps-letters {[.e get] eq "QwER" && [ztk::keyboard level] eq "caps"}
tapKind shift
ok caps-off {[ztk::keyboard level] eq "base"}
# Two taps far apart: shift on, then off.
tapKind shift
ztk::clock set [expr {[ztk::clock get] + 1000}]
tapKind shift
ok shift-slow {[ztk::keyboard level] eq "base"}

# The popup shows over a pressed letter and goes at the release.
foreach k [ztk::keyboard keys] { if {[lindex $k 1] eq "t"} { set tk $k } }
lassign [center $tk] cx cy
ztk::inject . touch down 1 $cx $cy
update
ok popup {[dict get [ztk::keyboard pressed] popup] ne ""}
ztk::inject . touch up 1 $cx $cy
update
ok popup-gone {[ztk::keyboard pressed] eq ""}

# The kind of a field: digits for a spinbox, @ for email, .com for url.
spinbox .sp -from 0 -to 9
entry .em
entry .url
pack .sp .em .url -side top
ztk::keyboard field .em -inputtype email
ztk::keyboard field .url -inputtype url
focus -force .sp
update
ok field-number {[ztk::keyboard page] eq "digits" && [dict get [ztk::keyboard state] field] eq "number"}
.sp delete 0 end
tapText 4
tapText 2
ok digits-type {[.sp get] eq "42"}
focus -force .em
update
ok field-email {[ztk::keyboard page] eq "letters" && [lsearch -index 1 [ztk::keyboard keys] @] >= 0}
focus -force .url
update
ok field-url {[lsearch -index 1 [ztk::keyboard keys] .com] >= 0}
tapText .com
ok url-com {[.url get] eq ".com"}
# A position: the digits, the directions, the marks, and a space on one page.
entry .pos
pack .pos -side top
ztk::keyboard field .pos -inputtype position
focus -force .pos
update
ok field-position {[ztk::keyboard page] eq "position" && [dict get [ztk::keyboard state] field] eq "position"}
foreach t [split "38°58.3'N, -76\"" ""] {
    if {$t eq " "} { tapKind space } else { tapText $t }
}
ok position-type {[.pos get] eq "38°58.3'N, -76\""}
tapKind backspace
ok position-back {[.pos get] eq "38°58.3'N, -76"}
tapKind abc
ok position-letters {[ztk::keyboard page] eq "letters" && [lsearch -index 0 [ztk::keyboard keys] emoji] < 0}
tapKind symbols
ok position-page {[ztk::keyboard page] eq "position"}
tapKind abc
focus .b
update
focus -force .pos
update
ok position-again {[ztk::keyboard page] eq "position"}
tapKind abc
entry .pos2
pack .pos2 -side top
ztk::keyboard field .pos2 -inputtype position
focus -force .pos2
update
ok position-next {[ztk::keyboard page] eq "position"}
# The next text field begins with the letters, with the keyboard up and after
# a hide (#2583).
entry .t1
entry .t2
pack .t1 .t2 -side top
foreach hide {0 1} {
    focus -force .t1
    update
    if {[ztk::keyboard page] eq "letters"} { tapKind symbols; tapKind numbers }
    ok next-field-setup-$hide {[ztk::keyboard page] eq "123"}
    if {$hide} { focus .; update; ztk::keyboard hide; update }
    focus -force .t2
    update
    ok next-field-letters-$hide {[ztk::keyboard page] eq "letters"}
}
# The same field keeps its page while the keyboard is up.
tapKind symbols
set kept [ztk::keyboard page]
focus -force .t2
update
ok same-field-keeps-page {[ztk::keyboard page] eq $kept && $kept ne "letters"}
destroy .t1 .t2
focus -force .pos2
update
foreach size {390x844 844x390 800x480} {
    wm geometry . $size
    update
    ok "position-size $size" {[tcl::mathfunc::min {*}[lmap k [ztk::keyboard keys] {lindex $k 5}]] >= 48}
}
wm geometry . 800x480
focus -force .e
update
ok position-left {[ztk::keyboard page] eq "letters"}
ok field-query {[ztk::keyboard field .url] eq "url" && [ztk::keyboard field .e] eq "text"}
ok bad-form {[catch {ztk::keyboard configure -form watch} m] && $m eq {bad form "watch": must be auto, phone, phone-landscape, tablet, or tablet-landscape}}
ztk::keyboard configure -form phone
wm geometry . 1180x820
update
ok form-forced {[form] eq "phone"}
ztk::keyboard configure -form auto

set ::failed
