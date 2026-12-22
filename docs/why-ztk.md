# Why ztk?

This page explains, with proof, why you might pick ztk. Each number and picture on it comes from the build of this site: `docs/why/measure.tcl` runs in `ztk --headless` each time the site builds, so the page cannot go out of date. The numbers below come from the build `{{why.build}}`.

## An app that an AI agent can test fully, in seconds

A coding agent changes code, runs it, and checks the result, many times an hour. For a user interface, the check is the hard part: most toolkits need a display, a browser, or a device before a test can see a window. ztk was built so that an agent, or a person, can check a window like any other output of a program.

### A window in one process, with no display

`ztk --headless` draws the real widgets with the CPU renderer into a picture. It needs no window server, no browser, and no device.

![A sign-up form with a title, two entries, a check button, and a button](why:form.png)

- **Start, draw, and save:** a process that starts, draws this form, writes a PNG, and ends takes **{{why.start_ms}} ms** (the median of 7 runs).
- **One more picture:** after the window is up, one more picture of it takes **{{why.draw_ms}} ms**.

```sh
ztk --headless --exit-after-frames 1 --screenshot form.png docs/why/form.tcl
```

### Each variation as a picture

One loop makes eight kinds of widget, each in five states, and takes a picture of each with `ztk::snapshot`. The **{{why.sheet_count}}** pictures took **{{why.sheet_ms}} ms** in all. The pages of the [widget reference](widgets/README.md) are made the same way.

![Forty widgets in a grid: buttons, check buttons, radio buttons, entries, combo boxes, scales, and progress bars, each in five states](why:sheet.png)

```tcl
foreach w $cells {
    set png [binary decode base64 [ztk::snapshot $w]]
}
```

### The widget tree as data

`ztk::tree` gives each widget with its class, its box, and whether it is shown. The form above has {{why.tree_count}} widgets; these are the first lines:

```text
{{why.tree}}
```

An agent can read the layout as a list and find a widget of zero size, a widget that is not shown, or a text that does not fit. It does not need a picture for that. [`docs/why/layout-check.tcl`](https://github.com/beetlebugorg/ztk/blob/main/docs/why/layout-check.tcl) is such a check in 30 lines. Here is its output on a window that is too short for its two buttons:

```text
{{why.fault}}
```

The same check found a real fault while this page was written. In the vector example, at its own window size, the buttons **Save** and **Load** of the side panel had no room, and **Export SVG** lost the bottom of its border. The screenshot showed only that something was missing; the tree showed which widgets, and why. The fix is in [ztk#769](https://github.com/beetlebugorg/ztk/pull/769).

### Input as script

`ztk::inject` sends pointer, key, and text events through the same hit test and focus as a real backend. This part of `measure.tcl` clicks the Name entry, types a name, and clicks **Sign up**:

```tcl
lassign [center .name] x y
ztk::inject . press 1 $x $y
ztk::inject . release 1 $x $y
ztk::inject . text "Ada"
lassign [center .go] x y
ztk::inject . press 1 $x $y
ztk::inject . release 1 $x $y
```

The command of the button got the name `{{why.sent}}`. A drag works the same way: the test `dnd: the frame in the middle of a drag shows the dragged rows of a list at the pointer` in `src/tests/dnd.zig` stops a drag halfway and checks the pixels under the pointer. See [Drive a window](debug/input.md).

### The same pixels each time

The {{why.runs}} runs above wrote the same picture each time: **{{why.same_pixels}}** (SHA-256 `{{why.sha}}…`). So a picture compare needs no retry and no tolerance on one machine.

The limits are real:

- **Fonts.** The pictures use the fonts of the system, so two systems can differ.
- **The GPU path.** The renderers of the GPU (Metal, Vulkan, Direct3D, WebGPU) can differ from the CPU renderer by a few levels at the edges.
- **Time.** An animation or a timer depends on time. `ztk::clock` sets the clock of the animations in the headless backend.

### Style diagnostics

`ztk::style diagnostics` gives the problems that the parser found in a style sheet, with their lines. For a sheet with a typo, `button { colr: red; }`:

```text
{{why.diagnostics}}
```

Today the diagnostics name an unknown property. A value that a property cannot take, such as `padding: wide`, has no diagnostic yet ([ztk#771](https://github.com/beetlebugorg/ztk/issues/771)).

### Accessibility as data

ztk draws its own widgets, so it makes the accessibility tree itself: a role, a name, a state, and a box for each widget. The backends give the tree to UI Automation on Windows, AT-SPI on Linux, and the accessibility API of macOS, and the web build gives it as JSON. A Tcl script reads the same nodes with [`ztk::debug access`](commands/debug.md#accessible-nodes), and an agent reads them with the MCP tool `ui_access`. So a check in the process of the app can test that each control has a name and a role. `ztk::debug style` gives the colors of a widget for a check of the contrast.

### One script on each platform

The same Tcl script runs in `ztk --headless`, in a desktop window, in the [web build](web.md), and in an app on a [phone](platforms/phones.md). So the app that the headless check tested is the app that ships, with the same widgets and the same layout.

### The loop of an agent

1. Change the code of the app.
2. Run it headless and write a picture: {{why.start_ms}} ms.
3. Read `ztk::tree` and run the layout check: in the same run.
4. Compare the picture with the last one (`ztk::debug mark` and `ztk::debug diff`, see [Visual diffs](debug/visual-diff.md)).
5. Fix and run again.

The [skill for agents](agents.md) has this loop with the commands.

### Compared with the usual ways

| | ztk `--headless` | A browser with a driver (Playwright) | A native UI test framework (XCUITest, Espresso) | A device farm (Firebase Test Lab) |
|---|---|---|---|---|
| Needs a display or a device | No | No: the browser runs headless ([docs](https://playwright.dev/docs/browsers)) | Yes: a Simulator, an emulator, or a device ([XCUITest](https://developer.apple.com/documentation/xctest/user-interface-tests), [Espresso](https://developer.android.com/training/testing/espresso)) | Yes: devices in a data center ([docs](https://firebase.google.com/docs/test-lab)) |
| The test runs in the process of the app | Yes | No: the driver talks to the browser | XCUITest: no, it drives the app from another process. Espresso: yes | No |
| What the test reads | The widget tree, the pictures, and the state of the script | The DOM and the accessibility tree ([ARIA snapshots](https://playwright.dev/docs/aria-snapshots)) | The accessibility elements (XCUITest) or the view hierarchy (Espresso) | The results of the test framework on each device |
| Start, draw, and picture | {{why.start_ms}} ms, measured above | Not measured here | Not measured here | Not measured here |

This page measures only ztk. The other columns say what each project documents, with a link to its docs.
