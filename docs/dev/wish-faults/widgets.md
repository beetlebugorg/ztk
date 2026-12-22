# ztk#2503: check of items 5 to 31

Source: ztk-src at ed478d810. Program: hunt/ztk (Debug). Each script ran in ztk with `--tcl 8.6` and `--tcl 9.1` and in wish 8.6.16 and 9.1.0 under Xvfb. No source of Tcl/Tk was read.

How to read the outputs: `== 8.6` and `== 9.1` are the levels. `<` is a line of ztk only, `>` is a line of wish only, and an indented line is in both. `SAME` means that ztk and wish are equal. So each block holds the four outputs. The full files are `c2503/NAME.out`. Run one again with `c2503/run.sh NAME` (each script starts with the same 4 lines: `package require Tk`, `bgerror`, the helper `T`, and `wm geometry`).

"Fix" sections are proposals from reading the ztk code. No fix was built or tested.

The groups are in the order of value to a user. One group is one commit. OWNER marks a decision of the owner.

## G1. Tab into an entry selects its text (item 13)

Files: src/focus.zig, src/library/tk.tcl. Both levels. Real, all five entry classes. The insert cursor also goes to the end. A readonly combobox is equal.

Script `13.tcl`:

```tcl
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
 button .b -text b; $c .e; .e insert 0 hello; button .z -text z; pack .b .e .z; update; focus -force .b; update
 .e icursor 2
 event generate .b <Tab>; update
 puts "$c focus [focus] sel [.e selection present] ins [.e index insert]"
 event generate .e <Tab>; update; puts " after focus [focus] sel [.e selection present] ins [.e index insert]"
 event generate .z <Shift-Tab>; update; puts " back focus [focus] sel [.e selection present] ins [.e index insert]"
 destroy .b .e .z
}
ttk::combobox .e -state readonly -values {aa bb}; button .b; .e set aa; pack .b .e; update; focus -force .b; update; event generate .b <Tab>; update; puts "ro focus [focus] sel [.e selection present]"
destroy .e .b
button .b; ttk::entry .e; pack .b .e; bind .e <<TraverseIn>> {puts "TraverseIn %W"}; bind .b <<TraverseOut>> {puts "TraverseOut %W"}; bind .e <<TraverseOut>> {puts "TraverseOut %W"}
update; focus -force .b; update; event generate .b <Tab>; update; event generate .e <Tab>; update
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< entry focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< spinbox focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< ttk::entry focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< ttk::spinbox focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< ttk::combobox focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
> entry focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> spinbox focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> ttk::entry focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> ttk::spinbox focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> ttk::combobox focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> TraverseOut .b
> TraverseIn .e
> TraverseOut .e
== 9.1 DIFF (< ztk, > wish)
< entry focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< spinbox focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< ttk::entry focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< ttk::spinbox focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
< ttk::combobox focus .e sel 0 ins 2
<  after focus .z sel 0 ins 2
<  back focus .e sel 0 ins 2
> entry focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> spinbox focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> ttk::entry focus .e sel 1 ins 5
>  after focus .z sel 1 ins 5
>  back focus .e sel 1 ins 5
> ttk::spinbox focus .e sel 1 ins 5
[cut: the rest is in c2503/13.out]
(equal lines left out)
```


`13b` shows that `tk::TabToWindow` of ztk (library/tk.tcl:201) selects already, but nothing calls it for the Tab key, and `<<TraverseIn>>` never comes.

Cause: focus.zig:485 cmdFocusMove calls `set(app, target)` only.
Fix: after `set`, do what `tk::TabToWindow` does, and send `<<TraverseOut>>` to the old widget and `<<TraverseIn>>` to the new one. The case `ro` stays: no selection in a readonly combobox (TabToWindow of ztk has no such check, so add it).
Test: src/tests/focus.zig: Tab and Shift-Tab into each class give `selection present` 1 and `index insert` at the end; the readonly combobox gives 0; a script `focus .e` gives 0.

## G2. A key replaces the selection in the ttk entries (item 14, the first half)

File: src/widgets/entry.zig. Both levels. ttk::entry, ttk::spinbox, ttk::combobox. The insert cursor can be outside the selection after `selection range` by a script. The cursor after BackSpace and Delete is wrong too.

Script `14.tcl`:

```tcl
puts "ws [tk windowingsystem]"
clipboard clear; clipboard append ZZ
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
 $c .e; pack .e; update; focus -force .e; update
 foreach {ins what} {end <Key-X> 1 <Key-X> 0 <Key-X> end <<Paste>> 1 <<Paste>> end <<Cut>> end <BackSpace> end <Delete> 0 <Delete>} {
  .e delete 0 end; .e insert 0 hello; .e selection range 1 3; .e icursor $ins
  event generate .e $what; update; puts "$c ins=$ins $what [.e get] [.e index insert]"
 }
 destroy .e
}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< entry ins=end <<Paste>> hloZZ 5
< entry ins=1 <<Paste>> hZZlo 3
> entry ins=end <<Paste>> helloZZ 7
> entry ins=1 <<Paste>> hZZello 3
< spinbox ins=end <<Paste>> hloel 5
< spinbox ins=1 <<Paste>> hello 3
> spinbox ins=end <<Paste>> helloel 7
> spinbox ins=1 <<Paste>> helello 3
< ttk::entry ins=end <Key-X> helloX 6
> ttk::entry ins=end <Key-X> hXlo 2
< ttk::entry ins=0 <Key-X> Xhello 1
< ttk::entry ins=end <<Paste>> hloel 5
> ttk::entry ins=0 <Key-X> hXlo 2
> ttk::entry ins=end <<Paste>> hello 3
< ttk::entry ins=end <BackSpace> hlo 3
< ttk::entry ins=end <Delete> hlo 3
< ttk::entry ins=0 <Delete> hlo 0
< ttk::spinbox ins=end <Key-X> helloX 6
> ttk::entry ins=end <BackSpace> hlo 1
> ttk::entry ins=end <Delete> hlo 1
> ttk::entry ins=0 <Delete> hlo 1
> ttk::spinbox ins=end <Key-X> hXlo 2
< ttk::spinbox ins=0 <Key-X> Xhello 1
< ttk::spinbox ins=end <<Paste>> hloel 5
> ttk::spinbox ins=0 <Key-X> hXlo 2
> ttk::spinbox ins=end <<Paste>> hello 3
< ttk::spinbox ins=end <BackSpace> hlo 3
< ttk::spinbox ins=end <Delete> hlo 3
< ttk::spinbox ins=0 <Delete> hlo 0
< ttk::combobox ins=end <Key-X> helloX 6
> ttk::spinbox ins=end <BackSpace> hlo 1
> ttk::spinbox ins=end <Delete> hlo 1
> ttk::spinbox ins=0 <Delete> hlo 1
> ttk::combobox ins=end <Key-X> hXlo 2
< ttk::combobox ins=0 <Key-X> Xhello 1
< ttk::combobox ins=end <<Paste>> hloel 5
> ttk::combobox ins=0 <Key-X> hXlo 2
> ttk::combobox ins=end <<Paste>> hello 3
< ttk::combobox ins=end <BackSpace> hlo 3
< ttk::combobox ins=end <Delete> hlo 3
< ttk::combobox ins=0 <Delete> hlo 0
> ttk::combobox ins=end <BackSpace> hlo 1
> ttk::combobox ins=end <Delete> hlo 1
> ttk::combobox ins=0 <Delete> hlo 1
== 9.1 DIFF (< ztk, > wish)
< entry ins=end <<Paste>> hloZZ 5
< entry ins=1 <<Paste>> hZZlo 3
> entry ins=end <<Paste>> helloZZ 7
> entry ins=1 <<Paste>> hZZello 3
< spinbox ins=end <<Paste>> hloel 5
< spinbox ins=1 <<Paste>> hello 3
> spinbox ins=end <<Paste>> helloel 7
> spinbox ins=1 <<Paste>> helello 3
< ttk::entry ins=end <Key-X> helloX 6
> ttk::entry ins=end <Key-X> hXlo 2
< ttk::entry ins=0 <Key-X> Xhello 1
< ttk::entry ins=end <<Paste>> hloel 5
> ttk::entry ins=0 <Key-X> hXlo 2
> ttk::entry ins=end <<Paste>> hello 3
[cut: the rest is in c2503/14.out]
(equal lines left out)
```

Script `14b.tcl`:

```tcl
foreach c {entry ttk::entry} {$c .e; pack .e; update; focus -force .e; update
foreach ev {<<Clear>> <Control-h> <Control-d>} {.e delete 0 end; .e insert 0 hello; .e selection range 1 3; .e icursor end; event generate .e $ev; update; puts "$c $ev [.e get] [.e index insert]"}
destroy .e}
ttk::entry .e -validate key -validatecommand {puts "V %d %i %S"; expr 1}; pack .e; update; focus -force .e; update; .e insert 0 hello; .e selection range 1 3; event generate .e <Key-X>; update; T {.e get}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  entry <<Clear>> hlo 3
< entry <Control-h> hello 5
> entry <Control-h> hlo 3
  entry <Control-d> hello 5
  ttk::entry <<Clear>> hlo 3
< ttk::entry <Control-h> hello 5
< ttk::entry <Control-d> hello 5
> ttk::entry <Control-h> hlo 1
> ttk::entry <Control-d> hlo 1
  V 1 0 hello
< V 1 5 X
< .e get -> helloX
> V 0 1 el
> V 1 1 X
> .e get -> hXlo
  END
== 9.1 DIFF (< ztk, > wish)
  entry <<Clear>> hlo 3
< entry <Control-h> hello 5
> entry <Control-h> hlo 3
  entry <Control-d> hello 5
  ttk::entry <<Clear>> hlo 3
< ttk::entry <Control-h> hello 5
< ttk::entry <Control-d> hello 5
> ttk::entry <Control-h> hlo 1
> ttk::entry <Control-d> hlo 1
  V 1 0 hello
< V 1 5 X
< .e get -> helloX
> V 0 1 el
> V 1 1 X
> .e get -> hXlo
  END
```


Cause: entry.zig:2152 uses the rule of the classic entry (the caret is inside the selection) for each class. For BackSpace, Delete, and `<<Paste>>` the text is right or not by the caret, which stays at its old place after deleteChars; wish puts it at the start of the selection for a ttk entry.
Fix: for `w.class.ttk`, a helper for .insert, .paste, .backspace, .delete: when there is a selection, set the caret to `sel_first`, then delete. `<<Cut>>` and `<<Clear>>` are equal today and stay.
Test: src/tests/entry2.zig: the table of 14.tcl for the ttk classes.

Dropped half: `<<Paste>>` of the classic entry deletes the selection. It is a listed difference (docs/differences.md:104, stage2-limits.md:125). The reason in stage2-limits.md is old: `tk windowingsystem` is now `x11`, not `ztk`.

## G3. Clicks and Return in ttk::treeview (items 7, 8)

File: src/ttk/treeview.zig (and treeview_nav.zig clickCell). Both levels, with different rules.

Shift-click keeps the focus item at both levels. Control-click keeps it at 8.6, and moves it at 9.1.

Script `7.tcl`:

```tcl
ttk::treeview .t; pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
set tm 1000
proc click {i {mod {}}} {lassign [.t bbox $i] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm 5000]]
 event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update; puts "$mod$i sel [.t selection] focus [.t focus]"}
click c
click e Shift-
event generate .t <Down>; update; puts "Down [.t selection] [.t focus]"
click b
click d Control-
click f Control-
click d Control-
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  c sel c focus c
< Shift-e sel c d e focus e
< Down f f
> Shift-e sel c d e focus c
> Down d d
  b sel b focus b
< Control-d sel b d focus d
< Control-f sel b d f focus f
< Control-d sel b f focus d
> Control-d sel b d focus b
> Control-f sel b d f focus b
> Control-d sel b f focus b
  END
== 9.1 DIFF (< ztk, > wish)
  c sel c focus c
< Shift-e sel c d e focus e
< Down f f
> Shift-e sel c d e focus c
> Down d d
  b sel b focus b
  Control-d sel b d focus d
  Control-f sel b d f focus f
  Control-d sel b f focus d
  END
```


A second fast Control-click must toggle back:

Script `7b.tcl`:

```tcl
ttk::treeview .t; pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
set tm 1000
proc click {i d {mod {}}} {lassign [.t bbox $i] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm $d]]
 event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update; puts "$mod$i sel [.t selection] focus [.t focus]"}
click b 5000
click d 5000 Control-
click d 50 Control-
click d 50 Control-
click a 5000
click e 5000 Shift-
click c 50 Shift-
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  b sel b focus b
< Control-d sel b d focus d
< Control-d sel b d focus d
< Control-d sel b d focus d
> Control-d sel b d focus b
> Control-d sel b focus b
> Control-d sel b d focus b
  a sel a focus a
< Shift-e sel a b c d e focus e
< Shift-c sel a b c focus c
> Shift-e sel a b c d e focus a
> Shift-c sel a b c focus a
  END
== 9.1 DIFF (< ztk, > wish)
  b sel b focus b
  Control-d sel b d focus d
< Control-d sel b d focus d
> Control-d sel b focus d
  Control-d sel b d focus d
  a sel a focus a
< Shift-e sel a b c d e focus e
< Shift-c sel a b c focus c
> Shift-e sel a b c d e focus a
> Shift-c sel a b c focus a
  END
```


At 8.6 a Shift-click selects from the focus item, not from the last click:

Script `7d.tcl`:

```tcl
ttk::treeview .t; pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
set tm 1000
proc click {i {mod {}}} {lassign [.t bbox $i] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm 5000]]
 event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update; puts "$mod$i sel [.t selection] focus [.t focus]"}
click d Shift-
.t selection set {}; .t focus b; click e Shift-
click a; .t focus c; click e Shift-
click a; click c Control-; click f Shift-
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  Shift-d sel d focus d
< Shift-e sel d e focus e
> Shift-e sel b c d e focus b
  a sel a focus a
< Shift-e sel a b c d e focus e
> Shift-e sel c d e focus c
  a sel a focus a
< Control-c sel a c focus c
< Shift-f sel c d e f focus f
> Control-c sel a c focus a
> Shift-f sel a b c d e f focus a
  END
== 9.1 DIFF (< ztk, > wish)
  Shift-d sel d focus d
< Shift-e sel d e focus e
> Shift-e sel d e focus b
  a sel a focus a
< Shift-e sel a b c d e focus e
> Shift-e sel a b c d e focus c
  a sel a focus a
  Control-c sel a c focus c
< Shift-f sel c d e f focus f
> Shift-f sel c d e f focus c
  END
```


With `-selecttype cell` the focus cell stays too:

Script `7c.tcl`:

```tcl
if {[catch {ttk::treeview .t -columns {x y} -selecttype cell}]} {puts no; exit}
pack .t; foreach i {a b c d} {.t insert {} end -id $i -text $i -values {1 2}}
update; focus -force .t; update; bind .t <<TreeviewFocus>> {puts " F"}
set tm 1000
proc click {i c {mod {}}} {lassign [.t bbox $i $c] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm 5000]]
 event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update; puts "$mod$i $c sel [.t cellselection] cf [.t cellfocus]"}
click a x; click c y Shift-; event generate .t <Down>; update; puts "Down [.t cellselection] cf [.t cellfocus]"
click a x; click b y Control-; click b y Control-
foreach k {End Shift-Home Shift-Left} {event generate .t <$k>; update; puts "$k [.t cellselection] cf [.t cellfocus]"}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< error: bad command "cellselection": must be bbox, children, cget, column, configure, delete, detach, drag, drop, exists, focus, heading, identify, index, instate, insert, item, move, next, parent, prev, see, selection, set, state, tag, xview, or yview
< 
<   at   proc click, line 2
<        .t cellselection
<   from 7c.tcl
<        click a x
< frames: 3
< <rc 1>
> no
== 9.1 DIFF (< ztk, > wish)
   F
  a x sel {a x} cf a x
> Shift-c y sel {a x} {a y} {b x} {b y} {c x} {c y} cf a x
   F
< Shift-c y sel {a x} {a y} {b x} {b y} {c x} {c y} cf c y
<  F
< Down {d y} cf d y
> Down {b x} cf b x
   F
  a x sel {a x} cf a x
   F
  Control-b y sel {a x} {b y} cf b y
  Control-b y sel {a x} cf b y
  End {b y} cf b y
  Shift-Home {b #0} {b x} {b y} cf b y
< Shift-Left {b x} {b y} cf b y
> Shift-Left {b #0} {b x} {b y} cf b y
  END
```


A leaf does not open:

Script `8.tcl`:

