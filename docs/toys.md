# Toys

Three games made with ztk. Each one runs in the page as WebAssembly, and a widget of Tk is part of its play: the tabs of a `ttk::notebook` are the streets of Lamplighter, a `listbox` is the bag of Skate Pond, and a `ttk::scale` is the burner of Tin Moon. Each game is a short Tcl script, and you can read and change its code under the frame.

<!-- toy-picker -->

## Play

- Click the frame, or press Enter on its button, to give the game the keys. A ring shows that the game has them.
- The arrow keys or W, A, S, and D move. Space or Z is A, and X is B. Enter starts.
- Escape or P pauses the game and gives the keys back to the page. The page scrolls as usual while the game has no keys.
- A gamepad works while the game has the keys.
- On a touch screen, tap the frame to play. Each game reads taps, swipes, and drags on the game itself, so no pad or button covers the screen. The tables under [Touch](#touch) give the gestures of each game. A drag on the game does not scroll or zoom the page.
- "Full screen" under the frame shows the game on the whole screen, at the largest size that fits. A turn of the phone keeps the game where it is. Safari on an iPhone has no full screen for a part of a page, so there the game fills the browser window, and the bars of the browser stay.
- The sound and the music are off until you turn them on under the frame. "Shake off" turns off the screen shake and the flashes.
- Each game keeps your open levels and your best scores in this browser only.

## Touch

Each game reads touch on its own canvas with Tk bindings of the pointer: `<ButtonPress-1>`, `<B1-Motion>`, and `<ButtonRelease-1>`. The same script gives the same gestures on the page, on Android, and on iOS. A click of a mouse is a tap too. A tap on the left third of a title screen goes to the level before, a tap on the right third goes to the next level, and a tap in the middle starts. The keys and a gamepad play each game as before.

### Lamplighter

On a touch screen the hero walks by itself, and a tap does the one action that matters: a jump. A lamp lights when the hero touches it, as with the keys, so a jump at the right place lights a high lamp. The game has two modes:

- The endless run is the last entry of the title, after Continue and the picker of all levels ([Levels](#levels)). It is one street with no end, made ahead of the view from the pieces of the levels: lamps at walking height, high lamps, gaps of water, steps up and down, and boards that break. The speed, the width of the gaps, and the speed of the night go up with the distance. The run ends when the night falls or when the hero falls into the water. The score is 10 for each lamp and 1 for each 10 pixels, and the game keeps the best score.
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

### The contract of a host

A game that reads touch on its own canvas sets `toy(direct)` to 1 in its first `array set toy`. The page and the native host then show no touch buttons, and the game gets the whole screen. The host sets `toy(touch)` to 1 on a touch screen, and the game reads it for the texts of its screens and for the walk of Lamplighter. `toy(orient)` gives the orientations of the game (`landscape`, `portrait`, or `any`) to the native host, and `toy(help)` gives the line of the cover of the page. A game with no `toy(direct)` gets the touch buttons as before.

## Levels

Each game has its levels made by hand first, then a list of levels from a generator with a seed. The title has Continue, the first open level that is not done, and the picker of all levels: cards with a picture of each level, its stars, and the letters of its modifiers. A level opens when one of the three levels before it is done, so a hard level does not block the game. Each game keeps the best result and the stars of each level in `toy(save)`.

The generator of each game makes a level from its seed and its parameters, the same level on each platform. A solver or a bot proves each level before the game offers it, and `tests/toys.sh` proves each shipped level again. `tools/toys-curate.tcl` made the shipped lists: it made many levels for each idea, kept the levels that its solver or bot passes with a way of a good length, and put them in order from easy to hard, in groups that share a theme.

| Game | Levels | The generator | The proof | Modifiers |
|---|---|---|---|---|
| Skate Pond | 7 by hand and 45 from the generator | A pond of 12 by 9 squares in a style: open ice, snowbanks, a wall of rocks with a pick, or open water with a plank and snow beside it. The flag goes on the square that needs the most moves to reach, and for rocks and water, on a square that no way reaches without the item. | A search by breadth over the states of the rules (the square, the way the skater faces, the pond, the bag, the selected item, and the flakes) finds the shortest way. Par is its length. A pond with no way, a way out of the range of its idea, a style whose way does not use its item, or a modifier that does not change the way is dropped. | Thin ice (it cracks into water behind the skater), Every flake (the flag counts after each snowflake), Move limit (par is the most moves). |
| Lamplighter | 5 by hand and 38 streets, and the endless run | A street of the endless run with a length, a style (the town, roofs, the canal, or the orchard: a mix of the pieces), and a difficulty at the start, with a gate at its end. | The generator proves each piece with the physics of the game (a span of 8 frames of taps, or no tap). A bot taps at the middle of each span and must reach the gate with the night under 80 percent. | Every lamp (a lamp behind the hero that is not lit ends the try), Short night (the night comes 1.6 times as fast), Fast walk (0.3 pixels a frame faster). |
| Tin Moon | 5 by hand and 51 skies | A sky with a width, 1 to 3 layers of wind, a ground in a style (plains, hills, spires, or a canyon with the pad low in it), a pad at the far end, motes, and fuel. | A bot flies the physics of the game: it moves the burner no faster than a held key does (0.025 a frame) toward a height, and a search over the heights of the layers finds a plan that lands on the pad. The list keeps the plan, and the test flies it again. | Gusts (the wind turns back for 3 s of each 8 s), Heavy cargo (less lift), Low fuel (70 in place of 100), Every mote (the pad counts after each mote). |

A street of the generator plays as the endless run: the hero walks by itself, and a tap, A, or Up jumps. In a picker, a tap on a card plays its level, and the arrows under the cards turn the page; with the keys, the arrows move, A plays, and B goes back.

"New set" in the picker of Skate Pond makes eight more ponds from new seeds, after the shipped list, and the solver proves each one. The code of a level (`SP-12`, or `SP-` and the seed for a pond of New set) is in the side panel. The endless run of Lamplighter, with its best score, is the open end of that game.

### Themes

Each level of a generator has a theme from a seed, drawn with canvas items: the colors of the game turned to a hue and a time of day, and a weather (falling snow on a pond; rain, snow, or fireflies on a street; snow or dust in a sky). A theme passes rules of contrast (the ratio of WCAG 2) before it ships: on a pond, the water, the rocks, the coat of the skater, the flag, and the snowflakes on the ice (3 to 4.5); on a street, the text and the gold of a lamp on the sky of the night (4.5 and 6) and the cloak on the ground (2.5); in a sky, the balloon and the motes on the sky and the pad on the ground (3). A color that fails gets lighter or darker until it passes. Each game draws its own background, so a theme looks the same in a light and a dark page.

### The time of play

`tools/toys-curate.tcl` estimates the time of a new player from the way of the solver or the flight of the bot:

| Game | Levels of the generator | Estimate |
|---|---|---|
| Skate Pond | 45 | 80 minutes |
| Lamplighter | 38 | 67 minutes, and the endless run |
| Tin Moon | 51 | 67 minutes |

- Skate Pond: 20 s to read a pond and 5 s for each move, times 1 + 0.1 for each move past 5 and for each modifier.
- Lamplighter: 10 s and the time of the walk of the bot, times 1.5 + 0.3 for each modifier + the difficulty at the start.
- Tin Moon: 15 s and 1.3 times the time of the flight of the bot, times 1.5 + 0.3 for each modifier.

The factors stand for the tries of a person on a harder level. They are guesses: no person played the levels to measure them, and a player who knows such games can be much faster. The levels made by hand add about 10 minutes to each game.

## Play outside the page

Each game runs as an app on a desktop, Android, or iOS, with no change: `docs/toys/native/NAME.tcl` sources the game and then `docs/toys/native/toyhost.tcl`, a host of the keys, of the screen, and of the saved state that uses only public commands of ztk ([Touch and the screen](platforms/phones.md#an-example-the-games-of-the-toys-page)).

```sh
ztk docs/toys/native/lamplighter.tcl
ztk bundle -o Lamplighter.apk --target aarch64-linux-android docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl
```

## How the games are made

Each game is one Tcl script for ztk, from 480 to 1,040 lines. The design notes give the goals, the controls, the levels, and the checks of each game:

- [Lamplighter](build/lamplighter.md)
- [Skate Pond](build/skatepond.md)
- [Tin Moon](build/tinmoon.md)

The sound is made at run time in the page, with oscillators and noise of the Web Audio API. No game uses a sample, a font of its own, or an image file.
