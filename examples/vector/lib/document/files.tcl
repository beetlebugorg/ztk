# The files: `ztk::document` keeps the path, the modified flag, the
# title of the window, and the type, asks before a change is lost, and
# writes a recovery file of a modified drawing every 30 seconds.
# `ztk::documents` has the types of the app (the key documents of
# ztcl.project has the same list), the recent files, the files of a
# double-click, and the recovery after a crash. The app has one window,
# so each file opens in its one document. This file reads and writes the
# drawing, and exports it as SVG, PDF, or PNG with the export of the
# canvas. The grid and the marks stay out of an export. On the web, the
# dialogs keep the files in the storage of the page.
namespace eval vector::files {
    # Drawing is the type that the app edits; the others it only writes,
    # with `export` (the role none).
    variable types {
        {name Drawing ext ztv mime application/x-ztv role editor}
        {name SVG ext svg mime image/svg+xml role none}
        {name PDF ext pdf mime application/pdf role none}
        {name PNG ext png mime image/png role none}
    }
}

proc vector::files::create {} {
    variable types
    ztk::documents configure -types $types \
        -opencommand vector::files::document -newcommand vector::files::document
    set ::vector::file [ztk::document create vector::document -window . -app Vector \
        -type Drawing -defaultextension .ztv -autosave 30 \
        -new vector::files::blank -read vector::files::read -write vector::files::write]
    bind $::vector::c <<CanvasChanged>> vector::files::changed
}

# The document of each file and of New: the one document of the window.
proc vector::files::document {args} {
    return $::vector::file
}

# The drawing of a run that crashed, at the start: the newest recovery
# file opens as a modified drawing, with the path of its file.
proc vector::files::recover {} {
    set list [ztk::documents recover]
    if {[llength $list]} { ztk::documents recover [dict get [lindex $list 0] file] }
}

# Each change of the items marks the document as modified, an undo and a
# redo too. `changes get` empties the records, so the changes of a new or
# an opened drawing, taken before, do not count.
proc vector::files::changed {} {
    if {[llength [$::vector::c changes get]]} { $::vector::file modified 1 }
}

proc vector::files::blank {} {
    set c $::vector::c
    $c delete shape
    set ::vector::doc::names {}
    $c history clear
    $c changes get
    vector::panel::sync
}

proc vector::files::read {path type} {
    set f [open $path r]
    set text [::read $f]
    close $f
    set c $::vector::c
    vector::doc::read $c $text
    $c history clear
    $c changes get
    ztk::canvas selection $c clear
    vector::panel::sync
}

# Writes the drawing, or with `export` the page as SVG, PDF, or PNG.
proc vector::files::write {path type} {
    switch -- $type {
        Drawing {
            lassign $::vector::view::size w h
            save $path [vector::doc::text $::vector::c $w $h]
        }
        SVG { save $path [render svg] }
        PDF - PNG { save $path [render [string tolower $type]] binary }
    }
}

# Writes the page as KIND (svg, pdf, or png) to a file that the user
# picks; the path, the type, and the modified state of the drawing stay.
proc vector::files::export {kind} {
    $::vector::file export [string toupper $kind]
}

# The page as KIND (svg, pdf, or png), with no selection, rulers, or grid.
proc vector::files::render {kind} {
    set c $::vector::c
    lassign $::vector::view::size w h
    ztk::canvas selection $c clear
    if {$::vector::view::show(rulers)} { ztk::canvas rulers $c off }
    $c layer configure grid -visible 0
    try {
        switch -- $kind {
            svg { return [$c svg -x 0 -y 0 -width $w -height $h] }
            pdf { return [$c pdf -x 0 -y 0 -width $w -height $h] }
            png {
                # Two pixels for each unit, for a sharp picture.
                set img [image create photo]
                $c image $img -box [list 0 0 $w $h] -zoom 2
                try { return [$img data -format png] } finally { image delete $img }
            }
        }
    } finally {
        vector::view::apply $c
    }
}

proc vector::files::save {path data {translation auto}} {
    set f [open $path w]
    fconfigure $f -translation $translation
    puts -nonewline $f $data
    close $f
}
