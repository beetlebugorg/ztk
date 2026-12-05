# SPDX-License-Identifier: BSD-2-Clause
# Draws one scene for each item type and option on a white canvas, and
# writes a PNG of each scene: wish 9.1 through `.c image`, and ztk
# through ztk::snapshot. tools/canvas-pictures.py compares two folders.
# Use: wish9.1 tools/canvas-scenes.tcl DIR
#      ztk --headless tools/canvas-scenes.tcl DIR
# Run wish in a headless Weston with Xwayland (docs/dev/canvas-audit.md).
set dir [lindex $argv 0]
file mkdir $dir
canvas .c -width 160 -height 120 -bg white -highlightthickness 0 -bd 0
pack .c
update
image create photo ph -width 4 -height 4
ph put {{red red blue blue} {red red blue blue} {green green yellow yellow} {green green yellow yellow}}
set scenes {
 rect-w1        {.c create rectangle 20 20 80 60 -outline black -width 1}
 rect-w1-fill   {.c create rectangle 20 20 80 60 -outline black -width 1 -fill red}
 rect-w2        {.c create rectangle 20 20 80 60 -outline black -width 2}
 rect-w3-fill   {.c create rectangle 20 20 80 60 -outline black -width 3 -fill red}
 rect-nooutline {.c create rectangle 20 20 80 60 -outline {} -fill red}
 rect-frac      {.c create rectangle 20.5 20.5 80.5 60.5 -outline black -fill red}
 poly-w1-fill   {.c create polygon 20 20 120 30 60 90 -fill red -outline black -width 1}
 poly-w2-fill   {.c create polygon 20 20 120 30 60 90 -fill red -outline black -width 2}
 poly-nooutline {.c create polygon 20 20 120 30 60 90 -fill red}
 poly-square    {.c create polygon 20 20 80 20 80 60 20 60 -fill red -outline black}
 oval-w1        {.c create oval 20 20 100 80 -outline black -width 1}
 oval-w1-fill   {.c create oval 20 20 100 80 -outline black -width 1 -fill blue}
 oval-w3        {.c create oval 20 20 100 80 -outline black -width 3}
 arc-pieslice   {.c create arc 20 20 100 100 -start 30 -extent 120 -style pieslice -fill red -outline black}
 arc-chord      {.c create arc 20 20 100 100 -start 30 -extent 200 -style chord -fill red -outline black}
 arc-arc        {.c create arc 20 20 100 100 -start 30 -extent 200 -style arc -outline black -width 2}
 line-h1        {.c create line 20 30 120 30 -fill black -width 1}
 line-v1        {.c create line 30 20 30 100 -fill black -width 1}
 line-h2        {.c create line 20 30 120 30 -fill black -width 2}
 line-h3        {.c create line 20 30 120 30 -fill black -width 3}
 line-diag      {.c create line 20 20 120 100 -fill black -width 1}
 line-poly      {.c create line 20 20 120 30 60 90 -fill black -width 5 -joinstyle miter}
 line-round     {.c create line 20 20 120 30 60 90 -fill black -width 9 -joinstyle round -capstyle round}
 line-bevel     {.c create line 20 20 120 30 60 90 -fill black -width 9 -joinstyle bevel -capstyle projecting}
 line-arrow     {.c create line 20 60 130 60 -arrow both -width 2}
 line-arrowshape {.c create line 20 60 130 60 -arrow last -arrowshape {20 25 8}}
 line-dash      {.c create line 20 60 140 60 -dash {6 4} -width 1}
 line-dashchar  {.c create line 20 60 140 60 -dash {-.} -width 2}
 line-smooth    {.c create line 20 100 50 20 100 100 140 20 -smooth true -width 2}
 line-raw       {.c create line 20 100 50 20 100 100 140 20 -smooth raw -width 2}
 bitmap         {.c create bitmap 80 60 -bitmap questhead -foreground black}
 bitmap-bg      {.c create bitmap 80 60 -bitmap gray50 -foreground blue -background yellow}
 image          {.c create image 80 60 -image ph}
 stipple-rect   {.c create rectangle 20 20 100 80 -fill black -stipple gray50 -outline {}}
 text           {.c create text 80 60 -text Hello -font {Helvetica 14} -fill black}
 text-angle     {.c create text 80 60 -text Hello -font {Helvetica 14} -fill black -angle 45}
 rotate-rect    {.c create polygon 40 40 120 40 120 80 40 80 -fill red -outline black -tags r; .c rotate r 80 60 30}
}
foreach {name script} $scenes {
    .c delete all
    eval $script
    update
    set f [file join $dir $name.png]
    if {[info commands ztk::snapshot] ne ""} {
        set fd [open $f wb]; puts -nonewline $fd [binary decode base64 [ztk::snapshot .c]]; close $fd
    } else {
        image create photo shot
        .c image shot
        shot write $f -format png
        image delete shot
    }
}
exit
