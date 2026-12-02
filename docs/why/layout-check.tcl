# Checks the layout of a window from the widget tree (docs/why-ztk.md):
# a mapped widget of zero size, and a widget that got less room than it
# asked for, so its text or its children are cut. Prints one line for
# each problem. Source it at the end of an app, or run it with
# ztk --headless check.tcl app.tcl.
proc layout_check {{top .}} {
    update
    set out {}
    foreach w [ztk::tree $top] {
        lassign $w path class x y width height mapped
        if {$path eq $top} continue
        if {!$mapped} {
            # Managed by a geometry manager in a shown parent, but not shown:
            # the manager had no room for it.
            if {[winfo manager $path] ne "" && [winfo ismapped [winfo parent $path]]} {
                lappend out "$path ($class): not shown, asks for [winfo reqwidth $path]x[winfo reqheight $path]"
            }
            continue
        }
        if {$width == 0 || $height == 0} {
            lappend out "$path ($class): mapped with size ${width}x$height"
            continue
        }
        set rw [winfo reqwidth $path]; set rh [winfo reqheight $path]
        if {$class in {Label Button TLabel TButton Checkbutton Radiobutton TCheckbutton TRadiobutton} && ($width < $rw || $height < $rh)} {
            lappend out "$path ($class): ${width}x$height, asks for ${rw}x$rh"
        }
    }
    return $out
}
