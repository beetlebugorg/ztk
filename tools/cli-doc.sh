#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Writes docs/cli.md, the page of the ztk program, from the help texts
# that the program prints. The page and the program then give the same
# flags.
# Use: tools/cli-doc.sh [ztk] > docs/cli.md   (after: zig build)
# The docs build (tools/site.tcl) writes the page. It is not in git
# (ztk#2327).
set -eu
ztk=${1:-zig-out/bin/ztk}
cat <<'T'
# The ztk program

This page has each form of the command line of `ztk`: the flags of a run, `ztk bundle`, `ztk runtime`, `ztk get`, `ztk sdk`, and `ztk image`. It comes from the help texts of the program (`ztk --help`, `ztk bundle --help`, `ztk runtime --help`, `ztk get --help`, `ztk sdk --help`, and `ztk image --help`), through `tools/cli-doc.sh`.

`ztk script.tcl` runs a Tk script in a window. The flags of the interpreter, such as `--allow`, `--root`, and `--tcl`, are those of ztcl: see [the ztcl program](https://beetlebug.org/ztcl/cli/).

## A run and its flags

```text
T
"$ztk" --help
cat <<'T'
```

## ztk bundle

`ztk bundle` makes an app for Linux, macOS, Windows, Android, or iOS from a script and its files. An Android app has the ztk runtime of `zig build android` ([Android](platforms/android/README.md)), and an iOS app has the ztk program of `zig build runtimes` ([iOS](platforms/ios/README.md)).

```text
T
"$ztk" bundle --help
echo '```'
cat <<'T'

## ztk runtime

`ztk runtime` downloads, checks, and lists the runtimes that `ztk bundle --target`, `ztk --ios`, and `ztk --android` put in an app: the cache, the check of the signature, and the flags for CI are in [Runtimes](runtimes.md).

```text
T
"$ztk" runtime --help
echo '```'
cat <<'T'

## ztk get

`ztk get` downloads, checks, and lists the packages of ztk, such as the Chromium engine of `ztk::webview`: the cache and the checks are in [Runtimes](runtimes.md#packages).

```text
T
"$ztk" get --help
echo '```'
cat <<'T'

## ztk sdk

`ztk sdk` downloads the SDK of libztk that a program in C, Go, or Rust links, and gives its folder to go, cargo, cc, and pkg-config: the steps are in [The Zig API, and Go and Rust](zig-api.md).

```text
T
"$ztk" sdk --help
echo '```'
# A ztk older than the command, such as the release that the Docs run
# downloads, has no page part for it.
if image_help=$("$ztk" image --help 2>/dev/null); then
cat <<'T'

## ztk image

`ztk image write` writes a disk image to an SD card or a USB stick, such as the card of a Raspberry Pi from `ztk bundle --target pi-zero2` ([The SD card of a Raspberry Pi](runtimes.md#the-sd-card-of-a-raspberry-pi)). Linux only, through udisks2.

```text
T
printf '%s\n' "$image_help"
echo '```'
fi
