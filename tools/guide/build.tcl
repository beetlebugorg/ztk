# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Builds the Ember style guide from spec.tcl, check.tcl, and the pictures
# of shots.tcl and hero.tcl: guide-letter.html and guide-poster.html.
# Then it prints each to PDF with a headless Chromium, and checks the PDFs:
#   fit check    each anatomy picture fits the page at its one scale, and
#                each link of the contents goes to a section
#   page check   no section of the letter guide is taller than a page
#   print check  nothing touches the edge of the printable box
# Run: ztcl --allow file,channels,exec,clock,package --tclsh build.tcl OUTDIR [CHROMIUM]
set dir [file dirname [file normalize [info script]]]
source [file join $dir spec.tcl]
source [file join $dir check.tcl]
package require ztcl::crypto

namespace eval guide {
    variable out [file normalize [lindex $::argv 0]]
    variable chrome [expr {[llength $::argv] > 1 ? [lindex $::argv 1] : "chromium"}]
    # The ztk program that reads the pixels of the print check (edges.tcl).
    variable ztk [expr {[llength $::argv] > 2 ? [lindex $::argv 2] : "ztk"}]
    # The place, the style, and the ink box of each picture (geom.tcl).
    variable geo {}
    # The pictures that do not fit the page at their scale.
    variable fit {}
    # The links with no target.
    variable links {}
    # The scale of the pictures: css px for each logical px.
    variable stateZoom 0.6
    variable anatomyZoom 1.5
    # The room around a widget in its picture, in logical px: the ring
    # and the outline are part of the picture; the empty sheet is not.
    variable around 10
    # The widest picture that the letter page holds, in css px.
    variable pageWidth 654
}

proc guide::readFile {path} {
    set f [open $path]
    set data [read $f]
    close $f
    return $data
}

proc guide::writeFile {path data} {
    set f [open $path w]
    puts $f $data
    close $f
}

# --- Inputs ------------------------------------------------------------------

# The fonts of the guide: IBM Plex Sans (SIL OFL 1.1) from the npm
# package @fontsource/ibm-plex-sans at a pinned version, each checked by
# its SHA-256; JetBrains Mono from assets/fonts of ztk.
proc guide::fonts {} {
    variable out
    set d [file join $out fonts]
    file mkdir $d
    # The mirrors of the npm package, in order: a CDN that does not answer
    # or gives other bytes leaves the next one to try. The SHA-256 decides.
    # The last one is the package of the npm registry, a tar file.
    set mirrors {
        https://cdn.jsdelivr.net/npm/@fontsource/ibm-plex-sans@5.2.8/files
        https://unpkg.com/@fontsource/ibm-plex-sans@5.2.8/files
        npm:https://registry.npmjs.org/@fontsource/ibm-plex-sans/-/ibm-plex-sans-5.2.8.tgz
    }
    foreach {weight sum} {
        400 3b646991d30055a93a4ecc499713d4347953a74a947ecab435ab72070cbdab0e
        600 8960851d691c054ed38e259bdcf1a6190d157b4203ed5bb32c632a863fb8ec2f
        700 42e7b0c143c19df9d99fd896e76b48f846edf0902d200bc29796b34d12c33aa7
    } {
        set name ibm-plex-sans-latin-$weight-normal.woff2
        set file [file join $d $name]
        # The CI keeps the folder in its cache (docs.yml), so it fetches
        # each file once.
        if {[file exists $file] && [guide::sha256 $file] eq $sum} continue
        set tried {}
        foreach base $mirrors {
            file delete $file
            if {[string match npm:* $base]} {
                set fetch [list guide::fromTar [string range $base 4 end] files/$name $file]
            } else {
                set fetch [list exec curl -sfL --retry 2 --retry-all-errors --connect-timeout 20 -o $file $base/$name]
            }
            if {[catch $fetch msg]} {
                lappend tried "$base: [lindex [split $msg \n] 0]"
                continue
            }
            set h [guide::sha256 $file]
            if {$h eq $sum} break
            lappend tried "$base: SHA-256 $h"
        }
        if {![file exists $file] || [guide::sha256 $file] ne $sum} {
            file delete $file
            error "font $name: no mirror gave the SHA-256 $sum:\n[join $tried \n]"
        }
    }
    set mono [file join $::dir .. .. assets fonts JetBrainsMono-Regular.ttf]
    if {[file exists $mono]} { file copy -force $mono $d }
}

