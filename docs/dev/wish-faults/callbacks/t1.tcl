ttk::treeview .t -height 5; pack .t
.t insert {} end -id A -text itemA -tags {tagaaaaaaaaaaa tagbbbbbbbbbbbb tagcccccccccccc}
.t tag bind tagaaaaaaaaaaa <Button-1> {puts a; %W item A -tags {}; set z [string repeat Q 45]}
.t tag bind tagbbbbbbbbbbbb <Button-1> {puts b}
.t tag bind tagcccccccccccc <Button-1> {puts c}
update
lassign [.t bbox A] x y w h
event generate .t <Button-1> -x [expr $x+5] -y [expr $y+5]
event generate .t <ButtonRelease-1> -x [expr $x+5] -y [expr $y+5]
update
puts done
