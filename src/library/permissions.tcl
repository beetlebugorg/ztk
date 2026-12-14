# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The permissions dialog of `ztk run` (src/runperm.zig). Before the main
# script of a project runs, it shows each capability of the key `allow`
# that has no stored answer, with a short description, and the network
# policy of the key `net`. The answer goes in the variable answer: once,
# always, or no. The window of the app stays hidden until the answer.

namespace eval ::ztk::priv::perm {
    variable answer ""
    # A plain description of each capability.
    variable about {
        file      {See and change your files}
        channels  {Open, read, and write files}
        clock     {Know the date and the time}
        event     {Run things later, on a timer}
        socket    {Talk to other computers}
        exec      {Run other programs as you}
        env       {Read your user name and settings}
        random    {Get random numbers from the system}
        package   {Load more Tcl code}
        interp    {Make more Tcl interpreters}
        thread    {Do work in the background}
        launch    {Open links and files in other apps}
        audio     {Play sounds}
        notify    {Show notifications}
        sqlite    {Use a database}
        meter     {Count its own use of time and memory}
        sysinfo   {See the processes and the hardware}
        signal    {Stop or slow down your other programs}
        location  {Know where the device is}
        sensors   {Read the motion of the device}
        device    {Vibrate and read the battery}
        tui       {Draw in the terminal}
        gpu       {Use the graphics card for math}
        cext      {Load native code as you}
        keychain  {Read saved passwords}
        credential {Read saved passwords}
        registry  {Read the registry}
        webview   {Show web pages}
        chromium  {Show web pages with the Chromium engine}
        hotkey    {Listen to keys in other apps}
        defaults  {Read app settings}
        vm        {Run virtual machines}
        embedded  {Read its own built-in files}
    }
    # The capabilities that give the full power of the user account.
    variable strong {exec cext launch file signal keychain credential}
}

proc ::ztk::priv::perm::show {app caps net changed} {
    variable about
    variable strong
    wm withdraw .
    set t .ztkperm
    toplevel $t
    wm title $t "Permissions"
    wm resizable $t 0 0
    wm protocol $t WM_DELETE_WINDOW { set ::ztk::priv::perm::answer no }
    ttk::frame $t.f -padding 20
    pack $t.f -fill both -expand 1
    ttk::label $t.f.title -text "$app asks for permission" -font {TkHeadingFont 15 bold}
    pack $t.f.title -anchor w
    set lead [expr {$changed ? "The code changed since you said \"Always\". It needs these again:" : "It needs these to run:"}]
    ttk::label $t.f.lead -text $lead -foreground gray50
    pack $t.f.lead -anchor w -pady {4 12}
    set rows {}
    foreach c $caps {
        set text [expr {[dict exists $about $c] ? [dict get $about $c] : $c}]
        lappend rows $c $text [expr {$c in $strong}]
    }
    if {$net ne ""} {
        if {$net eq "any"} {
            lappend rows net "Connect to any computer on the network" 1
        } else {
            lappend rows net "Connect to these computers: [string map {allow= {} , {, }} $net]" 0
        }
    }
    set i 0
    foreach {c text warn} $rows {
        set r $t.f.r$i
        ttk::frame $r -padding {0 6}
        pack $r -fill x
        ttk::label $r.dot -text [expr {$warn ? "!" : "•"}] -width 2 -foreground [expr {$warn ? "#d9534f" : "gray50"}] -font {TkDefaultFont 12 bold}
        ttk::label $r.text -text $text -font {TkDefaultFont 12}
        ttk::label $r.name -text $c -foreground gray50 -font {TkFixedFont 10}
        pack $r.dot -side left
        pack $r.text -side left
        pack $r.name -side right -padx {16 0}
        incr i
    }
    ttk::label $t.f.note -text "\"!\" marks a permission that can reach all of your files or programs." -foreground gray50
    if {[string first 1 [lmap {c x w} $rows {set w}]] >= 0} { pack $t.f.note -anchor w -pady {10 0} }
    ttk::frame $t.f.b
    pack $t.f.b -fill x -pady {18 0}
    ttk::button $t.f.b.no -text "Don't run" -command { set ::ztk::priv::perm::answer no }
    ttk::button $t.f.b.once -text "Allow once" -command { set ::ztk::priv::perm::answer once }
    ttk::button $t.f.b.always -text "Always allow" -default active -command { set ::ztk::priv::perm::answer always }
    pack $t.f.b.always $t.f.b.once -side right -padx {8 0}
    pack $t.f.b.no -side left
    bind $t <Escape> { set ::ztk::priv::perm::answer no }
    bind $t <Return> { set ::ztk::priv::perm::answer always }
    focus $t.f.b.always
}

proc ::ztk::priv::perm::done {} {
    destroy .ztkperm
    if {$::ztk::priv::perm::answer ne "no"} { wm deiconify . }
}
