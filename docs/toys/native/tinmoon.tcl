# The main script of the app of the game tinmoon: the game, with no
# change, then the native host (toyhost.tcl). An app:
#
#     ztk bundle -o App.apk --target aarch64-linux-android \
#         docs/toys/native/tinmoon.tcl docs/toys/tinmoon.tcl docs/toys/native/toyhost.tcl
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [info script]]
source [file join $here .. tinmoon.tcl]
source [file join $here toyhost.tcl]
