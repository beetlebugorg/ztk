# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Scene: 4. Play: the game (Lamplighter goes over this slot). A concept mock-up: it looks like an app and only
# plays a demo.

proc sceneGame {} {
    set c [stage #1b1b2e]
    $c create text 640 360 -text "Lamplighter" -fill #ffd166 -font {Helvetica 48 bold}
}
