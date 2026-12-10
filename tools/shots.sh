#!/bin/sh
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Draws the pictures of the docs that the build makes into a folder:
# tools/pictures.py has the list of them, and the site build makes them
# itself (docs/dev/pictures.md). Use it to look at the pictures with no
# site build.
# Use: tools/shots.sh [output folder]     (after: zig build)
# The default folder is zig-out/pictures.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 -I "$root/tools/pictures.py" "$@"