```tcl
ttk::treeview .t; pack .t
.t insert {} end -id a -text a; .t insert {} end -id p -text p; .t insert p end -id k -text k
bind .t <<TreeviewOpen>> {puts "OPEN [.t focus]"}; bind .t <<TreeviewClose>> {puts "CLOSE [.t focus]"}
update; focus -force .t; update
.t focus a; .t selection set a
foreach k {Return Return} {event generate .t <$k>; update; T {.t item a -open}}
.t focus p; .t selection set p
event generate .t <Return>; update; T {.t item p -open}
lassign [.t bbox a] x y w h
foreach n {1 2} {event generate .t <ButtonPress-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [expr {9000+$n*50}]; event generate .t <ButtonRelease-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [expr {9010+$n*50}]}
update; T {.t item a -open}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< OPEN a
< .t item a -open -> 1
< CLOSE a
> .t item a -open -> 0
  .t item a -open -> 0
  OPEN p
< .t item p -open -> 1
< OPEN a
< .t item a -open -> 1
> .t item p -open -> true
> .t item a -open -> 0
  END
== 9.1 DIFF (< ztk, > wish)
< OPEN a
< .t item a -open -> 1
< CLOSE a
> .t item a -open -> 0
  .t item a -open -> 0
  OPEN p
  .t item p -open -> 1
< OPEN a
< .t item a -open -> 1
> .t item a -open -> 0
  END
```

Script `8b.tcl`:

```tcl
ttk::treeview .t; pack .t
.t insert {} end -id a -text a; .t insert {} end -id p -text p; .t insert p end -id k -text k; .t item a -open 1
bind .t <<TreeviewOpen>> {puts "OPEN [.t focus]"}; bind .t <<TreeviewClose>> {puts "CLOSE [.t focus]"}
update; focus -force .t; update
.t focus a; foreach k {Return Left Right space} {event generate .t <$k>; update; T {.t item a -open}}
set tm 1000
foreach {i mod} {p {} p Shift- p Control-} {lassign [.t bbox $i] x y w h; .t item p -open 0; incr tm 9000
 foreach n {1 2} {event generate .t <${mod}ButtonPress-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr tm 40]; event generate .t <${mod}ButtonRelease-1> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr tm 10]}
 update; puts "dbl $mod open [.t item p -open] sel [.t selection]"}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< CLOSE a
< .t item a -open -> 0
< .t item a -open -> 0
< .t item a -open -> 0
< .t item a -open -> 0
> .t item a -open -> 1
> .t item a -open -> 1
> OPEN a
> .t item a -open -> true
> .t item a -open -> true
  OPEN p
< dbl  open 1 sel p
> dbl  open true sel p
  OPEN p
< dbl Shift- open 1 sel p
< OPEN p
< dbl Control- open 1 sel 
> dbl Shift- open true sel p k
> dbl Control- open 0 sel p k
  END
== 9.1 DIFF (< ztk, > wish)
< CLOSE a
< .t item a -open -> 0
< .t item a -open -> 0
< .t item a -open -> 0
< .t item a -open -> 0
> .t item a -open -> 1
> .t item a -open -> 1
> .t item a -open -> 1
> .t item a -open -> 1
  OPEN p
  dbl  open 1 sel p
  OPEN p
  dbl Shift- open 1 sel p
< OPEN p
< dbl Control- open 1 sel 
> dbl Control- open 0 sel p
  END
```


Cause: choose() at treeview.zig:2654 always calls setFocus. nav9.clickCell calls setCellFocus in its extend branch. `<Double-Button-1>` (the bindings in register) also gets the second press with Control. toggle() has no test for children.
Fix: in choose, no setFocus for .extend, and at 8.6 none for .toggle; keynav at 8.6 sets the focus itself. At 8.6 the range starts at d.focus. Remove setCellFocus from the extend branch of clickCell. In cmdTreeview .toggle and .double return when the item has no children. Bind `<Control-Double-Button-1>` to `control`.
Not part of the fix: in wish 8.6 Right opens a leaf, and `item -open` gives `true` in place of 1. Shift-click at 8.6 also selects the rows of a closed folder (`p k` in 8b).
Test: src/tests/treeview.zig, one table for each level.

## G4. Keys of ttk::treeview (items 6, 9)

Files: src/ttk/treeview_nav.zig, src/ttk/treeview.zig (keynav, bindings).

9.1, a plain fault: Shift-Up and Shift-Down stop after one row, with rows and with cells.

Script `6.tcl`:

```tcl
ttk::treeview .t; pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
.t focus b; .t selection set b; update
foreach k {Down Shift-Down Shift-Down Shift-Down Shift-Up} {event generate .t <$k>; update; puts "$k sel [.t selection] focus [.t focus]"}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  Down sel c focus c
< Shift-Down sel c d focus d
< Shift-Down sel c d e focus e
< Shift-Down sel c d e f focus f
< Shift-Up sel c d e focus e
> Shift-Down sel d focus d
> Shift-Down sel e focus e
> Shift-Down sel f focus f
> Shift-Up sel e focus e
  END
== 9.1 DIFF (< ztk, > wish)
  Down sel c focus c
  Shift-Down sel c d focus c
< Shift-Down sel c d focus c
< Shift-Down sel c d focus c
< Shift-Up sel b c focus c
> Shift-Down sel c d e focus c
> Shift-Down sel c d e f focus c
> Shift-Up sel c d e focus c
  END
```

Script `6b.tcl`:

```tcl
if {[catch {ttk::treeview .t -columns {x y z} -selecttype cell}]} {puts "no cells"; exit}
pack .t
foreach i {a b c d e f} {.t insert {} end -id $i -text $i -values {1 2 3}}
update; focus -force .t; update
.t focus b; T {.t cellfocus {b x}}; T {.t cellselection set {{b x}}}; update
foreach k {Shift-Down Shift-Down Shift-Right Shift-Right} {event generate .t <$k>; update; puts "$k cells [.t cellselection] focus [.t focus]"}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .t cellfocus {b x} -> ERR bad command "cellfocus": must be bbox, children, cget, column, configure, delete, detach, drag, drop, exists, focus, heading, identify, index, instate, insert, item, move, next, parent, prev, see, selection, set, state, tag, xview, or yview
< .t cellselection set {{b x}} -> ERR bad command "cellselection": must be bbox, children, cget, column, configure, delete, detach, drag, drop, exists, focus, heading, identify, index, instate, insert, item, move, next, parent, prev, see, selection, set, state, tag, xview, or yview
< error: bad command "cellselection": must be bbox, children, cget, column, configure, delete, detach, drag, drop, exists, focus, heading, identify, index, instate, insert, item, move, next, parent, prev, see, selection, set, state, tag, xview, or yview
< 
<   at   "foreach" body line 1
<        .t cellselection
<   from 6b.tcl
<        foreach k {Shift-Down Shift-Down Shift-Right Shift-Right} {event generate .t <$k>; update; puts "$k  …
< frames: 4
< <rc 1>
> no cells
== 9.1 DIFF (< ztk, > wish)
  .t cellfocus {b x} -> 
  .t cellselection set {{b x}} -> 
< Shift-Down cells {b x} {c x} focus b
< Shift-Down cells {b x} {c x} focus b
< Shift-Right cells {b x} {b y} focus b
< Shift-Right cells {b x} {b y} focus b
> Shift-Down cells {c x} focus 
> Shift-Down cells {c x} {d x} focus 
> Shift-Right cells {c x} {c y} {d x} {d y} focus 
> Shift-Right cells {c x} {c y} {c z} {d x} {d y} {d z} focus 
  END
```

Script `6d.tcl`:

```tcl
if {[info patchlevel] < 9} {exit}
ttk::treeview .t -columns {x y}; pack .t; foreach i {a b c d e f g h} {.t insert {} end -id $i -text $i}
update; focus -force .t; update
proc k {args} {foreach k $args {event generate .t <$k>; update; puts "$k sel [.t selection] focus [.t focus] anchor [.t selection anchor]"}}
.t focus b; .t selection set b; puts "anchor [.t selection anchor]"
k Shift-Down Shift-Down Shift-Down
puts "focus f by script"; .t focus f; k Shift-Down Shift-Down
puts "selection set d by script"; .t selection set d; k Shift-Down Shift-Up
puts "both a"; .t focus a; .t selection set a; k Shift-Down Shift-Down
puts "anchor h by script"; .t selection anchor h; k Shift-Up Shift-Up
puts "plain"; k Up Shift-Down Shift-Down Shift-Up Shift-Up Shift-Up Control-Down Shift-End Shift-Up Shift-Home Shift-Down
puts "click"; lassign [.t bbox c] x y w h; event generate .t <1> -x [expr {$x+2+30}] -y [expr {$y+4}] ; event generate .t <ButtonRelease-1>; k Shift-Down Shift-Down
lassign [.t bbox g] x y w h; event generate .t <Shift-1> -x [expr {$x+2+30}] -y [expr {$y+4}] ; event generate .t <ButtonRelease-1>; k Shift-Down Shift-Up Shift-Up
```

Outputs:

```
== 8.6 SAME
== 9.1 DIFF (< ztk, > wish)
  anchor 
< Shift-Down sel b c focus b anchor b
< Shift-Down sel b c focus b anchor b
< Shift-Down sel b c focus b anchor b
> Shift-Down sel c focus c anchor c
> Shift-Down sel c d focus c anchor c
> Shift-Down sel c d e focus c anchor c
  focus f by script
< Shift-Down sel b c d e f g focus f anchor b
< Shift-Down sel b c d e f g focus f anchor b
> Shift-Down sel c d e f focus f anchor c
> Shift-Down sel c d e f g focus f anchor c
  selection set d by script
< Shift-Down sel b c d e f g focus f anchor b
< Shift-Up sel b c d e focus f anchor b
> Shift-Down sel c d e f g h focus f anchor c
> Shift-Up sel c d e f g focus f anchor c
  both a
< Shift-Down sel b focus a anchor b
< Shift-Down sel b focus a anchor b
> Shift-Down sel c d e f g h focus a anchor c
> Shift-Down sel c d e f g h focus a anchor c
  anchor h by script
< Shift-Up sel a b c d e f g h focus a anchor h
< Shift-Up sel a b c d e f g h focus a anchor h
> Shift-Up sel g h focus a anchor h
> Shift-Up sel f g h focus a anchor h
  plain
< Up sel a focus a anchor a
< Shift-Down sel a b focus a anchor a
< Shift-Down sel a b focus a anchor a
< Shift-Up sel a focus a anchor a
< Shift-Up sel a focus a anchor a
< Shift-Up sel a focus a anchor a
> Up sel f g h focus a anchor h
> Shift-Down sel g h focus a anchor h
> Shift-Down sel h focus a anchor h
> Shift-Up sel g h focus a anchor h
> Shift-Up sel f g h focus a anchor h
> Shift-Up sel e f g h focus a anchor h
  Control-Down sel h focus h anchor h
  Shift-End sel h focus h anchor h
  Shift-Up sel g h focus h anchor h
  Shift-Home sel a b c d e f g h focus h anchor h
< Shift-Down sel h focus h anchor h
> Shift-Down sel b c d e f g h focus h anchor h
  click
  Shift-Down sel c d focus c anchor c
< Shift-Down sel c d focus c anchor c
< Shift-Down sel c d e f g h focus g anchor c
< Shift-Up sel c d e f focus g anchor c
< Shift-Up sel c d e f focus g anchor c
> Shift-Down sel c d e focus c anchor c
> Shift-Down sel c d e f g h focus c anchor c
> Shift-Up sel c d e f g focus c anchor c
> Shift-Up sel c d e f focus c anchor c
  END
```


Rule of wish 9.1 as seen in 6d: the end of the range is kept apart from the focus and the anchor. A Shift move goes from that end. `selection anchor ITEM` sets the end to ITEM. A script `focus` or `selection set` does not change it. With no anchor, the first Shift move is a plain move. Up at the first row changes nothing.

9.1 with no focus item:

Script `9c.tcl`:

```tcl
if {[info patchlevel] < 9} {exit}
ttk::treeview .t; pack .t; foreach i {a b c} {.t insert {} end -id $i -text $i}; .t insert a end -id k; .t item a -open 1
update; focus -force .t; update
foreach k {Up Down Right Left Shift-Up Shift-Down Control-Up Control-Down Control-Home Control-End Shift-Home Shift-End Next Prior} {.t focus {}; .t selection set {}; event generate .t <$k>; update; puts "$k sel=[.t selection] focus=[.t focus]"}
```

Outputs:

```
== 8.6 SAME
== 9.1 DIFF (< ztk, > wish)
< Up sel=a focus=a
< Down sel=a focus=a
< Right sel= focus=
< Left sel= focus=
< Shift-Up sel=a focus=a
< Shift-Down sel=a focus=a
> Up sel= focus=
> Down sel=k focus=k
> Right sel=k focus=k
> Left sel=a focus=a
> Shift-Up sel= focus=
> Shift-Down sel=a k b focus=
  Control-Up sel=a focus=a
< Control-Down sel=a focus=a
> Control-Down sel=c focus=c
  Control-Home sel=a focus=a
< Control-End sel=a focus=a
< Shift-Home sel=a focus=a
< Shift-End sel=a focus=a
< Next sel= focus=
< Prior sel= focus=
> Control-End sel=c focus=c
> Shift-Home sel=a k b c focus=
> Shift-End sel=c focus=
> Next sel=c focus=c
> Prior sel=a focus=a
  END
```


Cause: treeview_nav.zig key() starts each move at d.focus, and with d.focus null it takes rs[0] for each key. cellKey starts at the focus cell.
Fix: `extend_end: ?*Item` and `cell_extend_end: ?Cell` in Data; set them at each set of the anchor; clear them in removeItem, as d.anchor. With no focus, take the first row as the start and then do the move: Down goes to row 2, End to the last sibling, Up does nothing. The odd results of wish for Shift keys with no focus (`Shift-Down sel=a k b`) need no copy.
Prior and Next at 9.1 move the focus in wish. They only scroll in ztk. This is in the draft page hunt/tk9.md, so ztk#336 has it.

OWNER, 8.6: wish 8.6 has no Home, no End, and no extend with Shift, and with no focus item no key selects. ztk has them at 8.6 on purpose (stage2-limits.md:232 lists them, src/tests/treeview.zig:155 tests Shift-Down). Proposal: keep them, and add a line to docs/differences.md.

Script `9.tcl`:

```tcl
foreach k {Down Up End Home Next Prior space Return Right Left Shift-Down} {
 ttk::treeview .t; pack .t
 foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
 update; focus -force .t; update
 event generate .t <$k>; update; puts "$k sel=[.t selection] focus=[.t focus]"
 destroy .t
}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< Down sel=a focus=a
< Up sel=a focus=a
< End sel=f focus=f
< Home sel=a focus=a
> Down sel= focus=
> Up sel= focus=
> End sel= focus=
> Home sel= focus=
  Next sel= focus=
  Prior sel= focus=
  space sel= focus=
  Return sel= focus=
  Right sel= focus=
  Left sel= focus=
< Shift-Down sel=a focus=a
> Shift-Down sel= focus=
  END
== 9.1 DIFF (< ztk, > wish)
< Down sel=a focus=a
< Up sel=a focus=a
< End sel=a focus=a
> Down sel=b focus=b
> Up sel= focus=
> End sel=f focus=f
  Home sel=a focus=a
< Next sel= focus=
< Prior sel= focus=
> Next sel=f focus=f
> Prior sel=a focus=a
  space sel= focus=
  Return sel= focus=
< Right sel= focus=
> Right sel=a focus=a
  Left sel= focus=
< Shift-Down sel=a focus=a
> Shift-Down sel=b focus=b
  END
```

Script `6c.tcl`:

```tcl
ttk::treeview .t; pack .t; foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
update; focus -force .t; update; .t focus c; .t selection set c; update
foreach k {Shift-Down Shift-Down Shift-Up Shift-Up Shift-Up Shift-Up Down Shift-Up} {event generate .t <$k>; update; puts "$k sel [.t selection] focus [.t focus]"}
.t focus b; .t selection set b; event generate .t <Shift-Down>; event generate .t <Shift-Down>; .t selection set e; .t focus e; event generate .t <Shift-Down>; update; puts [.t selection]
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  Shift-Down sel d focus d
< Shift-Down sel d e focus e
> Shift-Down sel e focus e
  Shift-Up sel d focus d
< Shift-Up sel c d focus c
< Shift-Up sel b c d focus b
< Shift-Up sel a b c d focus a
> Shift-Up sel c focus c
> Shift-Up sel b focus b
> Shift-Up sel a focus a
  Down sel b focus b
< Shift-Up sel a b focus a
< b c d e f
> Shift-Up sel a focus a
> f
  END
== 9.1 DIFF (< ztk, > wish)
< Shift-Down sel c d focus c
< Shift-Down sel c d focus c
< Shift-Up sel b c focus c
< Shift-Up sel b c focus c
< Shift-Up sel b c focus c
< Shift-Up sel b c focus c
< Down sel d focus d
> Shift-Down sel d focus d
> Shift-Down sel d e focus d
> Shift-Up sel d focus d
  Shift-Up sel c d focus d
< d e f
> Shift-Up sel b c d focus d
> Shift-Up sel a b c d focus d
> Down sel e focus e
> Shift-Up sel d e focus e
> e
  END
```


Test: src/tests/treeview.zig at 9.1: Shift-Down 3 times and Shift-Up; the cell form; the table of 9c for Down, End, Up.

## G5. Notebook: a disabled tab is not the current tab (item 22)

File: src/ttk/notebook.zig. Both levels.

