# The input contract of ztk::webview: a click focuses a field of the
# page, keys type into it, the wheel scrolls the page, and the focus of
# another widget takes the focus from the page. tests/webview.sh runs it
# with the engine of macOS and of Windows. It prints one line for each
# check and a last line with the counts, and exits with 1 when a check
# fails.
set pass 0
set fail 0
proc check {name script want} {
    set got [uplevel #0 $script]
    if {$got eq $want} {
        incr ::pass
        puts "ok   $name"
    } else {
        incr ::fail
        puts "FAIL $name: got {$got}, want {$want}"
    }
}
proc sleep {ms} { after $ms {set ::slept 1}; vwait ::slept }
ztk::webview .w -width 320 -height 240 -html {<!doctype html><body style="margin:0;height:3000px">
<input id=f style="position:absolute;left:10px;top:10px;width:200px;height:30px">
<script>
window.downs = [];
document.addEventListener('mousedown', e => downs.push(e.button + '@' + e.clientX + ',' + e.clientY));
</script></body>}
entry .e
pack .w .e
bind .w <<WebviewLoaded>> {set ::loaded 1}
set id [after 20000 {set ::loaded timeout}]
vwait ::loaded
after cancel $id
update
set x [expr {[winfo x .w] + 50}]
set y [expr {[winfo y .w] + 25}]
ztk::inject . motion $x $y
ztk::inject . press 1 $x $y
ztk::inject . release 1 $x $y
sleep 200
check "a click at its point" {.w eval {downs.join(' ')}} 0@50,25
check "the click focuses the field" {.w eval {document.activeElement.id}} f
ztk::inject .w text "hi z"
ztk::inject .w key BackSpace
ztk::inject .w key Left
ztk::inject .w text X
sleep 200
check "keys type" {.w eval f.value} {hiX }
ztk::inject . wheel $x [expr {$y + 100}] -120
sleep 500
check "the wheel scrolls" {expr {[.w eval window.scrollY] > 0}} 1
# On iOS a drag of the page pans it, as a finger does (src/webview/input.js).
if {[.w eval {/iPhone|iPad/.test(navigator.userAgent)}]} {
    .w eval {window.scrollTo(0, 0)}
    ztk::inject . press 1 $x [expr {$y + 150}]
    ztk::inject . motion $x [expr {$y + 100}]
    ztk::inject . motion $x [expr {$y + 50}]
    ztk::inject . release 1 $x [expr {$y + 50}]
    sleep 300
    check "a drag pans the page" {list [.w eval {Math.round(window.scrollY)}] [.w eval {downs.length}]} {100 2}
}
focus .e
ztk::inject .e text y
sleep 200
check "another widget takes the focus" {list [.e get] [.w eval {document.hasFocus()}]} {y false}
destroy .w
puts "webview input: $pass pass, $fail fail"
exit [expr {$fail > 0}]
