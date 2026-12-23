# game: the loop, input, and saves of a 2D game

`ztk::game` gives a script the parts that each small game needs: a loop with a fixed step, named actions in place of raw keys, random numbers from a seed, a fit to the screen, and saves. It draws no picture. A game draws with a canvas or other widgets.

## How it works

The path of a jump, after `ztk::game action jump -keys space` and `ztk::game loop -update step`:

1. The player presses Space. `deliver` in `src/bind.zig` gives each event to `onEvent` in `game.zig` before the bindings run, and `onEvent` gives the key to `Input.key` (`input.zig`). The action gets the flag of a pending press.
2. The backend sends a frame event. `onFrame` adds the time since the last frame to an accumulator and runs one step for each whole 1/rate of a second, up to `-maxsteps` steps.
3. Each step starts with `Input.latch`. The pending press becomes the state of this step. Then the script `step` runs, and `ztk::game pressed jump` gives 1.
4. After the steps, the `-draw` script runs one time. The normal paint of the window follows.

`ztk::game view` is Tcl code in `src/library/game.tcl`. It zooms the window so that the game fits.

## Where to look

| To change | Open |
|---|---|
| The timing, the pause, or the budget of a step | `onFrame`, `schedule`, and `run` in `game.zig` |
| Keys, touch zones, swipes, or an axis | `input.zig` |
| The save files and their limits | `store.zig` |
| The folder of the saves | `storeAt` in `game.zig` |
| The fit to the screen | `src/library/game.tcl` |

## What to watch out for

- The same input must give the same game on each platform. The accumulator counts in integers, and the random numbers come from integer state, so keep floats out of the timing.
- A press between two steps must not get lost. Change the input state only through the pending flags and `latch`.
- An error in a step, or a step over its budget, stops the loop. The error goes to `bgerror`.
- `ztk::game step` and a change of the loop with `ztk::game loop` give an error when they run inside a step.
- A save is data. The name is checked before it becomes a path, and the text is read as a list and never evaluated.
- `ztk::game action` and `ztk::game axis` store the texts of `-pad` and `-tilt` and give them back. No code in this folder reads a gamepad or a motion sensor, so the two options change no action and no axis, and `ztk::game pad list` gives an empty list. The design page has them as a later stage.

## How to test it

```sh
zig build test -Dtest-filter=game
tests/game.sh
```

The tests of the loop are in `game_tests.zig`. The filters `input` and `store` select the tests of the other files. `tests/game.sh` needs a build. It plays the example of the user page two times in `ztk --headless`, with a save between the runs.

## More

- [Games: the loop and actions](https://beetlebug.org/ztk/game-loop/), a full example
- [`ztk::game` for users](https://beetlebug.org/ztk/commands/game/)
- [The design and its later stages](../../docs/dev/game-apis.md)
