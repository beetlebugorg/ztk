# Skate Pond 8: Save and run everywhere

In this step the game keeps your stars between visits, and the same script runs in a web page, on a desktop, and on a phone. You learn the small contract between a game and the web page of the site, the saves and the fit of [`ztk::game`](../../commands/game.md), `tk touchscreen`, and the zoom of a window.

## The game and its host

The game script does not know where it runs. On a desktop and on a phone, the game runs on [`ztk::game`](../../commands/game.md) with no host: the loop, the keys, the saves, and the fit to the screen come from it. On the site, the web page (`assets/toys.js`) also runs the frame of the game, its sound, and the touch buttons of the other games. The page and the game talk through one proc and one array:

| Name | From | Description |
|---|---|---|
| `toy_input KEY STATE` | host to game | A key, a button of a gamepad, or a touch button: `left`, `right`, `up`, `down`, `a`, `b`, or `start`, and `press` or `release`. |
| `toy_restore DATA` | host to game | Gives back the saved string of the last visit. |
| `toy(save)` | game to host | The string to keep. |
| `toy(sfx)` | game to host | A list of names of sound effects. The page plays them and clears the list. |
| `toy(music)` | game to host | The part of the music: `title`, `play`, or empty. |
| `toy(touch)` | host to game | 1 on a touch screen. The game changes its texts, for example "Tap" in place of "A". |
| `toy(calm)` | host to game | 1 when the player turns off the screen shake. |
| `toy(direct)` | game to host | 1 when the game reads touch on its own canvas. Then the host shows no touch buttons. |
| `toy(orient)` | game to host | `landscape`, `portrait`, or `any`, for a phone. Skate Pond plays in both. |

The first line of the game sets the values of the game ([the code](../../toys/skatepond.tcl#L31-L34)):

```tcl
array set toy {sfx {} music title save {} calm 0 direct 1 orient any}
if {![info exists toy(touch)]} { set toy(touch) [expr {[catch {tk touchscreen} t] ? 0 : $t}] }
set toy(help) "Swipe to push. Tap a square to skate there."
proc sfx {name} { lappend ::toy(sfx) $name }
```

`sfx` only adds a name to a list. The page makes the sound with the Web Audio API of the browser, from oscillators and noise, so the game has no sound file. Outside the page the game has no sound yet.

## Save a string

The saved state is a Tcl list of keys and values: the count of open ponds, the stars of each pond, and the seeds of "New set" ([the code](../../toys/skatepond.tcl#L175-L184)).

```tcl
proc save {} { set ::toy(save) [list unlocked $::g(unlocked) stars [array get ::stars] extra $::extra next $::nextSeed]; catch {ztk::game save skatepond $::toy(save)} }
```

`toy_restore` reads it back with `dict get` inside `catch`. A missing key, or a string from an older version of the game, does no harm: the game keeps its default for that key.

- The page keeps the string in the `localStorage` of the browser.
- `ztk::game save skatepond` writes it to the file `game-saves/skatepond.save` in `tk appdata`, a folder that the app can write on a phone. On a desktop, `tk appdata` gives an empty string, and the folder goes in the current folder. With no such folder (no `HOME`), `game save` gives an error, and the `catch` keeps the game running with no save. At the start, the game reads it back ([the code](../../toys/skatepond.tcl#L1401-L1403)):

```tcl
toy_restore [ztk::game load skatepond {}]
```

## A phone: touch, the orientation, and the zoom

The game asks `tk touchscreen` for `toy(touch)`. On a phone, `ztk::game view . -fit letterbox -orientation any` lets the screen turn and makes the game fill it:

- `tk insets .` gives the parts of the screen under the status bar, a notch, and the bar of the home gesture.
- `wm attributes . -zoom Z` draws the whole window Z times larger. The fit picks the largest zoom at which the game fits inside the insets, and puts the game in the middle with the padding of `.`.
- At each `<Configure>` of `.` and each `<<Insets>>`, the fit runs again. So a turn of the phone keeps the game whole, and [the layout of step 4](bag.md#a-layout-for-a-wide-and-a-tall-window) puts the bag under the pond in a tall window.

![Skate Pond in a tall window on a phone: the pond at the top, and the panel with the bag, "Swipe: push", "Tap: skate there", Undo, and Restart under it](../../site/shots/game-skatepond-phone.png)

A text of the game reads `toy(touch)`, and a trace on it draws the title again when the web page sets it after the start ([the code](../../toys/skatepond.tcl#L893-L894)).

## Run it outside the page

The main script of the app is two lines: it sources the game ([the code](../../toys/native/skatepond.tcl)).

```sh
ztk docs/toys/native/skatepond.tcl
ztk bundle -o SkatePond.apk --target aarch64-linux-android \
    docs/toys/native/skatepond.tcl docs/toys/skatepond.tcl
```

The first line runs the game in a window on a desktop. The second line makes an app for Android. [Touch and the screen](../../platforms/phones.md) has the commands of a phone, and [Android](../../platforms/android/README.md) has the steps to make and install the app.

**Next:** [9. Make it yours](yours.md).
