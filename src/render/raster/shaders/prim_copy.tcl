# The copy of an opaque picture at its own size, one texel for each pixel:
# what the tex primitive gives for a texel of alpha 255 with the weight 255
# on an opaque target, with no blend. Only the V3D has this program.
# Uniforms: the bus address of the texel of the pixel (0, 0), the bytes of a
# row, sr sg sb sa.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set t0 [qpu uniform]
set ts [qpu uniform]
set sr [qpu uniform]
set sg [qpu uniform]
set sb [qpu uniform]
set sa [qpu uniform]
set c [qpu load [expr {$t0 + [qpu y] * $ts + [qpu x] * 4}]]
qpu write [expr {(($c & 255) << $sr) | ((($c >> 8) & 255) << $sg) | ((($c >> 16) & 255) << $sb) | (255 << $sa)}]
