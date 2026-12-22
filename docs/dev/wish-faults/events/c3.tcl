wm geometry . 200x200
proc try {title binds evs} {
  catch {destroy .a}; frame .a -width 60 -height 60; place .a -x 0 -y 0; bindtags .a .a; update; focus -force .a; update
  set ::log {}; foreach b $binds {bind .a $b [list lappend ::log $b]}
  # reset history
  foreach e {{<Key-z> -time 100000} {<Motion> -x 50 -y 50 -time 200000}} {bind .a <Motion> [bind .a <Motion>]; event generate .a {*}$e}; set ::log {}
  foreach e $evs {event generate .a {*}$e; lappend ::log |}
  puts "$title: $::log"
}
set r {<KeyRelease-a>}
try "gg typed" {aa} {<a> <KeyRelease-a> <a> <KeyRelease-a> <a> <KeyRelease-a> <a> <KeyRelease-a>}
try "gg 1s apart" {aa} {{<a> -time 1000} {<KeyRelease-a> -time 1050} {<a> -time 1200} {<KeyRelease-a> -time 1250} {<a> -time 9000} {<KeyRelease-a> -time 9050} {<a> -time 9200}}
try "aba" {aba} {<a> <b> <a> <b> <a>}
try "abab" {ab} {<a> <b> <a> <b> <a> <b>}
try "Double-a typed" {<Double-a>} {<a> <KeyRelease-a> <a> <KeyRelease-a> <a> <KeyRelease-a> <a>}
try "word" {<Double-Key>} {{<h> -time 1} {<KeyRelease-h> -time 50} {<i> -time 100} {<KeyRelease-i> -time 150}}
try "s13" {<Shift-Control-1> <Control-1>} {{<1> -state 13}}
try "s13b" {<Shift-Control-1> <Alt-1> <Control-1>} {{<1> -state 13}}
try "s13c" {<Shift-Control-1> <Alt-1>} {{<1> -state 13}}
try "s13d" {<Shift-Control-1> <Lock-1> <Control-1>} {{<1> -state 7}}
try "s13e" {<Shift-Control-1> <Lock-1>} {{<1> -state 7}}
try "s13f" {<Shift-Control-Motion> <B1-Motion>} {{<Motion> -state 261}}
try "s13f2" {<B1-Motion> <Shift-Control-Motion>} {{<Motion> -state 261}}
try "s13g" {<Shift-Motion> <B1-Motion>} {{<Motion> -state 257}}
try "s13h" {<B1-Motion> <Shift-Motion>} {{<Motion> -state 257}}
try "s13i" {<Control-B1-Motion> <Shift-B1-Motion> <B1-Motion>} {{<Motion> -state 261}}
try "s13j" {<Shift-B1-Motion> <Control-B1-Motion> <B1-Motion>} {{<Motion> -state 261}}
try "s13k" {<Shift-1> <Control-1>} {{<1> -state 5}}
try "s13l" {<Control-1> <Shift-1>} {{<1> -state 5}}
exit
