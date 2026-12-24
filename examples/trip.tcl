# The window of docs/styling.md: a small form with a stylesheet.
# ztk only: it uses ztk::style and ztk::class, which Tk does not have. tests/shots.sh does not run it in wish.
ztk::style load trip.css
wm title . "New trip"
wm minsize . 260 200
ttk::label .title -text "New trip"
ttk::label .hint -text "The harbor opens at 8."
ttk::entry .name -width 28
.name insert 0 "Annapolis to St. Michaels"
set tide 1
ttk::checkbutton .tide -text "Wait for the tide" -variable tide
ttk::button .delete -text "Delete"
ttk::button .save -text "Save" -default active
ztk::class .hint add quiet
ztk::class .delete add danger
grid .title -  -sticky w -padx 20 -pady {16 0}
grid .hint -   -sticky w -padx 20 -pady {0 12}
grid .name -   -sticky ew -padx 20
grid .tide -   -sticky w -padx 20 -pady 12
grid .delete .save -sticky ew -pady {0 20}
grid configure .delete -padx {20 6}
grid configure .save -padx {6 20}
grid columnconfigure . {0 1} -weight 1 -uniform half
