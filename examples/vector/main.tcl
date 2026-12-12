# Vector: a drawing tool on the canvas of ztk. This file only starts the
# app: the code is in lib/, and README.md says where each feature of the
# canvas is.
set dir [file dirname [file normalize [info script]]]
foreach f {doc view icons tools edit panel files keys console window sample} {
    source [file join $dir lib $f.tcl]
}
namespace eval vector {
    variable c .c          ;# the canvas
    variable file ""       ;# the ztk::document of the drawing
}

ztk::style load [file join $dir vector.css]
# The table of shortcuts comes first: the tooltips and the menus read it.
vector::keys::create
vector::window::create
vector::tools::attach $::vector::c
vector::files::create
vector::keys::menus
vector::sample::draw $::vector::c
vector::files::recover
focus $::vector::c