Script `22.tcl`:

```tcl
proc nb args {destroy .n; ttk::notebook .n; pack .n; foreach i {a b c d} {.n add [frame .n.$i -width 50 -height 50] -text $i}; update}
proc st {} {set o {}; foreach t [.n tabs] {lappend o [string index $t end]:[.n tab $t -state]}; puts "  sel=[.n select] $o"}
nb; .n select 1; .n tab 1 -state disabled; st; update; st
nb; .n select 3; .n tab 3 -state disabled; st
nb; .n select 1; .n tab 1 -state hidden; st
nb; .n select 1; .n tab 2 -state disabled; .n forget 1; st
nb; .n select 1; .n tab 2 -state disabled; .n hide 1; st
nb; foreach i {1 2 3} {.n tab $i -state disabled}; .n tab 0 -state disabled; st
nb; .n select 3; .n tab 2 -state disabled; .n forget 3; st
nb; .n select 1; .n tab 1 -state disabled; .n tab 1 -state normal; st
foreach s {disabled hidden} {destroy .n; ttk::notebook .n; pack .n; .n add [frame .n.a] -text a -state $s; puts "add $s"; st; .n add [frame .n.b] -text b; st; update; st}
destroy .n; ttk::notebook .n; .n insert 0 [frame .n.a] -state disabled; st; .n tab 0 -state normal; st
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
<   sel=.n.b a:normal b:disabled c:normal d:normal
<   sel=.n.b a:normal b:disabled c:normal d:normal
<   sel=.n.d a:normal b:normal c:normal d:disabled
>   sel=.n.c a:normal b:disabled c:normal d:normal
>   sel=.n.c a:normal b:disabled c:normal d:normal
>   sel=.n.c a:normal b:normal c:normal d:disabled
<   sel=.n.c a:normal c:disabled d:normal
<   sel=.n.c a:normal b:hidden c:disabled d:normal
<   sel=.n.a a:disabled b:disabled c:disabled d:disabled
<   sel=.n.c a:normal b:normal c:disabled
<   sel=.n.b a:normal b:normal c:normal d:normal
>   sel=.n.d a:normal c:disabled d:normal
>   sel=.n.d a:normal b:hidden c:disabled d:normal
>   sel= a:disabled b:disabled c:disabled d:disabled
>   sel=.n.b a:normal b:normal c:disabled
>   sel=.n.c a:normal b:normal c:normal d:normal
<   sel=.n.a a:disabled
<   sel=.n.a a:disabled b:normal
<   sel=.n.a a:disabled b:normal
>   sel= a:disabled
>   sel=.n.b a:disabled b:normal
>   sel=.n.b a:disabled b:normal
<   sel= a:hidden
<   sel=.n.b a:hidden b:normal
<   sel=.n.b a:hidden b:normal
< error: Slave index 0 out of bounds
< 
<   at   22.tcl
<        .n insert 0 [frame .n.a] -state disabled
< frames: 21
>   sel=.n.a a:normal
>   sel=.n.a a:normal b:normal
>   sel=.n.a a:normal b:normal
> Error in startup script: Slave index 0 out of bounds
>     while executing
> ".n insert 0 [frame .n.a] -state disabled"
>     (file "22.tcl" line 16)
== 9.1 DIFF (< ztk, > wish)
<   sel=.n.b a:normal b:disabled c:normal d:normal
<   sel=.n.b a:normal b:disabled c:normal d:normal
<   sel=.n.d a:normal b:normal c:normal d:disabled
>   sel=.n.c a:normal b:disabled c:normal d:normal
>   sel=.n.c a:normal b:disabled c:normal d:normal
>   sel=.n.c a:normal b:normal c:normal d:disabled
<   sel=.n.c a:normal c:disabled d:normal
<   sel=.n.c a:normal b:hidden c:disabled d:normal
<   sel=.n.a a:disabled b:disabled c:disabled d:disabled
<   sel=.n.c a:normal b:normal c:disabled
<   sel=.n.b a:normal b:normal c:normal d:normal
>   sel=.n.d a:normal c:disabled d:normal
>   sel=.n.d a:normal b:hidden c:disabled d:normal
>   sel= a:disabled b:disabled c:disabled d:disabled
>   sel=.n.b a:normal b:normal c:disabled
>   sel=.n.c a:normal b:normal c:normal d:normal
<   sel=.n.a a:disabled
<   sel=.n.a a:disabled b:normal
<   sel=.n.a a:disabled b:normal
>   sel= a:disabled
>   sel=.n.b a:disabled b:normal
[cut: the rest is in c2503/22.out]
(equal lines left out)
```

Script `22b.tcl`:

```tcl
ttk::notebook .n; pack .n
T {.n insert 0 [frame .n.a]}; T {.n tabs}
T {.n insert end [frame .n.b]}; T {.n tabs}; T {.n select}
T {.n select .n.b}; T {.n tab .n.b -state disabled}; T {.n select}; T {.n select .n.b}; T {.n select}
bind .n <<NotebookTabChanged>> {puts "TC [.n select]"}
update; T {.n tab .n.a -state disabled}; T {.n select}; update; T {.n tab .n.b -state normal}; update; T {.n select}; T {winfo ismapped .n.a}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  .n insert 0 [frame .n.a] -> ERR Slave index 0 out of bounds
  .n tabs -> 
  .n insert end [frame .n.b] -> 
  .n tabs -> .n.b
  .n select -> .n.b
  .n select .n.b -> 
  .n tab .n.b -state disabled -> 
< .n select -> .n.b
> .n select -> 
  .n select .n.b -> 
< .n select -> .n.b
< TC .n.b
> .n select -> 
> TC 
> TC 
  .n tab .n.a -state disabled -> ERR .n.a is not managed by .n
< .n select -> .n.b
> .n select -> 
  .n tab .n.b -state normal -> 
< .n select -> .n.b
> .n select -> 
  winfo ismapped .n.a -> 0
  END
== 9.1 DIFF (< ztk, > wish)
< .n insert 0 [frame .n.a] -> ERR Managed window index "0" out of bounds
< .n tabs -> 
> .n insert 0 [frame .n.a] -> 
> .n tabs -> .n.a
  .n insert end [frame .n.b] -> 
< .n tabs -> .n.b
< .n select -> .n.b
> .n tabs -> .n.a .n.b
> .n select -> .n.a
  .n select .n.b -> 
  .n tab .n.b -state disabled -> 
< .n select -> .n.b
> .n select -> .n.a
  .n select .n.b -> 
< .n select -> .n.b
< TC .n.b
< .n tab .n.a -state disabled -> ERR .n.a is not managed by .n
< .n select -> .n.b
> .n select -> .n.a
> TC .n.a
> TC .n.a
> TC .n.a
> .n tab .n.a -state disabled -> 
> .n select -> 
> TC 
  .n tab .n.b -state normal -> 
< .n select -> .n.b
> .n select -> 
  winfo ismapped .n.a -> 0
  END
```


Rule of wish: the next current tab is the next `normal` tab after the old one, then the one before it, else none. A disabled first tab is not selected.
Difference to leave: `add -state hidden` to an empty notebook gives a `normal`, selected tab in wish. That looks like a fault of wish. ztk keeps `hidden`. Proposal: a line in docs/differences.md (OWNER, small).
Cause: nearest() at :606 skips only .hidden. applyTab() at :904 sets .disabled with no new selection. insert() at :1135 tests only `!= .hidden`.
Fix: nearest() takes only .normal. applyTab: for .disabled on the current tab do what hideTab does. insert: select only a .normal tab.
Note: when all tabs are off and one becomes normal again, wish selects none. ztk must not select one either.
Test: src/tests/notebook.zig: the rows of 22.tcl.

## G6. Insert in a menu (items 18, and the `insert` half of 21)

File: src/widgets/menu.zig. Both levels.

Script `18.tcl`:

```tcl
foreach ix {99 end 2 3 1 last {}} {
 menu .m -tearoff 0; .m add command -label a; .m add command -label b
 T ".m insert [list $ix] command -label X"
 set o {}; for {set i 0} {$i<=[.m index end]} {incr i} {lappend o [.m entrycget $i -label]}; puts "$ix: $o"; destroy .m
}
foreach ix {99 0 1 end} {
 menu .m -tearoff 1; .m add command -label a
 T ".m insert $ix command -label X"
 set o {}; for {set i 0} {$i<=[.m index end]} {incr i} {lappend o [.m type $i]:[expr {[.m type $i] eq "tearoff"?"":[.m entrycget $i -label]}]}; puts "tear $ix: $o"; destroy .m
}
menu .m -tearoff 0; T {.m insert 99 command -label first}; T {.m entrycget 99 -label}; T {.m index 99}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  .m insert 99 command -label X -> 
< 99: a X b
> 99: a b X
  .m insert end command -label X -> 
  end: a b X
  .m insert 2 command -label X -> 
< 2: a X b
> 2: a b X
  .m insert 3 command -label X -> 
< 3: a X b
> 3: a b X
  .m insert 1 command -label X -> 
  1: a X b
  .m insert last command -label X -> 
  last: a b X
< .m insert {} command -label X -> 
< : a b X
> .m insert {} command -label X -> ERR bad index ""
> : a b
  .m insert 99 command -label X -> 
< tear 99: tearoff: command:X command:a
> tear 99: tearoff: command:a command:X
  .m insert 0 command -label X -> 
  tear 0: tearoff: command:X command:a
  .m insert 1 command -label X -> 
  tear 1: tearoff: command:X command:a
  .m insert end command -label X -> 
  tear end: tearoff: command:a command:X
  .m insert 99 command -label first -> 
  .m entrycget 99 -label -> first
  .m index 99 -> 0
  END
== 9.1 DIFF (< ztk, > wish)
  .m insert 99 command -label X -> e003
< 99: a X b
> 99: a b X
  .m insert end command -label X -> e003
  end: a b X
  .m insert 2 command -label X -> e003
< 2: a X b
> 2: a b X
  .m insert 3 command -label X -> e003
< 3: a X b
> 3: a b X
  .m insert 1 command -label X -> e003
  1: a X b
  .m insert last command -label X -> e003
  last: a b X
< .m insert {} command -label X -> e003
< : a b X
> .m insert {} command -label X -> ERR bad menu entry index ""
> : a b
  .m insert 99 command -label X -> e002
< tear 99: tearoff: command:X command:a
> tear 99: tearoff: command:a command:X
  .m insert 0 command -label X -> e002
  tear 0: tearoff: command:X command:a
  .m insert 1 command -label X -> e002
  tear 1: tearoff: command:X command:a
  .m insert end command -label X -> e002
  tear end: tearoff: command:a command:X
  .m insert 99 command -label first -> e001
  .m entrycget 99 -label -> first
  .m index 99 -> 0
  END
```

Script `18b.tcl`:

```tcl
menu .m -tearoff 0; foreach l {a b c} {.m add command -label $l}
T {.m insert @0 command -label X}; T {.m insert @9999 command -label Y}; T {.m insert b command -label Z}
.m activate 1; T {.m insert active command -label W}
set o {}; for {set i 0} {$i<=[.m index end]} {incr i} {lappend o [.m entrycget $i -label]}; puts $o
menu .e -tearoff 0; foreach ix {0 5 active none end last} {T [list .e insert $ix command -label $ix]}; T {.e index end}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .m insert @0 command -label X -> 
< .m insert @9999 command -label Y -> 
> .m insert @0 command -label X -> ERR bad index "@0"
> .m insert @9999 command -label Y -> ERR bad index "@9999"
  .m insert b command -label Z -> 
  .m insert active command -label W -> 
< a W Z b c X Y
> a W Z b c
  .e insert 0 command -label 0 -> 
  .e insert 5 command -label 5 -> 
< .e insert active command -label active -> 
< .e insert none command -label none -> 
> .e insert active command -label active -> ERR bad index "active"
> .e insert none command -label none -> ERR bad index "none"
  .e insert end command -label end -> 
  .e insert last command -label last -> 
< .e index end -> 5
> .e index end -> 3
  END
== 9.1 DIFF (< ztk, > wish)
< .m insert @0 command -label X -> e004
< .m insert @9999 command -label Y -> e005
< .m insert b command -label Z -> e006
< .m insert active command -label W -> e007
< a W Z b c X Y
> .m insert @0 command -label X -> ERR bad menu entry index "@0"
> .m insert @9999 command -label Y -> ERR bad menu entry index "@9999"
> .m insert b command -label Z -> e004
> .m insert active command -label W -> e005
> a W Z b c
  .e insert 0 command -label 0 -> e001
  .e insert 5 command -label 5 -> e002
< .e insert active command -label active -> e003
< .e insert none command -label none -> e004
< .e insert end command -label end -> e005
< .e insert last command -label last -> e006
< .e index end -> 5
> .e insert active command -label active -> ERR bad menu entry index "active"
> .e insert none command -label none -> ERR bad menu entry index "none"
> .e insert end command -label end -> e003
> .e insert last command -label last -> e004
> .e index end -> 3
  END
```


Cause: menu.zig:1086 uses parseIndex, which gives the last entry for a number past the end (right for the other subcommands). :1087 makes -1 (`none`, `active`, empty) the end.
Fix: in `insert`, an integer >= the count is the count. -1 is the error of the level: 8.6 `bad index "X"`, 9.1 `bad menu entry index "X"`.
The empty index is an error in wish too, and ztk inserts. The report does not name it.
`insert @y` in a menu that is not posted is an error in wish. I did not test it in a posted menu, so leave it.
Test: src/tests/menu.zig: insert at 99, n, n+1 with and with no tearoff; `none`, `active`, `{}`.

## G7. A posted cascade follows its entry (item 17)

Files: src/widgets/menu.zig, src/widgets/menudraw.zig. Both levels.

Script `17.tcl`:

```tcl
menu .m -tearoff 0; menu .m.s -tearoff 0; .m.s add command -label s1; .m add cascade -label c -menu .m.s; .m add command -label d
update; .m post 50 50; update; T {winfo ismapped .m}
.m postcascade 0; update; T {winfo ismapped .m.s}
.m delete 0; update; T {winfo ismapped .m.s}; T {winfo ismapped .m}
.m unpost; update; T {winfo ismapped .m.s}; T {winfo ismapped .m}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  winfo ismapped .m -> 1
  winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
  winfo ismapped .m -> 1
< winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
  winfo ismapped .m -> 0
  END
== 9.1 DIFF (< ztk, > wish)
  winfo ismapped .m -> 1
  winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
  winfo ismapped .m -> 1
< winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
  winfo ismapped .m -> 0
  END
```


More than the report: an insert or a delete before the open cascade also leaves the submenu on the screen after `unpost`, because the index is old:

Script `17c.tcl`:

```tcl
menu .m -tearoff 0; menu .m.s -tearoff 0; .m.s add command -label s1; .m add command -label d;  .m add cascade -label c -menu .m.s; .m add command -label e
.m post 50 50; update; .m postcascade 1; update; T {winfo ismapped .m.s}
.m delete 0; update; T {winfo ismapped .m.s}
.m unpost; update; T {winfo ismapped .m.s}
.m post 50 50; update; .m postcascade 0; update; .m insert 0 command -label new; update; T {winfo ismapped .m.s}
.m unpost; update; T {winfo ismapped .m.s}
.m post 50 50; update; .m postcascade 1; update; .m delete 0 end; update; T {winfo ismapped .m.s}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  winfo ismapped .m.s -> 1
  winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
  winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
> winfo ismapped .m.s -> 0
  END
== 9.1 DIFF (< ztk, > wish)
  winfo ismapped .m.s -> 1
  winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
  winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
< winfo ismapped .m.s -> 1
> winfo ismapped .m.s -> 0
> winfo ismapped .m.s -> 0
  END
```


Cause: deleteRange (menu.zig:1038) and addEntry (:728) move d.active and not d.cascade. After that cascadeOf (menudraw.zig:145) finds another entry, and no code can unpost the submenu.
Fix: deleteRange: when d.cascade is in the range, unpost the submenu first (make menudraw unpostChain public), and set -1; when it is after the range, subtract n. addEntry: `if (d.cascade >= at) d.cascade += 1`.
Test: src/tests/menu.zig: `winfo ismapped` as in 17 and 17c.

## G8. entryconfigure is all or nothing, and the menu variables (items 19, 20)

File: src/widgets/menu.zig. Both levels. Do it with items 2 and 3 of the report, which are in the same functions. Two commits if you want.

Script `20.tcl`:

