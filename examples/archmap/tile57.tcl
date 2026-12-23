title "tile57" "From a chart file to a picture"

box read "Read the chart" {
    says "Finds the format, applies the updates, and gives the objects of the chart."
    code src/s57/ src/s101/ src/iso8211/
    box source "Open a chart" {
        says "One way in for a file, a folder, or a zip. It reports a missing update."
        code src/s101/source.zig src/zipsrc.zig src/auxfiles.zig
        show src/s101/source.zig open
    }
    box unpack "Unpack the records" {
        says "Reads the container that every official chart comes in."
        code src/iso8211/
    }
    box s57 "Read S-57" {
        says "Builds depths, buoys, and coasts from the older format."
        code src/s57/ src/numcast.zig src/jsonlimit.zig
    }
    box s101 "Read S-101" {
        says "Reads the new format, which needs no conversion."
        code src/s101/dataset.zig src/s101/native.zig
    }
    box adapt "Turn S-57 into S-101" {
        says "Gives each old object its new name, so that one set of rules fits both."
        code src/s101/
    }
    arrow source unpack "bytes"
    arrow unpack s57 "records"
    arrow unpack s101 "records"
    arrow s57 adapt "objects"
    arrow source s57
    arrow source s101
    arrow source adapt
    arrow s101 adapt
    arrow s101 s57
}
box rules "Decide how it looks" {
    says "Runs the official drawing rules on each object of the chart."
    code src/portray/ src/s101/instructions.zig
    box run "Run the rules" {
        says "Asks the rules of the standard, which are Lua, about each object."
        code src/portray/
    }
    box orders "Read the answer" {
        says "Turns the text of the rules into drawing orders."
        code src/s101/instructions.zig src/portray/items.zig
    }
    arrow run orders "text"
}
box scene "Build the scene" {
    says "Makes areas, lines, signs, and texts, and cuts them to tiles."
    code src/scene/
    box engine "Place each object" {
        says "Projects the chart to the map and clips it."
        code src/scene/
    }
    box lines "Draw special lines" {
        says "Repeats the small signs along a line, and finds how far a light reaches."
        code src/scene/linestyle.zig src/scene/lightreach.zig src/scene/symins.zig
    }
    box bake "Bake many charts" {
        says "Goes through a folder of charts, one scale after the other."
        code src/scene/bake_enc.zig
    }
    arrow lines engine "shapes"
    arrow engine bake "tiles"
    arrow lines bake
}
box tiles "Write map tiles" {
    says "Packs the scene into small squares that a web map loads."
    code src/tiles/ src/compose/ src/geometry/ src/coverage/
    box cover "Choose the best chart" {
        says "Where charts overlap, the one with the most detail wins."
        code src/geometry/ src/coverage/
    }
    box join "Join the charts" {
        says "Cuts each chart to its own ground, with no gap and no overlap."
        code src/compose/
    }
    box pack "Pack the tiles" {
        says "Writes the formats MVT and MLT, and one archive for all of them."
        code src/tiles/
    }
    arrow cover join "borders"
    arrow join pack "pieces"
}
box picture "Draw a picture" {
    says "Paints the scene as an image, a PDF, or text in a terminal."
    code src/render/
    box surface "Take the orders" {
        says "One interface for every output: areas, lines, signs, texts."
        code src/render/
    }
    box colour "Find color and sign" {
        says "Looks up the color of the day or the night, and the shape of a sign."
        code src/render/resolve.zig src/render/symbology.zig src/render/symbols.zig
    }
    box pixels "Paint pixels" {
        says "Fills the shapes with smooth edges and writes a PNG."
        code src/render/pixel.zig src/render/raster.zig src/render/canvas.zig
    }
    box paper "Print a PDF" {
        says "Writes the same chart as lines, sharp at each size."
        code src/render/pdf.zig
    }
    box ascii "Write to a terminal" {
        says "Draws the chart with letters and dots."
        code src/render/ascii.zig
    }
    arrow surface colour "names"
    arrow colour pixels "shapes"
    arrow colour paper "shapes"
    arrow surface ascii "orders"
    arrow ascii colour
    arrow surface pixels
    arrow surface paper
    arrow pixels paper
}
box style "Colors and signs" {
    says "Makes the colors for day, dusk, and night, the signs, and the letters."
    code src/style/ src/sprite/
}
box scans "Read paper charts" {
    says "Opens scanned charts, which are pictures already."
    code src/raster/
}
box doors "Serve programs" {
    says "One way in for Zig, C, and the browser. It uses all the others."
    code src/
}

arrow read rules "objects"
arrow rules scene "orders"
arrow scene tiles "shapes"
arrow scene picture "shapes"
arrow style picture "colors"
arrow scans tiles "pictures"
arrow tiles doors "tiles"
arrow picture doors "images"

# These boxes use each other too. The page shows it when you point at one.
arrow doors read
arrow doors rules
arrow doors scene
arrow doors style
arrow doors scans
arrow tiles read
arrow scans read
arrow picture read
arrow picture rules
arrow picture tiles
arrow scene read
arrow scene style
arrow style read
