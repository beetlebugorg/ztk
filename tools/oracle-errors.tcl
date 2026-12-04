# SPDX-License-Identifier: BSD-2-Clause
# Runs the cases of the geometry managers, focus, bind, event, grab,
# winfo, and wm, and prints the result, the message, and the error code
# of each. tools/oracle.sh compares the output of wish and of ztk:
#   tools/oracle.sh tools/oracle-errors.tcl
# Each case starts with no child of "." and no other toplevel.

proc reset {} {
    foreach c [winfo children .] { destroy $c }
    focus .
}

proc t {name script} {
    reset
    set rc [catch {uplevel #0 $script} m o]
    set code [expr {$rc == 1 ? [dict get $o -errorcode] : {}}]
    puts [list $name $rc $m $code]
}

# pack
t pack.0 {pack}
t pack.1 {pack bogus .x}
t pack.2 {pack c .x}
t pack.3 {button .a; pack .a -side middle}
t pack.4 {button .a; pack .a -anchor middle}
t pack.5 {button .a; pack .a -fill sideways}
t pack.6 {button .a; pack .a -expand maybe}
t pack.7 {button .a; pack .a -padx x}
t pack.8 {button .a; pack .a -ipadx -1}
t pack.9 {button .a; pack .a -bogus 1}
t pack.10 {button .a; pack .a -side}
t pack.11 {pack .nope}
t pack.12 {button .a; pack info .a}
t pack.13 {pack info .nope}
t pack.14 {pack propagate . maybe}
t pack.15 {pack slaves .nope}
t pack.16 {button .a; pack .a -side left -padx 3; pack forget .a; pack .a; pack info .a}
t pack.17 {button .a; pack .a -in .nope}
t pack.18 {button .a; pack .a -after .nope}
t pack.19 {button .a; button .b; pack .a -before .b}
t pack.20 {button .a; pack conf .a -side left; pack info .a}
t pack.21 {button .a; pack .a; pack i .a}
t pack.22 {pack propagate}
t pack.23 {button .a; pack .a -in .a}
t pack.24 {frame .f; button .f.a; pack .f.a -in .}
t pack.25 {button .a; pack .a -side le; pack info .a}
t pack.26 {button .a; pack .a -s left}

# place
t place.0 {place}
t place.1 {place bogus .x}
t place.2 {frame .a; place .a -relx inf}
t place.3 {frame .a; place .a -x x}
t place.4 {frame .a; place .a -anchor middle}
t place.5 {frame .a; place .a -bordermode bad}
t place.6 {frame .a; place .a -relwidth x}
t place.7 {frame .a; place .a -bogus 1}
t place.8 {frame .a; place .a -x}
t place.9 {place info .nope}
t place.10 {frame .a; place info .a}
t place.11 {frame .a; place .a -x 5 -y 6; place forget .a; place .a -relx 0.5; place info .a}
t place.12 {frame .a; place .a -in .nope}
t place.13 {frame .a; place .a -in .a}
t place.14 {frame .a; place conf .a -x 3; place info .a}
t place.15 {frame .a; place .a -relx nan}
t place.16 {frame .a; place .a -width -1}
t place.17 {frame .a; place .a; place slaves .}
t place.18 {place slaves}
t place.19 {frame .a; place .a -rel 1}

# grid
t grid.0 {grid}
t grid.1 {grid bogus .x}
t grid.2 {frame .ga; frame .gb; grid .ga; grid ^ .gb; grid info .ga}
t grid.3 {frame .f; frame .f.a; grid .f.a 3}
t grid.4 {frame .f; grid slaves .f -row -1}
t grid.5 {frame .f; grid slaves .f -column x}
t grid.6 {button .a; grid .a -row x}
t grid.7 {button .a; grid .a -row -1}
t grid.8 {button .a; grid .a -sticky q}
t grid.9 {button .a; grid .a -bogus 1}
t grid.10 {button .a; grid .a -columnspan 0}
t grid.11 {grid columnconfigure . x -weight 1}
t grid.12 {grid columnconfigure . 0 -weight x}
t grid.13 {grid columnconfigure . 0 -bogus 1}
t grid.14 {grid columnconfigure . 0 -uniform}
t grid.15 {grid col .}
t grid.16 {grid rowconfigure . -1 -weight 1}
t grid.17 {grid bbox . x}
t grid.18 {grid location . x 0}
t grid.19 {grid propagate . maybe}
t grid.20 {grid info .nope}
t grid.21 {button .a; grid info .a}
t grid.22 {button .a; grid .a -row 2 -column 3 -padx 4; grid forget .a; grid .a; grid info .a}
t grid.23 {button .a; grid .a -row 2 -column 3 -padx 4; grid remove .a; grid .a; grid info .a}
t grid.24 {grid anchor . middle}
t grid.25 {grid size .nope}
t grid.26 {button .a; grid .a -in .nope}
t grid.27 {grid x}
t grid.28 {grid ^}
t grid.29 {button .a; grid .a -padx {1 2 3}}
t grid.30 {button .a; grid .a -st news; grid info .a}
t grid.31 {button .a; grid .a; grid inf .a}
t grid.32 {frame .ga; frame .gb; frame .gc; grid .ga .gb; grid ^ ^ .gc; list [grid info .ga] [grid info .gb]}
t grid.33 {frame .ga; grid .ga -row 1; frame .gb; grid ^ .gb}
t grid.34 {grid rowconfigure . 0 -minsize x}
t grid.35 {grid rowconfigure . 0 -pad -1}

# focus
t focus.0 {toplevel .u; entry .e; pack .e; focus -force .e; update; focus -lastfor .u}
t focus.1 {entry .e; pack .e; focus -force .e; update; destroy .e; update; focus}
t focus.2 {focus -bogus .}
t focus.3 {focus .nope}
t focus.4 {focus -displayof .nope}
t focus.5 {focus -lastfor}
t focus.6 {focus a b c}
t focus.7 {entry .e; pack .e; focus -force .e; update; focus -last .}
t focus.8 {focus -displayof . extra}
t focus.9 {toplevel .u; entry .u.e; pack .u.e; focus -force .u.e; update; focus -lastfor .}

# bind
t bind.0 {frame .h; bind .h <Foo>}
t bind.1 {bind .nowin <1> x}
t bind.2 {frame .h; bind .h <Mod1-a> x; bind .h <Meta-b> x; bind .h}
t bind.3 {frame .h; bind .h <Foo> x}
t bind.4 {bind}
t bind.5 {frame .h; bind .h <1> a b}
t bind.6 {frame .h; bind .h <>}
t bind.7 {frame .h; bind .h <<>> x}
t bind.8 {frame .h; bind .h <Button-9> x}
t bind.9 {frame .h; bind .h <KeyPress-nosuch> x}
t bind.10 {frame .h; bind .h <Double-Triple-1> x; bind .h}
t bind.11 {frame .h; bind .h <Control-Shift-Key-A> x; bind .h}
t bind.12 {frame .h; bind .h <Any-Enter> x; bind .h}
t bind.13 {frame .h; bind .h <B1-Motion> x; bind .h}
t bind.14 {frame .h; bind .h <Lock-a> x; bind .h <Mod2-a> x; bind .h <M1-a> x; bind .h}
t bind.15 {frame .h; bind .h <Alt-a> x; bind .h <Option-b> x; bind .h}
t bind.16 {frame .h; bind .h a x; bind .h}
t bind.17 {set ::r {}; frame .h; pack .h; update; bind .h <Configure> {set ::r "%c %p %i %k"}; event generate .h <Configure>; set ::r}
t bind.18 {frame .h; pack .h; focus -force .h; update; bind .h <Key> {set ::r "%k %K %A %N"}; event generate .h <Key> -keysym a; set ::r}
t bind.19 {set ::r {}; frame .h; pack .h; update; bind .h <Map> {set ::r "%c %p %i %o %s %B %D %E %S %X %Y %d %R"}; event generate .h <Map>; set ::r}
t bind.20 {set ::r {}; frame .h; pack .h; update; bind .h <1> {set ::r "%c %p %t %w %h %f"}; event generate .h <1>; set ::r}

# event
t event.0 {event generate . <KeyPress> -keysym nosuch}
t event.1 {event generate . <Motion> -x 1.5 -y 2}
t event.2 {event generate . <Motion> -x x}
t event.3 {event generate .nope <Motion>}
t event.4 {event generate . <Foo>}
t event.5 {event generate . <Motion> -bogus 1}
t event.6 {event bogus}
t event.7 {event add <<V>>}
t event.8 {event add <<V>> <Foo>}
t event.9 {event info <<Nope>>}
t event.10 {event delete}
t event.11 {event generate}
t event.12 {event generate . <Motion> -when bad}
t event.13 {event generate . <1> -button x}
t event.14 {event gen . <<X>>}
t event.15 {event generate . <Motion> -x 1p -y 2c}
t event.16 {event generate . <Motion> -state x}
t event.17 {event generate . <Motion> -x}

# grab
t grab.0 {grab current .nope}
t grab.1 {grab .nope}
t grab.2 {grab status .nope}
t grab.3 {grab bogus .}
t grab.4 {grab}
t grab.5 {grab release}
t grab.6 {grab set}
t grab.7 {grab -global}
t grab.8 {grab current}
t grab.9 {grab stat .}
t grab.10 {grab set -bogus .}

# winfo
t winfo.0 {winfo atomname [winfo atom foo]}
t winfo.1 {winfo fpixels . 1.4}
t winfo.2 {toplevel .tt; update; winfo reqwidth .tt}
t winfo.3 {winfo exi .}
t winfo.4 {winfo bogus .}
t winfo.5 {winfo width .nope}
t winfo.6 {winfo}
t winfo.7 {winfo width}
t winfo.8 {winfo pixels . x}
t winfo.9 {winfo fpixels . 2c}
t winfo.10 {winfo atomname 99999999}
t winfo.11 {winfo atom}
t winfo.12 {winfo containing x 0}
t winfo.13 {winfo rgb . nocolor}
t winfo.14 {winfo exists}
t winfo.15 {winfo exists .nope}
t winfo.16 {winfo pathname 0}
t winfo.17 {winfo pathname x}
t winfo.18 {winfo fpixels . 0.1}
t winfo.19 {winfo fpixels . 2.5i}
t winfo.20 {winfo pixels . 1.4}
t winfo.21 {winfo reqh .}
t winfo.22 {frame .f; winfo reqwidth .f}
t winfo.23 {winfo cl .}
t winfo.24 {winfo p .}

# wm
t wm.0 {toplevel .w; wm geometry .w 300x200; update; wm geometry .w {}; update; list [winfo width .w] [winfo height .w]}
t wm.1 {toplevel .w; wm protocol .w WM_TAKE_FOCUS x; wm protocol .w}
t wm.2 {toplevel .w; update; wm stackorder .w}
t wm.3 {toplevel .w; toplevel .w2; wm stackorder .w isabove .w2}
t wm.4 {toplevel .w; wm positionfrom .w bad}
t wm.5 {toplevel .w; wm aspect .w x 1 1 1}
t wm.6 {toplevel .w; wm attributes .w -zoomed x}
t wm.7 {toplevel .w; wm transient .w .w}
t wm.8 {wm ti .}
t wm.9 {wm bogus .}
t wm.10 {wm title .nope}
t wm.11 {frame .f; wm title .f}
t wm.12 {wm}
t wm.13 {wm title}
t wm.14 {wm geometry . bad}
t wm.15 {wm minsize . x 1}
t wm.16 {wm maxsize . 1 x}
t wm.17 {wm resizable . x 1}
t wm.18 {wm state . bad}
t wm.19 {wm sizefrom . bad}
t wm.20 {wm focusmodel . bad}
t wm.21 {wm iconphoto . nope}
t wm.22 {wm attributes . -bogus}
t wm.23 {wm attributes . -alpha x}
t wm.24 {wm grid . x 1 1 1}
t wm.25 {wm overrideredirect . x}
t wm.26 {wm protocol . WM_DELETE_WINDOW x; wm protocol .}
t wm.27 {toplevel .w; wm iconify .w; wm state .w}
t wm.28 {wm transient . .nope}
t wm.29 {toplevel .w; wm group .w .nope}
t wm.30 {wm withdraw}
t wm.31 {wm geometry . 100x100+0}
t wm.32 {wm positionfrom . user; wm positionfrom .}
t wm.33 {wm stackorder . isabove}
t wm.34 {wm iconname . a b}
t wm.35 {wm aspect . 1 2 3}
t wm.36 {wm frame .nope}
t wm.37 {toplevel .w; wm st .w}
exit
