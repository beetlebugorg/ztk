# The app of tests/ios-location.sh: a window that stays for 12 s, while
# ZTK_TEST_LOCATION of the backend asks CoreLocation for a position.
# SPDX-License-Identifier: BSD-2-Clause
label .l -text "location test"
pack .l
after 12000 {puts "location: done"; exit}