# Fetches the tar file of an npm package from URL and writes its
# member package/MEMBER to FILE.
proc guide::fromTar {url member file} {
    set tgz $file.tgz
    set dir $file.d
    file delete -force $tgz $dir
    try {
        exec curl -sfL --retry 2 --retry-all-errors --connect-timeout 20 -o $tgz $url
        file mkdir $dir
        exec tar -xzf $tgz -C $dir package/$member
        file rename -force [file join $dir package $member] $file
    } finally {
        file delete -force $tgz $dir
    }
}

# The SHA-256 of a file, in hex.
proc guide::sha256 {file} {
    set f [open $file rb]
    set data [read $f]
    close $f
    set h [ztcl::crypto hash sha256 $data]
    if {[string length $h] == 32} { binary scan $h H* h }
    return $h
}

proc guide::loadGeometry {} {
    variable out
    variable geo
    set f [open $out/geom.tcl]
    while {[gets $f line] >= 0} { dict set geo {*}$line }
    close $f
}

# --- HTML helpers ----------------------------------------------------------

proc guide::esc {t} { string map {& &amp; < &lt; > &gt; \" &quot;} $t }
proc guide::role {k} { return "<code>--$k</code>" }

# A color of the palette in one form: #rrggbb, or #rrggbbaa with alpha.
proc guide::pal {scheme k} {
    set v [dict get $::spec::palette $scheme $k]
    set x [::check::rgba $v]
    if {$x eq ""} { return $v }
    return [expr {[string range $x 7 8] eq "ff" ? [string range $x 0 6] : $x}]
}

proc guide::swatch {scheme k} {
    set v [pal $scheme $k]
    return "<span class=\"sw\" style=\"background:$v\"></span><code>$v</code>"
}

# A section of the guide: a folder tab and its panel.
proc guide::section {class tab body {tail ""}} {
    return "<section class=\"$class\" id=\"[anchor $tab]\"><div class=\"tabhead\"><span class=\"tab\">$tab</span>$tail</div><div class=\"panel\">$body</div></section>"
}

# The id of a foundation section: f- and its name in lower case, with
# dashes for spaces ("Depth and motion" is f-depth-and-motion).
proc guide::anchor {name} { return f-[string map {" " -} [string tolower $name]] }

# A number with no ".0".
proc guide::num {v} { expr {$v == int($v) ? int($v) : $v} }

# A list of 1 to 4 sizes in words: "4 px", "4 px by 12 px", or "1 2 3 4 px".
proc guide::px4 {sizes} {
    set o [lmap v $sizes { num $v }]
    if {[llength [lsort -unique $o]] == 1} { return "[lindex $o 0] px" }
    lassign $o t r b l
    if {$t == $b && $r == $l} { return "$t px by $r px" }
    return "$t $r $b $l px"
}

# The token of a size, when the size is a step of a scale.
proc guide::tokenOf {kind v} {
    set v [num $v]
    set scale [dict get {space ::spec::space radius ::spec::radius line ::spec::lines} $kind]
    dict for {k x} [set $scale] { if {$x == $v} { return "$kind.$k" } }
    return ""
}

# --- Pictures ------------------------------------------------------------------

# The cut of a picture: the widget and `around` logical px about it, inside
# the picture. Gives {x0 y0 x1 y1 W H}.
proc guide::cut {g} {
    variable around
    set W [dict get $g W]
    set H [dict get $g H]
    set x0 [expr {max(0, [dict get $g x] - $around)}]
    set y0 [expr {max(0, [dict get $g y] - $around)}]
    set x1 [expr {min($W, [dict get $g x] + [dict get $g w] + $around)}]
    set y1 [expr {min($H, [dict get $g y] + [dict get $g h] + $around)}]
    return [list $x0 $y0 $x1 $y1 $W $H]
}

# The picture of one state, cut to the widget, at one scale for every widget.
proc guide::shot {id scheme state {zoom ""}} {
    variable geo
    if {$zoom eq ""} { set zoom $::guide::stateZoom }
    lassign [cut [dict get $geo $id-$scheme-$state]] cx0 cy0 cx1 cy1 W H
    set cw [expr {($cx1 - $cx0) * $zoom}]
    set ch [expr {($cy1 - $cy0) * $zoom}]
    set img "width:[expr {$W * $zoom}]px;height:[expr {$H * $zoom}]px;margin-left:-[expr {$cx0 * $zoom}]px;margin-top:-[expr {$cy0 * $zoom}]px"
    return "<span class=\"cut\" style=\"width:${cw}px;height:${ch}px\"><img src=\"shots/$id-$scheme-$state.png\" style=\"$img\" alt=\"[esc $id] $state, $scheme\"></span>"
}

# A picture of the sample window at the scale of the states (a window at
# rest is a state). The PNG is at scale 3.
# The width and the height of a PNG file, from its IHDR chunk.
proc guide::pngSize {path} {
    set fh [open $path rb]
    set head [read $fh 24]
    close $fh
    binary scan $head @16IuIu w h
    return [list $w $h]
}

proc guide::hero {scheme alt} {
    variable out
    variable stateZoom
    lassign [pngSize $out/hero-$scheme.png] w h
    return "<img src=\"hero-$scheme.png\" style=\"width:[expr {$w / 3 * $stateZoom}]px;height:[expr {$h / 3 * $stateZoom}]px\" alt=\"[esc $alt]\">"
}

# --- Anatomy -------------------------------------------------------------------
#
# The anatomy: the picture of the rest state with the box model that ztk
# computed for the widget (ztk::debug style): the ring of the outline, the
# border, the padding, the content box, the box of the ink (text and
# icons), the corner radius, and the band of the inset shade. Each band is
# drawn at its computed size, and each marker sits in its band. A callout
# is a line, a dot, and a number in the style of the ztk site.

namespace eval guide::anat {
    # The view: the cut origin, the zoom, and the margin around the picture.
    variable cx0 0
    variable cy0 0
    variable z 1
    variable M 28
}

# A point of the picture (logical px) in the SVG (css px).
proc guide::anat::X {v} { variable cx0; variable z; variable M; expr {($v - $cx0) * $z + $M} }
proc guide::anat::Y {v} { variable cy0; variable z; variable M; expr {($v - $cy0) * $z + $M} }

# A band: the rect A less the rect B, as one path with an even-odd hole.
proc guide::anat::band {cls a b} {
    lassign $a ax0 ay0 ax1 ay1
    lassign $b bx0 by0 bx1 by1
    return "<path class=\"$cls\" fill-rule=\"evenodd\" d=\"M[X $ax0] [Y $ay0]H[X $ax1]V[Y $ay1]H[X $ax0]Z M[X $bx0] [Y $by0]H[X $bx1]V[Y $by1]H[X $bx0]Z\"/>"
}

proc guide::anat::rect {cls box} {
    variable z
    lassign $box x0 y0 x1 y1
    return "<rect class=\"$cls\" x=\"[X $x0]\" y=\"[Y $y0]\" width=\"[expr {($x1 - $x0) * $z}]\" height=\"[expr {($y1 - $y0) * $z}]\"/>"
}

# The marks of the parts: {label value token x y side}. The side is where
# the marker goes: l, r, t, or b of the widget.
proc guide::anat::marks {st ink box bi ci} {
    variable z
    lassign $box x0 y0 x1 y1
    lassign [dict get $st margin] mt mr mb ml
    lassign [dict get $st border] bt br bb bl
    lassign [dict get $st padding] pt pr pb pl
    lassign [dict get $st radius] r0
    lassign [dict get $st outline] ow oo ocol
    set sh [dict get $st shadow]
    set cy [expr {($y0 + $y1) / 2.0}]
    set marks {}
    if {$ml + $mt + $mr + $mb > 0} {
        lappend marks [list "margin" [::guide::px4 [dict get $st margin]] "" [X [expr {$x0 - $ml/2.0}]] [Y $cy] l]
    }
    if {$ow > 0 && [string range $ocol 7 8] ne "00"} {
        lappend marks [list "ring (outline)" "[::guide::px4 [list $ow]], offset [::guide::px4 [list $oo]]" [::guide::tokenOf line $ow] \
            [X [expr {($x0+$x1)/2.0}]] [Y [expr {$y0 - $oo - $ow/2.0}]] t]
    }
    if {$bl > 0} {
        lappend marks [list "border" [::guide::px4 [dict get $st border]] [::guide::tokenOf line $bl] [X [expr {$x0 + $bl/2.0}]] [Y $cy] l]
    }
    if {$pl > 0} {
        set tok [join [lsort -unique [list [::guide::tokenOf space $pt] [::guide::tokenOf space $pl]]] " by "]
        lappend marks [list "padding" [::guide::px4 [dict get $st padding]] $tok \
            [X [expr {[lindex $bi 0] + $pl/2.0}]] [Y [expr {[lindex $bi 1] + ([lindex $bi 3]-[lindex $bi 1])*0.78}]] b]
    }
    lassign $ci c0 c1 c2 c3
    lappend marks [list "content box" "[expr {$c2-$c0}] by [expr {$c3-$c1}] px" "" [X $c0] [Y $c1] t]
    if {$ink ne ""} {
        lassign $ink kx0 ky0 kx1 ky1
        lappend marks [list "ink (text and icons)" [format "%.0f by %.0f px" [expr {$kx1-$kx0}] [expr {$ky1-$ky0}]] "" \
            [X $kx1] [Y [expr {($ky0+$ky1)/2.0}]] r]
    }
    if {$r0 > 0} {
        # The middle of the corner curve. A radius is at most half the
        # smaller side of the box, as ztk draws it: a pill is "full".
        set rr [expr {min($r0, ($x1 - $x0) / 2.0, ($y1 - $y0) / 2.0)}]
        set c [expr {$rr * (1 - sqrt(0.5))}]
        lappend marks [list "corner radius" [::guide::px4 [dict get $st radius]] [::guide::tokenOf radius $r0] \
            [X [expr {$x1 - $c}]] [Y [expr {$y0 + $c}]] r]
    }
    if {$sh ne "" && [lindex $sh 5]} {
        lassign $sh dx dy blur spread col
        set edge [expr {$dy < 0 ? $y1 - $bb - 1 : $y0 + $bt + 1}]
        lappend marks [list "inset shade" "dy [::guide::px4 [list $dy]], blur [::guide::px4 [list $blur]], $col" "" \
            [X [expr {($x0+$x1)/2.0 + ($x1-$x0)*0.18}]] [Y $edge] [expr {$dy < 0 ? "b" : "t"}]]
    }
    return $marks
}

# The markers and the key: each marker outside the widget on the side of
# its part, 30 px out and at least 34 px from each other marker.
proc guide::anat::callouts {marks box ring} {
    lassign $box x0 y0 x1 y1
    set svg ""
    set key ""
    set used {}
    set n 0
    foreach mk $marks {
        incr n
        lassign $mk label val tok dx dy side
        switch $side {
            l { set mx [expr {[X $x0] - 30}]; set my $dy }
            r { set mx [expr {[X $x1] + 30}]; set my $dy }
            t { set mx $dx; set my [expr {[Y $y0] - 30 - $ring}] }
            b { set mx $dx; set my [expr {[Y $y1] + 30}] }
        }
        set moved 1
        while {$moved} {
            set moved 0
            foreach u $used {
                lassign $u ux uy
                if {hypot($mx-$ux, $my-$uy) >= 34} continue
                if {$side in {l r}} { set my [expr {$uy + 34}] } else { set mx [expr {$ux + 34}] }
                set moved 1
            }
        }
        lappend used [list $mx $my]
        set d [expr {hypot($mx - $dx, $my - $dy)}]
        if {$d > 20} {
            set ux [expr {($mx-$dx)/$d}]
            set uy [expr {($my-$dy)/$d}]
            append svg "<line class=\"ptr\" x1=\"[expr {$dx+5*$ux}]\" y1=\"[expr {$dy+5*$uy}]\" x2=\"[expr {$mx-14*$ux}]\" y2=\"[expr {$my-14*$uy}]\"/>"
        }
        append svg "<circle class=\"dot\" cx=\"$dx\" cy=\"$dy\" r=\"3\"/><g class=\"mark\"><circle cx=\"$mx\" cy=\"$my\" r=\"12\"/><text x=\"$mx\" y=\"[expr {$my+5}]\" text-anchor=\"middle\">$n</text></g>"
        set tokHtml [expr {$tok ne "" ? " <code class=\"tok\">[::guide::esc $tok]</code>" : ""}]
        append key "<li><span class=\"num\">$n</span><span>[::guide::esc $label]</span> <code>[::guide::esc $val]</code>$tokHtml</li>"
    }
    return [list $svg $key $used]
}

proc guide::anatomy {id} {
    variable geo
    variable fit
    variable pageWidth
    set sw $::spec::w($id)
    set first [lindex [dict keys [dict get $sw states]] 0]
    set g [dict get $geo $id-light-$first]
    # A menu is posted over its place: its box is the box of the place, and
    # its style is the style of the menu (the target).
    set st [dict get $g [expr {[dict exists $sw post] ? "tstyle" : "style"}]]
    set z $::guide::anatomyZoom
    set M $::guide::anat::M
    lassign [cut $g] cx0 cy0 cx1 cy1 W H
    set ::guide::anat::cx0 $cx0
    set ::guide::anat::cy0 $cy0
    set ::guide::anat::z $z
    set iw [expr {($cx1 - $cx0) * $z}]
    set ih [expr {($cy1 - $cy0) * $z}]
    set VW [expr {$iw + 2 * $M}]
    set VH [expr {$ih + 2 * $M}]
    # One scale for every widget: a picture that does not fit the page at
    # that scale is an error, not a reason to shrink it.
    if {$VW > $pageWidth} { lappend fit "anatomy of $id is $VW px wide at zoom $z; the page has $pageWidth" }
    lassign [dict get $st margin] mt mr mb ml
    lassign [dict get $st border] bt br bb bl
    lassign [dict get $st padding] pt pr pb pl
    lassign [dict get $st outline] ow oo
    # The drawn box, the box inside the border, and the content box, in
    # logical px from the picture origin.
    set box [list [expr {[dict get $g x] + $ml}] [expr {[dict get $g y] + $mt}] \
        [expr {[dict get $g x] + [dict get $g w] - $mr}] [expr {[dict get $g y] + [dict get $g h] - $mb}]]
    lassign $box x0 y0 x1 y1
    set bi [list [expr {$x0+$bl}] [expr {$y0+$bt}] [expr {$x1-$br}] [expr {$y1-$bb}]]
    set ci [list [expr {[lindex $bi 0]+$pl}] [expr {[lindex $bi 1]+$pt}] [expr {[lindex $bi 2]-$pr}] [expr {[lindex $bi 3]-$pb}]]
    set ink [dict get $g ink]

    set svg "<defs><clipPath id=\"cut-$id\"><rect x=\"$M\" y=\"$M\" width=\"$iw\" height=\"$ih\"/></clipPath></defs>"
    append svg "<image href=\"shots/$id-light-$first.png\" clip-path=\"url(#cut-$id)\" x=\"[expr {$M - $cx0 * $z}]\" y=\"[expr {$M - $cy0 * $z}]\" width=\"[expr {$W * $z}]\" height=\"[expr {$H * $z}]\"/>"
    if {$pt + $pr + $pb + $pl > 0} { append svg [anat::band pad $bi $ci] }
    append svg [anat::rect content $ci]
    if {$ink ne ""} { append svg [anat::rect ink $ink] }
    set marks [anat::marks $st $ink $box $bi $ci]
    lassign [anat::callouts $marks $box [expr {($ow+$oo)*$z}]] calls key used
    append svg $calls
    # The view holds the picture and each marker in full (a marker has a
    # radius of 12 and a 1 px edge), so no circle is cut.
    lassign {0 0} vx0 vy0
    set vx1 $VW
    set vy1 $VH
    foreach u $used {
        lassign $u mx my
        set vx0 [expr {min($vx0, $mx - 14)}]
        set vy0 [expr {min($vy0, $my - 14)}]
        set vx1 [expr {max($vx1, $mx + 14)}]
        set vy1 [expr {max($vy1, $my + 14)}]
    }
    set VW [expr {$vx1 - $vx0}]
    set VH [expr {$vy1 - $vy0}]
    if {$VW > $pageWidth} { lappend fit "anatomy of $id with its markers is $VW px wide; the page has $pageWidth" }
    set head "<svg class=\"anat\" viewBox=\"$vx0 $vy0 $VW $VH\" width=\"$VW\" height=\"$VH\" role=\"img\" aria-label=\"The box of [esc [dict get $sw name]]\">"
    set svg "$head$svg</svg>"
    set legend "<p class=\"legend\"><span class=\"lg pad\"></span>padding <span class=\"lg content\"></span>content box <span class=\"lg ink\"></span>ink</p>"
    return "<div class=\"anatomy\">$svg<div><ol class=\"key\">$key</ol>$legend</div></div>"
}

# --- Widget pages ----------------------------------------------------------------

# One figure for each state: the light picture above the dark one.
proc guide::states {id} {
    set out "<div class=\"states\">"
    foreach st [dict keys [dict get $::spec::w($id) states]] {
        append out "<figure><div class=\"pair\"><div class=\"lt\">[shot $id light $st]</div><div class=\"dk\">[shot $id dark $st]</div></div><figcaption>$st</figcaption></figure>"
    }
    return "$out</div>"
}

# The table of the colors of each state: each color rule and each shade of
# the spec, with its role and its light and dark value.
proc guide::colors {id} {
    set what {background-color fill color text border-color line outline-color ring caret-color caret box-shadow shade}
    set rows ""
    foreach {state part sel props} [dict get $::spec::w($id) rules] {
        dict for {p v} $props {
            if {$p eq "box-shadow"} {
                if {$v eq "none"} {
                    lassign {none none none} r lv dv
                } else {
                    lassign $v kind r
                    set lv [swatch light $r]
                    set dv [swatch dark $r]
                    set r "$kind shade, [role $r]"
                }
            } elseif {[string match *color $p] && [dict exists $::spec::palette light $v]} {
                set r [role $v]
                set lv [swatch light $v]
                set dv [swatch dark $v]
            } else {
                continue
            }
            set pn [expr {$part eq "" ? "box" : $part}]
            append rows "<tr><td>$state</td><td>$pn</td><td>[string map $what $p]</td><td>$r</td><td>$lv</td><td>$dv</td></tr>"
        }
    }
    if {$rows eq ""} { return "" }
    return "<table class=\"colors\"><thead><tr><th>State</th><th>Part</th><th>What</th><th>Role</th><th>Light</th><th>Dark</th></tr></thead><tbody>$rows</tbody></table>"
}

proc guide::widgetSection {id} {
    set w $::spec::w($id)
    set body ""
    # The window has no box of its own to draw: its page shows its color.
    if {![dict exists $w sheet]} { append body "<div class=\"anatwrap\">[anatomy $id]</div>" }
    append body "<h4>States <span class=\"sub\">light above, dark below</span></h4>[states $id]"
    append body "<div class=\"cols2\"><div><h4>Behavior</h4><ul>"
    foreach b [dict get $w behavior] { append body "<li>[esc $b]</li>" }
    append body "</ul></div><div>"
    append body "<h4>Colors of each state</h4>[colors $id]</div></div>"
    return "<section class=\"widget\" id=\"w-$id\"><div class=\"tabhead\"><span class=\"tab\">[esc [dict get $w name]]</span><code class=\"cmd\">[esc [dict get $w cmd]]</code></div><div class=\"panel\">$body</div></section>"
}

# --- Foundations -----------------------------------------------------------------

proc guide::color {} {
    set h "<p class=\"lead\">Warm paper, white controls, and one warm accent, ember, for focus, checks, and selection. Green marks the safe action of a view, such as Save; red marks a dangerous one, such as Delete. Each color has a role; a widget names the role, never the value. Dark mode keeps the roles and lifts each color so it reads on near-black.</p>"
    append h "<table class=\"pal\"><thead><tr><th>Role</th><th>Light</th><th>Dark</th><th>Use</th></tr></thead><tbody>"
    dict for {k d} $::spec::roles {
        append h "<tr><td>[role $k]</td><td>[swatch light $k]</td><td>[swatch dark $k]</td><td>[esc $d]</td></tr>"
    }
    append h "</tbody></table>"
    return [section found Color $h]
}

proc guide::contrast {} {
    set h "<p class=\"lead\">Text has 4.5:1 against its background and lines 3:1, in light and in dark. <code>check.tcl</code> checks each pair.</p>"
    append h "<table class=\"pal\"><thead><tr><th>Pair</th><th>Needs</th><th>Light</th><th>Dark</th></tr></thead><tbody>"
    foreach c $::spec::checks {
        lassign $c a b min
        set cl [check::ratio [pal light $a] [pal light $b]]
        set cd [check::ratio [pal dark $a] [pal dark $b]]
        append h [format "<tr><td>%s on %s</td><td>%s:1</td><td class=\"%s\">%.1f:1</td><td class=\"%s\">%.1f:1</td></tr>" \
            [role $a] [role $b] $min [expr {$cl>=$min?"ok":"bad"}] $cl [expr {$cd>=$min?"ok":"bad"}] $cd]
    }
    append h "</tbody></table>"
    return [section found Contrast $h]
}

proc guide::size {} {
    set h "<p class=\"lead\">A few sizes, used everywhere. A space, a corner, or a line that is not on these scales is a bug: <code>check.tcl</code> finds it.</p><div class=\"scales\">"
    append h "<div><h4>Space</h4>"
    dict for {k v} $::spec::space {
        append h "<div class=\"sp\"><span class=\"bar\" style=\"width:[expr {$v*3}]px\"></span><code>space.$k</code> $v px</div>"
    }
    append h "<p class=\"note\">Controls: 4 by 12 inside. Rows: 4 apart. Under a heading: 8. Around a rule: 16. Inside a panel: 24 at most.</p></div><div><h4>Radius</h4>"
    dict for {k v} $::spec::radius {
        # A radius over 40 is "full": a pill.
        set rv [expr {$v > 40 ? 999 : $v}]
        append h "<div class=\"rd\"><span class=\"box\" style=\"border-radius:${rv}px\"></span><code>radius.$k</code> [expr {$v>40?"full":"$v px"}]</div>"
    }
    set uses {}
    dict for {k u} $::spec::radiusUse { lappend uses "radius.$k: $u." }
    append h "<p class=\"note\">[esc [join $uses { }]]</p></div><div><h4>Lines</h4>"
    dict for {k v} $::spec::lines {
        append h "<div class=\"ln\"><span class=\"line\" style=\"border-top:${v}px solid var(--fg)\"></span><code>line.$k</code> $v px</div>"
    }
    append h "<h4>Type</h4>"
    dict for {k v} $::spec::type {
        lassign $v s wt
        append h "<div class=\"ty\" style=\"font:$wt ${s}px/1.3 var(--sans)\">[string totitle $k] <code>$s px / $wt</code></div>"
    }
    append h "</div></div>"
    return [section found Size $h]
}

proc guide::depth {} {
    set h "<p class=\"lead\">The light is straight on. Depth comes from a ring around each panel and from a 3 px shade inside each element, in a darker tone of its own color. There is no blur outside an element, no glow, and no gradient.</p><div class=\"shades\">"
    foreach {k st} {rest rest press pressed} {
        append h "<figure>[shot button light $st 1.5][shot primary light $st 1.5]<figcaption><code>shade.$k</code> [esc [lindex [dict get $::spec::shades $k] 4]]</figcaption></figure>"
    }
    append h "<figure>[shot entry light rest 1.5]<figcaption><code>shade.field</code> [esc [lindex [dict get $::spec::shades field] 4]]</figcaption></figure></div><h4>Motion</h4><ul>"
    dict for {k v} $::spec::motion { append h "<li><code>motion.$k</code> [esc [lindex $v 1]]</li>" }
    append h "</ul>"
    return [section found "Depth and motion" $h]
}

proc guide::rules {} {
    set res [check::run]
    set h "<p class=\"lead\">The rules are code. <code>check.tcl</code> runs each one on the spec and the theme; this page prints its results. <code>ember.tokens.json</code> (design tokens) and <code>ember.spec.json</code> (widgets, state rules, behavior, and these rules) are the same data for other tools.</p><table class=\"rules\"><tbody>"
    foreach {id text} $::check::rules {
        set bad [dict get $res $id]
        set ok [expr {![llength $bad]}]
        set why [expr {$ok ? "" : "<br><small>[esc [join $bad {; }]]</small>"}]
        append h "<tr><td class=\"[expr {$ok ? "ok" : "bad"}]\">[expr {$ok ? "pass" : "fail"}]</td><td><code>$id</code></td><td>[esc $text]$why</td></tr>"
    }
    append h "</tbody></table>"
    return [section found Rules $h]
}

# --- The page ----------------------------------------------------------------------

proc guide::cover {} {
    # Each entry links to its section, in the HTML and in the PDF.
    set toc ""
    foreach name {Color Contrast Size "Depth and motion" Rules} {
        append toc "<li><a href=\"#[anchor $name]\">$name</a></li>"
    }
    foreach id $::spec::widgets {
        append toc "<li><a href=\"#w-$id\">[esc [dict get $::spec::w($id) name]]</a></li>"
    }
    set date [clock format [clock seconds] -format %Y-%m-%d]
    set h "<h1>The design of ztk</h1><p class=\"lead\">The colors, sizes, depth, and behavior of each widget, from one spec. The theme, the pictures, the rules, and this guide come from the same code.</p>"
    append h "<div class=\"hero\">[hero light {A settings window in Ember, light}][hero dark {The same window, dark}]</div>"
    append h "<h4>Contents</h4><ol class=\"toc\">$toc</ol>"
    append h "<p class=\"meta\">ztk, $date · spec.tcl · ember.css · ember.tokens.json · ember.spec.json</p>"
    return "<header class=\"cover\"><div class=\"tabhead\"><span class=\"tab\">Ember</span></div><div class=\"panel\">$h</div></header>"
}

# The poster has no fixed size: the page grows to its content, which keeps
# the one scale of the pictures.
set guide::posterSize {(function(){ const m = 0.7 * 96; const w = document.documentElement.scrollWidth, h = document.documentElement.scrollHeight; const s = document.createElement('style'); s.textContent = '@page { size: ' + (w + 2 * m) + 'px ' + (h + 2 * m) + 'px; margin: ' + m + 'px; }'; document.head.appendChild(s); })();}

proc guide::page {kind} {
    set css [readFile [file join $::dir guide.css]]
    set vars ":root \{"
    dict for {k v} [dict get $::spec::palette light] { append vars " --$k: $v;" }
    append vars " --flare: [dict get $::spec::radius flare]px; \}"
    set pg [expr {$kind eq "poster" ? "@page { margin: 0.7in; }" : ""}]
    set h "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>Ember: the design of ztk</title><style>$vars\n$css\n$pg</style></head><body class=\"$kind\">"
    append h [cover]
    append h "<main><div class=\"fgrid\">[color][contrast][size][depth][rules]</div><div class=\"wgrid\">"
    foreach id $::spec::widgets { append h [widgetSection $id] }
    append h "</div></main>"
    append h "<script>[readFile [file join $::dir frame.js]]</script>"
    if {$kind eq "poster"} { append h "<script>$::guide::posterSize</script>" }
    append h "</body></html>"
    return $h
}

# Each link of the page goes to an id of the page.
proc guide::linkCheck {kind html} {
    variable links
    set ids [lmap {- id} [regexp -all -inline { id="([^"]+)"} $html] { set id }]
    foreach {- target} [regexp -all -inline {href="#([^"]+)"} $html] {
        if {$target ni $ids} { lappend links "$kind: #$target has no section" }
    }
}

proc guide::print {kind} {
    variable out
    variable chrome
    set html [page $kind]
    linkCheck $kind $html
    writeFile $out/guide-$kind.html $html
    exec $chrome --headless --no-sandbox --disable-gpu --no-pdf-header-footer \
        --run-all-compositor-stages-before-draw --virtual-time-budget=5000 \
        --print-to-pdf=$out/ember-guide-$kind.pdf file://$out/guide-$kind.html 2>@1
}

# --- Checks of the output --------------------------------------------------------

proc guide::fitCheck {} {
    variable fit
    variable links
    foreach f $fit { puts "fit check: $f" }
    foreach l $links { puts "link check: $l" }
    return [expr {[llength $fit] + [llength $links]}]
}

# frame.js puts each section taller than a page into the title of the PDF.
proc guide::pageCheck {} {
    variable out
    # pdfinfo (Poppler) reads the title. A host with no pdfinfo skips it.
    if {[catch {exec pdfinfo $out/ember-guide-letter.pdf} info]} {
        puts "page check: skipped, no pdfinfo"
        return 0
    }
    if {![regexp -line {^Title:\s+(TOO TALL.*)$} $info -> tall]} { return 0 }
    puts "page check: $tall"
    return 1
}

# Nothing may touch the edge of the printable box, or the printer cuts it.
# Each page is drawn at 96 dpi; the 1 px columns and the row just inside
# the margin of the page must be white. pdftoppm (Poppler) draws the
# pages, and ztk reads their pixels (edges.tcl). A host with no pdftoppm
# skips the check.
proc guide::printCheck {} {
    variable out
    variable ztk
    if {[catch {exec pdftoppm -v 2>@1}]} {
        puts "print check: skipped, no pdftoppm"
        return 0
    }
    set fail 0
    foreach {kind margin} {letter 0.5 poster 0.7} {
        set dir [file join $out printcheck]
        file delete -force $dir
        file mkdir $dir
        exec pdftoppm -r 96 -png $out/ember-guide-$kind.pdf $dir/p
        set pngs [lsort [glob $dir/*.png]]
        set m [expr {int(round($margin * 96))}]
        foreach line [split [exec $ztk --headless --allow file [file join $::dir edges.tcl] $m {*}$pngs] \n] {
            if {$line eq ""} continue
            lassign $line png side
            puts "print check: $kind [file tail $png] touches the $side edge"
            incr fail
        }
        file delete -force [file join $out printcheck]
    }
    return $fail
}

guide::fonts
guide::loadGeometry
foreach kind {letter poster} { guide::print $kind }
if {[guide::fitCheck] || [guide::pageCheck] || [guide::printCheck]} { exit 1 }
puts "print check: no page touches the edge"