```tcl
menu .m -tearoff 0; .m add command -label x -underline 0 -state normal
T {.m entryconfigure 0 -label y -underline zz}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -state bad}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -nosuch 1}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -foreground nocolor}; T {.m entrycget 0 -label}
T {.m entryconfigure 0 -label y -foreground}; T {.m entrycget 0 -label}
T {.m configure -borderwidth 7 -relief bad}; T {.m cget -borderwidth}
T {.m add command -label z -underline zz}; T {.m index end}
button .b -text x; T {.b configure -text y -underline zz}; T {.b cget -text}
ttk::notebook .n; .n add [frame .n.a] -text x; T {.n tab 0 -text y -underline zz}; T {.n tab 0 -text}
T {.n tab 0 -text y -state bad}; T {.n tab 0 -text}
ttk::treeview .t; .t insert {} end -id a -text x; T {.t item a -text y -open bad}; T {.t item a -text}
ttk::combobox .c; T {.c configure -width 9 -height zz}; T {.c cget -width}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  .m entryconfigure 0 -label y -underline zz -> ERR expected integer but got "zz"
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -state bad -> ERR bad state "bad": must be active, normal, or disabled
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -nosuch 1 -> ERR unknown option "-nosuch"
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -foreground nocolor -> ERR unknown color name "nocolor"
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -foreground -> ERR value for "-foreground" missing
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m configure -borderwidth 7 -relief bad -> ERR bad relief "bad": must be flat, groove, raised, ridge, solid, or sunken
  .m cget -borderwidth -> 1
  .m add command -label z -underline zz -> ERR expected integer but got "zz"
  .m index end -> 0
  .b configure -text y -underline zz -> ERR expected integer but got "zz"
  .b cget -text -> x
  .n tab 0 -text y -underline zz -> ERR expected integer but got "zz"
  .n tab 0 -text -> x
  .n tab 0 -text y -state bad -> ERR bad state "bad": must be normal, disabled, or hidden
  .n tab 0 -text -> x
  .t item a -text y -open bad -> ERR expected boolean value but got "bad"
  .t item a -text -> x
  .c configure -width 9 -height zz -> 
  .c cget -width -> 9
  END
== 9.1 DIFF (< ztk, > wish)
  .m entryconfigure 0 -label y -underline zz -> ERR bad index "zz": must be integer?[+-]integer?, end?[+-]integer?, or ""
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -state bad -> ERR bad state "bad": must be active, disabled, or normal
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -nosuch 1 -> ERR unknown option "-nosuch"
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -foreground nocolor -> ERR unknown color name "nocolor"
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m entryconfigure 0 -label y -foreground -> ERR value for "-foreground" missing
< .m entrycget 0 -label -> y
> .m entrycget 0 -label -> x
  .m configure -borderwidth 7 -relief bad -> ERR bad relief "bad": must be flat, groove, raised, ridge, solid, or sunken
  .m cget -borderwidth -> 1
  .m add command -label z -underline zz -> ERR bad index "zz": must be integer?[+-]integer?, end?[+-]integer?, or ""
  .m index end -> 0
  .b configure -text y -underline zz -> ERR bad index "zz": must be integer?[+-]integer?, end?[+-]integer?, or ""
  .b cget -text -> x
< .n tab 0 -text y -underline zz -> ERR expected integer but got "zz"
> .n tab 0 -text y -underline zz -> ERR bad index "zz": must be integer?[+-]integer?, end?[+-]integer?, or ""
  .n tab 0 -text -> x
< .n tab 0 -text y -state bad -> ERR bad state "bad": must be normal, disabled, or hidden
> .n tab 0 -text y -state bad -> ERR bad state "bad": must be disabled, hidden, or normal
  .n tab 0 -text -> x
  .t item a -text y -open bad -> ERR expected boolean value but got "bad"
  .t item a -text -> x
  .c configure -width 9 -height zz -> 
  .c cget -width -> 9
  END
```


Cause: configureEntry (:691) sets each option in the loop that parses it. An error on the second pair leaves the first. The button, the notebook tab, and the treeview item are right already.
Fix: a first loop that finds and parses each pair, then the loop that sets.

Script `19.tcl`:

```tcl
menu .m -tearoff 0
.m add radiobutton -label r1 -variable r; T {info exists r}; T {set r}
.m add radiobutton -label r2 -variable r2 -value v2; T {info exists r2}
.m add checkbutton -label c1 -variable c1; T {info exists c1}; T {set c1}
.m add checkbutton -label c1b -variable c1b -offvalue off; T {set c1b}
.m entryconfigure 2 -variable c2; T {info exists c2}; T {set c2}
.m entryconfigure 0 -variable r9; T {info exists r9}
.m add checkbutton -label nov; T {info exists nov}
.m add radiobutton -label novr; T {info exists selectedButton}
radiobutton .rb -variable rbv; T {info exists rbv}
checkbutton .cb -variable cbv; T {info exists cbv}
.cb configure -variable cbv2; T {info exists cbv2}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< info exists r -> 0
< set r -> ERR can't read "r": no such variable
< info exists r2 -> 0
> info exists r -> 1
> set r -> 
> info exists r2 -> 1
  info exists c1 -> 1
  set c1 -> 0
  set c1b -> off
< info exists c2 -> 0
< set c2 -> ERR can't read "c2": no such variable
< info exists r9 -> 0
> info exists c2 -> 1
> set c2 -> 0
> info exists r9 -> 1
  info exists nov -> 1
< info exists selectedButton -> 0
> info exists selectedButton -> 1
  info exists rbv -> 1
  info exists cbv -> 1
  info exists cbv2 -> 1
  END
== 9.1 DIFF (< ztk, > wish)
< info exists r -> 0
< set r -> ERR can't read "r": no such variable
< info exists r2 -> 0
> info exists r -> 1
> set r -> 
> info exists r2 -> 1
  info exists c1 -> 1
  set c1 -> 0
  set c1b -> off
< info exists c2 -> 0
< set c2 -> ERR can't read "c2": no such variable
< info exists r9 -> 0
> info exists c2 -> 1
> set c2 -> 0
> info exists r9 -> 1
  info exists nov -> 1
< info exists selectedButton -> 0
> info exists selectedButton -> 1
  info exists rbv -> 1
  info exists cbv -> 1
  info exists cbv2 -> 1
  END
```

Script `19b.tcl`:

```tcl
menu .m -tearoff 0; .m add checkbutton -label l -variable a(1); T {info exists a(1)}
.m entryconfigure 0 -offvalue zz -variable q; T {set q}
.m entryconfigure 0 -label other; T {set q}
set k 5; .m entryconfigure 0 -variable k; T {set k}
.m add radiobutton -label R; T {.m entrycget 1 -variable}; T {.m entrycget 1 -value}
T {info exists selectedButton}; T {set selectedButton}
unset q; .m entryconfigure 0 -variable q; T {set q}; unset k; T {info exists k}; unset q; T {info exists q}
.m add radiobutton -label R2 -variable rr; unset -nocomplain rr; T {info exists rr}
trace add variable t1 write {error boom;list}; T {.m entryconfigure 0 -variable t1}; T {.m add radiobutton -label z -variable t1 -value 3}; T {.m index end}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  info exists a(1) -> 1
< set q -> ERR can't read "q": no such variable
< set q -> ERR can't read "q": no such variable
> set q -> zz
> set q -> zz
  set k -> 5
  .m entrycget 1 -variable -> selectedButton
  .m entrycget 1 -value -> R
< info exists selectedButton -> 0
< set selectedButton -> ERR can't read "selectedButton": no such variable
< error: can't unset "q": no such variable
< 
<   at   19b.tcl
<        unset q
< frames: 0
< <rc 1>
> info exists selectedButton -> 1
> set selectedButton -> 
> set q -> zz
> info exists k -> 0
> info exists q -> 0
> info exists rr -> 0
> .m entryconfigure 0 -variable t1 -> 
> .m add radiobutton -label z -variable t1 -value 3 -> 
> .m index end -> 3
> END
== 9.1 DIFF (< ztk, > wish)
  info exists a(1) -> 1
< set q -> ERR can't read "q": no such variable
< set q -> ERR can't read "q": no such variable
> set q -> zz
> set q -> zz
  set k -> 5
  .m entrycget 1 -variable -> selectedButton
  .m entrycget 1 -value -> R
< info exists selectedButton -> 0
< set selectedButton -> ERR can't read "selectedButton": no such variable
< error: can't unset "q": no such variable
< 
<   at   19b.tcl
<        unset q
< frames: 0
< <rc 1>
> info exists selectedButton -> 1
> set selectedButton -> 
> set q -> zz
> info exists k -> 0
> info exists q -> 0
> info exists rr -> 0
> .m entryconfigure 0 -variable t1 -> 
> .m add radiobutton -label z -variable t1 -value 3 -> e004
> .m index end -> 3
> END
```


Cause: initVariable (:743) returns for a radiobutton, and entryconfigure (:1178) does not call it.
Fix: a radiobutton sets an unset variable to `{}`, a checkbutton to its -offvalue. Call it after configureEntry in entryconfigure. Ignore an error of a trace (19b, the last lines: wish gives no error), and find the entry again after it, because the trace can delete it.
Test: src/tests/menu.zig: 20.tcl and 19.tcl.

## G9. Combobox with equal values (item 24)

File: src/ttk/combobox.zig. Both levels.

Script `24.tcl`:

```tcl
foreach vals {{b b a} {{} {} x}} {
ttk::combobox .c -values $vals; pack .c
T {.c current}; T {.c current 1}; T {.c current}; T {.c get}
T {.c current 0}; T {.c current}
.c current 1; .c set b; T {.c current}
.c set zz; T {.c current}; .c set b; T {.c current}
.c current 1; .c configure -values {q r b b}; T {.c current}
.c current 2; .c delete 0 end; .c insert 0 b; T {.c current}
destroy .c}
ttk::combobox .c -values {b b a}; pack .c; update; focus -force .c; update; .c current 1
foreach k {Down Down} {event generate .c <$k>; update; puts "open? [.c current]"; break}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  .c current -> -1
  .c current 1 -> 
< .c current -> 0
> .c current -> 1
  .c get -> b
  .c current 0 -> 
  .c current -> 0
< .c current -> 0
> .c current -> 1
  .c current -> -1
  .c current -> 0
  .c current -> 2
  .c current -> 2
  .c current -> 0
  .c current 1 -> 
< .c current -> 0
> .c current -> 1
  .c get -> 
  .c current 0 -> 
  .c current -> 0
  .c current -> -1
  .c current -> -1
  .c current -> -1
  .c current -> -1
  .c current -> 2
< open? 0
> open? 1
  END
== 9.1 DIFF (< ztk, > wish)
  .c current -> 
  .c current 1 -> 
< .c current -> 0
> .c current -> 1
  .c get -> b
  .c current 0 -> 
  .c current -> 0
< .c current -> 0
> .c current -> 1
  .c current -> 
  .c current -> 0
  .c current -> 2
  .c current -> 2
  .c current -> 0
  .c current 1 -> 
< .c current -> 0
> .c current -> 1
  .c get -> 
  .c current 0 -> 
  .c current -> 0
  .c current -> 
  .c current -> 
  .c current -> 
  .c current -> 
  .c current -> 2
< open? 0
> open? 1
  END
```

Script `24b.tcl`:

```tcl
ttk::combobox .c -values {b b a}; pack .c; update; focus -force .c; update
.c current 1; T {event generate .c <Down>}; update
if {[winfo exists .c.popdown.f.l]} {T {.c.popdown.f.l curselection}}
T {ttk::combobox::Unpost .c}; T {.c current}
set v b; .c configure -textvariable v; T {.c current}; .c current 1; T {.c current}; set v a; T {.c current}; set v b; T {.c current}
.c current 1; .c configure -values {x b b}; T {.c current}
.c current 1; .c configure -values {b}; T {.c current}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  event generate .c <Down> -> 
> .c.popdown.f.l curselection -> 1
  ttk::combobox::Unpost .c -> 
< .c current -> 0
< .c current -> 0
< .c current -> 0
> .c current -> 1
> .c current -> 1
> .c current -> 1
  .c current -> 2
  .c current -> 0
  .c current -> 1
  .c current -> 0
  END
== 9.1 DIFF (< ztk, > wish)
  event generate .c <Down> -> 
> .c.popdown.f.l curselection -> 1
  ttk::combobox::Unpost .c -> 
< .c current -> 0
< .c current -> 0
< .c current -> 0
> .c current -> 1
> .c current -> 1
> .c current -> 1
  .c current -> 2
  .c current -> 0
  .c current -> 1
  .c current -> 0
  END
```


Rule of wish: the index of the last `current N` stays as long as the value at that index is the text of the field. Else the first match counts.
Cause: currentIndex (:129) searches the text each time.
Fix: Data has `e_index` for the spinbox already (entry.zig:186, used at spinbox.zig:302). Set it in `current N` (:165) and in select (:403), and test it first in currentIndex. A search stores its result, also -1 for no match: in 24.tcl `current 1; set zz; current; set b; current` gives 0 in wish, not 1.
This also stops the wheel in a Tk theme at two equal values (25b).
Test: src/tests of the combobox: 24.tcl.

## G10. Validation of the ttk entries (items 15, 16)

File: src/widgets/entry.zig. Both levels. ttk::entry, ttk::spinbox, ttk::combobox. The classic entry is equal, apart from the time of bgerror (G14).

A script that edits the entry wins, and the outer edit is dropped. The usual use is a script that makes the text upper case (15b, the entry .f):

Script `15.tcl`:

```tcl
foreach c {ttk::entry ttk::spinbox ttk::combobox entry} {
puts "- $c"
$c .e
if {$c ne "ttk::combobox" || 1} {catch {.e configure -validate all -validatecommand {.e insert end Q; expr 1}}}
T {.e insert 0 abc}; T {.e get}; T {.e cget -validate}
T {.e insert end d}; T {.e get}
destroy .e
}
ttk::entry .f; .f insert 0 hello; .f configure -validate all -validatecommand {.f delete 0 end; expr 1}
T {.f delete 0 1}; T {.f get}; T {.f cget -validate}
set v 1; ttk::entry .g -textvariable v -validate all -validatecommand {set ::v changed; expr 1}
T {.g insert end 2}; T {.g get}; T {set v}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .e insert 0 abc -> 
< .e get -> abcQ
> .e insert 0 abc -> 1
> .e get -> Q
< .e insert end d -> 
< .e get -> abcQdQ
> .e insert end d -> 1
> .e get -> QQ
< .e insert 0 abc -> 
< .e get -> abcQ
> .e insert 0 abc -> 1
> .e get -> Q
< .e insert end d -> 
< .e get -> abcQdQ
> .e insert end d -> 1
> .e get -> QQ
< .e insert 0 abc -> 
< .e get -> abcQ
> .e insert 0 abc -> 1
> .e get -> Q
< .e insert end d -> 
< .e get -> abcQdQ
> .e insert end d -> 1
> .e get -> QQ
< .f delete 0 1 -> 
> .f delete 0 1 -> 1
< .g insert end 2 -> 
< .g get -> c2hanged
< set v -> c2hanged
> .g insert end 2 -> 1
> .g get -> changed
> set v -> changed
== 9.1 DIFF (< ztk, > wish)
< .e insert 0 abc -> 
< .e get -> abcQ
> .e insert 0 abc -> 1
> .e get -> Q
< .e insert end d -> 
< .e get -> abcQdQ
> .e insert end d -> 1
> .e get -> QQ
< .e insert 0 abc -> 
< .e get -> abcQ
> .e insert 0 abc -> 1
> .e get -> Q
< .e insert end d -> 
< .e get -> abcQdQ
> .e insert end d -> 1
> .e get -> QQ
< .e insert 0 abc -> 
< .e get -> abcQ
> .e insert 0 abc -> 1
> .e get -> Q
< .e insert end d -> 
< .e get -> abcQdQ
> .e insert end d -> 1
> .e get -> QQ
< .f delete 0 1 -> 
> .f delete 0 1 -> 1
[cut: the rest is in c2503/15.out]
(equal lines left out)
```

Script `15b.tcl`:

```tcl
ttk::entry .e -validate key -validatecommand {.e delete 0 end; .e insert 0 [string toupper %P]; expr 0}; pack .e; update; focus -force .e; update
foreach k {a b c} {event generate .e <Key-$k>; update; puts [.e get]}
ttk::entry .f -textvariable v -validate key -validatecommand {set ::v [string toupper %P]; expr 1}
.f insert end a; T {.f get}; .f insert end b; T {.f get}; .f delete 0 1; T {.f get}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  A
  AB
  ABC
< .f get -> aA
< .f get -> AAbB
< .f get -> BB
> .f get -> A
> .f get -> AB
> .f get -> B
  END
== 9.1 DIFF (< ztk, > wish)
  A
  AB
  ABC
< .f get -> aA
< .f get -> AAbB
< .f get -> BB
> .f get -> A
> .f get -> AB
> .f get -> B
  END
```

Script `15c.tcl`:

```tcl
foreach c {ttk::entry entry} {
$c .e; .e insert 0 hello; .e configure -validate key -validatecommand {.e delete 0 end; expr 1}
T {.e insert end WORLD}; T {.e get}; T {.e index insert}
.e delete 0 end; .e insert 0 hello; .e configure -validate key; T {.e delete 3 5}; T {.e get}; T {.e index insert}
destroy .e}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .e insert end WORLD -> 
< .e get -> WORLD
< .e index insert -> 5
< .e delete 3 5 -> 
> .e insert end WORLD -> 1
> .e get -> 
> .e index insert -> 0
> .e delete 3 5 -> 1
  .e get -> 
  .e index insert -> 0
  .e insert end WORLD -> 
  .e get -> 
  .e index insert -> 0
  .e delete 3 5 -> 
  .e get -> 
  .e index insert -> 0
  END
== 9.1 DIFF (< ztk, > wish)
< .e insert end WORLD -> 
< .e get -> WORLD
< .e index insert -> 5
< .e delete 3 5 -> 
> .e insert end WORLD -> 1
> .e get -> 
> .e index insert -> 0
> .e delete 3 5 -> 1
  .e get -> 
  .e index insert -> 0
  .e insert end WORLD -> 
  .e get -> 
  .e index insert -> 0
  .e delete 3 5 -> 
  .e get -> 
  .e index insert -> 0
  END
```


