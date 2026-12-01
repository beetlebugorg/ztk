# Learn Tk with games

Three small games, each one Tcl script for ztk, run in this page. Play them here, then follow a tutorial that builds the game and teaches the parts of Tk that it uses.

<!-- toy-picker -->

## The three tutorials

### Skate Pond

![Skate Pond: a purple pond of the generator with thin ice, snowflakes, and the card of the level](site/shots/game-skatepond-iris.png)

A sliding puzzle on a frozen pond, with a listbox as the bag. You learn the canvas and its items, a game loop with `after`, keys and touch on a canvas, path finding for a tap, and levels from a seed that a solver proves.

[Build Skate Pond](games/skatepond/README.md)

### Lamplighter

![Lamplighter: the hero at a lit lamp in the street Gatehouse, with the tab "Gatehouse ●" over the street](site/shots/game-lamplighter-lamp.png)

A platform game in a hill town at nightfall, with the tabs of a `ttk::notebook` as its streets. You learn the notebook, a sky that the code paints, a jump with gravity, and an endless street that scrolls and proves each piece with the physics of the game.

[Build Lamplighter](games/lamplighter/README.md)

### Tin Moon

![Tin Moon: the balloon over the plains of a green sky at dawn, with dust in the air](site/shots/game-tinmoon-sky.png)

A balloon flight, where a `ttk::scale` is the burner and each layer of the sky has its own wind. You learn widgets that share a variable with the game, a world wider than the window, a drag on a canvas, and a bot that flies each level before the game offers it.

[Build Tin Moon](games/tinmoon/README.md)

## Play

- Click the frame, or press Enter on its button, to give the game the keys. A ring shows that the game has them.
- The arrow keys or W, A, S, and D move. Space or Z is A, and X is B. Enter starts.
- Escape or P pauses the game and gives the keys back to the page. The page scrolls as usual while the game has no keys.
- "Pause" under the frame, a click outside the frame, a scroll of the frame off the screen, and a tab in the background also pause the game. A click or a tap on the game goes only to the game, and the other buttons under the frame keep the game running. Click or tap the frame again to play on.
- A gamepad works while the game has the keys.
- On a touch screen, tap the frame to play. Each game reads taps, swipes, and drags on the game itself, so no pad or button covers the screen. The tables under [Touch](#touch) give the gestures of each game. A drag on the game does not scroll or zoom the page.
- "Full screen" under the frame shows the game on the whole screen, at the largest size that fits. A turn of the phone keeps the game where it is. Safari on an iPhone has no full screen for a part of a page, so there the game fills the browser window, and the bars of the browser stay.
- The sound and the music are off until you turn them on under the frame. "Shake off" turns off the screen shake and the flashes.
- Each game keeps your open levels and your best scores in this browser only.

## Touch

Each game reads touch on its own canvas with Tk bindings of the pointer: `<ButtonPress-1>`, `<B1-Motion>`, and `<ButtonRelease-1>`. The same script gives the same gestures on the page, on Android, and on iOS. A click of a mouse is a tap too. A tap on the left third of a title screen goes to the level before, a tap on the right third goes to the next level, and a tap in the middle starts. The keys and a gamepad play each game as before.

### Lamplighter

On a touch screen the hero walks by itself, and a tap does the one action that matters: a jump. A lamp lights when the hero touches it, as with the keys, so a jump at the right place lights a high lamp. The game has two modes:

- The endless run is the last entry of the title, after Continue and the picker of all levels ([Levels and saves](#levels-and-saves)). It is one street with no end, made ahead of the view from the pieces of the levels: lamps at walking height, high lamps, gaps of water, steps up and down, and boards that break. The speed, the width of the gaps, and the speed of the night go up with the distance. The run ends when the night falls or when the hero falls into the water. The score is 10 for each lamp and 1 for each 10 pixels, and the game keeps the best score.
- The levels: Continue, or a card of the picker, starts a level. In the five levels made by hand, on a touch screen, the hero walks by itself too. It turns back at the closed gate and at the left edge, so it can go back to a lamp that it missed, and it waits at a wall for a jump. A press of Left or Right gives the walk back to the keys.

| Gesture | Effect |
|---|---|
| Tap on the street | Jump, always to the full height. |
| Tap on the mark II at the top right | Pause. |
| Tap while paused | Play on. A tap on the left third goes to the title. |
| Tap after the end of a run or a level | Run again, or the next level. A tap on the left third goes to the title. |

The generator of the run has a seed: a seed gives the same street on each platform. It shows the seed at the end of a run, and `set ::toy(seed) N` before a run picks one. Before the generator adds a piece of street, it runs the physics of the game over the piece for each frame of a tap, and keeps the piece only when a span of at least 8 frames (133 ms) of taps passes it, or when no tap is needed. A piece that fails becomes easier and is tried again. A piece that scrolls off the left goes with its canvas items, so the count of items stays the same over a long run. The game plays in landscape.

### Skate Pond

| Gesture | Effect |
|---|---|
| Swipe on the pond | Push the skater that way, as an arrow key does. |
| Tap a square | Skate there by the fewest pushes. A search over the slides of the pond finds the pushes, so a tap does only what the arrow keys can do, and never ends in the water. A gold ring marks the square. |
| Tap near a square | The squares are smaller than a finger on a phone, so a tap goes to the nearest square where the skater can stop, within one square of the tap. A red cross marks a tap with no way. |
| Tap the skater, or the water or the rock in front of it | Use the plank or the pick, as A does. |
| Tap an item of the bag | Select it. |
| Tap Undo or Restart under the bag | Take back a move, or start the level again. |

The game plays in landscape and in portrait. In a window that is taller than wide, the side panel goes under the pond.

### Tin Moon

| Gesture | Effect |
|---|---|
| Drag up or down on the sky | Move the burner: 110 pixels of drag go from no heat to full heat. The heat stays when the finger lifts, and a bar beside the finger shows it. |
| Drag the scale | Move the burner, as before. |
| Tap on the mark II at the top right | Pause. A tap plays on. |
| Tap after a landing | The next level. A tap on the left third flies the level again. |
| Tap after a crash | Fly the level again. |

The game plays in landscape.

## Levels and saves

Each game has its levels made by hand first, then levels from a generator. The title has Continue, the first open level that is not done, and the picker of all levels. A level opens when one of the three levels before it is done, so a hard level does not block the game. Each game keeps your open levels and your stars in this browser only. [Skate Pond 6: Levels from a seed](games/skatepond/levels.md) explains the generator and the solver.

## Play outside the page

Each game runs as an app on a desktop, Android, or iOS, with no change: `docs/toys/native/NAME.tcl` sources the game and then `docs/toys/native/toyhost.tcl`, a host of the keys, of the screen, and of the saved state that uses only public commands of ztk. Skate Pond needs no host: it runs on [`ztk::game`](commands/game.md) ([Skate Pond 8: Save and run everywhere](games/skatepond/everywhere.md)).

```sh
ztk docs/toys/native/lamplighter.tcl
ztk bundle -o Lamplighter.apk --target aarch64-linux-android docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl
```
