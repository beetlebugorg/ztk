# Install

ztk is one program file. It has the interpreter, the widgets, and the fonts in it, so there is nothing else to install. The download is about 20 MB, and 31 MB when it is unpacked.

You want to look first? Open the [playground](https://beetlebug.org/ztk/play/index.html): it runs ztk in your browser, and you can change each example there.

## With Homebrew

On macOS and Linux, this is the shortest way:

```sh
brew install beetlebugorg/tap/ztk
```

`brew upgrade ztk` gets the next release later.

## With a download

This is the way on Windows, and on each computer without Homebrew. [Download](download.md) has the file for your computer, and the commands that unpack it and put `ztk` where the terminal finds it.

## See that it works

Print the version of `ztk`:

```sh
ztk --version
```

When you see a number, you are ready for the [quick start](quickstart.md), where you make your first window.

When the terminal does not find `ztk`, the folder of the program is not on your `PATH`. Open a new terminal first, because an old one still has the old `PATH`.

## In your own web page

A web page gets ztk from npm. [On the web](web.md) shows what to do with it:

```sh
npm install @beetlebug/ztk
```

## From the source

Build ztk yourself when you want a change that no release has yet, or when you want to change ztk. You need [Zig 0.17.0](https://ziglang.org/download/). On Linux you also need `glslc`, which compiles the shaders.

```sh
git clone https://github.com/beetlebugorg/ztk
cd ztk
zig build -Doptimize=ReleaseFast
zig-out/bin/ztk examples/gallery.tcl
```

The last command opens a window with the widgets. The first build compiles everything: on a computer with four cores it took ten and a half minutes.

`zig build test` runs the tests, and `zig build wasm` makes the web build in `zig-out/web`. The steps and the limits of one system are on its page: [Linux](platforms/linux/install.md), [macOS](platforms/macos/install.md), and [Windows](platforms/windows/install.md).

## In GitHub Actions

A test of your app needs `ztk` on the runner. The action `setup-ztk` puts it there, on Linux, macOS, and Windows:

```yaml
- uses: beetlebugorg/ztk/.github/actions/setup-ztk@main
  with:
    version: 1.0.0-beta.28   # or latest, the default
- run: ztk --headless app.tcl
```

It checks the SHA-256 of the archive against `SHA256SUMS` of the release, and it stores the program in the cache of the runner.

With `web: FOLDER`, the action also copies the web build of the release there: `ztk.wasm`, `ztk.js`, `webgpu.js`, and the fonts. The outputs `version` and `path` give the version and the folder of the program.

## An app in one file

The people who use your app need no ztk. `ztk bundle` makes one program file with your script in it: [An app in one file](app-in-one-file.md) shows how.

[Programs, SDKs, and runtimes](sdks.md) has the other forms of ztk, such as the library for a program in Go, Rust, or C.

## When ztk stops on an internal error

A fault inside ztk or ztcl, such as a read of bad memory, is a bug in ztk or ztcl, and the script is not its cause. The `ztk` program then writes a text to the error output before it ends: the signal and its address, the version and the target, the script, and the return addresses of the stack. With a window on macOS, an alert shows the first lines too. The crash report of the system follows as usual. Send the text with a report at <https://github.com/beetlebugorg/ztk/issues/new>.
