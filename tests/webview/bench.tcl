# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Times the bridge of ztk::webview: the start of the view, a round trip
# of ztk.call from the page with a small value and with 1 MB, and the
# time of eval and call from Tcl. tests/webview.sh runs it with the
# engine: tests/webview.sh ZTK tests/webview/bench.tcl
#
#   ztk --headless --clock real --allow webview tests/webview/bench.tcl

set t0 [clock microseconds]
ztk::webview .w -width 320 -height 240 -html {<!doctype html><title>bench</title><body>bench
<script>
window.rt = async (n, size) => {
  const s = 'x'.repeat(size);
  await ztk.call('echo', s);
  const t = performance.now();
  for (let i = 0; i < n; i++) await ztk.call('echo', s);
  return ((performance.now() - t) / n).toFixed(3);
};
</script></body>}
pack .w
bind .w <<WebviewLoaded>> {set ::loaded [clock microseconds]}
vwait ::loaded
puts [format "load: %.1f ms from the create to <<WebviewLoaded>>" [expr {($::loaded - $t0) / 1000.0}]]
.w bind echo {apply {{s} {return $s}}}
puts "ztk.call round trip, 10 bytes: [.w eval {rt(2000, 10)}] ms"
puts "ztk.call round trip, 1 MB: [.w eval -timeout 60000 {rt(20, 1000000)}] ms"
.w eval 1
puts [format "eval from Tcl: %.3f ms" [expr {[lindex [time {.w eval 1} 2000] 0] / 1000.0}]]
puts [format "call from Tcl, 10 bytes: %.3f ms" [expr {[lindex [time {.w call String 0123456789} 2000] 0] / 1000.0}]]
set big [string repeat x 1000000]
puts [format "call from Tcl, 1 MB in and out: %.3f ms" [expr {[lindex [time {.w call String $big} 20] 0] / 1000.0}]]
exit
