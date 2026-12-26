#!/usr/bin/env python3
"""Write the US5MA1BH benchmark as Tcl. See bench/README.md."""
# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause

import argparse
import json
import math
from pathlib import Path
import subprocess


def read(cell, layer):
    # Read only the base file, even when the directory also has updates.
    result = subprocess.run(
        ["ogr2ogr", "-oo", "UPDATES=IGNORE", "-f", "GeoJSON", "/vsistdout/", str(cell), layer],
        stdout=subprocess.PIPE, check=True,
    )
    return [f for f in json.loads(result.stdout)["features"] if f["geometry"]]


def read_fiona(cell, layer):
    # The Python wheel can supply GDAL on a Mac without ogr2ogr.
    import fiona

    with fiona.open(cell, layer=layer, enabled_drivers=["S57"],
                    allow_unsupported_drivers=True, UPDATES="IGNORE") as data:
        return [f for f in data if f["geometry"]]


def points(group):
    if group and isinstance(group[0], (float, int)):
        yield group
    else:
        for part in group:
            yield from points(part)


def water(depth):
    if depth is None:
        return "#e9f7fe"
    for limit, color in [ (0, "#8fbb9e"), (2, "#8fcced"), (5, "#b7e3f6"),
                          (10, "#d2eff8"), (30, "#e1f5fe") ]:
        if depth < limit:
            return color
    return "#f6fcff"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cell", type=Path, help="US5MA1BH.000 from NOAA")
    parser.add_argument("--fiona", action="store_true", help="read with the Python package Fiona")
    args = parser.parse_args()
    cell = args.cell.resolve()
    if cell.name != "US5MA1BH.000" or not cell.is_file():
        parser.error("expected the US5MA1BH.000 base file")
    reader = read_fiona if args.fiona else read
    layers = {k: reader(cell, k) for k in (
        "DEPARE", "DEPCNT", "LNDARE", "LAKARE", "COALNE", "SLCONS",
        "UWTROC", "BOYLAT", "OBSTRN", "PILPNT", "SOUNDG",
    )}
    x, y = zip(*(p[:2] for f in layers["DEPARE"] for p in points(f["geometry"]["coordinates"])))
    west, east, south, north = min(x), max(x), min(y), max(y)
    factor = math.cos((south + north) * math.pi / 360)
    width = 2048
    scale = width / (east - west) / factor
    height = round((north - south) * scale)

    def xy(p):
        return round((p[0] - west) * scale * factor, 2), round((north - p[1]) * scale, 2)

    def coords(part):
        return " ".join("%g %g" % xy(p) for p in part)

    # Only numbers from the file enter the Tcl, never chart text.
    print("# NOAA ENC US5MA1BH geometry. Rendering benchmark, unsuitable for navigation.")
    print(f'''set steps [expr {{$argc>0?[lindex $argv 0]:12}}]
set snap [expr {{$argc>1?[lindex $argv 1]:0}}]
wm geometry . 1024x768
canvas .c -width 1024 -height 768 -background #f5fbff -highlightthickness 0 -scrollregion {{0 0 {width} {height}}} -xscrollincrement 1 -yscrollincrement 1
pack .c -expand 1 -fill both
update
set init [clock microseconds]
.c layer create water''')
    for layer in ("DEPARE", "LNDARE", "LAKARE"):
        if layer == "LNDARE":
            print(".c layer create land")
        for feature in layers[layer]:
            g = feature["geometry"]
            if g["type"] not in ("Polygon", "MultiPolygon"):
                continue
            if layer == "DEPARE":
                color = water(feature["properties"].get("DRVAL1"))
            else:
                color = "#f1dbab" if layer == "LNDARE" else "#b6dfeb"
            polygons = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
            for poly in polygons:
                path = " ".join(f"M {coords(ring)} Z" for ring in poly if len(ring) > 2)
                if path:
                    print(f".c create path {{{path}}} -fill {color} -outline {{}} -fillrule evenodd -tags {layer}")

    print(".c layer create lines")
    for layer, color, pen in [("DEPCNT", "#679db2", 0.6), ("COALNE", "#615d48", 1.2), ("SLCONS", "#665639", 1.3)]:
        for feature in layers[layer]:
            g = feature["geometry"]
            if g["type"] not in ("LineString", "MultiLineString"):
                continue
            lines = [g["coordinates"]] if g["type"] == "LineString" else g["coordinates"]
            for line in lines:
                if len(line) > 1:
                    print(f".c create line {coords(line)} -width {pen} -fill {color} -tags {layer}")

    print(".c layer create depths")
    taken = set()
    for feature in layers["SOUNDG"]:
        for p in points(feature["geometry"]["coordinates"]):
            xx, yy = xy(p)
            slot = int(xx / 49), int(yy / 28)
            if slot in taken or len(p) < 3:
                continue
            taken.add(slot)
            print(f".c create text {xx} {yy} -text {{{p[2]:g}}} -font {{Helvetica 9}} -fill #365777 -tags depth")

    print('''.c layer create marks
proc mark {id x y paint} {
    set tags [list mark m$id]
    set m [list 1 0 0 1 $x $y]
    .c create path {M 0 -6 L 5 3 L -5 3 Z} -transform $m -fill $paint -outline #1c3145 -width 1 -tags $tags
    .c create path {M -6 5 L 6 5} -transform $m -outline #1c3145 -width 1 -tags $tags
}''')
    count = 0
    for layer, color in [("UWTROC", "#4e636e"), ("OBSTRN", "#d37e4a"),
                         ("BOYLAT", "#e3453a"), ("PILPNT", "#22666b")]:
        for feature in layers[layer]:
            g = feature["geometry"]
            if g["type"] != "Point":
                continue
            xx, yy = xy(g["coordinates"])
            count += 1
            print(f"mark {count} {xx} {yy} {color}")

    print('''set build [expr {[clock microseconds]-$init}]
.c xview moveto 0.24
.c yview moveto 0.34
proc shot {name} {if {$::snap} {puts "png $name [ztk::snapshot .c]"}}
proc summary {name times} {
  set times [lsort -integer $times]
  set n [llength $times]
  puts [list $name [lindex $times [expr {$n/2}]] [lindex $times [expr {($n*95-1)/100}]] [lindex $times end]]
  flush stdout
}
set start [clock microseconds]
update
set elapsed [expr {[clock microseconds]-$start}]
puts [list items [llength [.c find all]] create $build first $elapsed]
flush stdout
shot first
set times {}
for {set i 0} {$i<$steps} {incr i} {
   set start [clock microseconds]
   .c xview scroll 7 units
   .c yview scroll -3 units
   update
   lappend times [expr {[clock microseconds]-$start}]
}
summary pan $times
shot pan
set times {}
for {set i 0} {$i<$steps} {incr i} {
   set start [clock microseconds]
   .c view zoom 1.021 512 384
   update
   lappend times [expr {[clock microseconds]-$start}]
}
summary zoom $times
after 220
update
shot rest
set times {}
for {set i 0} {$i<4} {incr i} {
   set start [clock microseconds]
   .c layer configure depths -visible [expr {$i%2}]
   update
   lappend times [expr {[clock microseconds]-$start}]
   if {$i==0} {shot hidden}
}
summary layer $times
.c itemconfigure mark -outline #782626
.c move m1 8 -5
update
shot styled
puts [list probe [.c find overlapping 470 318 539 380] [llength [.c find withtag mark]] [.c layer names]]
exit''')


if __name__ == "__main__":
    main()
