# SPDX-License-Identifier: BSD-2-Clause
# Builds the Ember style guide from spec.tcl, check.tcl, and the pictures
# of shots.tcl: guide-letter.html and guide-poster.html, then prints each
# to PDF with a headless Chromium.
# Run: ztcl --allow file,channels,exec --tclsh build.tcl OUTDIR [CHROMIUM]
set dir [file dirname [file normalize [info script]]]
source [file join $dir spec.tcl]
source [file join $dir check.tcl]
set out [file normalize [lindex $argv 0]]
set chrome [expr {[llength $argv] > 1 ? [lindex $argv 1] : "chromium"}]

# The fonts of the guide: IBM Plex Sans (SIL OFL 1.1) from the npm
# package @fontsource/ibm-plex-sans at a pinned version, each checked by
# its SHA-256; JetBrains Mono from assets/fonts of ztk.
package require ztcl::crypto
proc fonts {} {
    set d [file join $::out fonts]; file mkdir $d
    set base https://cdn.jsdelivr.net/npm/@fontsource/ibm-plex-sans@5.2.8/files
    foreach {w sum} {
        400 3b646991d30055a93a4ecc499713d4347953a74a947ecab435ab72070cbdab0e
        600 8960851d691c054ed38e259bdcf1a6190d157b4203ed5bb32c632a863fb8ec2f
        700 42e7b0c143c19df9d99fd896e76b48f846edf0902d200bc29796b34d12c33aa7
    } {
        set n ibm-plex-sans-latin-$w-normal.woff2; set f [file join $d $n]
        if {![file exists $f]} { exec curl -sfL -o $f $base/$n }
        set c [open $f rb]; set data [read $c]; close $c
        set h [ztcl::crypto hash sha256 $data]
        if {[string length $h] == 32} { binary scan $h H* h }
        if {$h ne $sum} { file delete $f; error "font $n: SHA-256 $h, want $sum" }
    }
    set mono [file join $::dir .. .. assets fonts JetBrainsMono-Regular.ttf]
    if {[file exists $mono]} { file copy -force $mono $d }
}
fonts

