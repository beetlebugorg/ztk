# Architecture map

A map of a program that you can explore. The first page has a folder for each part of the program, and arrows that say what goes from one part to the next. A click opens a folder until it is the page, and its own parts are in it. Escape, the path at the top, or a click beside the folder goes back. The arrow keys and Return do the same.

A project has one description of a few lines. A build step reads the description and the source tree, checks that the description is true, and writes one data file for the app:

```sh
ztk --headless --allow interp,file,channels examples/archmap/build.tcl examples/archmap/tile57.tcl TILE57_FOLDER examples/archmap/map-data.tcl
```

```sh
ztk --allow file,channels examples/archmap/main.tcl
```

`tile57.tcl` describes [tile57](https://github.com/beetlebugorg/tile57), which turns nautical charts into map tiles and pictures.

## The description

```tcl
title "tile57" "From a chart file to a picture"

box read "Read the chart" {
    says "Finds the format, applies the updates, and gives the objects of the chart."
    code src/iso8211/ src/s57/ src/s101/
    box source "Open a chart" {
        says "One way in for a file, a folder, or a zip."
        code src/s101/source.zig
        show src/s101/source.zig open
    }
}
box rules "Decide how it looks" {
    says "Runs the official drawing rules on each object of the chart."
    code src/portray/
}
arrow read rules "objects"
```

| Word | What it says |
|---|---|
| `title NAME SENTENCE` | The name of the program, and the title of the first page. |
| `box NAME TITLE BODY` | A part. A box in the body of a box is a part of it, and shows when the box is open. |
| `says SENTENCE` | What the part does. Each box needs it. |
| `code PATH ...` | The files of the part: a file, a folder, or a pattern such as `src/jit*.zig`. The longest path wins, so an inner box can take a file out of the box around it. |
| `show FILE NAME` | A function or a type that shows how the part works. `Type.name` is a function in a type. |
| `arrow FROM TO TEXT` | TEXT goes from one box to the other box of the same level. |
| `strict` | Each import between two boxes of one level needs an arrow. |

There is no word for a place or a color. The app gives each box its place from the arrows, and a level with no arrows is a grid. The description runs in a safe interpreter that has only these seven words.

## The check

The build step stops, and names each fault, when:

- a file, a folder, a function, or a type of the description is gone, or the name to show is there two times;
- a `.zig` file of the folders that the description names is in no box;
- an arrow has no proof. A proof is an import between its two boxes, in either direction, or one file that imports both, since that file can hand the result of one box to the other.

An import with no arrow is no fault, unless the description says `strict`. An open folder names the boxes that it uses and the boxes that use it.

A test file (`*_test.zig`, `*_tests.zig`, or a file in a folder `tests`) needs no box. Its tests count for the box that has its folder. The counts of files, lines, and tests come from the source, so the description has no numbers.

The check cannot find a file in the wrong box or a wrong sentence. Someone who knows the code reads each description once.
