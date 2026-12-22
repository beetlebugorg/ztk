package require Tk
proc t {name s} { if {[catch {uplevel #0 $s} r]} {set r "ERR $r"}; puts "$name: [string range $r 0 150]" }
ttk::treeview .t -columns {a b}; pack .t
t tvinsert {list [.t insert {} end -id fooooooo] [.t delete fooooooo] [string repeat Z 8]}
.t insert {} end -id p1; .t insert p1 end -id childaaa; .t insert p1 end -id childbbb
t tvchildren {list [.t children p1] [.t delete {childaaa childbbb}] [string repeat Z 8]}
.t insert {} end -id q1 -text "hello world text" -values {v1 v2} -tags {x y}
t tvitem {list [.t item q1 -text] [.t item q1 -text other] [string repeat Z 16]}
t tvitem2 {list [.t item q1] [.t item q1 -text other2 -values {9 9 9} -tags z] [string repeat Z 16]}
t tvset {list [.t set q1 a] [.t set q1 a NEWVALUE] [string repeat Z 16]}
t tvtag {.t tag configure x -background red; list [.t tag configure x -background] [.t tag configure x -background blue]}
t tvparent {.t insert q1 end -id qq; list [.t parent qq] [.t next q1] [.t prev q1] [.t delete q1] [string repeat Z 2]}
t tvsel {.t insert {} end -id selected1; .t selection set selected1; .t focus selected1; list [.t selection] [.t focus] [.t delete selected1] [string repeat Z 9]}
t tvhead {.t heading a -text "heading one" -command "some command"; list [.t heading a -text] [.t heading a -command] [.t heading a -text x -command y] [string repeat Z 11]}
t tvcols {list [.t cget -columns] [.t column a -id] [.t configure -columns {ccccc d}] [string repeat Z 3]}
button .b -text "some long text"; pack .b
t btext {list [.b cget -text] [.b configure -text "x"] [string repeat Z 14]}
t bconf {list [.b configure -text] [.b configure -text "yyyyyyyy"] [string repeat Z 14]}
entry .e; pack .e; .e insert 0 "entry content here"
t eget {list [.e get] [.e delete 0 end] [.e insert 0 zzzzzzzzzzzzzzzzzzzzzz]}
listbox .l; pack .l; .l insert end "item number one" two
t lget {list [.l get 0] [.l delete 0 end] [string repeat Z 15]}
.l insert end "item number one" two
t lget2 {list [.l get 0 end] [.l delete 0 end] [string repeat Z 15]}
menu .m; .m add command -label "a label here" -command "cmd here"
t mget {list [.m entrycget 0 -label] [.m entrycget 0 -command] [.m entryconfigure 0 -label x -command y] [.m delete 0] [string repeat Z 12]}
text .x; pack .x; .x insert end "text content" tagone; .x tag configure tagone -foreground red -font "Courier 12"
t xget {list [.x get 1.0 end] [.x tag names] [.x tag cget tagone -font] [.x tag delete tagone] [.x delete 1.0 end] [string repeat Z 12]}
.x mark set markname 1.0
t xmark {list [.x mark names] [.x mark unset markname] [string repeat Z 8]}
t wmt {wm title . "title one"; list [wm title .] [wm title . x] [string repeat Z 9]}
t wmp {wm protocol . WM_DELETE_WINDOW "command text"; list [wm protocol . WM_DELETE_WINDOW] [wm protocol .] [wm protocol . WM_DELETE_WINDOW {}] [string repeat Z 12]}
t bnd {bind .b <a> "a binding script"; list [bind .b <a>] [bind .b <a> {}] [string repeat Z 16]}
t bnd2 {event add <<Virt>> <Control-x>; list [event info <<Virt>>] [event info] [event delete <<Virt>>] [string repeat Z 8]}
t btags {bindtags .b {aaaaaaaaaa bbbbbbbbb}; list [bindtags .b] [bindtags .b {}] [string repeat Z 10]}
t clip {clipboard clear; clipboard append "clipboard data"; list [clipboard get] [clipboard clear] [string repeat Z 14]}
t wcls {frame .f1 -class Classname; list [winfo class .f1] [winfo name .f1] [winfo children .] [destroy .f1] [string repeat Z 9]}
t sty {ttk::style configure Foo -bar "value one"; list [ttk::style configure Foo -bar] [ttk::style configure Foo] [ttk::style configure Foo -bar x] [string repeat Z 9]}
t sty2 {ttk::style map Foo -bar {active one}; list [ttk::style map Foo -bar] [ttk::style map Foo -bar {active xxxxxxxx}] [string repeat Z 9]}
t sty3 {ttk::style layout Foo {Button.border -sticky nswe}; list [ttk::style layout Foo] [ttk::style layout Foo {Button.padding -sticky w}] [string repeat Z 22]}
t fnt {font create ff -family Courier -size 10; list [font names] [font configure ff -family] [font delete ff] [string repeat Z 7]}
ttk::combobox .c -values {one two three}; pack .c
t cb {.c set two; list [.c get] [.c cget -values] [.c set z] [.c configure -values {}] [string repeat Z 13]}
ttk::notebook .n; pack .n; frame .n.a; .n add .n.a -text "tab text one"
t nb {list [.n tab .n.a -text] [.n select] [.n tabs] [.n tab .n.a -text n] [destroy .n.a] [string repeat Z 12]}
panedwindow .p; frame .p.a; .p add .p.a
t pw {list [.p panes] [.p forget .p.a] [destroy .p.a]  [string repeat Z 4]}
t grb {frame .g; pack .g; update; grab .g; list [grab current] [grab release .g] [destroy .g] [string repeat Z 2]}
t foc {entry .ef; pack .ef; update; focus -force .ef; list [focus] [focus -lastfor .] [destroy .ef] [string repeat Z 3]}
t mgr {frame .pk; frame .ps; pack .pk -in .ps; list [pack slaves .ps] [pack info .pk] [winfo manager .pk] [destroy .ps .pk] [string repeat Z 3]}
t opt {option add *foo.bar "opt value"; frame .foo -class Foo; list [option get .foo bar Bar] [option clear] [string repeat Z 9]}
t wtr {toplevel .tt; wm transient .tt .; wm group .tt .; wm iconname .tt "icon nm"; wm client .tt cli; wm command .tt {a b}; list [wm transient .tt] [wm group .tt] [wm iconname .tt] [wm client .tt] [wm command .tt] [wm geometry .tt] [destroy .tt] [string repeat Z 3]}
spinbox .s -values {a b c}; t sp {list [.s get] [.s cget -values] [.s set b] [.s configure -values z] [string repeat Z 5]}
t scl {tk appname myappname; list [tk appname] [tk appname x] [string repeat Z 9]}