set geo {}
set f [open $out/geom.tcl]; while {[gets $f line] >= 0} { dict set geo {*}$line }; close $f
# A color of the palette in one form: #rrggbb, or #rrggbbaa with alpha.
proc pal {s k} {
    set v [dict get $::spec::palette $s $k]
    set x [::check::rgba $v]
    if {$x eq ""} { return $v }
    return [expr {[string range $x 7 8] eq "ff" ? [string range $x 0 6] : $x}]
}
proc esc {t} { string map {& &amp; < &lt; > &gt; \" &quot;} $t }
proc role {k} { return "<code>--$k</code>" }
proc swatch {s k} {
    set v [pal $s $k]
    return "<span class=\"sw\" style=\"background:$v\"></span><code>$v</code>"
}

# The picture of one state with its place in the picture (logical px).
proc shot {id scheme state {zoom 0.6}} {
    # The widget and 10 logical px around it, at one scale for every widget.
    set g [dict get $::geo $id-$scheme-$state]
    set W [dict get $g W]; set H [dict get $g H]
    set cx0 [expr {max(0, [dict get $g x] - 10)}]; set cy0 [expr {max(0, [dict get $g y] - 10)}]
    set cx1 [expr {min($W, [dict get $g x] + [dict get $g w] + 10)}]; set cy1 [expr {min($H, [dict get $g y] + [dict get $g h] + 10)}]
    set cw [expr {($cx1 - $cx0) * $zoom}]; set ch [expr {($cy1 - $cy0) * $zoom}]
    return "<span class=\"cut\" style=\"width:${cw}px;height:${ch}px\"><img src=\"shots/$id-$scheme-$state.png\" style=\"width:[expr {$W * $zoom}]px;height:[expr {$H * $zoom}]px;margin-left:-[expr {$cx0 * $zoom}]px;margin-top:-[expr {$cy0 * $zoom}]px\" alt=\"[esc $id] $state, $scheme\"></span>"
}

# The anatomy picture: the rest state, zoomed, with a callout for each part
# in the style of the ztk site: a line, a dot, and the name in mono.
# The token of a size, when the size is a step of a scale.
proc tokenOf {kind v} {
    set v [expr {$v == int($v) ? int($v) : $v}]
    set scale [dict get {space ::spec::space radius ::spec::radius line ::spec::lines} $kind]
    dict for {k x} [set $scale] { if {$x == $v} { return "$kind.$k" } }
    return ""
}
proc px4 {l} {
    set o {}; foreach v $l { lappend o [expr {$v == int($v) ? int($v) : $v}] }
    if {[llength [lsort -unique $o]] == 1} { return "[lindex $o 0] px" }
    lassign $o t r b l
    if {$t == $b && $r == $l} { return "$t px by $r px" }
    return "$t $r $b $l px"
}

# The anatomy: the picture of the rest state with the box model that ztk
# computed for the widget (ztk::debug style): the ring of the outline, the
# border, the padding, the content box, the box of the ink (text and
# icons), the corner radius, and the band of the inset shade. Each band is
# drawn at its computed size, and each marker sits in its band.
# A picture of the sample window at the scale of the states (a window at
# rest is a state): 0.6 css px for each logical px. The PNG is at scale 3.
proc hero {scheme alt} {
    lassign [exec magick identify -format "%w %h" $::out/hero-$scheme.png] w h
    return "<img src=\"hero-$scheme.png\" style=\"width:[expr {$w / 3 * 0.6}]px;height:[expr {$h / 3 * 0.6}]px\" alt=\"[esc $alt]\">"
}

proc anatomy {id {zoom 1.5}} {
    set sw $::spec::w($id)
    set first [lindex [dict keys [dict get $sw states]] 0]
    set g [dict get $::geo $id-light-$first]
    # A menu is posted over its place: its box is the box of the place, and
    # its style is the style of the menu (the target).
    set st [dict get $g [expr {[dict exists $sw post] ? "tstyle" : "style"}]]
    set ink [dict get $g ink]
    set z $zoom
    set M 28
    set W [dict get $g W]; set H [dict get $g H]
    # The picture is cut to the widget and 10 logical px around it, room
    # for the ring and the outline: the empty sheet is not part of it.
    set cx0 [expr {max(0, [dict get $g x] - 10)}]; set cy0 [expr {max(0, [dict get $g y] - 10)}]
    set cx1 [expr {min($W, [dict get $g x] + [dict get $g w] + 10)}]; set cy1 [expr {min($H, [dict get $g y] + [dict get $g h] + 10)}]
    set iw [expr {($cx1 - $cx0) * $z}]; set ih [expr {($cy1 - $cy0) * $z}]
    set VW [expr {$iw + 2 * $M}]; set VH [expr {$ih + 2 * $M}]
    # One scale for every widget: a picture that does not fit the page at
    # that scale is an error, not a reason to shrink it.
    if {$VW > 654} { lappend ::fit "anatomy of $id is $VW px wide at zoom $z; the page has 654" }
    lassign [dict get $st margin] mt mr mb ml
    lassign [dict get $st border] bt br bb bl
    lassign [dict get $st padding] pt pr pb pl
    lassign [dict get $st radius] r0
    lassign [dict get $st outline] ow oo ocol
    set sh [dict get $st shadow]
    # The drawn box, in logical px from the picture origin.
    set x0 [expr {[dict get $g x] + $ml}]; set y0 [expr {[dict get $g y] + $mt}]
    set x1 [expr {[dict get $g x] + [dict get $g w] - $mr}]; set y1 [expr {[dict get $g y] + [dict get $g h] - $mb}]
    proc X {v} [list expr "(\$v - $cx0) * $z + $M"]
    proc Y {v} [list expr "(\$v - $cy0) * $z + $M"]
    set svg "<svg class=\"anat\" viewBox=\"0 0 $VW $VH\" width=\"$VW\" height=\"$VH\" role=\"img\" aria-label=\"The box of [esc [dict get $sw name]]\">"
    append svg "<defs><clipPath id=\"cut-$id\"><rect x=\"$M\" y=\"$M\" width=\"$iw\" height=\"$ih\"/></clipPath></defs>"
    append svg "<image href=\"shots/$id-light-$first.png\" clip-path=\"url(#cut-$id)\" x=\"[expr {$M - $cx0 * $z}]\" y=\"[expr {$M - $cy0 * $z}]\" width=\"[expr {$W * $z}]\" height=\"[expr {$H * $z}]\"/>"
    # Bands as paths with an even-odd hole: outer rect minus inner rect.
    proc band {cls a b} {
        lassign $a ax0 ay0 ax1 ay1; lassign $b bx0 by0 bx1 by1
        return "<path class=\"$cls\" fill-rule=\"evenodd\" d=\"M[X $ax0] [Y $ay0]H[X $ax1]V[Y $ay1]H[X $ax0]Z M[X $bx0] [Y $by0]H[X $bx1]V[Y $by1]H[X $bx0]Z\"/>"
    }
    set bi [list [expr {$x0+$bl}] [expr {$y0+$bt}] [expr {$x1-$br}] [expr {$y1-$bb}]]
    set ci [list [expr {[lindex $bi 0]+$pl}] [expr {[lindex $bi 1]+$pt}] [expr {[lindex $bi 2]-$pr}] [expr {[lindex $bi 3]-$pb}]]
    if {$pt + $pr + $pb + $pl > 0} { append svg [band pad $bi $ci] }
    append svg "<rect class=\"content\" x=\"[X [lindex $ci 0]]\" y=\"[Y [lindex $ci 1]]\" width=\"[expr {([lindex $ci 2]-[lindex $ci 0])*$z}]\" height=\"[expr {([lindex $ci 3]-[lindex $ci 1])*$z}]\"/>"
    if {$ink ne ""} {
        lassign $ink kx0 ky0 kx1 ky1
        append svg "<rect class=\"ink\" x=\"[X $kx0]\" y=\"[Y $ky0]\" width=\"[expr {($kx1-$kx0)*$z}]\" height=\"[expr {($ky1-$ky0)*$z}]\"/>"
    }
    set marks {}
    set cy [expr {($y0 + $y1) / 2.0}]
    if {$ml + $mt + $mr + $mb > 0} { lappend marks [list "margin" [px4 [dict get $st margin]] "" [X [expr {$x0 - $ml/2.0}]] [Y $cy] l] }
    if {$ow > 0 && [string range $ocol 7 8] ne "00"} {
        set tok [tokenOf line $ow]
        lappend marks [list "ring (outline)" "[px4 [list $ow]], offset [px4 [list $oo]]" $tok [X [expr {($x0+$x1)/2.0}]] [Y [expr {$y0 - $oo - $ow/2.0}]] t]
    }
    if {$bl > 0} { lappend marks [list "border" [px4 [dict get $st border]] [tokenOf line $bl] [X [expr {$x0 + $bl/2.0}]] [Y $cy] l] }
    if {$pl > 0} { lappend marks [list "padding" [px4 [dict get $st padding]] [join [lsort -unique [list [tokenOf space $pt] [tokenOf space $pl]]] " by "] [X [expr {[lindex $bi 0] + $pl/2.0}]] [Y [expr {[lindex $bi 1] + ([lindex $bi 3]-[lindex $bi 1])*0.78}]] b] }
    lappend marks [list "content box" "[expr {[lindex $ci 2]-[lindex $ci 0]}] by [expr {[lindex $ci 3]-[lindex $ci 1]}] px" "" [X [lindex $ci 0]] [Y [lindex $ci 1]] t]
    if {$ink ne ""} { lappend marks [list "ink (text and icons)" [format "%.0f by %.0f px" [expr {$kx1-$kx0}] [expr {$ky1-$ky0}]] "" [X $kx1] [Y [expr {($ky0+$ky1)/2.0}]] r] }
    if {$r0 > 0} {
        set c [expr {$r0 * (1 - sqrt(0.5))}]
        lappend marks [list "corner radius" [px4 [dict get $st radius]] [tokenOf radius $r0] [X [expr {$x1 - $c}]] [Y [expr {$y0 + $c}]] r]
    }
    if {$sh ne "" && [lindex $sh 5]} {
        lassign $sh dx dy blur spread col
        set edge [expr {$dy < 0 ? $y1 - $bb - 1 : $y0 + $bt + 1}]
        lappend marks [list "inset shade" "dy [px4 [list $dy]], blur [px4 [list $blur]], $col" "" [X [expr {($x0+$x1)/2.0 + ($x1-$x0)*0.18}]] [Y $edge] [expr {$dy < 0 ? "b" : "t"}]]
    }
    # Markers outside the widget on the side of their part; 28 px apart.
    set used {}; set key ""; set n 0
    foreach mk $marks {
        incr n
        lassign $mk label val tok dx dy side
        switch $side {
            l { set mx [expr {[X $x0] - 30}]; set my $dy }
            r { set mx [expr {[X $x1] + 30}]; set my $dy }
            t { set mx $dx; set my [expr {[Y $y0] - 30 - ($ow+$oo)*$z}] }
            b { set mx $dx; set my [expr {[Y $y1] + 30}] }
        }
        set moved 1
        while {$moved} {
            set moved 0
            foreach u $used { lassign $u ux uy; if {hypot($mx-$ux, $my-$uy) < 34} { if {$side in {l r}} { set my [expr {$uy + 34}] } else { set mx [expr {$ux + 34}] }; set moved 1 } }
        }
        lappend used [list $mx $my]
        set d [expr {hypot($mx - $dx, $my - $dy)}]
        if {$d > 20} {
            set ux [expr {($mx-$dx)/$d}]; set uy [expr {($my-$dy)/$d}]
            append svg "<line class=\"ptr\" x1=\"[expr {$dx+5*$ux}]\" y1=\"[expr {$dy+5*$uy}]\" x2=\"[expr {$mx-14*$ux}]\" y2=\"[expr {$my-14*$uy}]\"/>"
        }
        append svg "<circle class=\"dot\" cx=\"$dx\" cy=\"$dy\" r=\"3\"/><g class=\"mark\"><circle cx=\"$mx\" cy=\"$my\" r=\"12\"/><text x=\"$mx\" y=\"[expr {$my+5}]\" text-anchor=\"middle\">$n</text></g>"
        append key "<li><span class=\"num\">$n</span><span>[esc $label]</span> <code>[esc $val]</code>[expr {$tok ne "" ? " <code class=\"tok\">[esc $tok]</code>" : ""}]</li>"
    }
    append svg "</svg>"
    set legend "<p class=\"legend\"><span class=\"lg pad\"></span>padding <span class=\"lg content\"></span>content box <span class=\"lg ink\"></span>ink</p>"
    return "<div class=\"anatomy\">$svg<div><ol class=\"key\">$key</ol>$legend</div></div>"
}

