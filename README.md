# ztk

**Modern Tk for every screen.** Write one script. Get a fast, smooth app for desktop, phone, and the web.

**Docs and live demos:** https://beetlebug.org/ztk/

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/site/shots/hero-widgets-dark.png">
  <img src="docs/site/shots/hero-widgets-light.png" width="830" alt="A sheet of ztk widgets in cards: buttons, text input, choices, a slider and progress bars, tabs, a tree, a table, and a canvas, with the name of the command of each part.">
</picture>

*The widgets of ztk, each with the name of its command.*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/site/shots/hero-dark.png">
  <img src="docs/site/shots/hero-light.png" width="830" alt="One script on each screen: the game Lamplighter on its title screen, in a large desktop window and on a small iPhone in the iOS Simulator, in landscape.">
</picture>

*One script, three screens: the game Lamplighter, [`docs/toys/native/lamplighter.tcl`](docs/toys/native/lamplighter.tcl), on a desktop, iOS, and Android.*

> [!NOTE]
> AI agents write the code, the tests, and the docs of this project, on purpose. A person sets the direction. [Why](#why-ai-driven)

## What will you build?

- **[A desktop app.](https://beetlebug.org/ztk/quickstart/)** Windows, macOS, and Linux apps from one script, shipped as a single file.
- **[A phone app.](https://beetlebug.org/ztk/platforms/phones/)** Real native screens on iPhone and Android, in the same Tcl you write for the desktop.
- **[A kiosk screen.](https://beetlebug.org/ztk/platforms/linux/features/#a-device-with-no-desktop)** Full-screen, touch-first apps for status boards, check-in desks, and machine panels.
- **[A game or a tool.](https://beetlebug.org/ztk/toys/)** Canvas, animation, keys, and the mouse. Three games walk you through it.

## How it works

You write the same Tcl and Tk commands as always. ztk runs them on a fresh interpreter written in Zig, draws them with each platform's graphics hardware, and lets CSS handle the look. One script covers the desktop, phones, and the web.

#### On the desktop

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://beetlebug.org/ztk/assets/shots/desk-spreadsheet-dark.png">
  <img src="https://beetlebug.org/ztk/assets/shots/desk-spreadsheet-light.png" width="640" alt="The Spreadsheet example in a window: a formula bar, Undo, Copy, and Paste buttons, number formats, and a grid of costs by quarter with totals and percent shares.">
</picture>

*A spreadsheet with 10,000 rows and formulas: [`examples/spreadsheet.tcl`](examples/spreadsheet.tcl).*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://beetlebug.org/ztk/assets/shots/desk-vector-dashboard-dark.png">
  <img src="https://beetlebug.org/ztk/assets/shots/desk-vector-dashboard-light.png" width="830" alt="Two windows side by side. On the left, the Vector example: a tool column, a drawing of a sun over two mountains, and a properties panel. On the right, a status board titled Print farm with three colored tiles and a list of five print jobs with status badges.">
</picture>

*A vector drawing tool and a status board: [`examples/vector.tcl`](examples/vector.tcl) and [`examples/dashboard.tcl`](examples/dashboard.tcl).*

#### Write it once

- **[One script, every screen.](https://beetlebug.org/ztk/platforms/phones/)** The same Tk script runs on Linux, macOS, Windows, the web, iOS, and Android.
- **[Native controls on phones.](https://beetlebug.org/ztk/platforms/ios/)** On iOS and Android, a script builds its screens from the views of the system: navigation stacks, lists, tabs, pickers, and alerts. The Tk widgets work there too.
- **[A modern look.](https://beetlebug.org/ztk/styling/)** A CSS stylesheet styles each widget, in light and dark.
- **[Fast.](https://beetlebug.org/ztk/performance/)** In `zig build bench`, a frame with 1,000 widgets uses 0.85 ms of CPU time at the 99th percentile.
- **[Other languages.](https://beetlebug.org/ztk/other-languages/)** An app in Rust, Go, or JavaScript compiles to WebAssembly and opens a ztk window.

#### Check it and ship it

- **[Made for agents.](https://beetlebug.org/ztk/agents/)** An agent can see the window, read each widget, and click in it, with no display.
- **[Safe to run.](https://beetlebug.org/ztk/security/)** An app from a URL runs in a sandbox with no file, network, or process access.
- **[One command to ship.](https://beetlebug.org/ztk/install/#an-app-in-one-file)** `ztk bundle` writes the app for each desktop and phone platform.
- **[No library to install.](https://beetlebug.org/ztk/references/)** ztk uses the platform, the ztcl interpreter, and the Zig standard library. The decoders of JPEG and WebP are compiled in.

## Install

| Platform | Install |
|---|---|
| macOS | `brew install beetlebugorg/tap/ztk`, or the `.tar.gz` of a [release](https://github.com/beetlebugorg/ztk/releases) |
| Linux | `brew install beetlebugorg/tap/ztk`, or the static `.tar.gz` of a [release](https://github.com/beetlebugorg/ztk/releases) |
| Windows | The `.zip` of a [release](https://github.com/beetlebugorg/ztk/releases) |
| iOS and Android | `ztk bundle` writes the app from your script: [Touch and the screen](https://beetlebug.org/ztk/platforms/phones/) |
| Web | `npm install @beetlebug/ztk` |

[Install](https://beetlebug.org/ztk/install/) has the build from source. [Programs, SDKs, and runtimes](https://beetlebug.org/ztk/sdks/) tells which form of ztk you need, also the SDK for an app in Go, Rust, or C.

## Example

```tcl
ttk::label .title -text "Hello from ztk"
ttk::entry .name -textvariable name
ttk::button .greet -text "Greet" -style Accent.TButton -command {set msg "Hello, $name!"}
ttk::label .msg -textvariable msg
pack .title .name .greet .msg -padx 12 -pady 4 -anchor w
ttk::style configure Accent.TButton -foreground white -background #2563eb
```

```sh
ztk hello.tcl
```

## Documentation

- [The ztk program](https://beetlebug.org/ztk/cli/): each flag of the command line, and `ztk bundle`
- [Security model](https://beetlebug.org/ztk/security/): what a script and an app from a URL can reach, and how to report a vulnerability
- [Quick start](https://beetlebug.org/ztk/quickstart/) and [the widgets](https://beetlebug.org/ztk/widgets/)
- [Styling and themes](https://beetlebug.org/ztk/styling/) and [animation](https://beetlebug.org/ztk/animation/)
- [Apps in Rust, Go, C, or JavaScript](https://beetlebug.org/ztk/other-languages/): a program that compiles to WebAssembly makes a native ztk window. The [demos](https://github.com/beetlebugorg/ztk-wasm-demos) have a spreadsheet and a vector app in each language.
- [On the web](https://beetlebug.org/ztk/web/), [On Linux](https://beetlebug.org/ztk/platforms/linux/), [On macOS](https://beetlebug.org/ztk/platforms/macos/), [On Windows](https://beetlebug.org/ztk/platforms/windows/), and [embed in Zig](https://beetlebug.org/ztk/embedding/)
- [Touch and the screen](https://beetlebug.org/ztk/platforms/phones/), [On iOS](https://beetlebug.org/ztk/platforms/ios/), and [On Android](https://beetlebug.org/ztk/platforms/android/)
- [For agents](https://beetlebug.org/ztk/agents/): the tools that see, read, and drive a window
- [Tk apps on ztk](https://beetlebug.org/ztk/apps/) and [the games](https://beetlebug.org/ztk/toys/)
- [The ztk:: commands](https://beetlebug.org/ztk/commands/) and [debugging](https://beetlebug.org/ztk/debugging/): [visual diffs](https://beetlebug.org/ztk/debugging/visual-diff/), traces, slow frames, and the MCP tools
- [Performance](https://beetlebug.org/ztk/performance/) and [differences from Tk](https://beetlebug.org/ztk/differences/)
- For contributors: [docs/dev/](docs/dev/README.md) has the plan, the task lists, and the reports.

## Why AI-driven

**This project is 100% AI-driven, on purpose.** AI agents write the code, the tests, and the docs. A person sets the direction.

It is an experiment in how far a project can go when you let go of how software "should" be developed and move as fast as the agents permit. An optimization that was too much work before is a 15-minute change now, so we try each one.

The world changed. Tk looks like a toolkit for people to learn. ztk is for AI. It is for agents.

## Status

ztk is experimental, and it is not yet a drop-in Tk. [Differences from Tk](https://beetlebug.org/ztk/differences/) lists what is missing, such as text peers and the selections of the system. AI coding agents wrote the code and the docs, under human direction. Review the code before you depend on it. The [plan](docs/dev/plan.md#11-stages) has the roadmap, and the [issues](https://github.com/beetlebugorg/ztk/issues) take bug reports and requests.

On the test suite of Tk 8.6.16, 8,961 of the 8,973 tests that apply pass (99.9 %). On the test suite of Tk 9.1.0, 10,407 of the 10,683 tests that apply pass (97.4 %). The runs are from 2026-12-11. [Compatibility](https://beetlebug.org/ztk/compatibility/) has each area and each file.

## Contributing

A contribution starts in a [Discussion](https://github.com/beetlebugorg/ztk/discussions): a bug with the smallest script that shows it, or an idea with the use that you have for it. A maintainer makes an issue from the Discussion, and an AI agent of the project does the work of the issue. Do not open an issue or a pull request yourself. [CONTRIBUTING.md](https://beetlebug.org/ztk/contributing/) has the steps, and [DISCUSSIONS.md](https://github.com/beetlebugorg/ztk/blob/main/DISCUSSIONS.md) has what a discussion of a bug, an idea, or a question must give.

## Contact

Write to [opensource@beetlebug.org](mailto:opensource@beetlebug.org) about ztk. Start a [Discussion](https://github.com/beetlebugorg/ztk/discussions) for a bug or a request, and report a security problem as [SECURITY.md](https://beetlebug.org/ztk/security/) says.

## License

The code is BSD-2-Clause: see [LICENSE](LICENSE). The code examples of the documentation are BSD-2-Clause too. The lamplighter mascot in `docs/site/mascot/` is not under this license: see [The mascot](https://beetlebug.org/ztk/mascot/). ztk has no code of Tk.

The documentation and the website are [CC BY-NC-SA 4.0](LICENSE-docs): share and adapt them with credit, under the same license, and not for commercial use.

[References](https://beetlebug.org/ztk/references/) credits Tk and the other sources.
