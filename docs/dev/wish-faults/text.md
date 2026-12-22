AREA text. All faults below were run in ztk and in wish 8.6.16 and 9.1.0. ztk gives the same at --tcl 8.6 and 9.1 unless noted.
Scripts: text/final/ (written F/ below). Causes marked "read" come from the source; "guess" is not traced. Brief: the flag is `--tcl 8.6`, not `-tcl`.

SEV 1: panic, memory fault, hang
1. Use after free: `dump -command` whose script deletes a tag gives garbage bytes as the tag name. F/f2.tcl
   `.t tag add mylongtagname 1.1 2.1; proc X {k v i} {puts [list $k $v $i]; .t tag delete mylongtagname}; .t dump -tag -command X 1.0 end`
   ztk: `tagoff <garbage bytes> 2.1`. wish: only the tagon line.
   Cause (read): textsearch.zig:380 (also 383, 426) puts tag.name in `out` with no copy; the callbacks run after the walk. e.id and cw.path are borrowed too. Fix: dupe the names into the arena.
2. Panic: undo after a window was embedded. Legal, wish prints ok. F/f3.tcl
   `text .t -undo 1; pack .t; frame .f; .t window create 1.0 -window .f; .t insert end "\n\n"; .t delete 1.0 end; .t edit undo; .t edit undo`
   ztk: index out of bounds, index 0 len 0, textlayout.zig:485.
   Quiet form, F/f3b.tcl: insert "ab\ncd", window at 1.0, undo. ztk leaves "d\n", wish leaves "\n".
   Cause (read): text.zig:1054 undoes an insert with `forward(act.pos, countChars)`, and the window takes one of the counted characters. wish's results fit a delete to the recorded end index. Fix: record the end Pos in undo.zig Action, and clamp so that the last line stays.
3. Panic: "display lines" index in an empty -startline/-endline range. F/f4.tcl has the related wrong index.
   `text .t; pack .t; .t configure -endline 1; .t index "1.0 -6 display lines"`
   ztk: integer overflow, textview.zig:1150 (`lineCount() - 1` with 0 lines), via text.zig:770 and 759. wish: 1.0.
   With text "one\ntwo\nthree" and -startline 2 -endline 2, `index "1.0 -2 display lines"` gives `0.2`; wish 1.0. Fix: return start() when lineCount()==0.
4. Panic: a <Destroy> binding of an embedded window edits the text during `delete`. F/f1.tcl
   `.t insert end "a\nb\nc\nd"; frame .t.f; bind .t.f <Destroy> {.t delete 1.0 end}; .t window create 3.1 -window .t.f; .t delete 3.0 3.2`
   ztk: index out of bounds, buffer.zig:258, via text.zig:858. wish ALSO aborts here ("TkBTreeLinesTo couldn't find line").
   Wrong result where wish is right, F/f1b.tcl: "abc", window at 1.1, binding `.t insert 1.0 Q`, `.t delete 1.1`. ztk leaves `Q<U+FFFC>bc` ("a" lost, a stray object character). wish: `Qabc`.
   Cause (read): deleteRange calls textembed.deleteIn (runs scripts), then uses the old a and z at 858. Fix: destroy the windows after the text delete, or hold a and z as marks.
5. Hang: a <<WidgetViewSync>> binding that inserts text makes `update` never return. F/f11.tcl
   `bind .t <<WidgetViewSync>> {if {%d} {.t insert end \n}}; update; .t insert end x; update`
   ztk: more than 5000 rounds in one `update`, timers never run. wish: `update` returns after 0 or 1 rounds; timers run.
   Cause (guess): textsync.zig:76-85 queues the event as idle work that the same `update` drains.

SEV 2: wrong result or state
6. `edit undo` and `edit redo` change a DISABLED text. F/f5.tcl
   `text .t -undo 1; .t insert 1.0 abc; .t configure -state disabled; .t edit undo`. ztk: text empty. wish: abc, no error.
   Cause (read): text.zig:1294, no disabled(w) check. Fix: return empty when disabled.