proc perms {l} {
    if {[llength $l] <= 1} { return [list $l] }
    set out {}
    foreach x $l { foreach p [perms [lsearch -all -inline -not -exact $l $x]] { lappend out [linsert $p 0 $x] } }
    return $out
}

proc states {id} {
    # One figure for each state: the light picture above the dark one.
    set out "<div class=\"states\">"
    foreach st [dict keys [dict get $::spec::w($id) states]] {
        append out "<figure><div class=\"pair\"><div class=\"lt\">[shot $id light $st]</div><div class=\"dk\">[shot $id dark $st]</div></div><figcaption>$st</figcaption></figure>"
    }
    return "$out</div>"
}

proc colors {id} {
    set rows ""
    foreach {state part sel props} [dict get $::spec::w($id) rules] {
        dict for {p v} $props {
            if {$p eq "box-shadow"} {
                if {$v eq "none"} { set r none; set lv "none"; set dv "none" } else {
                    lassign $v kind r
                    set lv [swatch light $r]; set dv [swatch dark $r]
                    set r "$kind shade, [role $r]"
                }
            } elseif {[string match *color $p] && [dict exists $::spec::palette light $v]} {
                set r [role $v]; set lv [swatch light $v]; set dv [swatch dark $v]
            } else { continue }
            set pn [expr {$part eq "" ? "box" : $part}]
            append rows "<tr><td>$state</td><td>$pn</td><td>[string map {background-color fill color text border-color line outline-color ring caret-color caret box-shadow shade} $p]</td><td>$r</td><td>$lv</td><td>$dv</td></tr>"
        }
    }
    if {$rows eq ""} { return "" }
    return "<table class=\"colors\"><thead><tr><th>State</th><th>Part</th><th>What</th><th>Role</th><th>Light</th><th>Dark</th></tr></thead><tbody>$rows</tbody></table>"
}

