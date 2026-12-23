# src/tests: the unit tests of ztk

These tests run ztk inside one test program, with no real window. Most of them start a complete app on the headless backend, run a few lines of Tcl, send a click or a key, and compare the result with a text in the test. For a command of Tk, that text is the answer of the real Tk (`wish` 8.6.16). Some tests draw a frame and compare it with a stored picture.

The tests that need a real window system, a phone, or a browser are scripts in [tests/](../../tests/README.md).

## How the tests are found

Zig runs only the tests that the root file reaches. The root is `src/ztk.zig`. Its `test` block imports each file of this folder by name:

```zig
_ = @import("tests/button.zig");
```

**A new test file with no such line does not run, and no error tells you.** The block has several groups, so that a computer with little memory can compile one part at a time (`-Dtest-group=N`). Put the line in any group.

Tests of one module can also be in the module, in its own `test` blocks. The rule is in [architecture.md](../../docs/dev/architecture.md): new tests of one module go in that module or beside it in `NAME_tests.zig`, and this folder is for tests of two or more modules. Many older files here test one widget and have not moved.

## How a test works

Read the test "button: the pointer paths" in `button.zig`. Its first lines, with the helpers `setup`, `center`, and `n` of that file written out:

```zig
var h: Harness = undefined;
try h.init();
defer h.deinit();
_ = try h.eval("set n 0; button .b -text OK -command {incr n}; grid .b -padx 20 -pady 20; update");
const c = center(&h, ".b");
h.head.click(h.win, c[0], c[1]);
try h.update();
try t.expectEqualStrings("1", try h.eval("set n"));
```

1. `Harness` in `src/testing.zig` makes an interpreter, an `App`, and a `Headless` backend. The backend stands in for the window system.
2. `h.eval` runs Tcl and gives the result as text. `h.evalError` expects an error and gives its message.
3. `h.head` is the fake window system. It has `click`, `press`, `typeText`, `resize`, and `advance`, which moves the clock. The input goes through the same event code as the input of a real window.
4. `h.update` runs the pending work, as `update` does in a script.
5. `h.deinit` ends the app. The testing allocator then reports each leak.

## Golden pictures

`expectGolden("button-hover", image, .{})` compares a frame with `tests/golden/button-hover.png`. A difference writes `button-hover.actual.png` and `button-hover.diff.png` next to the stored file, with the changed pixels in red. Open them first. `expectScene` compares the list of shapes before they are drawn with the text file `NAME.scene.txt`, and prints the lines that differ.

`ZTK_UPDATE_GOLDEN=1` writes the stored files again. Use it for a change of the look that somebody asked for. Rule 8 of [AGENTS.md](../../AGENTS.md) forbids it as a way to make a test pass.

## Where to look

| To test | Open |
|---|---|
| A widget | The file with its name, such as `listbox.zig`. `textw.zig` is the text widget, and `text.zig` is fonts and shaping. |
| `pack` and `place`, `grid`, or `flex` | `pack.zig`, `grid.zig`, `flex.zig` |
| `bind`, focus, and events | `bind.zig`, `focus.zig` |
| A callback that destroys a widget | `lifetime.zig`, and `stress.zig` for random runs |
| CSS and themes | `css.zig` for the parser, `style.zig` for the cascade |
| Drawing on the CPU | `scene.zig` |
| Drawing on a GPU | `vulkan.zig`, `metal.zig`, `d3d12.zig` |
| The Zig API and the C ABI | `api.zig`, `api2.zig` |
| The native look of a system | `aqua_look.zig`, `aqua_pixels.zig`, `fluent_look.zig` |
| Native screens of a phone, on fake views | `native_views.zig`, `native_choice.zig` |
| The on-screen keyboard | `keyboard.zig`, which runs the `keyboard*.tcl` files |

## What to watch out for

- **The harness must not move after `init`.** Declare it with `undefined` and call `init` on it, as above.
- **Transitions are off.** A frame shows the end state. Use `initAnimated` for a test of the animation.
- **The harness has the modern look by default.** Ember, the default look of an app, needs `next_ember = true` before `init`.
- **A test that passes prints no line.** The build shows any line on stderr as a failed command. Use `note` and `skip` of `src/testing.zig` for text.
- **The JIT of ztcl is off here.** The harness turns it off because of the memory that its stack traces use.
- **Expected texts of a Tk command come from a real `wish`.** The top of a file such as `pack.zig` names the release, 8.6.16. Run the command there. Do not copy the text that ztk gives today.
- **A test that opens a window needs `ZTK_TEST_WINDOWS=1`.** Without it, the tests of Win32 and AppKit windows skip.

## Run them

```sh
zig build test
zig build test -Dtest-filter=button
ZTK_TEST_VERBOSE=1 zig build test
```

The filter is a part of the test name, and most names start with the name of the subject. The verbose run gives the reason of each skip. The compile of the test binary needs a lot of memory. [AGENTS.md](../../AGENTS.md) has the memory cap to use.
