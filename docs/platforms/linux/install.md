# Install on Linux

This page installs the `ztk` program on Linux and checks that it opens a window. The program is one static file, so each way gives the same program.

## With Homebrew

```sh
brew install beetlebugorg/tap/ztk
```

Homebrew on Linux installs the release program for x86-64 or arm64. `brew upgrade ztk` gets a new release.

## From the release archive

Each [release](https://github.com/beetlebugorg/ztk/releases) has two archives for each CPU ([Download](../../download.md) links them). `ztk-VERSION-x86_64-linux-gnu.tar.gz` and `ztk-VERSION-aarch64-linux-gnu.tar.gz` use the glibc of the system (2.28 or newer): take them on most distributions. `ztk-VERSION-x86_64-linux-musl.tar.gz` and `ztk-VERSION-aarch64-linux-musl.tar.gz` are static: they run on Alpine and on a distribution with an older glibc. The archive has the program `ztk`, the README, and the licenses. Put the program in a folder of your `PATH`:

```sh
tar -xzf ztk-VERSION-x86_64-linux-gnu.tar.gz
mkdir -p ~/.local/bin
cp ztk-VERSION-x86_64-linux-gnu/ztk ~/.local/bin/
```

The program opens the Vulkan loader of the system when it exists, and it uses the CPU renderer when it does not.

## From source

You need [Zig 0.17.0](https://ziglang.org/download/) and `glslc`, the shader compiler of the Vulkan SDK or of the package `shaderc` (the package name differs on each distribution).

```sh
git clone https://github.com/beetlebugorg/ztk
cd ztk
# Makes zig-out/bin/ztk:
zig build -Doptimize=ReleaseFast
```

`zig build` with no `-Doptimize` makes a Debug program, with each safety check on. On Arch Linux, `packaging/arch/ztk-git/PKGBUILD` builds the package `ztk-git` from the main branch with `makepkg -si`.

## Check the install

```sh
ztk version
ztk examples/platform-gallery.tcl
```

The second command needs the `examples` folder of the source, and a Wayland or an X11 session. It opens the widget gallery. This check needs no display:

```sh
printf 'puts [expr {6 * 7}]\nexit\n' > t.tcl
# Prints 42:
ztk --headless t.tcl
```

With no display, `ztk app.tcl` stops with the message `ztk: no Wayland or X display`. Use `--headless`, or run it in a desktop session.

The next page, [Develop](develop.md), runs your own script.
