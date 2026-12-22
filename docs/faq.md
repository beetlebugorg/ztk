# FAQ

## Is ztk a drop-in replacement for Tk?

Not yet. ztk has the widgets on [the widgets page](widgets/README.md), and a script that uses only those runs in ztk and in `wish` 8.6. [Differences from Tk](differences.md) lists what is missing.

On the test suite of Tk 8.6.16, 9,207 of the 9,207 tests that apply pass (100.0 %). On the test suite of Tk 9.1.0, 11,093 of the 11,093 tests that apply pass (100.0 %). The runs are from 2026-12-17. [Compatibility](compatibility.md) has each area and each file.

## Does it use the code of Tk?

No. ztk has no code of Tk, and the only libraries it links are the decoders of JPEG and WebP, compiled in from source. It runs on [ztcl](https://beetlebug.org/ztcl/), a Tcl 8.6 interpreter in Zig. [References](references/README.md) credits Tk and the other sources.

## Can I keep my look of Tk?

Yes. `ztk::style theme classic` or `ttk::style theme use classic` gives the reliefs and the gray of Tk on X11. [Styling and themes](styling.md) shows both themes.

## Which platforms does it run on?

Linux with Wayland, Windows with Win32 and Direct3D 12 ([Windows](platforms/windows/README.md)), the browser, and a headless backend on Linux, macOS, and Windows. macOS has AppKit and Metal ([macOS](platforms/macos/README.md)).

## Why does `ztk bundle` ask to download a runtime?

An app for another platform, such as an iPhone, an Android phone, or Windows, has the `ztk` program of that platform in it: its runtime. Your `ztk` has only the runtime of your own computer, so it asks before it downloads another one from the release of its version on GitHub, and it checks the signature of the project and the SHA-256 of each file. `ztk runtime install TARGET` downloads one ahead of time, `--yes` or `ZTK_RUNTIME_DOWNLOAD=1` allows the download in CI, and `zig build runtimes` builds them from source. See [Runtimes](runtimes.md).

## Why does my script fail with `invalid command name "open"`?

The `ztk` program gives a script `file`, `channels`, and `clock` by default, so `open` works there. A program that embeds the ztk library gives a script only the capabilities that it turns on, and a script in the browser has no file access. An app from a URL has no capability. [Security](../SECURITY.md) has each default.

## Does it work with screen readers?

Yes, on most systems. In the browser, ztk keeps a hidden tree of elements with ARIA roles, names, and values over the canvas ([Screen readers](web.md#screen-readers)). On the desktop and on iOS, the screen reader of the system reads the Tk widgets of each window, follows the keyboard focus, and presses a button:

| System | Screen reader | Page |
|---|---|---|
| Windows | Narrator and the others, through UI Automation | [Screen readers](platforms/windows/widgets.md#screen-readers) |
| macOS | VoiceOver, through the accessibility API of AppKit | [VoiceOver](platforms/macos/features.md#voiceover) |
| Linux on Wayland | Orca, through AT-SPI | [Screen readers](platforms/linux/features.md#screen-readers) |
| iOS | VoiceOver | [VoiceOver](platforms/ios/features.md#voiceover) |

On Android, TalkBack reads the native views of `ztk::android`, and the Tk widgets are not in its tree yet. On X11 a screen reader does not see the widgets. `tk accessible check_screenreader` gives 1 where the backend gives the tree to a screen reader ([`tk accessible`](commands/accessible.md)).

## Who wrote ztk?

ztk is a project of [beetlebug](https://github.com/beetlebugorg). The code and the docs were written largely with AI coding agents, under human direction. Review the code before you depend on it.

## Where is the roadmap?

The [plan](dev/plan.md#11-stages) has the stages. Report bugs and requests in the [issues](https://github.com/beetlebugorg/ztk/issues).