7. The `-create` script of a window runs in the frame of the proc that called `update`, not at global level, so it overwrites locals. F/f6.tcl
   ztk: `level 1`, local n becomes 7. wish: `level 0`, n stays 5. Cause (read): textembed.zig:578 `app.it.eval`. `dump -command` has the same fault (end of cmdDump, textsearch.zig). Fix: evaluate at global level. About 40 `eval(` calls in src/widgets/ need a look; I did not check them.
8. `edit modified` is wrong. F/f8.tcl. After insert then undo back to the start: ztk 1, wish 0. After `window create` or `image create` only: ztk 1, wish 0. After undo then redo back to the point of `edit modified 0`: ztk 1, wish 0. Cause (read): one boolean set to true on each edit (text.zig:957-962).
9. F/f10.tcl, ztk / wish:
   - `replace 1.2 1.5 LONGER` with insert at 1.3: insert goes to 1.8 / stays 1.3
   - "ab", embedded window, " cd": `1.0 wordend` 1.1 / 1.3, and `1.2 wordstart` 1.2 / 1.0 (wish does not break a word at an embed)
   - `edit redo` with nothing to redo, between two inserts: the next undo removes both inserts / only the second
   - `configure -maxundo 1` with 3 steps on the stack: 3 undos stay / 1 (ztk trims only at the next edit)
   - `tag add a 1.4 1.2 1.0 1.1`: a = 1.0 1.1 / empty (wish stops at the first reversed range; `tag remove` the same)
   - `insert 1.0 "" zz`: tag zz is not made / is made
10. `dump -command` after the script destroys the widget: ztk calls the script for each remaining item, wish stops. F/f9.tcl. Also, an error in the script ends the dump with that error in ztk; wish sends it to bgerror and goes on. Cause (read): the items are collected first, with no alive check in the loop.

SEV 3: events
11. `<<Selection>>` is missing when a script deletes the selected text. F/f7.tcl. wish sends it, ztk does not. Cause (read): deleteRange never calls selectionChanged (insertText does, text.zig:922).
12. Extra `<<Selection>>` when nothing changes: `tag remove sel 1.0 end` with no selection, or `tag add sel` on selected text. wish sends none. Cause (read): texttag.zig:234 has no "changed" test.
13. Order after an insert: ztk sends <<Modified>> then <<UndoStack>>; wish the reverse.

SEV 4: errors and small differences
14. `search -overlap` without `-all`: ztk runs it, wish gives `the "-overlap" option requires the "-all" option to be present`.
15. `tag nextrange|prevrange nosuchtag badindex`, and `delete badindex` on a disabled text: ztk gives "bad text index", wish returns empty with no error.
16. Marks at one index: `mark next 1.0` and `dump` give insert before current; wish current before insert.
17. `2.0 display lineend` on an empty text (2.0 = end): ztk 2.0, wish 1.0.
18. `tag delete sel` clears the selection; in wish the range stays.
19. `(?s)a.*b` in `search -regexp`: ztk takes the longest match over lines, wish the match in one line.

Clean apart from the faults above: random sequences run in both programs for insert, delete, tags, elide, marks and gravity, undo with separators, count, index arithmetic, peers, windows, images, yview/see, and search with all switches; separate ztk-only panic runs, also with <<Modified>>, <<Selection>>, <<UndoStack>>, -yscrollcommand, <Map>, <Unmap>, and <Configure> scripts that edit or destroy the text. Tag bindings that delete text or tags, destroy the widget, or use break agree with wish.
Weaker coverage: `replace`, `compare`, and `mark next/previous` were skipped in most of the later diff runs to hide the differences above, and text-level pixel results were not compared.
Dropped as false or as a wish quirk: about 15 suspects, such as tag <Enter> (my pointer was in ztk's padding), `count` signs with several options, sel of one peer in the dump of another, multi-line search with elided text, `+ 0 any chars`, and -create scripts that crash wish but not ztk.