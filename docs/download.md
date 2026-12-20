# Download

The current release is **1.0.0-beta.25**. Pick your computer below and download one file. It holds the `ztk` program, the README, and the licenses. [All releases](https://github.com/beetlebugorg/ztk/releases) has the older versions.

On macOS or Linux, Homebrew is the shortest way:

```sh
brew install beetlebugorg/tap/ztk
```

## macOS

| Your Mac | The file |
|---|---|
| Apple silicon (M1 or newer) | [ztk-1.0.0-beta.25-aarch64-macos.tar.gz](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-aarch64-macos.tar.gz) |
| Intel | [ztk-1.0.0-beta.25-x86_64-macos.tar.gz](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-x86_64-macos.tar.gz) |

The Apple menu, **About This Mac**, tells which one you have: "Chip: Apple M…" is Apple silicon.

```sh
tar -xzf ztk-1.0.0-beta.25-aarch64-macos.tar.gz
mkdir -p ~/.local/bin
cp ztk-1.0.0-beta.25-aarch64-macos/ztk ~/.local/bin/
ztk --version
```

## Windows

| Your PC | The file |
|---|---|
| Windows 10 or 11, x86-64 | [ztk-1.0.0-beta.25-x86_64-windows.zip](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-x86_64-windows.zip) |

In PowerShell:

```powershell
Expand-Archive ztk-1.0.0-beta.25-x86_64-windows.zip $env:LOCALAPPDATA\Programs
$dir = "$env:LOCALAPPDATA\Programs\ztk-1.0.0-beta.25-x86_64-windows"
[Environment]::SetEnvironmentVariable("Path", "$env:Path;$dir", "User")
```

Open a new terminal, then run `ztk --version`.

## Linux

| Your computer | The file |
|---|---|
| x86-64 (most PCs): Ubuntu, Debian, Fedora, Arch, and the other distributions with glibc 2.28 or newer | [ztk-1.0.0-beta.25-x86_64-linux-gnu.tar.gz](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-x86_64-linux-gnu.tar.gz) |
| arm64 (a Raspberry Pi 4 or 5 with a 64-bit OS, other ARM boards), glibc 2.28 or newer | [ztk-1.0.0-beta.25-aarch64-linux-gnu.tar.gz](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-aarch64-linux-gnu.tar.gz) |
| x86-64, musl: Alpine, or a distribution with an older glibc | [ztk-1.0.0-beta.25-x86_64-linux-musl.tar.gz](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-x86_64-linux-musl.tar.gz) |
| arm64, musl: Alpine, or a distribution with an older glibc | [ztk-1.0.0-beta.25-aarch64-linux-musl.tar.gz](https://github.com/beetlebugorg/ztk/releases/download/v1.0.0-beta.25/ztk-1.0.0-beta.25-aarch64-linux-musl.tar.gz) |

`uname -m` tells which one you have: `x86_64` or `aarch64`. Take the `glibc` file on most distributions: it uses the C library and the GPU driver of the system with the dynamic linker. The `musl` file is static: it needs no package of the system, so it runs on Alpine and on a distribution older than glibc 2.28. It loads the GPU driver with a loader of its own, and it uses the CPU renderer when that fails.

The `musl` file has no sound input yet: `ztcl::audio listen` and `ztcl::audio inputs` need libasound, which only the `glibc` file can load (ztcl#2563). Take the `glibc` file for an app that records sound.

```sh
tar -xzf ztk-1.0.0-beta.25-x86_64-linux-gnu.tar.gz
mkdir -p ~/.local/bin
cp ztk-1.0.0-beta.25-x86_64-linux-gnu/ztk ~/.local/bin/
ztk --version
```

## Then

Run a script with `ztk script.tcl`. The [quick start](quickstart.md) has a first app.

## In a web page

You need no download for the web. The [playground](https://beetlebug.org/ztk/play/index.html) runs ztk in the browser, and `npm install @beetlebug/ztk` puts it in your page ([On the web](web.md)).

## The other files of a release

A release has about 45 files. You need none of these to run ztk:

| Files | What they are for |
|---|---|
| `ztk-VERSION-TARGET.symbols.tar.gz` | The debug symbols. They decode a crash report ([Install](install.md)). |
| `libztk-…` and `libztk-tcl8.6-…` | The library, for an app in C, Go, or Rust, or for Python tkinter ([Programs and SDKs](sdks.md)). `ztk sdk install` gets it for you. |
| `ztk-runtime-…` and `ztk-runtimes-….json` | The runtimes for `ztk bundle`. `ztk bundle` and `ztk runtime install` download them for you ([Runtimes](runtimes.md)). |
| `SHA256SUMS` | The SHA-256 of each file. Check a download with `sha256sum -c SHA256SUMS --ignore-missing` (on macOS, `shasum -a 256 -c SHA256SUMS --ignore-missing`). |