Cause: validateChange (:1230) returns .ok for the nested edit and does not note it, so the outer insertChars and deleteChars go on with an old index.
Fix: a flag in Data that a nested insertChars, deleteChars, or setText of a ttk entry sets while d.validating. After the script, with the flag on, return a code that drops the outer edit: no -invalidcommand, validation stays on, and no error.

Errors:

Script `16.tcl`:

```tcl
foreach c {ttk::entry ttk::spinbox ttk::combobox entry} {
puts "- $c"
$c .e -validate key -validatecommand {set x abc}
T {.e insert 0 a}; T {.e get}; T {.e cget -validate}; update
T {.e configure -validate key}; T {.e delete 0 end}; T {.e get}; T {.e cget -validate}; update
.e configure -validate all
T {.e validate}; update
.e configure -validate all -validatecommand {error boom}
T {.e insert 0 a}; T {.e get};T {.e cget -validate}; update; T {.e validate}; update
destroy .e
}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< BG expected boolean value but got "abc"
< .e insert 0 a -> 
> .e insert 0 a -> ERR expected boolean value but got "abc"
< BG expected boolean value but got "abc"
< .e insert 0 a -> 
> .e insert 0 a -> ERR expected boolean value but got "abc"
< BG expected boolean value but got "abc"
< .e insert 0 a -> 
> .e insert 0 a -> ERR expected boolean value but got "abc"
< BG expected boolean value but got "abc"
> BG expected boolean value but got "abc"
< BG expected boolean value but got "abc"
< BG boom
> BG expected boolean value but got "abc"
> BG boom
== 9.1 DIFF (< ztk, > wish)
< BG expected boolean value but got "abc"
< .e insert 0 a -> 
> .e insert 0 a -> ERR expected boolean value but got "abc"
< BG expected boolean value but got "abc"
< .e insert 0 a -> 
> .e insert 0 a -> ERR expected boolean value but got "abc"
< BG expected boolean value but got "abc"
< .e insert 0 a -> 
> .e insert 0 a -> ERR expected boolean value but got "abc"
< BG expected boolean value but got "abc"
> BG expected boolean value but got "abc"
< BG expected boolean value but got "abc"
< BG boom
> BG expected boolean value but got "abc"
> BG boom
(equal lines left out)
```

Script `16b.tcl`:

```tcl
foreach c {ttk::entry entry} {
$c .e; pack .e; update; focus -force .e; update
foreach s {{error boom} {set x abc}} {.e configure -validate key -validatecommand $s; puts "- $c $s"; event generate .e <Key-a>; puts gen; update; T {.e get}; T {.e cget -validate}}
.e configure -validate key -validatecommand {expr 0} -invalidcommand {error inv}; event generate .e <Key-a>; puts gen; update; T {.e cget -validate}
destroy .e}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  - ttk::entry error boom
  gen
> BG boom
  .e get -> 
  .e cget -validate -> none
  - ttk::entry set x abc
< BG expected boolean value but got "abc"
  gen
> BG expected boolean value but got "abc"
  .e get -> 
  .e cget -validate -> none
< BG inv
  gen
> BG inv
  .e cget -validate -> none
  - entry error boom
< BG boom
  gen
> BG boom
  .e get -> 
  .e cget -validate -> none
  - entry set x abc
< BG expected boolean value but got "abc"
  gen
> BG expected boolean value but got "abc"
  .e get -> 
  .e cget -validate -> none
< BG inv
  gen
> BG inv
  .e cget -validate -> none
  END
== 9.1 DIFF (< ztk, > wish)
  - ttk::entry error boom
  gen
> BG boom
  .e get -> 
  .e cget -validate -> none
  - ttk::entry set x abc
< BG expected boolean value but got "abc"
  gen
> BG expected boolean value but got "abc"
  .e get -> 
  .e cget -validate -> none
< BG inv
  gen
> BG inv
  .e cget -validate -> none
  - entry error boom
< BG boom
  gen
> BG boom
  .e get -> 
  .e cget -validate -> none
  - entry set x abc
< BG expected boolean value but got "abc"
  gen
> BG expected boolean value but got "abc"
  .e get -> 
  .e cget -validate -> none
< BG inv
  gen
> BG inv
  .e cget -validate -> none
  END
```


More than the report: (a) an error of -invalidcommand must be the error of `insert` or `delete` too (28.tcl). (b) For a typed key, ztk loses the error of `-validatecommand {error boom}`: there is no bgerror at all (16b).
Cause: :1261 reports a bad boolean with backgroundError. :1279 runs -invalidcommand with evalGlobal. cmdEntry .insert, .backspace, .delete, .paste do not look at d.var_failed.
Fix: in the ttk branch put the message in the result with failCode and set d.var_failed. The same with evalGlobalErr for -invalidcommand. In cmdEntry return error.TclError when d.var_failed is set, so the binding reports it.
Note: `insert` gives `1` in wish 8.6 and 9.1 when a validation ran. That is a leak of the script result. Do not copy it.
Test: src/tests/entry2.zig: 15, 15b, 15c, 16, 16b.

## G11. Listbox and its variable (item 5, and 27 part 1)

File: src/widgets/listbox.zig. Both levels.

Script `5.tcl`:

```tcl
set v {}
listbox .l -listvariable v; pack .l
trace add variable v write {apply {args {set ::v [lsort $::v]}}}
foreach x {c a b} {.l insert end $x}
T {set v}
T {.l get 0 end}
T {.l delete 0}
T {set v}
T {.l get 0 end}
update
T {.l get 0 end}
# a trace that sets a constant
set w {}
listbox .m -listvariable w; pack .m
trace add variable w write {apply {args {set ::w {p q}}}}
T {.m insert end z}
T {list $w [.m get 0 end] [.m size]}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  set v -> a b c
< .l get 0 end -> c a b
> .l get 0 end -> a b c
  .l delete 0 -> 
< set v -> a b
< .l get 0 end -> a b
< .l get 0 end -> a b
> set v -> b c
> .l get 0 end -> b c
> .l get 0 end -> b c
  .m insert end z -> 
< list $w [.m get 0 end] [.m size] -> {p q} z 1
> list $w [.m get 0 end] [.m size] -> {p q} {p q} 2
  END
== 9.1 DIFF (< ztk, > wish)
  set v -> a b c
< .l get 0 end -> c a b
> .l get 0 end -> a b c
  .l delete 0 -> 
< set v -> a b
< .l get 0 end -> a b
< .l get 0 end -> a b
> set v -> b c
> .l get 0 end -> b c
> .l get 0 end -> b c
  .m insert end z -> 
< list $w [.m get 0 end] [.m size] -> {p q} z 1
> list $w [.m get 0 end] [.m size] -> {p q} {p q} 2
  END
```

Script `5b.tcl`:

```tcl
set v {b a}; listbox .l -listvariable v; pack .l
trace add variable v write {apply {args {if {[llength $::v]>3} {set ::v [lrange $::v end-2 end]}}}}
foreach x {1 2 3 4} {.l insert end $x}; T {set v}; T {.l get 0 end}
listbox .m -listvariable w; set n 0; trace add variable w write {incr n; unset w; list}; T {.m insert end a}; T {info exists w}; T {.m get 0 end}
listbox .o -listvariable u; trace add variable u write {error no;list}; T {.o insert end a}; T {.o get 0 end}; T {set u}
listbox .p -listvariable y; trace add variable y write {set y "a \{b"; list}; T {.p insert end a}; T {.p get 0 end}; T {set y}
entry .e -textvariable z; trace add variable z write {set z [string toupper $z]; list}; .e insert 0 abc; T {.e get}; T {set z}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  set v -> 2 3 4
< .l get 0 end -> b a 1 2 3 4
> .l get 0 end -> 2 3 4
  .m insert end a -> 
< info exists w -> 0
> info exists w -> 1
  .m get 0 end -> a
  .o insert end a -> 
  .o get 0 end -> a
  set u -> a
  .p insert end a -> 
  .p get 0 end -> a
< set y -> a {b
> set y -> a
  .e get -> ABC
  set z -> ABC
  END
== 9.1 DIFF (< ztk, > wish)
  set v -> 2 3 4
< .l get 0 end -> b a 1 2 3 4
> .l get 0 end -> 2 3 4
  .m insert end a -> 
< info exists w -> 0
> info exists w -> 1
  .m get 0 end -> a
  .o insert end a -> 
  .o get 0 end -> a
  set u -> a
  .p insert end a -> 
  .p get 0 end -> a
< set y -> a {b
> set y -> a
  .e get -> ABC
  set z -> ABC
  END
```

Script `27a.tcl`:

```tcl
set v {a b}; listbox .l -listvariable v; trace add variable v write {puts "W $v";list}
T {.l delete 9}; T {.l delete 5 9}; T {.l delete 1 0}; T {.l delete 0 0}; T {.l insert end}; T {.l insert 0 z}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< W a b
  .l delete 9 -> 
< W a b
  .l delete 5 9 -> 
< W a b
  .l delete 1 0 -> 
  W b
  .l delete 0 0 -> 
> W b
  .l insert end -> 
  W z b
  .l insert 0 z -> 
  END
== 9.1 DIFF (< ztk, > wish)
< W a b
  .l delete 9 -> 
< W a b
  .l delete 5 9 -> 
< W a b
  .l delete 1 0 -> 
  W b
  .l delete 0 0 -> 
> W b
  .l insert end -> 
  W z b
  .l insert 0 z -> 
  END
```


Cause: writeTo (:529) sets d.writing, cmdListboxvar (:1356) drops each nested write, and nothing reads the variable after the write. The next edit then writes the old rows over the value of the trace. `delete` (:695) and `insert` with no item write with no change.
Fix: after varlink.write in writeTo, when the widget lives, read the variable. When it differs from the text that went out, loadVar, or write the rows back when it is not a list or is unset. entry.zig writeVar (:328) does the same. Call writeVarTk in `delete` only when a row goes. `insert` with no item is equal today.
Test: src/tests/listbox.zig: 5, 5b, 27a.

## G12. Listbox: Shift-click and Control-Shift-space need `extended` (item 26)

File: src/widgets/listbox.zig. Both levels. single, browse, and multiple.

Script `26.tcl`:

```tcl
foreach m {single browse extended multiple} {
 listbox .l -selectmode $m; pack .l; .l insert end a b c d e; bind .l <<ListboxSelect>> {puts "  EV [.l curselection]"}
 update; focus -force .l; update
 proc ck {i {mod {}}} {lassign [.l bbox $i] x y w h; event generate .l <${mod}ButtonPress-1> -x [expr {$x+2}] -y [expr {$y+4}]; event generate .l <${mod}ButtonRelease-1> -x [expr {$x+2}] -y [expr {$y+4}]; update; puts "$::m $mod$i [.l curselection] act [.l index active]"}
 ck 1; ck 3 Shift-; ck 0 Control-
 foreach k {Shift-Down Shift-Up Control-Down space Shift-space Control-Shift-space} {event generate .l <$k>; update; puts "$m $k [.l curselection] act [.l index active]"}
 destroy .l
}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
<   EV 3
< single Shift-3 3 act 3
< single Control-0 3 act 0
< single Shift-Down 3 act 0
< single Shift-Up 3 act 0
< single Control-Down 3 act 1
> single Shift-3 1 act 3
> single Control-0 1 act 0
> single Shift-Down 1 act 0
> single Shift-Up 1 act 0
> single Control-Down 1 act 1
<   EV 1
<   EV 3
< browse Shift-3 3 act 3
< browse Control-0 3 act 0
< browse Shift-Down 3 act 0
< browse Shift-Up 3 act 0
> browse Shift-3 1 act 3
> browse Control-0 1 act 0
> browse Shift-Down 1 act 0
> browse Shift-Up 1 act 0
<   EV 1
<   EV 1 3
< multiple Shift-3 1 3 act 3
< multiple Control-0 1 3 act 0
< multiple Shift-Down 1 3 act 0
< multiple Shift-Up 1 3 act 0
< multiple Control-Down 1 3 act 1
<   EV 3
< multiple space 3 act 1
<   EV 1 3
< multiple Shift-space 1 3 act 1
<   EV 3
< multiple Control-Shift-space 3 act 1
> multiple Shift-3 1 act 3
> multiple Control-0 1 act 0
> multiple Shift-Down 1 act 0
> multiple Shift-Up 1 act 0
> multiple Control-Down 1 act 1
>   EV 
> multiple space  act 1
>   EV 1
> multiple Shift-space 1 act 1
> multiple Control-Shift-space 1 act 1
== 9.1 DIFF (< ztk, > wish)
<   EV 3
< single Shift-3 3 act 3
< single Control-0 3 act 0
< single Shift-Down 3 act 0
< single Shift-Up 3 act 0
< single Control-Down 3 act 1
> single Shift-3 1 act 3
> single Control-0 1 act 0
> single Shift-Down 1 act 0
> single Shift-Up 1 act 0
> single Control-Down 1 act 1
<   EV 1
<   EV 3
< browse Shift-3 3 act 3
[cut: the rest is in c2503/26.out]
(equal lines left out)
```

Script `26b.tcl`:

```tcl
listbox .l -selectmode browse; pack .l; .l insert end a b c d e; bind .l <<ListboxSelect>> {puts "  EV [.l curselection]"}
update; focus -force .l; update
foreach m {browse single multiple} {.l configure -selectmode $m; .l selection clear 0 end; .l activate 2; puts $m
foreach k {Control-Shift-space Shift-Select} {event generate .l <$k>; update; puts "$k [.l curselection]"}}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  browse
<   EV 2
< Control-Shift-space 2
<   EV 2
< Shift-Select 2
> Control-Shift-space 
> Shift-Select 
  single
<   EV 2
< Control-Shift-space 2
<   EV 2
< Shift-Select 2
> Control-Shift-space 
> Shift-Select 
  multiple
<   EV 2
< Control-Shift-space 2
<   EV 
> Control-Shift-space 
  Shift-Select 
  END
== 9.1 DIFF (< ztk, > wish)
  browse
<   EV 2
< Control-Shift-space 2
<   EV 2
< Shift-Select 2
> Control-Shift-space 
> Shift-Select 
  single
<   EV 2
< Control-Shift-space 2
<   EV 2
< Shift-Select 2
> Control-Shift-space 
> Shift-Select 
  multiple
<   EV 2
< Control-Shift-space 2
<   EV 
> Control-Shift-space 
  Shift-Select 
  END
```


Cause: beginExtend (:1186) falls to beginSelect in each mode. The same path serves Control-Shift-space and Shift-Select.
Fix: `if (mode(w) != .extended) return;`. Shift-click still activates the row in both (`act` is equal).
Test: src/tests/listbox.zig: 26.tcl for the 4 modes.

## G13. ttk::treeview data (items 10, 11, and `see` of 27)

Files: src/ttk/treeview.zig.

`-columns` that breaks `-displaycolumns`, both levels:

Script `10.tcl`:

```tcl
ttk::treeview .t -columns {x y z} -displaycolumns {z x}; pack .t; update
T {.t configure -columns {x}}
T {.t cget -columns}
T {.t cget -displaycolumns}
T {.t column z}
T {.t configure -columns {x} -displaycolumns {x}}
T {.t cget -columns}
ttk::treeview .u -columns {x y z} -displaycolumns {2 0}
T {.u configure -columns {x}}
T {.u cget -columns}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .t configure -columns {x} -> 
< .t cget -columns -> x
> .t configure -columns {x} -> ERR Invalid column index z
> .t cget -columns -> x y z
  .t cget -displaycolumns -> z x
  .t column z -> ERR Invalid column index z
  .t configure -columns {x} -displaycolumns {x} -> 
  .t cget -columns -> x
< .u configure -columns {x} -> 
< .u cget -columns -> x
> .u configure -columns {x} -> ERR Column index 2 out of bounds
> .u cget -columns -> x y z
  END
== 9.1 DIFF (< ztk, > wish)
< .t configure -columns {x} -> 
< .t cget -columns -> x
> .t configure -columns {x} -> ERR Invalid column index "z"
> .t cget -columns -> x y z
  .t cget -displaycolumns -> z x
  .t column z -> ERR Invalid column index "z"
  .t configure -columns {x} -displaycolumns {x} -> 
  .t cget -columns -> x
< .u configure -columns {x} -> 
< .u cget -columns -> x
> .u configure -columns {x} -> ERR Column index "2" out of bounds
> .u cget -columns -> x y z
  END
```


