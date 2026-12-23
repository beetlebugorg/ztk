# The calls of the host in the record of tk-fuzz

`tools/tk-fuzz.tcl` compares each fixed call of ztk with wish 8.6 and wish
9.1. A call whose result comes from the host has the state `environment`
in `tests/tk-fuzz.tsv`. It keeps that state while it differs, and it is
counted apart from the calls that differ. A change of the result of ztk
is still a failure.

The record was made with wish on macOS, and the checks below ran with
wish 8.6.16 and 9.1.0 under Xvfb on Linux. ztk draws with its own fonts
and has no display, so these results cannot be equal.

## The display and the window manager

`winfo atom`, `winfo id`, `winfo screen`, the sizes of the screen, the
pointer, the visuals, the server, `wm` (frame, maximum size, state,
stack order, position source), `tk inactive`, and `tk useinputmethods`
come from the X server or the window system. `menu invoke` of a tear-off
entry makes a window of the window manager in wish 8.6. These results are
of the host, with no rule of Tk to follow.

## The fonts

`font actual` and `font metrics` give the fonts of the host. The results
below come from the font metrics. Each was checked against the metrics of
the same font in ztk, so a real bug cannot hide in this state:

| Call | Rule of Tk | Check in ztk |
|---|---|---|
| `bbox` of an entry, a spinbox, and the ttk entries | the width of the character, the height of `-linespace`; before a map, y is (1 - linespace) / 2 in a classic entry and 0 in a ttk entry | the width is `font measure` of the character, the height is `font metrics -linespace`, and x and y follow the rule (ztk#2400) |
| `cget -rowheight` of a ttk::treeview at 9.1 | `-linespace` + 2 | 15 + 2 = 17, as wish 9.1 gives 18 + 2 = 20 |
| `cget -headingheight` of a ttk::treeview at 9.1 | `-linespace` + the padding of the heading + 2 borders + 2 | 15 + 6 + 2 + 2 = 25, as wish 9.1 gives 18 + 6 + 2 + 2 = 28 |
| `yview` of a text before a map | 1 pixel of the height of the line | 1/14, as wish gives 1/10 at 8.6 and 1/17 at 9.1 |
| `dlineinfo` of a text | the baseline is the ascent | 10, the ascent of the font of ztk |
| `coords` of a classic scale | x comes from the width of the value text; y from the pixel range, in points at 9.1 | y is -17 and 18 at 8.6, as wish gives; at 9.1 the sizes in points follow the resolution of the screen |

## The theme of the record

`ttk::style configure .` and `ttk::style map .` give the settings of the
theme. ztk runs the calls with its classic theme, and the record has the
theme of wish on its host. In the classic theme of wish 9.1 under Xvfb,
`ttk::style map .` is the same as in ztk.

## Not in this state

The order of a hash table (`image names`, `font names`, `event info`)
and the values in pixels of `-width` and `-height` of a canvas at 8.6 are
results of Tk, not of the host. They keep the state `differs`.

`coords` of a ttk::scale before a map keeps the state `differs`. Wish
gives `1 1` for a value at or below `-from` and `2 1` above it at 8.6
(`0 0` and `1 0` at 9.1 in the default theme), and with `-to 10` the
value 5 still gives `1 1`. No rule from these outputs alone explains it,
so ztk keeps its own result until a rule of Tk is known (ztk#2400).

## Windows

`tests/tk-fuzz-win.tsv` is the record on Windows, with wish 8.6.16 and
9.1.0 built for Windows. The calls that are of the host in the record of
X11 are of the host there too. Six more come from the scaling and the
metrics of Windows: `cget -width` of a scrollbar, where wish gives
the width of a scroll bar of the system, and in wish 8.6 `cget -width`
and `-height` of a canvas and `cget -padx` and `-pady` of a menubutton,
which wish 8.6 gives in pixels at the scaling of the screen. These are of
the host on Windows too:

- `configure` of a menubutton in wish 8.6 lists the same `-padx` and
  `-pady` in pixels.
- `coords` of a classic scale: x comes from the width of the value text
  in the font of Windows, as the table of the fonts above says.
- `winfo rootx .`, `winfo rooty .`, and `wm minsize .` come from the window
  manager of Windows: the place of the window on the screen, and the
  width of its title bar.
- The errorcode of a value that is no integer, at the level 8.6 (175
  calls, such as `button .w -height x`). Tcl 8.6.16 gives `TCL VALUE
  NUMBER` on Windows and `TCL VALUE INTEGER` on Linux. ztcl gives one
  answer on each host, the one of Linux, so that a script does not get
  another errorcode on another system. At the level 9.1 both give
  `TCL VALUE NUMBER`.
