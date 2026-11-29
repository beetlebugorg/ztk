# The main script of the app of the game skatepond: the game, with no
# change, then the native host (toyhost.tcl). An app:
#
#     ztk bundle -o App.apk --target aarch64-linux-android \
#         docs/toys/native/skatepond.tcl docs/toys/skatepond.tcl docs/toys/native/toyhost.tcl
# SPDX-License-Identifier: BSD-2-Clause

set here [file dirname [info script]]
source [file join $here .. skatepond.tcl]
source [file join $here toyhost.tcl]