Cause: :490 calls setDisplay with strict=false, after the columns are replaced.
Fix: check the display list against the new ids before `d.cols` changes, and give the error of badColumn. With both options in one call the new -displaycolumns counts, so check that text. The option must also go back: here ztk keeps the old text after an error of -displaycolumns (10b), so use the same way. An unset column number is the other message (`Column index 2 out of bounds`).

`move` in the same parent, 8.6 only:

Script `11.tcl`:

```tcl
proc mk {} {destroy .t; ttk::treeview .t; foreach i {a b c d e} {.t insert {} end -id $i}}
foreach {it ix} {a 0 a 1 a 2 a 3 a 4 a end b 3 c 0 c 2 c 3 c 1 e 1 e 4 a 9} {mk; .t move $it {} $ix; puts "$it $ix: [.t children {}]"}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  a 0: a b c d e
< a 1: a b c d e
< a 2: b a c d e
< a 3: b c a d e
< a 4: b c d a e
> a 1: b a c d e
> a 2: b c a d e
> a 3: b c d a e
> a 4: b c d e a
  a end: b c d e a
< b 3: a c b d e
> b 3: a c d b e
  c 0: c a b d e
  c 2: a b c d e
< c 3: a b c d e
> c 3: a b d c e
  c 1: a c b d e
  e 1: a e b c d
  e 4: a b c d e
  a 9: b c d e a
  END
== 9.1 SAME
a 0: a b c d e
a 1: a b c d e
a 2: b a c d e
a 3: b c a d e
a 4: b c d a e
a end: b c d e a
b 3: a c b d e
c 0: c a b d e
c 2: a b c d e
c 3: a b c d e
c 1: a c b d e
e 1: a e b c d
e 4: a b c d e
a 9: b c d e a
END
```


Rule of wish 8.6: the item goes out first, and then INDEX counts in the list without it. 9.1 is equal.
Cause: :1519 subtracts 1 at both levels. Fix: only `if (it.tcl9())`, and clamp to the shorter list.

`see` under a detached item, 9.1 only, low:

Script `27d.tcl`:

```tcl
ttk::treeview .t -height 4; pack .t
.t insert {} end -id p; .t insert p end -id q; .t insert q end -id r
.t detach p; update
T {.t see r}; T {.t item p -open}; T {.t item q -open}
.t move p {} 0; T {.t see r}; T {.t item p -open}; T {.t item q -open}
```

Outputs:

```
== 8.6 SAME
.t see r -> 
.t item p -open -> 1
.t item q -open -> 1
.t see r -> 
.t item p -open -> 1
.t item q -open -> 1
END
== 9.1 DIFF (< ztk, > wish)
  .t see r -> 
< .t item p -open -> 1
< .t item q -open -> 1
> .t item p -open -> 0
> .t item q -open -> 0
  .t see r -> 
  .t item p -open -> 1
  .t item q -open -> 1
  END
```

Script `27f.tcl`:

```tcl
ttk::treeview .t -height 4; pack .t
.t insert {} end -id p; .t insert p end -id q; .t insert q end -id r; .t item p -open 0
T {.t see r}; T {list [.t item p -open] [.t item q -open]}
.t item p -open 0; .t item q -open 0; .t detach q; T {.t see r}; T {list [.t item p -open] [.t item q -open]}
```

Outputs:

```
== 8.6 SAME
.t see r -> 
list [.t item p -open] [.t item q -open] -> 1 1
.t see r -> 
list [.t item p -open] [.t item q -open] -> 0 1
END
== 9.1 DIFF (< ztk, > wish)
  .t see r -> 
  list [.t item p -open] [.t item q -open] -> 1 1
  .t see r -> 
< list [.t item p -open] [.t item q -open] -> 0 1
> list [.t item p -open] [.t item q -open] -> 0 0
  END
```


Cause: see() (:1822) opens the parents before the test for a row. Fix: at 9.1 return when a parent is detached.
Test: src/tests/treeview.zig at each level.

## G14. bgerror of a validation comes later (item 28)

Files: src/widgets/entry.zig, src/app.zig. Both levels. Classic entry and spinbox (the ttk classes give an error, G10).

Script `28.tcl`:

```tcl
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
puts "- $c"
$c .e -validate key -validatecommand {error boom}
puts before; catch {.e insert 0 a} r; puts "after $r"; update idletasks; puts idle; update; puts upd
$c .f -validate key -validatecommand {expr 0} -invalidcommand {error inv}
puts before; catch {.f insert 0 a} r; puts "after $r"; update idletasks; puts idle; update; puts upd
$c .g -validate key -validatecommand {set z notbool}
puts before; catch {.g insert 0 a} r; puts "after $r"; update idletasks; puts idle; update; puts upd
destroy .e .f .g
}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< BG boom
> BG boom
< BG inv
> BG inv
< BG expected boolean value but got "notbool"
> BG expected boolean value but got "notbool"
< BG boom
> BG boom
< BG inv
> BG inv
< BG expected boolean value but got "notbool"
> BG expected boolean value but got "notbool"
< BG inv
< after 
> after inv
< BG expected boolean value but got "notbool"
< after 
> after expected boolean value but got "notbool"
< BG inv
< after 
> after inv
< BG expected boolean value but got "notbool"
< after 
> after expected boolean value but got "notbool"
< BG inv
< after 
> after inv
< BG expected boolean value but got "notbool"
< after 
> after expected boolean value but got "notbool"
== 9.1 DIFF (< ztk, > wish)
< BG boom
> BG boom
< BG inv
> BG inv
< BG expected boolean value but got "notbool"
> BG expected boolean value but got "notbool"
< BG boom
> BG boom
< BG inv
> BG inv
< BG expected boolean value but got "notbool"
> BG expected boolean value but got "notbool"
< BG inv
< after 
> after inv
< BG expected boolean value but got "notbool"
< after 
> after expected boolean value but got "notbool"
< BG inv
< after 
> after inv
< BG expected boolean value but got "notbool"
< after 
> after expected boolean value but got "notbool"
< BG inv
< after 
> after inv
< BG expected boolean value but got "notbool"
[cut: the rest is in c2503/28.out]
(equal lines left out)
```


Cause: evalGlobal (:1168) and :1272 call app.backgroundError, which runs `bgerror` at once inside `insert`.
Fix: keep the message and the options, and call reportBackground in a native idle callback (loop.addNativeIdle), in order. Do it for the validation only: other callers run in the event loop already. Do it after G10.
Risk: a bgerror that opens a dialog inside `insert` is the real cost of today's order. A script that reads its error list right after `insert` in a test of ztk (src/tests/entry2.zig:57) needs an `update`.
Test: 28.tcl.

## G15. Notebook indexes and messages at 9.1, and -compound (items 30, and `end-1` of 27)

File: src/ttk/notebook.zig. 9.1, and -compound at both levels.

Script `27e.tcl`:

```tcl
ttk::notebook .n; foreach i {a b} {.n add [frame .n.$i] -text $i}
foreach x {end end-1 end-2 0+1 1-1 current current+1 end+1 5} {T ".n index $x"}
T {.n tab end-1 -text}
T {.n insert end-1 .n.a}; T {.n tabs}
```

Outputs:

```
== 8.6 SAME
.n index end -> 2
.n index end-1 -> ERR Invalid slave specification end-1
.n index end-2 -> ERR Invalid slave specification end-2
.n index 0+1 -> ERR Invalid slave specification 0+1
.n index 1-1 -> ERR Invalid slave specification 1-1
.n index current -> 0
.n index current+1 -> ERR Invalid slave specification current+1
.n index end+1 -> ERR Invalid slave specification end+1
.n index 5 -> ERR Slave index 5 out of bounds
.n tab end-1 -text -> ERR Invalid slave specification end-1
.n insert end-1 .n.a -> ERR Invalid slave specification end-1
.n tabs -> .n.a .n.b
END
== 9.1 DIFF (< ztk, > wish)
  .n index end -> 2
< .n index end-1 -> 0
< .n index end-2 -> ERR Managed window index "end-2" out of bounds
> .n index end-1 -> 1
> .n index end-2 -> 0
  .n index 0+1 -> 1
  .n index 1-1 -> 0
  .n index current -> 0
  .n index current+1 -> ERR Invalid managed window specification current+1
  .n index end+1 -> ERR Managed window index "end+1" out of bounds
  .n index 5 -> ERR Managed window index "5" out of bounds
< .n tab end-1 -text -> a
> .n tab end-1 -text -> b
  .n insert end-1 .n.a -> 
  .n tabs -> .n.a .n.b
  END
```

Script `30b.tcl`:

```tcl
ttk::notebook .n; foreach i {a b} {.n add [frame .n.$i] -text $i}
foreach ix {1 2 3 end end-1 end+1 current -1 2+0} {foreach s {index select "tab" "forget"} {if {$s eq "forget" && $ix in {1 end-1 current}} continue; T ".n $s $ix"}}
T {.n insert 2 .n.a}; T {.n insert 3 .n.a}; T {.n insert end .n.a}; T {.n tabs}
T {.n insert 2 [frame .n.c]}; T {.n tabs}
T {.n insert 4 [frame .n.d]}; T {.n tabs}
```

Outputs:

```
== 8.6 SAME
== 9.1 DIFF (< ztk, > wish)
< .n tab 1 -> -padding 0 -sticky nsew -state normal -text b -image {} -compound {} -underline -1
< .n index 2 -> ERR Managed window index "2" out of bounds
< .n select 2 -> ERR Managed window index "2" out of bounds
< .n tab 2 -> ERR Managed window index "2" out of bounds
< .n forget 2 -> ERR Managed window index "2" out of bounds
> .n tab 1 -> -padding 0 -sticky nsew -state normal -text b -image {} -compound {} -underline {}
> .n index 2 -> 2
> .n select 2 -> ERR Tab index "2" out of bounds
> .n tab 2 -> ERR Tab index "2" out of bounds
> .n forget 2 -> ERR Tab index "2" out of bounds
< .n select end -> ERR Invalid managed window specification end
< .n tab end -> ERR Invalid managed window specification end
< .n forget end -> ERR Invalid managed window specification end
< .n index end-1 -> 0
> .n select end -> ERR Tab index "end" out of bounds
> .n tab end -> ERR Tab index "end" out of bounds
> .n forget end -> ERR Tab index "end" out of bounds
> .n index end-1 -> 1
< .n tab end-1 -> -padding 0 -sticky nsew -state normal -text a -image {} -compound {} -underline -1
> .n tab end-1 -> -padding 0 -sticky nsew -state normal -text b -image {} -compound {} -underline {}
< .n index current -> 0
> .n index current -> 1
< .n tab current -> -padding 0 -sticky nsew -state normal -text a -image {} -compound {} -underline -1
> .n tab current -> -padding 0 -sticky nsew -state normal -text b -image {} -compound {} -underline {}
< .n index 2+0 -> ERR Managed window index "2+0" out of bounds
< .n select 2+0 -> ERR Managed window index "2+0" out of bounds
< .n tab 2+0 -> ERR Managed window index "2+0" out of bounds
< .n forget 2+0 -> ERR Managed window index "2+0" out of bounds
> .n index 2+0 -> 2
> .n select 2+0 -> ERR Tab index "2+0" out of bounds
> .n tab 2+0 -> ERR Tab index "2+0" out of bounds
> .n forget 2+0 -> ERR Tab index "2+0" out of bounds
< .n insert 2 [frame .n.c] -> ERR Managed window index "2" out of bounds
< .n tabs -> .n.b .n.a
> .n insert 2 [frame .n.c] -> 
> .n tabs -> .n.b .n.a .n.c
< .n tabs -> .n.b .n.a
> .n tabs -> .n.b .n.a .n.c
(equal lines left out)
```

Script `30.tcl`:

```tcl
ttk::notebook .n
T {.n index 0}; T {.n index end}; T {.n select 0}; T {.n tab 0}; T {.n forget 0}; T {.n hide 0}; T {.n insert 3 .n.a}; T {.n tab end}; T {.n select end}
.n add [frame .n.a]; T {.n tab .n.a -state bad}; T {.n tab 0 -sticky q}; T {.n tab 0 -compound q}; T {.n tab 0 -state {}}; T {.n tab 1 -text}; T {.n index 1}; T {.n forget 1}; T {.n select 1}; T {.n select end}; T {.n insert 5 .n.a}; T {.n insert 0 .n.zz}; T {.n tab bogus}; T {.n add .n.a -state bad}; T {.n tab -1}
ttk::button .b; T {.b configure -state bad}; T {.b configure -default bad}; label .l; T {.l configure -state bad}; entry .e; T {.e configure -state bad}; button .q; T {.q configure -state bad}
menu .m; T {.m add command -state bad}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .n tab 0 -compound q -> 
< .n tab 0 -state {} -> ERR bad state "": must be normal, disabled, or hidden
> .n tab 0 -compound q -> ERR bad compound "q": must be none, text, image, center, top, bottom, left, or right
> .n tab 0 -state {} -> ERR ambiguous state "": must be normal, disabled, or hidden
== 9.1 DIFF (< ztk, > wish)
< .n index 0 -> ERR Managed window index "0" out of bounds
> .n index 0 -> 0
< .n select 0 -> ERR Managed window index "0" out of bounds
< .n tab 0 -> ERR Managed window index "0" out of bounds
< .n forget 0 -> ERR Managed window index "0" out of bounds
< .n hide 0 -> ERR Managed window index "0" out of bounds
< .n insert 3 .n.a -> ERR Managed window index "3" out of bounds
< .n tab end -> ERR Invalid managed window specification end
< .n select end -> ERR Invalid managed window specification end
< .n tab .n.a -state bad -> ERR bad state "bad": must be normal, disabled, or hidden
> .n select 0 -> ERR Tab index "0" out of bounds
> .n tab 0 -> ERR Tab index "0" out of bounds
> .n forget 0 -> ERR Tab index "0" out of bounds
> .n hide 0 -> ERR Tab index "0" out of bounds
> .n insert 3 .n.a -> ERR bad window path name ".n.a"
> .n tab end -> ERR Tab index "end" out of bounds
> .n select end -> ERR Tab index "end" out of bounds
> .n tab .n.a -state bad -> ERR bad state "bad": must be disabled, hidden, or normal
< .n tab 0 -compound q -> 
< .n tab 0 -state {} -> ERR bad state "": must be normal, disabled, or hidden
< .n tab 1 -text -> ERR Managed window index "1" out of bounds
< .n index 1 -> ERR Managed window index "1" out of bounds
< .n forget 1 -> ERR Managed window index "1" out of bounds
< .n select 1 -> ERR Managed window index "1" out of bounds
< .n select end -> ERR Invalid managed window specification end
> .n tab 0 -compound q -> ERR bad compound "q": must be none, text, image, center, top, bottom, left, right, or ""
> .n tab 0 -state {} -> ERR ambiguous state "": must be disabled, hidden, or normal
> .n tab 1 -text -> ERR Tab index "1" out of bounds
> .n index 1 -> 1
> .n forget 1 -> ERR Tab index "1" out of bounds
> .n select 1 -> ERR Tab index "1" out of bounds
> .n select end -> ERR Tab index "end" out of bounds
< .n add .n.a -state bad -> ERR bad state "bad": must be normal, disabled, or hidden
> .n add .n.a -state bad -> ERR bad state "bad": must be disabled, hidden, or normal
(equal lines left out)
```


The report is partly wrong: `Tab index "X" out of bounds` comes only when X is the count (`0` of 0, `2` of 2, `2+0`, `end`) and the subcommand needs a tab. Past that, and below 0, it stays `Managed window index "X" out of bounds`. `index X` with X the count is the count, with no error. `insert N` with N the count adds a NEW page there; for a page of the notebook it stays an error. So `insert 0` into an empty notebook works at 9.1 and fails in ztk (22b): that is a wrong result and the main reason for this group.
Cause: contentIndex (:811) gives managedIndex9 `len - 1` as the end, refuses `i == len`, and parseTabOpts (:893) has one message for both levels. `-compound` has no check.
Fix: end = len at 9.1; let `len` through for `index` and for `insert` of a new page; tabNotFound (:1366) for the rest. The state words `disabled, hidden, or normal` at 9.1, and `ambiguous` for an empty state at both. Check -compound, with `or ""` at 9.1. Also `-underline` at 9.1 is `{}` by default and takes `end-1`; this is a new difference.
Test: src/tests/notebook.zig at 9.1.

## G16. Pack takes a page of a notebook (item 23)

Files: src/ttk/notebook.zig, src/pack.zig, src/grid.zig. Both levels. Low.

Script `23.tcl`:

