# Lamplighter: a platform game in Tk

This tutorial builds the parts of Lamplighter, a platform game, one Tk idea at a time. You learn to use a `ttk::notebook` as the map of a level and to paint a sky that turns from dusk to night. You also learn to make a jump that feels good, and to scroll an endless street. It goes faster than [Skate Pond](../skatepond/README.md), so start there if the canvas is new to you.

## The game

Night falls on a hill town, and you carry the last flame. Each level is a walk through two or three streets, and each street is a tab of the notebook. Touch a lamp to light it: each lamp pushes the night back. Light all the lamps of a level to open its gate, before the night falls.

![Lamplighter: the hero at a lit lamp in the street Gatehouse, with the tab "Gatehouse ●" over the street](../../site/shots/game-lamplighter-lamp.png)

Play it here. Click the frame to give it the keys, or tap it on a phone.

<!-- toy-play: lamplighter -->

- Walk with Left and Right. Jump with Up, Space, or Z. Hold the jump key to jump higher.
- On a phone the hero walks by itself, and a tap jumps.
- Walk off the right edge to open the next tab. A click on a tab that you saw moves you back to the start of that street.
- After the five levels made by hand, the streets of a generator, and an endless street with no end.

## What you learn

| Step | You build | The Tk idea |
|---|---|---|
| [1. Streets as tabs](streets.md) | The streets of a level | `ttk::notebook`: canvases as pages, the state and the text of a tab, and `<<NotebookTabChanged>>` |
| [2. Paint the night](sky.md) | A sky from dusk to night, and a glow | Colors mixed in code, `itemconfigure` on a tag, and the order of items |
| [3. Run and jump](jump.md) | A hero that runs, jumps, and lands | A game loop with speed and gravity, a jump buffer, and coyote time |
| [4. The endless street](run.md) | A street that scrolls with no end | A camera with `move` on a tag, items that go with their piece, and a generator that proves each piece |
| [5. Make it yours](yours.md) | Your own street and jump | Small changes to the game |

The whole game is [one Tcl script](../../toys/lamplighter.tcl) of about 1,450 lines.

**Next:** [1. Streets as tabs](streets.md).
