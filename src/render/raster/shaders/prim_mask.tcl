# The mask primitive: the color with the weight mul8(mask, a).
# Uniforms: r g b a sr sg sb sa af, the bus address of the texel of (x0, y0),
# sx, sy, x0, y0.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set r [qpu uniform]
set g [qpu uniform]
set b [qpu uniform]
set a [qpu uniform]
set sr [qpu uniform]
set sg [qpu uniform]
set sb [qpu uniform]
set sa [qpu uniform]
set af [qpu uniform]
set m0 [qpu uniform]
set sx [qpu uniform]
set sy [qpu uniform]
set x0 [qpu uniform]
set y0 [qpu uniform]
# The QPU shades whole quads of 2x2 pixels: a lane left of x0 or above
# y0 has a negative offset, which the unsigned mul24 makes a read at a
# wild bus address, and the V3D hangs (board, 2026-12-17). Its pixel is
# not written, so the read clamps at 0.
set m [byteat [expr {$m0 + max([qpu x] - $x0, 0) * $sx + max([qpu y] - $y0, 0) * $sy}]]
qpu write [over [qpu tile] $r $g $b [mul8 $m $a] $sr $sg $sb $sa $af]
