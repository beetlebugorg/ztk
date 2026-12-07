# A trail log for Android: a tab screen with a navigation stack of a list of
# trails, and a form for each trail, with sample data. Each part is a
# class of its own file. tools/showcase-shots.tcl takes its pictures on
# an Android emulator with ztk::snapshot.
set dir [file dirname [file normalize [info script]]]
foreach f {data.tcl trails.tcl form.tcl} { source [file join $dir $f] }

set list [TrailList new]
set tabs [ztk::android::TabScreen new]
$tabs add [ztk::android::NavigationStack new $list] -title Trails -symbol map
$tabs add [ztk::android::NavigationStack new [ztk::android::Screen new -title Saved]] -title Saved -symbol bookmark
$tabs add [ztk::android::NavigationStack new [ztk::android::Screen new -title Profile]] -title Profile -symbol person.crop.circle
ztk::android::app root $tabs
