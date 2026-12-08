# A trail log for iOS: a tab screen with a navigation stack of a list of
# trails, and a form for each trail, with sample data. Each part is a
# class of its own file. tools/showcase-shots.tcl takes its pictures in
# the iOS Simulator with ztk::snapshot.
set dir [file dirname [file normalize [info script]]]
foreach f {data.tcl map.tcl trails.tcl form.tcl} { source [file join $dir $f] }

set list [TrailList new]
set tabs [ztk::ios::TabScreen new]
$tabs add [ztk::ios::NavigationStack new $list] -title Trails -symbol map
$tabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Saved]] -title Saved -symbol bookmark
$tabs add [ztk::ios::NavigationStack new [ztk::ios::Screen new -title Profile]] -title Profile -symbol person.crop.circle
ztk::ios::app root $tabs
