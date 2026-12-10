# A mail client: a toolbar, a tree of folders, a list of messages, a
# preview, and a status bar, with sample data. It sends no mail.
# tools/showcase-shots.tcl takes its pictures at 900x560.
set dir [file dirname [file normalize [info script]]]
foreach f {data.tcl toolbar.tcl folders.tcl messages.tcl preview.tcl} {
    source [file join $dir $f]
}

wm title . Mail
Toolbar new .bar
pack .bar -side top -fill x
pack [ttk::separator .sep1] -side top -fill x

ttk::frame .status -padding {16 8}
ttk::label .status.msg -text "Synced 2 minutes ago"
ttk::progressbar .status.p -length 140 -value 70
pack .status.msg -side left
pack .status.p -side right
pack .status -side bottom -fill x
pack [ttk::separator .sep2] -side bottom -fill x

ttk::panedwindow .pw -orient horizontal
pack .pw -fill both -expand 1 -padx 16 -pady 12
Folders new .folders
.pw add .folders -weight 0
ttk::panedwindow .right -orient vertical
.pw add .right -weight 1
set preview [Preview new .preview]
set list [Messages new .messages $preview]
.right add .messages -weight 0
.right add .preview -weight 1
$list select 0
