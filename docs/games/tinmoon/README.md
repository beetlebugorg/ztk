# Tin Moon: a balloon flight in Tk

This tutorial builds the parts of Tin Moon, a balloon flight, one Tk idea at a time. You learn widgets that share a variable with the game, and a world wider than its window. You also learn a physics of wind and warm air, a drag that sets a value, and a bot that flies each level before the game offers it. Start with [Skate Pond](../skatepond/README.md) if the canvas is new to you.

## The game

Fly a tin balloon over a small moon. You steer only with height: each layer of the sky has its own wind, and the streaks show its way. Climb or sink into the wind that you need, and land softly on the green pad.

![Tin Moon after a landing: a box with "Delivered: 1050" and two of three stars, the balloon on the green pad, the burner scale on the right, and the fuel bar under the sky](../../site/shots/game-tinmoon-landed.png)

Play it here. Click the frame to give it the keys, or tap it on a phone.

<!-- toy-play: tinmoon -->

- Up and Down move the burner, the scale on the right. You can also drag the scale.
- On a phone, drag up or down on the sky to move the burner.
- More heat makes the balloon rise, slowly, as warm air does.
- The bar under the sky is the fuel. Moon motes on the way are extra points.

## What you learn

| Step | You build | The Tk idea |
|---|---|---|
| [1. The burner and the fuel](widgets.md) | The scale, the fuel bar, and the layout | `ttk::scale` and `ttk::progressbar` with `-variable`, and `grid` |
| [2. A world wider than the window](world.md) | A sky of 900 to 1,600 pixels in a view of 420 | `-scrollregion`, `xview moveto`, a camera, and parallax |
| [3. Wind, lift, and a drag](fly.md) | The flight and the touch control | A physics in one proc, a drag on a canvas, and `canvasx` |
| [4. A bot proves each sky](bot.md) | Levels from a seed that a bot can land | A generator, a bot with the limits of a player, and a search |
| [5. Make it yours](yours.md) | Your own sky and balloon | Small changes to the game |

The whole game is [one Tcl script](../../toys/tinmoon.tcl) of about 1,050 lines.

**Next:** [1. The burner and the fuel](widgets.md).