```tcl
ttk::notebook .n; pack .n; foreach i {a b} {.n add [frame .n.$i -width 50 -height 50] -text $i}; update
T {pack .n.a}; T {.n tabs}; T {winfo manager .n.a}; T {.n select}; update; T {winfo ismapped .n.a}
T {grid .n.b}; T {.n tabs}
ttk::notebook .o; frame .o.z; .o add .o.z; T {place .o.z -x 0}; T {.o tabs}; T {winfo manager .o.z}
ttk::panedwindow .p; pack .p; .p add [frame .p.a]; T {pack .p.a}; T {.p panes}
panedwindow .q; pack .q; .q add [frame .q.a]; T {pack .q.a}; T {.q panes}
frame .f1; frame .f1.x; pack .f1.x; T {grid .f1.x}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< pack .n.a -> ERR cannot use geometry manager pack inside .n which already has slaves managed by notebook
> pack .n.a -> 
  .n tabs -> .n.b
< winfo manager .n.a -> 
> winfo manager .n.a -> pack
  .n select -> .n.b
< winfo ismapped .n.a -> 0
< grid .n.b -> 
> winfo ismapped .n.a -> 1
> grid .n.b -> ERR cannot use geometry manager grid inside .n which already has slaves managed by pack
  .n tabs -> 
  place .o.z -x 0 -> 
  .o tabs -> 
  winfo manager .o.z -> place
  pack .p.a -> 
  .p panes -> 
  pack .q.a -> 
  .q panes -> 
  grid .f1.x -> 
  END
== 9.1 DIFF (< ztk, > wish)
< pack .n.a -> ERR cannot use geometry manager "pack" inside ".n": notebook is already managing its content windows
> pack .n.a -> 
  .n tabs -> .n.b
< winfo manager .n.a -> 
> winfo manager .n.a -> pack
  .n select -> .n.b
< winfo ismapped .n.a -> 0
< grid .n.b -> 
> winfo ismapped .n.a -> 1
> grid .n.b -> ERR cannot use geometry manager "grid" inside ".n": pack is already managing its content windows
  .n tabs -> 
  place .o.z -x 0 -> 
  .o tabs -> 
  winfo manager .o.z -> place
  pack .p.a -> 
  .p panes -> 
  pack .q.a -> 
  .q panes -> 
  grid .f1.x -> 
  END
```

Script `23b.tcl`:

```tcl
frame .f; frame .f.x; ttk::notebook .n; pack .n; .n add [frame .n.a]; .n add [frame .n.b]
T {pack .n.a -in .n}; T {winfo manager .n.a}; T {.n tabs}
frame .g; frame .g.x; grid .g.x; T {pack .g.x}; T {winfo manager .g.x}
frame .h; frame .h.x; frame .h.y; pack .h.x .h.y; T {grid .h.x}; T {winfo manager .h.x}
ttk::notebook .z; .z add [frame .z.a]; T {pack .z.a}; T {.z add .z.a}; T {.z tabs}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< pack .n.a -in .n -> ERR cannot use geometry manager pack inside .n which already has slaves managed by notebook
< winfo manager .n.a -> 
> pack .n.a -in .n -> 
> winfo manager .n.a -> pack
  .n tabs -> .n.b
  pack .g.x -> 
  winfo manager .g.x -> pack
  grid .h.x -> ERR cannot use geometry manager grid inside .h which already has slaves managed by pack
  winfo manager .h.x -> 
  pack .z.a -> 
< .z add .z.a -> ERR can't add .z.a as slave of .z
< .z tabs -> 
> .z add .z.a -> 
> .z tabs -> .z.a
  END
== 9.1 DIFF (< ztk, > wish)
< pack .n.a -in .n -> ERR cannot use geometry manager "pack" inside ".n": notebook is already managing its content windows
< winfo manager .n.a -> 
> pack .n.a -in .n -> 
> winfo manager .n.a -> pack
  .n tabs -> .n.b
  pack .g.x -> 
  winfo manager .g.x -> pack
  grid .h.x -> ERR cannot use geometry manager "grid" inside ".h": pack is already managing its content windows
  winfo manager .h.x -> 
  pack .z.a -> 
< .z add .z.a -> ERR cannot add ".z.a" as content of ".z"
< .z tabs -> 
> .z add .z.a -> 
> .z tabs -> .z.a
  END
```


Cause: the page leaves the notebook, and then claim() finds the other pages in the notebook and gives the error. So ztk loses the page and also gives an error. A panedwindow is equal.
Fix, least: do the claim before the forget, so an error changes nothing. Fix as wish: `contentOf` of a notebook does not count for claim (a flag in layout.Manager), and `add` lets the old manager go first, as widgets/paned.zig:602 does. The second one also gives `.z add .z.a` after `pack .z.a` (23b), which fails today for a page that wants to come back. That is the case a user can meet.
Do it with item 1 of the report: the same line, notebook.zig:964.
Test: src/tests/notebook.zig: 23b.

## G17. Recursive cascade at 9.1 (item 21)

File: src/widgets/menu.zig. 9.1 only. 8.6 is equal.

Script `21.tcl`:

```tcl
menu .m -tearoff 0; menu .m.s -tearoff 0
T {.m add cascade -label x -menu .m}; T {.m index end}
.m add cascade -label s -menu .m.s; T {.m.s add cascade -label back -menu .m}; T {.m.s index end}
menu .k -tearoff 0; .k add command -label a
T {.k entryconfigure 0 -label b}; .k add cascade -label c; T {.k entryconfigure 1 -menu .k}; T {.k entrycget 1 -menu}
foreach ix {none active bogus {} -1 last} {T [list .k insert $ix command -label q$ix]; T {.k index end}}
T {.k delete none}; T {.k entrycget none -label}; T {.k entrycget active -label}; T {.k type active}
menu .p; .p add cascade -label z -menu .p.q; T {menu .p.q}; T {.p.q add cascade -label z -menu .p}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .k insert none command -label qnone -> 
< .k index end -> 2
< .k insert active command -label qactive -> 
< .k index end -> 3
> .k insert none command -label qnone -> ERR bad index "none"
> .k index end -> 1
> .k insert active command -label qactive -> ERR bad index "active"
> .k index end -> 1
< .k index end -> 3
< .k insert {} command -label q -> 
< .k index end -> 4
> .k index end -> 1
> .k insert {} command -label q -> ERR bad index ""
> .k index end -> 1
< .k index end -> 4
> .k index end -> 1
< .k index end -> 5
> .k index end -> 2
== 9.1 DIFF (< ztk, > wish)
< .m add cascade -label x -menu .m -> e001
< .m index end -> 0
< .m.s add cascade -label back -menu .m -> e001
< .m.s index end -> 0
> .m add cascade -label x -menu .m -> ERR cannot add recursive cascade menu ".m"
> .m index end -> 
> .m.s add cascade -label back -menu .m -> ERR cannot add recursive cascade menu ".m"
> .m.s index end -> 
< .k entryconfigure 1 -menu .k -> 
< .k entrycget 1 -menu -> .k
< .k insert none command -label qnone -> e003
< .k index end -> 2
< .k insert active command -label qactive -> e004
< .k index end -> 3
> .k entryconfigure 1 -menu .k -> ERR cannot add recursive cascade menu ".k"
> .k entrycget 1 -menu -> 
> .k insert none command -label qnone -> ERR bad menu entry index "none"
> .k index end -> 1
> .k insert active command -label qactive -> ERR bad menu entry index "active"
> .k index end -> 1
< .k index end -> 3
< .k insert {} command -label q -> e005
< .k index end -> 4
> .k index end -> 1
> .k insert {} command -label q -> ERR bad menu entry index ""
> .k index end -> 1
< .k index end -> 4
< .k insert last command -label qlast -> e006
< .k index end -> 5
> .k index end -> 1
> .k insert last command -label qlast -> e003
> .k index end -> 2
< .p.q add cascade -label z -menu .p -> e001
> .p.q add cascade -label z -menu .p -> ERR cannot add recursive cascade menu ".p"
(equal lines left out)
```

Script `21b.tcl`:

```tcl
menu .a -tearoff 0; menu .b -tearoff 0; menu .c -tearoff 0
T {.a add cascade -menu .b}; T {.b add cascade -menu .c}; T {.c add cascade -menu .a}; T {.c index end}
T {.c add cascade -menu .c}; T {.c insert 0 cascade -menu .b}
menu .d -tearoff 0; T {.d add cascade -menu .late}; T {menu .late -tearoff 0}; T {.late add cascade -menu .d}
T {.late add command -label ok}
```

Outputs:

```
== 8.6 SAME
.a add cascade -menu .b -> 
.b add cascade -menu .c -> 
.c add cascade -menu .a -> 
.c index end -> 0
.c add cascade -menu .c -> 
.c insert 0 cascade -menu .b -> 
.d add cascade -menu .late -> 
menu .late -tearoff 0 -> .late
.late add cascade -menu .d -> 
.late add command -label ok -> 
END
== 9.1 DIFF (< ztk, > wish)
  .a add cascade -menu .b -> e001
  .b add cascade -menu .c -> e001
< .c add cascade -menu .a -> e001
< .c index end -> 0
< .c add cascade -menu .c -> e002
< .c insert 0 cascade -menu .b -> e003
> .c add cascade -menu .a -> ERR cannot add recursive cascade menu ".a"
> .c index end -> 
> .c add cascade -menu .c -> ERR cannot add recursive cascade menu ".c"
> .c insert 0 cascade -menu .b -> ERR cannot add recursive cascade menu ".b"
  .d add cascade -menu .late -> e001
  menu .late -tearoff 0 -> .late
< .late add cascade -menu .d -> e001
< .late add command -label ok -> e002
> .late add cascade -menu .d -> ERR cannot add recursive cascade menu ".d"
> .late add command -label ok -> e001
  END
```


wish refuses each cycle, not only a menu in itself: a > b > c > a, and a menu that comes later. menudraw.zig:209 has this error at the post only.
Fix: in configureEntry (the check loop of G8), at 9.1, walk the cascades from the new -menu by path. Stop at a visited menu. Give the error when the walk reaches this menu or its master. Take topOf() for clones. Do it with item 4 (the hang), which needs the same walk.
Test: src/tests/menu.zig: 21b.

## G18. Trace error of `current` (item 31)

File: src/ttk/combobox.zig. Both levels. Low.

Script `31.tcl`:

```tcl
ttk::combobox .c -values {a b c} -textvariable v; pack .c
trace add variable v write {error boom; list}
T {.c current 1}; T {.c get}; T {set v}; T {.c current}; update
T {.c set c}; T {.c get}; T {set v}; update
T {.c insert end q}; T {.c get}; update
ttk::entry .e -textvariable w; trace add variable w write {error bam;list}
T {.e insert 0 a}; T {.e get}; update
ttk::spinbox .s -textvariable s -from 0 -to 9; trace add variable s write {error sam;list}; T {.s set 4}; T {.s get}; update
entry .k -textvariable k; trace add variable k write {error kam;list}; T {.k insert 0 a}; T {.k get}; update
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .c current 1 -> 
> .c current 1 -> ERR can't set "v": boom
  .c get -> b
  set v -> b
  .c current -> 1
< .c set c -> 
> .c set c -> can't set "v": boom
  .c get -> c
  set v -> c
  .c insert end q -> ERR can't set "v": boom
  .c get -> cq
  .e insert 0 a -> ERR can't set "w": bam
  .e get -> a
< .s set 4 -> 
> .s set 4 -> can't set "s": sam
  .s get -> 4
  .k insert 0 a -> ERR can't set "k": kam
  .k get -> a
  END
== 9.1 DIFF (< ztk, > wish)
< .c current 1 -> 
> .c current 1 -> ERR can't set "v": boom
  .c get -> b
  set v -> b
  .c current -> 1
< .c set c -> 
> .c set c -> can't set "v": boom
  .c get -> c
  set v -> c
  .c insert end q -> ERR can't set "v": boom
  .c get -> cq
  .e insert 0 a -> ERR can't set "w": bam
  .e get -> a
< .s set 4 -> 
> .s set 4 -> can't set "s": sam
  .s get -> 4
  .k insert 0 a -> ERR can't set "k": kam
  .k get -> a
  END
```


Fix: at :165, `d.var_failed = false`, valueChanged, and return error.TclError when it is set, as spinbox.zig does. `set` stays: wish gives the message as a normal result, with no error. Do not copy that.
Test: 31.tcl.

## G19. Small entry differences (rest of item 27)

File: src/widgets/entry.zig. Both levels. Low.

Script `27b.tcl`:

```tcl
ttk::entry .e; .e insert 0 hello; ttk::combobox .c; ttk::spinbox .s; entry .k
foreach w {.e .c .s .k} {T "$w index anchor"; T "$w index bogus"; T "$w icursor anchor"; T "$w index an"; T "$w selection range anchor end"}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .e index anchor -> 0
> .e index anchor -> ERR bad entry index "anchor"
  .e index bogus -> ERR bad entry index "bogus"
< .e icursor anchor -> 
> .e icursor anchor -> ERR bad entry index "anchor"
  .e index an -> ERR bad entry index "an"
< .e selection range anchor end -> 
< .c index anchor -> 0
> .e selection range anchor end -> ERR bad entry index "anchor"
> .c index anchor -> ERR bad entry index "anchor"
  .c index bogus -> ERR bad entry index "bogus"
< .c icursor anchor -> 
> .c icursor anchor -> ERR bad entry index "anchor"
  .c index an -> ERR bad entry index "an"
< .c selection range anchor end -> 
< .s index anchor -> 0
> .c selection range anchor end -> ERR bad entry index "anchor"
> .s index anchor -> ERR bad entry index "anchor"
  .s index bogus -> ERR bad entry index "bogus"
< .s icursor anchor -> 
> .s icursor anchor -> ERR bad entry index "anchor"
  .s index an -> ERR bad entry index "an"
< .s selection range anchor end -> 
> .s selection range anchor end -> ERR bad entry index "anchor"
  .k index anchor -> 0
  .k index bogus -> ERR bad entry index "bogus"
  .k icursor anchor -> 
< .k index an -> ERR bad entry index "an"
> .k index an -> 0
  .k selection range anchor end -> 
  END
== 9.1 DIFF (< ztk, > wish)
< .e index anchor -> 0
> .e index anchor -> ERR bad entry index "anchor"
  .e index bogus -> ERR bad entry index "bogus"
< .e icursor anchor -> 
> .e icursor anchor -> ERR bad entry index "anchor"
  .e index an -> ERR bad entry index "an"
< .e selection range anchor end -> 
< .c index anchor -> 0
> .e selection range anchor end -> ERR bad entry index "anchor"
> .c index anchor -> ERR bad entry index "anchor"
  .c index bogus -> ERR bad entry index "bogus"
< .c icursor anchor -> 
> .c icursor anchor -> ERR bad entry index "anchor"
  .c index an -> ERR bad entry index "an"
< .c selection range anchor end -> 
< .s index anchor -> 0
> .c selection range anchor end -> ERR bad entry index "anchor"
> .s index anchor -> ERR bad entry index "anchor"
  .s index bogus -> ERR bad entry index "bogus"
< .s icursor anchor -> 
> .s icursor anchor -> ERR bad entry index "anchor"
  .s index an -> ERR bad entry index "an"
< .s selection range anchor end -> 
> .s selection range anchor end -> ERR bad entry index "anchor"
  .k index anchor -> 0
  .k index bogus -> ERR bad entry index "bogus"
  .k icursor anchor -> 
< .k index an -> ERR bad entry index "an"
> .k index an -> 0
  .k selection range anchor end -> 
  END
```


Fix: parseIndex (:996), `anchor` only for `!w.class.ttk`. New: the classic entry takes a prefix of `anchor` (`an`), and ztk does not.

A disabled classic entry or spinbox does not read the index of `selection from|to|adjust|range`. The report says "`sel.first` on a disabled empty entry gives an error": true only for `selection`, and for any bad index. For delete, insert, index, and icursor both give the error.

Script `27c3.tcl`:

```tcl
foreach c {entry spinbox} {$c .e; .e insert 0 abc; .e configure -state disabled
foreach s {{.e selection from bogus} {.e selection to bogus} {.e selection adjust bogus} {.e selection range bogus end} {.e selection range 0 bogus} {.e selection to sel.first} {.e selection range 0 2} {.e selection present}} {T $s}
destroy .e}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< .e selection from bogus -> ERR bad entry index "bogus"
< .e selection to bogus -> ERR bad entry index "bogus"
< .e selection adjust bogus -> ERR bad entry index "bogus"
< .e selection range bogus end -> ERR bad entry index "bogus"
< .e selection range 0 bogus -> ERR bad entry index "bogus"
< .e selection to sel.first -> ERR selection isn't in widget .e
> .e selection from bogus -> 
> .e selection to bogus -> 
> .e selection adjust bogus -> 
> .e selection range bogus end -> 
> .e selection range 0 bogus -> 
> .e selection to sel.first -> 
  .e selection range 0 2 -> 
  .e selection present -> 0
< .e selection from bogus -> ERR bad spinbox index "bogus"
< .e selection to bogus -> ERR bad spinbox index "bogus"
< .e selection adjust bogus -> ERR bad spinbox index "bogus"
< .e selection range bogus end -> ERR bad spinbox index "bogus"
< .e selection range 0 bogus -> ERR bad spinbox index "bogus"
< .e selection to sel.first -> ERR selection isn't in widget .e
> .e selection from bogus -> 
> .e selection to bogus -> 
> .e selection adjust bogus -> 
> .e selection range bogus end -> 
> .e selection range 0 bogus -> 
> .e selection to sel.first -> 
  .e selection range 0 2 -> 
  .e selection present -> 0
  END
== 9.1 DIFF (< ztk, > wish)
< .e selection from bogus -> ERR bad entry index "bogus"
< .e selection to bogus -> ERR bad entry index "bogus"
< .e selection adjust bogus -> ERR bad entry index "bogus"
< .e selection range bogus end -> ERR bad entry index "bogus"
< .e selection range 0 bogus -> ERR bad entry index "bogus"
< .e selection to sel.first -> ERR selection isn't in widget .e
> .e selection from bogus -> 
> .e selection to bogus -> 
> .e selection adjust bogus -> 
> .e selection range bogus end -> 
> .e selection range 0 bogus -> 
> .e selection to sel.first -> 
  .e selection range 0 2 -> 
  .e selection present -> 0
< .e selection from bogus -> ERR bad spinbox index "bogus"
< .e selection to bogus -> ERR bad spinbox index "bogus"
< .e selection adjust bogus -> ERR bad spinbox index "bogus"
< .e selection range bogus end -> ERR bad spinbox index "bogus"
< .e selection range 0 bogus -> ERR bad spinbox index "bogus"
< .e selection to sel.first -> ERR selection isn't in widget .e
> .e selection from bogus -> 
> .e selection to bogus -> 
> .e selection adjust bogus -> 
> .e selection range bogus end -> 
> .e selection range 0 bogus -> 
> .e selection to sel.first -> 
  .e selection range 0 2 -> 
  .e selection present -> 0
  END
```


