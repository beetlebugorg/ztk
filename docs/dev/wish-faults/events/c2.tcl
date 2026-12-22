wm geometry . 200x200
proc try {title binds evs} {
  catch {destroy .a}; frame .a -width 60 -height 60; place .a -x 0 -y 0; bindtags .a .a; update; focus -force .a; update
  set ::log {}; foreach b $binds {bind .a $b [list lappend ::log $b]}
  # reset history
  foreach e {{<Key-z> -time 100000} {<Motion> -x 50 -y 50 -time 200000}} {bind .a <Motion> [bind .a <Motion>]; event generate .a {*}$e}; set ::log {}
  foreach e $evs {event generate .a {*}$e; lappend ::log |}
  puts "$title: $::log"
}
try "a b" {<Double-Key> <Key>} {<a> <b> <b>}
try "a b c" {<Triple-Key>} {<a> <b> <c>}
try "a A" {<Double-Key>} {<a> <A>}
try "a rel b" {<Double-Key>} {<a> <KeyRelease-a> <b> <KeyRelease-b>}
try "a rel a" {<Double-Key>} {<a> <KeyRelease-a> <a> <KeyRelease-a>}
try "key a rel a" {<Double-Key-a>} {<a> <KeyRelease-a> <a> <KeyRelease-a>}
try "btn 1 3" {<Double-Button>} {<1> <3> <3>}
try "btn 1 rel 3" {<Double-Button>} {<1> <ButtonRelease-1> <3> <ButtonRelease-3>}
try "rel rel" {<Double-ButtonRelease-1> <Triple-ButtonRelease-1>} {<ButtonRelease-1> <ButtonRelease-1> <ButtonRelease-1>}
try "press press rel" {<Double-ButtonRelease-1>} {<1> <1> <ButtonRelease-1>}
try "p r p r" {<Double-ButtonRelease-1>} {<1> <ButtonRelease-1> <1> <ButtonRelease-1>}
try "enter b b" {<Enter><Button>} {<Enter> <1> <1>}
try "enter b r b" {<Enter><Button>} {<Enter> <1> <ButtonRelease-1> <1>}
try "a b b seq" {ab} {<a> <b> <b>}
try "a b rel b seq" {ab} {<a> <KeyRelease-a> <b> <KeyRelease-b> <b>}
try "motion key b b" {<Motion><Button><1>} {<Motion> <a> <1> <1>}
try "motion b b" {<Motion><Button><1>} {<Motion> <1> <1>}
try "motion key b" {<Motion><Button>} {<Motion> <a> <1>}
try "a b with button between" {ab} {<a> <1> <b>}
try "a b with shift between" {aB} {<a> <Shift_L> <B>}
try "a b with motion between" {ab} {<a> <Motion> <b>}
try "a b with enter between" {ab} {<a> <Enter> <b>}
try "a b with c between" {ab} {<a> <c> <b>}
try "1 key 1" {<Double-1>} {<1> <a> <1>}
try "1 keyrel 1" {<Double-1>} {<1> <KeyRelease-a> <1>}
try "1 3 1" {<Double-1>} {<1> <3> <1>}
try "dbl time" {<Double-1>} {{<1> -time 0} {<1> -time 499} {<1> -time 1000} {<1> -time 1500} {<1> -time 2001}}
try "dbl pos" {<Double-1>} {{<1> -x 1 -y 1} {<1> -x 6 -y 1} {<1> -x 12 -y 1} {<1> -x 12 -y 7}}
try "dbl pos rootx" {<Double-1>} {{<1> -rootx 1 -rooty 1} {<1> -rootx 100 -rooty 100}}
try "key pos" {<Double-a>} {{<a> -x 1 -y 1} {<a> -x 40 -y 1}}
try "key time" {<Double-a>} {{<a> -time 0} {<a> -time 700} {<a> -time 800}}
try "aa pos" {aa} {<a> {<a> -x 2 -y 20 -time 700} {<a> -x 3 -y 2 -time 700} {<a> -x 3 -y 2 -time 700}}
try "aa" {aa} {<a> <a> <a> <a> <a>}
try "aaa+aa" {aa aaa} {<a> <a> <a> <a> <a>}
try "aa time" {aa} {<a> {<a> -time 5000} {<a> -time 5001} {<a> -time 5002}}
try "111" {<Shift-1><1><1>} {{<1> -state 1} <1> <1>}
try "111 state5" {<Shift-1><1><1>} {{<1> -state 5} <1> <1>}
try "111 state5 keyrel" {<Shift-1><1><1>} {{<1> -state 5} <KeyRelease-a> <1> <1>}
try "111 far" {<1><1><1>} {{<1> -x 10} {<1> -x 1} {<1> -x 1}}
try "111 long" {<1><1><1>} {{<1> -time 0} {<1> -time 5000} {<1> -time 10000}}
try "11 vs double" {<1><1> <Double-1>} {<1> <1> <1>}
try "Triple vs double" {<Triple-1> <Double-1> <1> <Quadruple-1>} {<1> <1> <1> <1> <1> <1>}
try "Triple only" {<Triple-1> <1>} {<1> <1> <1> <1> <1>}
try "Tbtn" {<Triple-Button><1>} {<1> <1> <1> <1> <1>}
try "spec" {<Key> <Key-a> <Control-Key> <Control-a> <Shift-Control-Key>} {<a> <b> <Control-a> <Control-b> {<a> -state 5}}
try "spec2" {<Button> <B1-Button> <Button-1> <Shift-Button> <Shift-Double-Button-1> <Double-Button>} {<1> <1> {<1> -state 1} {<1> -state 1} {<3> -state 256}}
try "spec3" {<Double-Key-a> <Control-Key-a> ba} {<b> <a> {<a> -state 4} {<a> -state 4}}
try "spec4" {<Shift-Control-1> <Alt-1> <Lock-1> <Control-1>} {{<1> -state 4} {<1> -state 5} {<1> -state 13} {<1> -state 15} {<1> -state 6} {<1> -state 2}}
try "motion" {<B1-Motion> <Motion> <Shift-Motion> <Double-B1-Motion>} {<Motion> {<Motion> -state 256} {<Motion> -state 257} {<Motion> -state 1}}
try "dblmotion" {<Double-1> <Double-B1-Motion> <B1-Motion>} {<1> <ButtonRelease-1> <1> <B1-Motion> <B1-Motion> <ButtonRelease-1>}
try "virtual" {<<V>> <1>} {<1> <<V>>}
event add <<V>> <1> <Control-a>
try "virtual phys" {<<V>> <1>} {<1> <Control-a> <<V>>}
try "virtual phys key" {<<V>> <Control-Key> <Key-a>} {<1> <Control-a> <<V>>}
event add <<W>> <Double-1>
try "virtual dbl" {<<V>> <<W>>} {<1> <1> <1>}
try "virtual same" {<<V>> <<W>> <Double-1>} {<1> <1> <1>}
event add <<A>> <x>; event add <<B>> <x>
try "two virtuals" {<<A>> <<B>>} {<x>}
try "two virtuals r" {<<B>> <<A>>} {<x>}
exit