proc widgetSection {id} {
    set w $::spec::w($id)
    set h "<section class=\"widget\" id=\"w-$id\"><div class=\"tabhead\"><span class=\"tab\">[esc [dict get $w name]]</span><code class=\"cmd\">[esc [dict get $w cmd]]</code></div><div class=\"panel\">"
    # The window has no box of its own to draw: its page shows its color.
    if {![dict exists $w sheet]} { append h "<div class=\"anatwrap\">[anatomy $id]</div>" }
    append h "<h4>States <span class=\"sub\">light above, dark below</span></h4>[states $id]"
    append h "<div class=\"cols2\"><div><h4>Behavior</h4><ul>"
    foreach b [dict get $w behavior] { append h "<li>[esc $b]</li>" }
    append h "</ul></div><div>"
    append h "<h4>Colors of each state</h4>[colors $id]</div></div></div></section>"
    return $h
}

proc foundations {} {
    set h "<section class=\"found\"><div class=\"tabhead\"><span class=\"tab\">Color</span></div><div class=\"panel\">"
    append h "<p class=\"lead\">One warm accent, ember, on neutral paper. Each color has a role; a widget names the role, never the value. Dark mode keeps the roles and lifts the accent to lamp amber so it reads on near-black.</p>"
    append h "<table class=\"pal\"><thead><tr><th>Role</th><th>Light</th><th>Dark</th><th>Use</th></tr></thead><tbody>"
    dict for {k d} $::spec::roles { append h "<tr><td>[role $k]</td><td>[swatch light $k]</td><td>[swatch dark $k]</td><td>[esc $d]</td></tr>" }
    append h "</tbody></table><h4>Contrast</h4><table class=\"pal\"><thead><tr><th>Pair</th><th>Needs</th><th>Light</th><th>Dark</th></tr></thead><tbody>"
    foreach c $::spec::checks {
        lassign $c a b min
        set cl [check::ratio [pal light $a] [pal light $b]]; set cd [check::ratio [pal dark $a] [pal dark $b]]
        append h [format "<tr><td>%s on %s</td><td>%s:1</td><td class=\"%s\">%.1f:1</td><td class=\"%s\">%.1f:1</td></tr>" [role $a] [role $b] $min [expr {$cl>=$min?"ok":"bad"}] $cl [expr {$cd>=$min?"ok":"bad"}] $cd]
    }
    append h "</tbody></table></div></section>"
    append h "<section class=\"found\"><div class=\"tabhead\"><span class=\"tab\">Size</span></div><div class=\"panel\"><p class=\"lead\">A few sizes, used everywhere. A space, a corner, or a line that is not on these scales is a bug: <code>check.tcl</code> finds it.</p><div class=\"scales\">"
    append h "<div><h4>Space</h4>"
    dict for {k v} $::spec::space { append h "<div class=\"sp\"><span class=\"bar\" style=\"width:[expr {$v*3}]px\"></span><code>space.$k</code> $v px</div>" }
    append h "<p class=\"note\">Controls: 4 by 12 inside. Rows: 4 apart. Under a heading: 8. Around a rule: 16. Inside a panel: 24 at most.</p></div><div><h4>Radius</h4>"
    dict for {k v} $::spec::radius { set rv [expr {$v > 40 ? 999 : $v}]; append h "<div class=\"rd\"><span class=\"box\" style=\"border-radius:${rv}px\"></span><code>radius.$k</code> [expr {$v>40?"full":"$v px"}]</div>" }
    set uses {}
    dict for {k u} $::spec::radiusUse { lappend uses "radius.$k: $u." }
    append h "<p class=\"note\">[esc [join $uses { }]]</p></div><div><h4>Lines</h4>"
    dict for {k v} $::spec::lines { append h "<div class=\"ln\"><span class=\"line\" style=\"border-top:${v}px solid var(--fg)\"></span><code>line.$k</code> $v px</div>" }
    append h "<h4>Type</h4>"
    dict for {k v} $::spec::type { lassign $v s wt; append h "<div class=\"ty\" style=\"font:$wt ${s}px/1.3 var(--sans)\">[string totitle $k] <code>$s px / $wt</code></div>" }
    append h "</div></div></div></section>"
    append h "<section class=\"found\"><div class=\"tabhead\"><span class=\"tab\">Depth and motion</span></div><div class=\"panel\"><p class=\"lead\">The light is straight on. Depth comes from a ring around each panel and control and from a 3 px shade inside each element, in a darker tone of its own color. There is no blur outside an element, no glow, and no gradient.</p><div class=\"shades\">"
    foreach {k st} {rest rest press pressed} { append h "<figure>[shot button light $st 1.5][shot primary light $st 1.5]<figcaption><code>shade.$k</code> [esc [lindex [dict get $::spec::shades $k] 4]]</figcaption></figure>" }
    append h "<figure>[shot entry light rest 1.5]<figcaption><code>shade.field</code> [esc [lindex [dict get $::spec::shades field] 4]]</figcaption></figure></div><h4>Motion</h4><ul>"
    dict for {k v} $::spec::motion { append h "<li><code>motion.$k</code> [esc [lindex $v 1]]</li>" }
    append h "</ul></div></section>"
    return $h
}