Fix: in selection() (:1610 and :1628) return before parseIndex, for the classic classes.

## G20. OWNER: Emacs keys in the entries (item 12)

File: src/widgets/entry.zig `bindings`. Both levels. All 5 classes: Control-b, -f, -h, -d, -k. Control-t in the classic entry and spinbox only (both ttk outputs are equal). New: Meta-b, -f, -d, -BackSpace, -Delete in the classic classes only.

Script `12.tcl`:

```tcl
puts "ws [tk windowingsystem]"
foreach c {entry spinbox ttk::entry ttk::spinbox ttk::combobox} {
 $c .e; pack .e; update; focus -force .e; update
 foreach k {b f h d k t a e i Left Right BackSpace Delete Home End} {
  .e delete 0 end; .e insert 0 abcdef; .e icursor 3; .e selection clear
  if {$k in {Left Right BackSpace Delete Home End}} {set s $k} else {set s Control-$k}
  event generate .e <$s>; update; puts "$c $s [.e get] [.e index insert]"
 }
 foreach k {b f d BackSpace Delete Left Right} {
  .e delete 0 end; .e insert 0 "ab cd ef gh"; .e icursor 5; .e selection clear
  set m [expr {[string length $k]>1 && $k in {Left Right} ? "Control" : "Meta"}]
  event generate .e <$m-$k>; update; puts "$c $m-$k [.e get] [.e index insert]"
 }
 foreach k {k d h} {
  .e delete 0 end; .e insert 0 "abcdef"; .e icursor 3; .e selection range 1 5
  event generate .e <Control-$k>; update; puts "$c sel Control-$k [.e get] [.e index insert] [.e selection present]"
 }
 destroy .e
}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
< entry Control-b abcdef 3
< entry Control-f abcdef 3
< entry Control-h abcdef 3
< entry Control-d abcdef 3
< entry Control-k abcdef 3
< entry Control-t abcdef 3
> entry Control-b abcdef 2
> entry Control-f abcdef 4
> entry Control-h abdef 2
> entry Control-d abcef 3
> entry Control-k abc 3
> entry Control-t abdcef 4
< entry Meta-b ab cd ef gh 5
< entry Meta-f ab cd ef gh 5
< entry Meta-d ab cd ef gh 5
< entry Meta-BackSpace ab c ef gh 4
< entry Meta-Delete ab cdef gh 5
> entry Meta-b ab cd ef gh 3
> entry Meta-f ab cd ef gh 8
> entry Meta-d ab cd gh 5
> entry Meta-BackSpace ab  ef gh 3
> entry Meta-Delete ab  ef gh 3
< entry sel Control-k abcdef 3 1
< entry sel Control-d abcdef 3 1
< entry sel Control-h abcdef 3 1
< spinbox Control-b abcdef 3
< spinbox Control-f abcdef 3
< spinbox Control-h abcdef 3
< spinbox Control-d abcdef 3
< spinbox Control-k abcdef 3
< spinbox Control-t abcdef 3
> entry sel Control-k abc 3 1
> entry sel Control-d abcef 3 1
> entry sel Control-h af 1 0
> spinbox Control-b abcdef 2
> spinbox Control-f abcdef 4
> spinbox Control-h abdef 2
> spinbox Control-d abcef 3
> spinbox Control-k abc 3
> spinbox Control-t abdcef 4
< spinbox Meta-b ab cd ef gh 5
< spinbox Meta-f ab cd ef gh 5
< spinbox Meta-d ab cd ef gh 5
< spinbox Meta-BackSpace ab c ef gh 4
< spinbox Meta-Delete ab cdef gh 5
> spinbox Meta-b ab cd ef gh 3
> spinbox Meta-f ab cd ef gh 8
> spinbox Meta-d ab cd gh 5
> spinbox Meta-BackSpace ab  ef gh 3
> spinbox Meta-Delete ab  ef gh 3
< spinbox sel Control-k abcdef 3 1
< spinbox sel Control-d abcdef 3 1
< spinbox sel Control-h abcdef 3 1
< ttk::entry Control-b abcdef 3
< ttk::entry Control-f abcdef 3
< ttk::entry Control-h abcdef 3
< ttk::entry Control-d abcdef 3
< ttk::entry Control-k abcdef 3
> spinbox sel Control-k abc 3 1
[cut: the rest is in c2503/12.out]
(equal lines left out)
```


The text widget lacks them too, and there it is listed (stage2-limits.md:217); 12b shows it. For the entries it is not listed.
Cause: `bindings` has only Control-a and Control-e. `mac_bindings` has b, f, d, h, k already, with the actions that the fix needs.
Notes for the fix: Control-k deletes from the cursor to the end, also with a selection. Control-d in a classic entry deletes one character, also with a selection; in a ttk entry it deletes the selection. The mac forms delete the selection.
Decision: the keys change the default bindings of the modern look, on Linux and maybe on Windows (Control-h and Control-f mean other things in Windows apps, but Tk has them there). Proposal: add them on Linux, in all looks, and in the text widget in a second commit.
Test: src/tests/entry.zig: 12.tcl.

## G21. OWNER: the wheel on a closed combobox, ttk::spinbox, and the tabs (item 25)

Files: src/ttk/combobox.zig, src/ttk/range.zig, src/ttk/notebook.zig.

Script `25.tcl`:

```tcl
foreach c {ttk::combobox ttk::spinbox} {
 $c .c -values {a b c d}; pack .c; .c set b; update
 bind .c <<ComboboxSelected>> {puts "  SEL [%W get]"}
 foreach e {{<MouseWheel> -delta -120} {<MouseWheel> -delta 120} <Button-5> <Button-4> {<MouseWheel> -delta -1200}} {T "event generate .c $e -x 5 -y 5"; update; puts " [.c get]"}
 destroy .c
}
ttk::spinbox .c -from 0 -to 10; pack .c; .c set 5; update; foreach e {{<MouseWheel> -delta -120} <Button-4>} {T "event generate .c $e -x 5 -y 5"; update; puts " [.c get]"}
spinbox .s -from 0 -to 10; pack .s; .s delete 0 end; .s insert 0 5; update; foreach e {{<MouseWheel> -delta -120} <Button-4>} {T "event generate .s $e -x 5 -y 5"; update; puts " [.s get]"}
ttk::notebook .n; pack .n; foreach i {a b c} {.n add [frame .n.$i -width 90 -height 50] -text $i}; update
foreach e {{<MouseWheel> -delta -120} {<MouseWheel> -delta -120} {<MouseWheel> -delta 120} <Button-5>} {T "event generate .n $e -x 8 -y 8"; update; puts " [.n select]"}
T {event generate .n <MouseWheel> -delta -120 -x 40 -y 60}; update; puts " [.n select]"
T {llength [bind TCombobox <MouseWheel>]>0}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
<  b
>   SEL c
>  c
>   SEL b
<  b
>   SEL c
>  c
>   SEL b
<  b
>  a
<  b
>  a
<  b
>  a
<  5
>  4
< llength [bind TCombobox <MouseWheel>]>0 -> ERR list element in braces followed by ">0" instead of space
> llength [bind TCombobox <MouseWheel>]>0 -> ERR list element in braces followed by "]>0" instead of space
== 9.1 DIFF (< ztk, > wish)
<  b
>   SEL c
>  c
>   SEL b
<  b
>   SEL d
>  d
<  b
>  a
<  b
>  a
<  5
>  4
<  5
>  4
<  .n.a
>  .n.b
<  .n.a
>  .n.c
<  .n.a
>  .n.b
<  .n.a
>  .n.b
<  .n.a
< llength [bind TCombobox <MouseWheel>]>0 -> ERR list element in braces followed by ">0" instead of space
>  .n.c
> llength [bind TCombobox <MouseWheel>]>0 -> 4
(equal lines left out)
```


The combobox part is a listed difference (stage2-limits.md:153, docs/reference/ttk-combobox.tcl:64). ttk::spinbox (both levels) and the notebook (9.1) are not listed in the repo. The draft hunt/tk9.md has all three.
In a Tk theme (`ttk::style theme use clam`) the combobox steps already:

Script `25b.tcl`:

```tcl
ttk::style theme use clam
ttk::combobox .c -values {a b c d}; pack .c; .c set b; update
foreach e {{<MouseWheel> -delta -120} {<MouseWheel> -delta 120} <Button-5> <Button-4> {<MouseWheel> -delta -240}} {T "event generate .c $e -x 5 -y 5"; update; puts " [.c get]"}
.c configure -values {b b a}; .c current 1; T {.c current}; T {event generate .c <MouseWheel> -delta -120}; T {.c current}; T {.c get}
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  event generate .c <MouseWheel> -delta -120 -x 5 -y 5 -> 
   c
  event generate .c <MouseWheel> -delta 120 -x 5 -y 5 -> 
   b
  event generate .c <Button-5> -x 5 -y 5 -> 
<  b
>  c
  event generate .c <Button-4> -x 5 -y 5 -> 
   b
  event generate .c <MouseWheel> -delta -240 -x 5 -y 5 -> 
<  c
< .c current -> 0
>  d
> .c current -> 1
  event generate .c <MouseWheel> -delta -120 -> 
< .c current -> 0
< .c get -> b
> .c current -> 2
> .c get -> a
  END
== 9.1 DIFF (< ztk, > wish)
  event generate .c <MouseWheel> -delta -120 -x 5 -y 5 -> 
   c
  event generate .c <MouseWheel> -delta 120 -x 5 -y 5 -> 
   b
  event generate .c <Button-5> -x 5 -y 5 -> 
   b
  event generate .c <Button-4> -x 5 -y 5 -> 
   b
  event generate .c <MouseWheel> -delta -240 -x 5 -y 5 -> 
<  c
< .c current -> 0
>  d
> .c current -> 1
  event generate .c <MouseWheel> -delta -120 -> 
< .c current -> 0
< .c get -> b
> .c current -> 2
> .c get -> a
  END
```


There it steps one value for each event. wish steps by delta / 120, so -240 is two values.
Decision: a wheel that changes a value while the user scrolls a form is a known trap, and the modern look avoids it. Proposal: add it to ttk::spinbox and the combobox only in the themes of Tk, add the notebook tabs at 9.1, and move the line to docs/differences.md.
Test: a wheel event on each, in the modern look and in clam.

## Dropped, or better as a documented difference

- Item 29, `<<TreeviewSelect>>` after the delete of a parent: real at both levels, but wish is silent when a selected child goes with its parent, although the selection changes. When the deleted item itself is selected, wish sends it too. ztk is more useful. Proposal: a line in docs/differences.md, no code.

Script `29.tcl`:

```tcl
ttk::treeview .t; pack .t
.t insert {} end -id b -open 1; .t insert b end -id c; .t insert {} end -id z
bind .t <<TreeviewSelect>> {puts "S [%W selection]"}
.t selection set {b c}; update; .t focus c; puts del; .t delete b; update; puts "sel [.t selection]"
.t selection set z; update; puts del; .t delete z; update
.t insert {} end -id b -open 1; .t insert b end -id c; .t insert {} end -id z
puts second; .t selection set c; update; puts del; .t delete b; update; puts "sel [.t selection]"
.t insert {} end -id b -open 1; .t insert b end -id c
puts third; .t selection set {b c}; update; puts detach; .t detach b; update; puts "sel [.t selection]"
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
  S b c
  del
  S 
  sel 
  S z
  del
  S 
  second
  S c
  del
< S 
  sel 
  third
  S b c
  detach
  sel 
  END
== 9.1 DIFF (< ztk, > wish)
  S b c
  del
  S 
  sel 
  S z
  del
  S 
  second
  S c
  del
< S 
  sel 
  third
  S b c
  detach
  sel 
  END
```


- Item 29, the order of Map and Unmap: real and stable (3 equal runs of wish 9.1), but the report has it wrong. In a `forget` ztk already gives Unmap before Map; only Unmap reads `winfo ismapped` of the new page as 1. In `select` and `hide` ztk gives Map before Unmap, and wish the reverse. `<<NotebookTabChanged>>` comes before Map in wish after `forget` and `hide`. Low. The fix is in selectAt and removeTab (send the Unmap before arrange). I found no script that needs it.

Script `29b.tcl`:

```tcl
ttk::notebook .n; pack .n; foreach i {a b c} {.n add [frame .n.$i -width 90 -height 50] -text $i}; update
foreach i {a b c} {bind .n.$i <Map> {puts " Map %W [winfo ismapped .n.a][winfo ismapped .n.b][winfo ismapped .n.c]"}; bind .n.$i <Unmap> {puts " Unmap %W [winfo ismapped .n.a][winfo ismapped .n.b][winfo ismapped .n.c]"}}
bind .n <<NotebookTabChanged>> {puts " TC [.n select] [winfo ismapped .n.a][winfo ismapped .n.b][winfo ismapped .n.c]"}
puts "forget first"; .n forget 0; update
.n insert 0 .n.a -text a; update; puts "select a"; .n select .n.a; update
puts "forget a again"; .n forget .n.a; puts back; update
.n add .n.a; .n select .n.c; update; puts "hide c"; .n hide .n.c; puts back; update
puts "forget last"; .n select .n.a; update; .n forget .n.a; puts back; update
```

Outputs:

```
== 8.6 DIFF (< ztk, > wish)
<  Unmap .n.a 010
>  Unmap .n.a 000
>  TC .n.b 000
<  TC .n.b 010
>  Unmap .n.b 000
<  Unmap .n.b 100
>  Unmap .n.a 000
<  Unmap .n.a 010
>  TC .n.b 000
<  TC .n.b 010
<  Unmap .n.b 001
>  Unmap .n.b 000
>  Unmap .n.c 000
>  TC .n.a 000
<  Unmap .n.c 100
<  TC .n.a 100
>  Unmap .n.a 000
<  Unmap .n.a 010
>  TC .n.b 000
<  TC .n.b 010
== 9.1 DIFF (< ztk, > wish)
<  Unmap .n.a 010
>  Unmap .n.a 000
>  TC .n.b 000
<  TC .n.b 010
>  Unmap .n.b 000
<  Unmap .n.b 100
>  Unmap .n.a 000
<  Unmap .n.a 010
>  TC .n.b 000
<  TC .n.b 010
<  Unmap .n.b 001
>  Unmap .n.b 000
>  Unmap .n.c 000
>  TC .n.a 000
<  Unmap .n.c 100
<  TC .n.a 100
>  Unmap .n.a 000
<  Unmap .n.a 010
>  TC .n.b 000
<  TC .n.b 010
(equal lines left out)
```


- Item 14, `<<Paste>>` of the classic entry: listed (see G2).
- Item 25, the combobox: listed (see G21).
- Item 27, `sel.first` for delete, insert, index, icursor: equal (27c SAME at both levels). Only `selection` differs (G19).
- Item 30, `Tab index` for each bad index: wrong as a rule (see G15).

## Not decided

- G6: `insert @y` in a posted menu.
- G4: the results of wish 9.1 for Shift keys with no focus item. They look like a fault of wish.
- G3: wish 9.1 with a Shift-click on a closed folder: not tested.
- Real keys and a real pointer: each event came from `event generate`.

# Decisions (relayed by the coordinator, 2026-12-22)
1. G20, Emacs keys: add them on Linux (X11 and Wayland alike), per level as wish. A binding or an accelerator of the app wins. Control-a and the ztk keys that exist now stay. Own commit; the changes/ line names the keys. macOS: no change.
2. G21, wheel: ttk::spinbox only in the Tk themes; notebook tabs at 9.1.
3. G4 at 8.6 (Home, End, Shift-extend of the treeview): keep ztk.
4. G5, `add -state hidden` to an empty notebook: keep ztk.
5. 29, the extra <<TreeviewSelect>>: keep ztk.
3 to 5: one entry each in docs/differences.md and a test that pins it.
Branches: #2503 is stacked on #2501; two land branches, #2501 first. Each commit: "Part of #2503".
