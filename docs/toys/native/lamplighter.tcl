# The main script of the app of the game lamplighter: the game, with no
# change, then the native host (toyhost.tcl). An app:
#
#     ztk bundle -o App.apk --target aarch64-linux-android \
#         docs/toys/native/lamplighter.tcl docs/toys/lamplighter.tcl docs/toys/native/toyhost.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [info script]]
source [file join $here .. lamplighter.tcl]
source [file join $here toyhost.tcl]
