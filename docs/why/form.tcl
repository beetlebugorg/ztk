# The window of the page "Why ztk?": a small sign-up form.
wm title . "Sign up"
ttk::label .title -text "Create an account" -font {-size 16 -weight bold}
ttk::label .nl -text Name
ttk::entry .name
ttk::label .el -text Email
ttk::entry .email
set news 0
ttk::checkbutton .news -text "Send me the news" -variable news
ttk::button .go -text "Sign up" -command {set ::sent [.name get]}
grid .title - -sticky w -padx 16 -pady {16 8}
grid .nl .name -sticky ew -padx 16 -pady 4
grid .el .email -sticky ew -padx 16 -pady 4
grid x .news -sticky w -padx 16 -pady 4
grid x .go -sticky e -padx 16 -pady {8 16}
grid columnconfigure . 1 -weight 1
