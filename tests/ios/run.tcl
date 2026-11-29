# The script of `ztk --ios` in tests/ios-sim.sh: the app has the file
# after the script, main.tcl.
label .l -text "ztk --ios"
pack .l
puts "ztk-ios: run [file exists [file join [file dirname [info script]] main.tcl]]"
after 500 exit
