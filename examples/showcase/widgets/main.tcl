# A sheet of the widgets of ztk, one card for each family, in a grid of
# three columns. tools/showcase-shots.tcl takes its pictures at 960x524,
# the size that the sheet asks for.
set dir [file dirname [file normalize [info script]]]
source [file join $dir card.tcl]
source [file join $dir cards.tcl]

wm title . "ztk widgets"
array set ::sheet {text "Hello, ztk" kind Button n 12 c1 1 c2 0 r b s1 1 s2 0 level 64}
ttk::frame .sheet -padding 14
pack .sheet -fill both -expand 1
foreach c {0 1 2} { grid columnconfigure .sheet $c -weight 1 -uniform c }

Buttons   new .buttons Buttons               0 0
TextInput new .input   "Text input"          0 1
Choices   new .choices Choices               0 2
Range     new .range   "Slider and progress" 1 0
Tabs      new .tabs    Tabs                  1 1
Tree      new .tree    Tree                  1 2
Table     new .table   Table                 2 0 -columnspan 2
Shapes    new .shapes  Canvas                2 2
