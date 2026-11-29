# Install on Windows

This page installs the `ztk` program on Windows and checks that it opens a window.

## From the release archive

Each [release](https://github.com/beetlebugorg/ztk/releases) has `ztk-VERSION-x86_64-windows.zip`. The archive has `ztk.exe`, the README, and the licenses.

1. Unpack the archive, for example to `%LOCALAPPDATA%\Programs\ztk`.
2. Add that folder to the `Path` of your user.
3. Open a new terminal.

In PowerShell:

```powershell
Expand-Archive ztk-VERSION-x86_64-windows.zip $env:LOCALAPPDATA\Programs
$dir = "$env:LOCALAPPDATA\Programs\ztk-VERSION-x86_64-windows"
[Environment]::SetEnvironmentVariable("Path", "$env:Path;$dir", "User")
```

## From source

Install [Zig 0.17.0](https://ziglang.org/download/). The build needs no other tool: the shaders compile at run time with the shader compiler of Windows.

```sh
git clone https://github.com/beetlebugorg/ztk
cd ztk
zig build -Doptimize=ReleaseFast
```

The program is `zig-out\bin\ztk.exe`. `zig build` with no `-Doptimize` makes a Debug program, with each safety check on.

## Check the install

```sh
ztk --version
ztk examples\platform-gallery.tcl
```

The second command needs the `examples` folder of the source. It opens the widget gallery. This check needs no window:

```sh
ztk --headless t.tcl
```

With a file `t.tcl` that has the two lines `puts [expr {6 * 7}]` and `exit`, the command prints `42`.

The next page, [Develop](develop.md), runs your own script.
