AREA widgets. Each fault below ran in its own fresh process in ztk and in wish. Both levels (8.6.16 and 9.1.0) unless noted. My broad open-issue searches, tk-fuzz-related docs and the "difference" notes showed none of them; I did not grep tests/tk-fuzz.tsv or tksuite*-open.tsv per fault. `L` = puts. Line numbers are from ztk-src.
Case files: widgets/*.cs. Run one with `python3 -I cs.py FILE.cs 9.1` from that folder.

## 1. Crash, hang, memory
1. **Use after free: a page in two notebooks.** `ttk::notebook .a; ttk::notebook .b; pack .a .b; frame .f; .a add .f; .b add .f; update; destroy .f; update; puts [.a tabs]`
   ztk: garbage bytes (`\xe0`), or `.f0`, the name of an unrelated new frame. wish: `{}`; `.a` loses .f at the second `add`. Cause: ttk/notebook.zig:964, `if (m != &manager) m.forget(c)` skips a page of another notebook. Fix: as widgets/paned.zig:602, `or c.manager_data != w`.
   Same line and same fault in widgets/textembed.zig:668: two texts with one `-window`, after `destroy .f` and new frames `.a window names` gives `.g0`. canvas/windows.zig:53 has the line too: `.a itemcget $i -window` stays `.f`, wish `{}` (wrong state seen, no garbage seen).
2. **Freed menu entry stays in the menu.** `trace add variable c write {error boom;list}; menu .m -tearoff 0; catch {.m add checkbutton -label Check -variable c}; .m entrycget 0 -label`
   ztk: `add` fails with `can't set "c": boom`, the entry stays, its label is garbage; a longer script then panics in the allocator ("incorrect alignment", out/menu9.1-1.tcl). wish: `add` succeeds, label `Check`. Cause: widgets/menu.zig addEntry, `errdefer en.drop(w)` still runs when initVariable fails after the insert. Fix: ignore the trace error, as Tk does, and end the errdefer at the insert.
3. **Panic, 9.1 only (the default level).** `trace add variable c write {.m delete 0 end;list}; menu .m -tearoff 0; .m add checkbutton -label R -variable c`
   ztk: `index out of bounds: index 0, len 0`, menu.zig:243 setId, from :1073 (add) and :1096 (insert). wish: `e001`. Fix: set the id before the insert, or find the entry again.
4. **Hang, 9.1.** `menu .m -tearoff 0; .m add cascade -label x -menu .m.t; catch {.m clone .m.t}; . configure -menu .m`
   ztk never returns. wish 9.1 returns at once (wish 8.6 hangs too). Cause: menu.zig loops() compares paths with m, but not the first master of m. Fix: compare topOf(m).

## 2. Wrong result or state
5. **-listvariable with a trace that edits the variable.** `set v {}; listbox .l -listvariable v; trace add variable v write {apply {args {set ::v [lsort $::v]}}}; foreach x {c a b} {.l insert end $x}; list $v [.l get 0 end]` ztk: `{a b c} {c a b}`. wish: `{a b c} {a b c}`. Cause: listbox.zig:1356 drops each nested write (`d.writing`). Fix: compare the variable after the write and load it.
6. **Treeview Shift-Up/Down stop after one row (9.1).** Rows a-f, focus b: Down, Shift-Down, Shift-Down. ztk: `c d`. wish: `c d e`. Same with `-selecttype cell`. Cause: treeview_nav.zig key/cellKey start each move from the focus, which stays. Fix: keep the last extended row and cell.
7. **Treeview Shift-click moves the focus.** Click c, Shift-click e: focus is e, wish c. The next Down then goes from e. With 8.6, Control-click moves it too, wish does not. A second fast Control-click does not toggle back. Cause: treeview.zig choose() always calls setFocus; `<Double-Button-1>` takes the Control press.
8. **Return or double-click opens a leaf.** An item with no children gets `<<TreeviewOpen>>` and `-open 1`; wish does nothing. Fix: test for children in the .toggle and .double actions.
9. **Treeview keys with no focus item.** 8.6: ztk selects the first row, wish does nothing. 9.1: End goes to the first row, wish to the last; Down goes to row 1, wish row 2.
10. **`.t configure -columns {x}` with `-displaycolumns {z x}`**: ztk accepts it and keeps the dead `z`. wish: `Invalid column index "z"`, no change. Cause: treeview.zig:490, setDisplay with strict=false.
11. **`.t move a {} 2` in a b c d, 8.6 only**: ztk `b a c d`, wish 8.6 `b c a d`. ztk uses the 9.1 rule at both levels.
12. **Emacs keys missing** in entry, spinbox, ttk::entry, ttk::spinbox, combobox: Control-d and Control-k do nothing in all of them; Control-b, -f and -h checked in the two entries; Control-t in the classic entry. Known only for the text widget (stage2-limits.md).
13. **Tab into an entry or combobox does not select the text.** ztk `selection present` 0, wish 1. Cause: `<<TraverseIn>>` is generated only in library/combobox.tcl and nothing binds it.
14. **Typing over a selection in ttk::entry.** `hello`, `selection range 1 3`, cursor at the end, key X: ztk `helloX`, wish `hXlo`. The reverse in the classic entry: `<<Paste>>` deletes the selection in ztk, wish on X11 keeps it.
15. **ttk::entry validation script that edits.** `ttk::entry .e -validate all -validatecommand {.e insert end Q;expr 1}; .e insert 0 abc`: ztk `abcQ`, wish `Q` (wish drops the outer insert).
16. **ttk::entry `-validatecommand {set x abc}`**: `insert` and `delete` succeed with a background error. wish: the command fails, `expected boolean value but got "abc"`. entry.zig:1261.
17. **Deleting a posted cascade entry leaves its submenu on the screen.** Post .m, `postcascade 0`, `.m delete 0`: `.m.s` stays mapped, wish unmaps it. menu.zig:1038 deleteRange.
18. **`.m insert 99 command`** goes before the last entry, wish at the end. menu.zig subcommand insert; parseIndex clamps to n-1.
19. **Menu variables.** `add radiobutton -variable r` does not create r (wish sets it to `{}`); `entryconfigure -variable c2` does not create c2.
20. **`entryconfigure 0 -label y -underline zz`** fails but keeps label `y`; wish keeps the old label.
21. **Self cascade (9.1).** `.m add cascade -menu .m` is accepted; wish: `cannot add recursive cascade menu ".m"`. `insert none` and `insert active` (none active) are accepted; wish: `bad menu entry index`.
22. **Notebook `-state disabled` on the current tab** keeps it selected; wish selects the next one. After a forget of the current tab ztk can select a disabled tab (nearest() skips only hidden). `add -state disabled` or `hidden` to an empty notebook differs too.
23. **Notebook page and `pack .n.a`**: ztk gives a geometry manager error; wish lets pack take the page.
24. **Combobox with equal values.** `-values {b b a}; .c current 1; .c current`: ztk 0, wish 1. combobox.zig currentIndex always searches the text. Fix: store the index.
25. **Combobox wheel** on the closed field does nothing (combobox.zig .wheel, `if (!open)`); wish steps the value. No wheel on ttk::spinbox, or on notebook tabs in 9.1.
26. **Listbox Shift-click in single and browse mode** selects the row and sends the event; wish does not. listbox.zig beginExtend needs `if (mode != .extended) return`.
27. Low: `.l delete 9` past the end fires the `-listvariable` write trace; `ttk::entry index anchor` works, wish gives `bad entry index`; `sel.first` on a disabled empty entry gives an error; `.t see` on a detached branch opens it (9.1); `.n index end-1` gives 0 of 2 tabs, wish 1 (9.1).

## 3. Order of events
28. **bgerror runs at once in entry validation**, not at idle. `entry .e -validate key -validatecommand {error boom}; .e insert 0 a; puts after`: ztk `BG`, `after`; wish `after`, then `BG` in the event loop. Also `-invalidcommand`. entry.zig:1168, 1261, 1272. Fix: queue the report as an idle callback.
29. `focusdel`: deleting an open parent with a selected child sends an extra `<<TreeviewSelect>>` (S b c, S c; wish only S b c). On `.n forget` of the current tab ztk maps the new page before it unmaps the old one.

## 4. Error messages (9.1)
30. Notebook: `bad state "bad": must be normal, disabled, or hidden`, wish `disabled, hidden, or normal`. `Managed window index "0" out of bounds`, wish `Tab index "0" out of bounds`; the same for `end`.
31. Combobox `.c current 1` with a failing write trace gives no error; wish fails with `can't set "v": boom`.

Outside my area: a script file with a parse error at its end runs nothing in ztk (`puts a` newline `set x {`); wish prints `a` first.

Clean: classic entry and spinbox validation modes, %-substitutions and quoting, destroy in validation, textvariable traces that change or fail, array and unset variables; listbox item colours after deletes, disabled state, bad lists, destroy in a trace; menu clone sync, invoke with traces, destroy in -postcommand; treeview insert, detach, delete, tags, column drag during a reconfigure; notebook insert order, traversal keys, destroy in Map or TabChanged. Crash-only fuzzing at 9.1 found no crash in entry, treeview and listbox. I saw no finished crash-only result for notebook and combobox; their diff runs had no crash. I stopped the last menu run early after another timeout at seed 300, which I did not reduce (probably fault 4), so menus can hold more.
Dropped as false: about 14 suspects (Tk quirks, key names absent under Xvfb, hash order, documented differences, or scripts that crash wish too).
Note: timed-out wish 8.6 runs of mine leaked four processes that used several GB for a few minutes. I stopped them and their Xvfb by PID and touched no process of another agent.