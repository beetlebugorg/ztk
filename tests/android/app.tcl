# The app of tests/android-app.sh: a button that the test taps, and the
# events of the life of the app and of the insets, in the log.
ttk::label .t -text "ztk on Android"
ttk::entry .e
ttk::button .b -text Tap -command {puts "ztk-test: tapped"}
pack .t .e .b -padx 20 -pady 10 -fill x
bind . <<Insets>> {puts "ztk-test: insets [tk insets]"}
bind . <<AppBackground>> {puts "ztk-test: background"}
bind . <<AppForeground>> {puts "ztk-test: foreground"}
bind .e <FocusIn> {puts "ztk-test: focus [focus]"}
after 500 {
    update
    puts "ztk-test: button [winfo rootx .b] [winfo rooty .b] [winfo width .b] [winfo height .b]"
    puts "ztk-test: entry [winfo rootx .e] [winfo rooty .e] [winfo width .e] [winfo height .e]"
}
