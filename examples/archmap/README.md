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
| `code PATH ...` | The files and the folders of the part. The longest path wins, so an inner box can take a file or a folder out of the box around it. |
| `show FILE FUNCTION` | A function that shows how the part works. |
| `arrow FROM TO ?TEXT?` | TEXT goes from one box to the other. An arrow with no text says that one box uses the other one. It is not in the picture: point at a box to see the boxes that it uses. |

There is no word for a place or a color. The app gives each box its place from the arrows. The description runs in a safe interpreter that has only these six words.

## The check

The build step stops, and names each fault, when:

- a file, a folder, or a function of the description is gone;
- a source file of a folder that the description names is in no box;
- a file of one box imports a file of another box, and no arrow is between them.

The counts of files, lines, and tests come from the source, so the description has no numbers.
