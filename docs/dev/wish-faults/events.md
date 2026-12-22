AREA events: 20 faults. Scripts are in events/ (NAME.tcl; `./run.sh NAME 8.6|9.1` writes NAME.w for wish, NAME.z for ztk, NAME.d for the diff). Z = ztk, W = wish. I ran all of them at 8.6 and 9.1, except 1 (ztk crashes at 8.6 and 9.1; wish 8.6 only) and 10b, 13, 17, 18 (8.6 only). A grep of docs/reference and searches of the issues found no record of these, except the notes named in 16 and 19.

**Severity 1: crash**
1. `wm manage` again on the same window from an `<Unmap>` or `<Destroy>` binding puts it in `app.tops` more than once. `destroy` removes one entry, so a freed Widget stays there.
   - m3: `frame .c; pack .c; update; bind .c <Unmap> {wm manage .c}; wm manage .c; update; puts [wm stackorder .]` gives `. .c .c` in Z.
   - m2 (the same with a child `.c.k` and the binding on both, then `destroy .c`, a toplevel, `wm stackorder .`): segfault at wm.zig:1592.
   - Found by fuzz, with no direct recursion: c35 (81 lines, 9.1): segfault, with `. .b .b` seen before it.
   - Caveat: wish is not clean here. wish 8.6 hung on m3 until the 20 s timeout, and aborted at exit on m2.
   - Cause: src/wm.zig:1415-1426. `manage` calls `reportGeometry`, which runs bindings, and then checks only `alive()`. Fix: after `reportGeometry`, return if `w.isToplevel()`; make `closeWindow` (toplevel.zig:148) remove each entry.

**Severity 2: wrong result, visible in normal apps**
2. b1: a frame made BEFORE its `-in` container shows no content. `frame .a; label .a.x -text hi; frame .b; pack .a.x; pack .a -in .b -fill x; pack .b -fill x; update`
   - Z: .a.x is 1x1 and not mapped, also after more `update` calls, until a later geometry change. W: mapped at once.
   - Cause: layout.zig:317-346 and `run` at 364-375. `arrangeNode` goes in child order, so .a is flagged again after its visit, and `run` repeats only for `dirty.measure`. Fix: repeat while a `dirty.layout` flag stays.
3. f2: pack then forget before the first layout loses the size. `frame .f -width 100 -height 50; frame .f.a; pack .f.a; pack forget .f.a; pack .f; update`
   - Z: .f is 1x1. W: 100x50. The same for ttk::frame with grid. A toplevel gets 200x200, W 100x50.
   - Cause: layout.zig:445-448 (`noManagedChild` sets `keep_req` before a measure). Fix: measure first, or do not set it while `dirty.measure`.
4. c7: `winfo geometry` of a toplevel always ends in +0+0. `toplevel .t; wm geometry .t 60x60+600+10; update; winfo geometry .t`
   - Z: 60x60+0+0. W: 60x60+600+10. `winfo x` and docs/reference/winfo.tcl:171 agree with W. `%x %y` of `<Configure>` on a toplevel are also 0 0 (W: 70 80).
   - Cause: cmds.zig, the `.geometry` case uses `w.geom.x/y`. Fix: use the `screenOrigin` branch of `.x, .y`; do the same for Configure.
5. f7: `event generate W <Button-1> -x 3 -y 4` ignores -x and -y in `%X %Y`. .t at +20+30, .t.a at 10,5: Z `19,29`, W `33,39`. Also for keys, Motion, Enter, and virtual events.
   - Cause: `root_x` stays -1 (bind.zig:227 and 1068, dispatch.zig:1105). Fix: with -x/-y and no -rootx/-rooty, set root from the widget origin plus x, y.
6. f6: content of `place` gets no `<Unmap>`/`<Map>`, and `winfo ismapped` stays 1, when its container is forgotten and shown again. Content of a withdrawn toplevel, packed too, also gets no `<Unmap>`/`<Map>`. W sends both.
   - Likely cause: place.zig `arrange` starts with `shown = true` and never looks at the mapped flag of the parent.
