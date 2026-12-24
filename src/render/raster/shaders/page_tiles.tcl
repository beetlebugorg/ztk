# A tile that repeats over triangles, the nearest texel: the two varyings
# are the place in texels from the corner of the tile, 0 or more, and the
# tile has W by H texels. The weight is mul8(texel alpha, a). A texel with
# the weight 0 leaves the pixel as it is.
# Uniforms: a sr sg sb sa, the bus address of texel (0, 0) of the tile, the
# bytes of a row, then as floats W, 1/W, H, and 1/H.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

# The texel of the place V in a tile of N texels, with R = 1/N.
proc wrap {v n r} {
    set k [expr {double(int($v * $r + 0.0001220703125))}]
    return [expr {max(int($v - $k * $n), 0)}]
}

set u [qpu vary]
set v [qpu vary]
set a [qpu uniform]
set sr [qpu uniform]
set sg [qpu uniform]
set sb [qpu uniform]
set sa [qpu uniform]
set t0 [qpu uniform]
set ts [qpu uniform]
set w [qpu uniformf]
set rw [qpu uniformf]
set h [qpu uniformf]
set rh [qpu uniformf]
set c [qpu load [expr {$t0 + [wrap $v $h $rh] * $ts + [wrap $u $w $rw] * 4}]]
set k [mul8 [expr {($c >> 24) & 255}] $a]
qpu writeif $k [over [qpu tile] [expr {$c & 255}] [expr {($c >> 8) & 255}] [expr {($c >> 16) & 255}] $k $sr $sg $sb $sa 0]
