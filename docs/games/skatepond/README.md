# Skate Pond: a sliding puzzle in Tk

This tutorial builds Skate Pond, a puzzle game, one Tk idea at a time. At the end you know how to draw a scene on a canvas, run a game loop, read keys and touch, put a widget beside the canvas, and make levels from a seed. Each step has a live snippet: edit its code, and the window next to it runs the code again.

## The game

A push sends the skater over the ice until something stops it. Reach the red flag. A snowbank or a rock stops the skater, and a patch of snow holds the skater on it. Open water ends the move, and the run goes back one move.

![Skate Pond after the first level: three gold stars in a box over the pond, the text "2 moves, par 2", and the side panel with the level name, the moves, and the bag](../../site/shots/game-skatepond-clear.png)

Play it here. Click the frame to give it the keys, or tap it on a phone.

<!-- toy-play: skatepond -->

- Push with the arrow keys, or swipe on the pond.
- Tap a square, and the skater goes there by the fewest pushes.
- A plank or a pick on the ice goes into the bag on the right. A (Space or Z) lays the plank on the water in front of you, or breaks the rock in front of you with the pick.
- B undoes a move. Enter starts the level again.
- Each level has three stars: one for the flag, one for the flag within par, and one when you pick up each snowflake.

## What you learn

| Step | You build | The Tk idea |
|---|---|---|
| [1. Draw the pond](pond.md) | The pond from a list of strings | Canvas items, their options, and tags |
| [2. Slide on the ice](slide.md) | A skater that slides and stops | The game loop with `after`, `coords`, easing, and key bindings |
| [3. Tap and swipe](tap.md) | Touch control and path finding | Pointer bindings on a canvas: `<ButtonPress-1>`, `<B1-Motion>`, and `<ButtonRelease-1>` |
| [4. The bag](bag.md) | The side panel | A `listbox` beside the canvas, `<<ListboxSelect>>`, and a layout that follows `<Configure>` |
| [5. Screens](screens.md) | The title, the picker, and the play | A state machine, text and polygons on a canvas |
| [6. Levels from a seed](levels.md) | A generator and a solver | A random generator of your own, and a search by breadth |
| [7. Themes](themes.md) | A color theme for each level | Colors from a hue, and a contrast rule |
| [8. Save and run everywhere](everywhere.md) | Saved progress, the web, and phones | `ztk::game save`, `tk appdata`, `tk touchscreen`, and the zoom of the window |
| [9. Make it yours](yours.md) | Your own pond and your own feel | Small changes to the game |

## Before you start

- Know a little Tcl: `set`, `proc`, `expr`, `foreach`, `if`, and lists.
- Run each snippet in the page. Or save it in a file, and run the file with the `ztk` program: `ztk pond.tcl` ([Install](../../install.md)).
- The whole game is [one Tcl script](../../toys/skatepond.tcl) of about 1,400 lines. Each step links to the lines of the game that it shows.

The game draws each picture with canvas items: rectangles, ovals, lines, polygons, and text. It has no image file and no font file of its own.

**Next:** [1. Draw the pond](pond.md).
