# The app of tests/android-lists.sh: a tk_optionMenu, a read-only
# ttk::combobox, and an editable ttk::combobox, each with native lists.
# Each choice writes a line to the log, and the position of each widget
# goes to the log.
proc chosen {args} { puts "ztk-test: option $::fruit" }
set fruit Pears
tk_optionMenu .om fruit Apples Pears Plums
trace add variable fruit write chosen
ttk::combobox .c -state readonly -values {Red Green Blue}
.c current 0
bind .c <<ComboboxSelected>> {puts "ztk-test: combo [.c get]"}
ttk::combobox .e -values {North South East West}
bind .e <<ComboboxSelected>> {puts "ztk-test: edit [.e get]"}
pack .om .c .e -padx 20 -pady 30 -fill x

after 500 {
    update
    foreach w {om c e} {
        puts "ztk-test: $w [winfo rootx .$w] [winfo rooty .$w] [winfo width .$w] [winfo height .$w]"
    }
}