proc rules {} {
    set res [check::run]
    set h "<section class=\"found\"><div class=\"tabhead\"><span class=\"tab\">Rules</span></div><div class=\"panel\"><p class=\"lead\">The rules are code. <code>check.tcl</code> runs each one on the spec and the theme; this page prints its results. <code>ember.tokens.json</code> (design tokens) and <code>ember.spec.json</code> (widgets, state rules, behavior, and these rules) are the same data for other tools.</p><table class=\"rules\"><tbody>"
    foreach {id text} $::check::rules {
        set bad [dict get $res $id]
        append h "<tr><td class=\"[expr {[llength $bad]?"bad":"ok"}]\">[expr {[llength $bad]?"fail":"pass"}]</td><td><code>$id</code></td><td>[esc $text][expr {[llength $bad] ? "<br><small>[esc [join $bad {; }]]</small>" : ""}]</td></tr>"
    }
    append h "</tbody></table></div></section>"
    return $h
}

proc page {kind} {
    set L $::spec::palette
    set css [read [set f [open [file join $::dir guide.css]]]][close $f]
    set vars ":root \{"
    dict for {k v} [dict get $::spec::palette light] { append vars " --$k: $v;" }
    append vars " --flare: [dict get $::spec::radius flare]px; \}"
    if {$kind eq "poster"} { set pg "@page { margin: 0.7in; }" } else { set pg "" }
    set h "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>Ember: the design of ztk</title><style>$vars\n$css\n$pg</style></head><body class=\"$kind\">"
    append h "<header class=\"cover\"><div class=\"tabhead\"><span class=\"tab\">Ember</span></div><div class=\"panel\"><h1>The design of ztk</h1><p class=\"lead\">The colors, sizes, depth, and behavior of each widget, from one spec. The theme, the pictures, the rules, and this guide come from the same code.</p><div class=\"hero\">[hero light {A settings window in Ember, light}][hero dark {The same window, dark}]</div><h4>Contents</h4><ol class=\"toc\"><li>Color</li><li>Size</li><li>Depth and motion</li><li>Rules</li>[join [lmap id $::spec::widgets {string cat <li> [esc [dict get $::spec::w($id) name]] </li>}] {}]</ol><p class=\"meta\">ztk, [clock format [clock seconds] -format %Y-%m-%d] · spec.tcl · ember.css · ember.tokens.json · ember.spec.json</p></div></header>"
    append h "<main><div class=\"fgrid\">[foundations][rules]</div><div class=\"wgrid\">"
    foreach id $::spec::widgets { append h [widgetSection $id] }
    append h "</div></main>"
    set jf [open [file join [file dirname [info script]] frame.js]]; append h "<script>[read $jf]</script>"; close $jf
    if {$kind eq "poster"} { append h "<script>(function(){ const m = 0.7 * 96; const w = document.documentElement.scrollWidth, h = document.documentElement.scrollHeight; const s = document.createElement('style'); s.textContent = '@page { size: ' + (w + 2 * m) + 'px ' + (h + 2 * m) + 'px; margin: ' + m + 'px; }'; document.head.appendChild(s); })();</script>" }
    append h "</body></html>"
    return $h
}

