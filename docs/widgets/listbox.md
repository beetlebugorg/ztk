# Listbox

**Live:** the Lists card of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery), and the layer list of the [vector tool](https://beetlebug.org/ztk/play/index.html?example=vector).

## listbox

![A mail window with a sidebar of Inbox, Drafts, Sent, and Archive, with Inbox selected, and a list of three messages](../site/shots/widget-listbox-light.png)

<!-- widget: listbox; shot: update -->
```tcl
wm title . "Mail"
array set box {
    Inbox {"Lunch on Friday?" "Your invoice for November" "Build 412 passed"}
    Drafts {"Re: the new logo"}
    Sent {}
    Archive {"Trip photos" "Tickets for Lisbon" "Welcome to the team"}
}
listbox .side -width 8 -activestyle none -exportselection 0
.side insert end Inbox Drafts Sent Archive
ztk::class .side add sidebar
listbox .mail -yscrollcommand {.sb set} -emptytext "No messages"
scrollbar .sb -command {.mail yview}
bind .side <<ListboxSelect>> {
    .mail delete 0 end
    .mail insert end {*}$box([.side get [.side curselection]])
}
.side selection set 0
event generate .side <<ListboxSelect>>
pack .side -side left -fill y -padx 8 -pady 8
pack .sb -side right -fill y -pady 8
pack .mail -side left -fill both -expand 1 -pady 8
```

<!-- toy-card: skatepond -->

<!-- more: The details of listbox -->

- The listbox has the options, the subcommands, and the four selection modes of Tk 8.6: `single`, `browse`, `multiple`, and `extended`. The pointer and the keys select rows as in `wish`, and a change by the user sends `<<ListboxSelect>>`.
- `-listvariable` links the rows to a list variable in both directions.
- When the selection moves from one row to another row, its background eases between the rows in 180 ms. The outline of the active row and the text colors of the rows move with the background.
- A scroll eases, and a touchpad scrolls by pixels with momentum. A whole step of `yview scroll` or `yview moveto` puts a row at the top, as in Tk.
- The additions: `-emptytext` shows a text in an empty listbox, and the style class `sidebar` gives a list with no field and round accent rows.
- The parts `::item`, `::selection`, `::active`, and `::empty` accept CSS rules.

<!-- end more -->
