# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Headless: the error of a missing bitmap file, and the delete of a bitmap
# image, leave no stale state.
#   ztk --headless tests/imgbmap-errors.tcl
catch {image create bitmap i1 -file /no/such/file} m
if {![string match {couldn't read bitmap file*} $m]} {error "message: $m"}
if {![string match {couldn't read bitmap file*} $::errorInfo]} {error "errorInfo: $::errorInfo"}
image create bitmap i2 -data {#define a_width 8
#define a_height 1
static unsigned char a_bits[] = { 0x01 };
}
image delete i2
if {![catch {i2 cget -data}]} {error "i2 still exists"}
catch {image create bitmap i3 -data {#define a_width 8
#define a_height 1
static unsigned char a_bits[] = { 0x01 };
} -foreground nocolor} m
puts ok
exit
