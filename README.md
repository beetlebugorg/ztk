# ztk

> [!IMPORTANT]
> **This project is 100% AI-driven, on purpose.** AI agents write the code, the tests, and the docs. A person sets the direction.
>
> It is an experiment in how far a project can go when you let go of how software "should" be developed and move as fast as the agents permit. An optimization that was too much work before is a 15-minute change now, so we try each one.
>
> The world changed. Tk looks like a toolkit for people to learn. ztk is for AI. It is for agents.

Tk, rebuilt in Zig. ztk runs Tk scripts on the [ztcl](https://github.com/beetlebugorg/ztcl) interpreter, with a GPU renderer, a modern look from CSS, smooth animation, and a WebAssembly build for the browser.

**Docs and live demos:** https://beetlebug.org/ztk/

![The widget gallery drawn by ztk: buttons, switches, radio buttons, entries, a scale, ttk widgets, and a canvas in cards](docs/site/shots/gallery-light.png)

- **Tk scripts.** The widgets of Tk 8.6, among them `text`, `canvas`, `listbox`, `menu`, `ttk::notebook`, `ttk::treeview`, and the other `ttk` widgets, with `pack`, `grid`, `place`, `bind`, and the option database. Each example also runs in `wish` 8.6, and [well-known Tk apps](https://beetlebug.org/ztk/apps/) run with no change.
- **Native on each desktop.** Its own Wayland and X11 clients on Linux, AppKit with Metal on macOS, and Win32 with Direct3D 12 on Windows, with the tray, drag and drop, and the dialogs of each system. `ztk bundle` makes one program for each platform from any host.
- **A modern look.** A stylesheet in a subset of CSS styles each widget, with a dark scheme, transitions, and a classic theme with the look of Tk.
- **Fluid.** A frame with 1,000 widgets uses 0.85 ms of CPU time at the 99th percentile, and a render thread draws animations while the script is busy.
- **On the web.** The same scripts run in the browser with WebGPU, WebGL 2, or a 2D canvas.
- **No third-party library.** ztk uses the platform, ztcl, and the Zig standard library. `ztk::terminal` uses libghostty-vt through ztcl.

## Install

```sh
npm install @beetlebug/ztk     # for the web
```

[Install](https://beetlebug.org/ztk/install/) has the release binaries and the build from source.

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
- [Apps in Rust, Go, or JavaScript](https://beetlebug.org/ztk/wasm-apps/): a program that compiles to WebAssembly makes a native ztk window. The [demos](https://github.com/beetlebugorg/ztk-wasm-demos) have a spreadsheet and a vector app in each language.
- [On the web](https://beetlebug.org/ztk/web/), [On Linux](https://beetlebug.org/ztk/linux/), [On macOS](https://beetlebug.org/ztk/platforms/macos/), [On Windows](https://beetlebug.org/ztk/windows/), and [embed in Zig](https://beetlebug.org/ztk/embedding/)
- [The ztk:: commands](https://beetlebug.org/ztk/commands/) and [debugging](https://beetlebug.org/ztk/debugging/)
- [Performance](https://beetlebug.org/ztk/performance/) and [differences from Tk](https://beetlebug.org/ztk/differences/)
- For contributors: [docs/dev/](docs/dev/README.md) has the plan, the task lists, and the reports.

## Status

ztk is experimental, and it is not yet a drop-in Tk. [Differences from Tk](https://beetlebug.org/ztk/differences/) lists what is missing, such as `send` and the selections and clipboard of the system. AI coding agents wrote the code and the docs, under human direction. Review the code before you depend on it. The [plan](docs/dev/plan.md#11-stages) has the roadmap, and the [issues](https://github.com/beetlebugorg/ztk/issues) take bug reports and requests.

## Contributing

A contribution starts in a [Discussion](https://github.com/beetlebugorg/ztk/discussions): a bug with the smallest script that shows it, or an idea with the use that you have for it. A maintainer makes an issue from the Discussion, and an AI agent of the project does the work of the issue. Do not open an issue or a pull request yourself. [CONTRIBUTING.md](https://beetlebug.org/ztk/contributing/) has the steps.

## Contact

Write to [opensource@beetlebug.org](mailto:opensource@beetlebug.org) about ztk. Start a [Discussion](https://github.com/beetlebugorg/ztk/discussions) for a bug or a request, and report a security problem as [SECURITY.md](https://beetlebug.org/ztk/security/) says.

## License

BSD-2-Clause. See [LICENSE](LICENSE). ztk has no code of Tk. [References](https://beetlebug.org/ztk/references/) credits Tk and the other sources.
