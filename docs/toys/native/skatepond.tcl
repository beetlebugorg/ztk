# The main script of the app of the game skatepond. The game runs on
# ztk::game (docs/game-loop.md): its loop, its keys, its saves, and its
# fit to the screen need no host. An app:
#
#     ztk bundle -o App.apk --target aarch64-linux-android \
#         docs/toys/native/skatepond.tcl docs/toys/skatepond.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [info script]]
source [file join $here .. skatepond.tcl]