7. f3: `pack propagate .f 0` (grid too) after a layout goes back to -width/-height. `.f` -width 40 with 90x70 content: Z 40x40, W stays 90x70. Cause: layout.zig:281.
8. f10: `pack .a; grid columnconfigure . 0 -weight 1` (rowconfigure too) is an error in Z, "cannot use geometry manager grid inside .", and works in W. Fix: claim the container only when grid gets content.
9. f8: the sequence `gg` matches once only. Six presses of g: Z fires at g2 only; W at g2, g4, g6, also with 8 s between the pairs. Cause: bind.zig:216-224, the check "The event before the sequence must not fit". Fix: start over after a match.
10. f8, c2: `<Double-Key>` (and Triple) fires for two different keys, so typing `h i` fires it. W needs the same key. Cause: `count_any`, bind.zig:915 and dispatch.zig:905, 1217. b) c2: `<Enter><Button>` fires again on a second press; W fires once.
11. f5: relative grid placement. `grid .a -column 2; grid .a .b .c`: Z puts .b, .c in columns 3, 4 and `grid size` is 5 2; W 0, 1 and 3 2. Cause: grid.zig `place`, the column goes on from the stored column of .a. b) `grid .c - x; grid .c .c .b ^ -column 0`: Z accepts the `^`, W gives `can't find slave to extend with "^"`.
12. f4: `pack .a -in .t` (also -before/-after a slave in .t) and `place .a -in .t`, with .a a child of `.` and .t a toplevel, work in Z and map .a. W: `can't pack .a inside .t`. grid is right. Fix: add the `toplevel()` check of grid.zig:916 at pack.zig:671/674 and place.zig:329/332.
13. a3: `place slaves .` after a, b, c: Z `.a .b .c`, W `.c .b .a` (newest first).
14. c5: `grab current .f` with the grab on .t.f of another toplevel: Z empty, W `.t.f`. Cause: grab.zig:82 compares toplevels. Fix: drop that line. b) `tk_focusNext .t` in a withdrawn toplevel: Z `.t.e`, W `.t`; start at `focus_ok` (focus.zig:496).

**Severity 3: event missing or in the wrong order**
15. c5: the focus is in .t.e, then `wm withdraw .t; update`. W sends FocusOut and `focus` is empty; Z sends nothing and `focus` stays `.t.e`. `focus .t.e` in a withdrawn toplevel takes the focus at once in Z; W waits until it is shown. Xvfb has no window manager, so check this one on a desktop.
16. f11: an error in a binding calls `bgerror` inside `event generate` in Z. W calls it at idle, after the caller goes on. Cause: bind.zig:1215. (docs/differences.md:97 notes only the output of bgerror.)
17. c4: `<Unmap>` order. W child first, and at once in `pack forget`; Z parent first, at the next update. `winfo ismapped` of a child just after `pack forget` of the parent: Z 1, W 0.
18. c2: `<Double-ButtonRelease-1>` counts presses. Three generated releases with no press never fire it in Z. Three presses and one release fire `<Triple-ButtonRelease-1>` in Z, not in W. Only generated events show it.

**Severity 4: small**
19. c1: `%D` of a virtual event gives the -data in Z; W `??`. (bind.zig:1105 does this on purpose, but the note at docs/reference/bind.tcl:46 does not name it.)
20. a1: `toplevel .t -width 20 -height 0` (or -width 0 -height 30) is 200x200 in Z; W 20x1 and 1x30.

**Not counted (edge cases, decide if you care):** pack and grid with several windows apply nothing when a later one is bad, W keeps the earlier ones; place in a container smaller than its border is clamped in Z; `-in` with `-before` of another container: Z takes -in, W takes the container of -before; a 1-pixel window alone in a grid is not mapped in W; `<B1-Motion>` against `<Shift-Motion>` with both held: W always B1, Z the newer binding.

**Clean:** random sequences with weights, uniform, sticky, spans, pads, minsize, anchor, forget/remove (apart from the above); bindtags changes, rebind and destroy in a binding, break/continue, `-when`; after idle order and nested tkwait; -lastfor and focus after destroy; wm state normal/withdrawn, transient, group, protocol, minsize/maxsize/resizable. 36 seeds of 150 sequences that destroy, regrid, grab, and focus inside bindings gave only crash 1.
**Not checked:** `wm iconify` (no window manager in Xvfb), and real pointer input.
**Dropped as false:** 12 suspects (labelframe theme padding, tkwait with a blink timer, Xvfb artifacts, keysym from -state, virtual clock, known notes).
Nothing posted, no commits, no change in ztk-src. The folder is about 18 MB.