foreach kind {letter poster} {
    set html [page $kind]
    set f [open $out/guide-$kind.html w]; puts $f $html; close $f
    exec $chrome --headless --no-sandbox --disable-gpu --no-pdf-header-footer --run-all-compositor-stages-before-draw --virtual-time-budget=5000 --print-to-pdf=$out/ember-guide-$kind.pdf file://$out/guide-$kind.html 2>@1
}

if {[info exists ::fit]} { foreach f $::fit { puts "fit check: $f" }; exit 1 }
# Page check: frame.js puts each section taller than a page into the title.
set title [exec pdfinfo $out/ember-guide-letter.pdf]
if {[regexp -line {^Title:\s+(TOO TALL.*)$} $title -> tall]} { puts "page check: $tall"; exit 1 }

# Print check: nothing may touch the edge of the printable box, or the
# printer cut it. Each page is rendered at 96 dpi; the 1 px columns and
# rows just inside the page margin must be white.
set fail 0
foreach {kind margin} {letter 0.5 poster 0.7} {
    set pdf $out/ember-guide-$kind.pdf
    set dir [file join $out printcheck]; file delete -force $dir; file mkdir $dir
    exec pdftoppm -r 96 -png $pdf $dir/p
    foreach png [lsort [glob $dir/*.png]] {
        lassign [exec magick identify -format "%w %h" $png] w h
        set m [expr {int(round($margin * 96))}]
        foreach {geo side} [list "1x[expr {$h-2*$m}]+$m+$m" left "1x[expr {$h-2*$m}]+[expr {$w-$m-1}]+$m" right "[expr {$w-2*$m}]x1+$m+$m" top] {
            set mean [exec magick $png -crop $geo +repage -colorspace Gray -format "%\[fx:minima\]" info:]
            if {$mean < 0.98} { puts "print check: $kind [file tail $png] touches the $side edge"; incr fail }
        }
    }
    file delete -force $dir
}
if {$fail} { exit 1 }
puts "print check: no page touches the edge"
