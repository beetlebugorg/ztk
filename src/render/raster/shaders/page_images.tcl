# The images of one page, 1 texel for each pixel: the texel at the two
# varyings, with the weight mul8(texel alpha, a). A texel with the weight 0
# leaves the pixel as it is.
# Uniforms: a sr sg sb sa, the bus address of texel (0, 0), the bytes of a
# row.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set u [qpu vary]
set v [qpu vary]
set a [qpu uniform]
set sr [qpu uniform]
set sg [qpu uniform]
set sb [qpu uniform]
set sa [qpu uniform]
set t0 [qpu uniform]
set ts [qpu uniform]
set c [qpu load [expr {$t0 + int($v) * $ts + int($u) * 4}]]
set w [mul8 [expr {($c >> 24) & 255}] $a]
qpu writeif $w [over [qpu tile] [expr {$c & 255}] [expr {($c >> 8) & 255}] [expr {($c >> 16) & 255}] $w $sr $sg $sb $sa 0]
