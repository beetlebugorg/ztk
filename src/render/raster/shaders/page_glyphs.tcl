# The letters of one color from the page of the glyphs: the coverage at the
# two varyings times a is the weight. A pixel with the weight 0 stays as it
# is.
# Uniforms: r g b a sr sg sb sa, the bus address of the page, the bytes of
# a row.
#
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

set u [qpu vary]
set v [qpu vary]
set r [qpu uniform]
set g [qpu uniform]
set b [qpu uniform]
set a [qpu uniform]
set sr [qpu uniform]
set sg [qpu uniform]
set sb [qpu uniform]
set sa [qpu uniform]
set t0 [qpu uniform]
set ts [qpu uniform]
set w [mul8 [byteat [expr {$t0 + int($v) * $ts + int($u)}]] $a]
qpu writeif $w [over [qpu tile] $r $g $b $w $sr $sg $sb $sa 0]
