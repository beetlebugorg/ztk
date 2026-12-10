# Dialogs

**Live:** the [playground](https://beetlebug.org/ztk/play/index.html) runs the example below.

## The dialogs and `ztk::toast`

![A yellow warning banner with the text Your changes are not saved, a green Close button, and a Banner color button](../site/shots/widget-dialogs-light.png)

<!-- widget: dialogs; shot: update -->
```tcl
wm title . "Draft.txt"
. configure -padx 16 -pady 16
frame .banner -padx 12 -pady 8
label .banner.l -text "Your changes are not saved."
pack .banner.l -anchor w
ztk::class .banner add banner
button .close -text "Close…" -command {
    set r [tk_messageBox -message "Save the changes?" -detail "The changes are lost when you close the window." -type yesnocancel -icon question]
    switch $r {
        yes { ztk::toast "Saved" }
        no { ztk::toast "Not saved" }
    }
}
button .color -text "Banner color…" -command {
    set c [tk_chooseColor -initialcolor #2563eb]
    if {$c ne ""} { .banner configure -background $c }
}
ztk::class .close add primary
pack .banner -fill x -pady {0 12}
pack .close .color -side left -anchor n -padx {0 8}
```

- `tk_messageBox` has the options, the types, the icons, and the results of `messageBox.n`. Return invokes the button with the focus, and Escape gives `cancel`, or `no`, `abort`, or `ok` when the type has no cancel button. On Windows, macOS, and iOS it is the message box of the system.
- `tk_dialog` gives the number of the button, or -1 when the window closes.
- `tk_chooseColor` has a grid of swatches, sliders for red, green, and blue, and a hex field. It gives a color such as `#2563eb`, or an empty string for a cancel. On Windows, macOS, and iOS it is the color dialog of the system. The color picker of iOS has no Cancel, so on iOS each close gives its color.
- `tk_getOpenFile`, `tk_getSaveFile`, and `tk_chooseDirectory` list the folders and the files, with the filters of `-filetypes`. They need the file capability of the program. On Windows and macOS they are the dialogs of the system. On iOS, `tk_getOpenFile` is the document picker of the system, and it gives copies of the picked files in the folder `ztk-files` of `tk appdata`; `tk_getSaveFile` and `tk_chooseDirectory` are the dialogs that ztk draws. On Wayland they are the file chooser of the desktop portal when the session bus has `org.freedesktop.portal.Desktop`, and else the dialogs that ztk draws.
- With `tk_strictMotif` set to 1, `tk_getOpenFile` and `tk_getSaveFile` are the dialog in the style of Motif, as in Tk: a filter entry with a folder and a pattern, the list of the folders, the list of the files, and the selection entry. Return in the filter entry or the Filter button lists the folder of the filter.
- Each dialog is a toplevel of the class `Dialog` with a grab, and it fades in. In a browser, each dialog draws on a layer over the page, so it can be larger than the app, and the file dialogs use the pickers of the browser ([On the web](../web.md#dialogs-and-waits)).
- `ztk::toast text ?-duration ms?` shows a short message at the bottom of the window. It slides in, stays for 2,500 ms by default, and slides out. The style class `banner` gives a frame the look of a message in the page.
