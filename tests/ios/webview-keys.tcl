# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# The soft keyboard of iOS for a field of a page of ztk::webview
# (tests/ios-webview.sh): a tap on the field of the page shows the
# keyboard, its text goes into the field, and a tap on the page outside
# the field hides the keyboard. ZTK_TEST_TAPS and ZTK_TEST_TEXT of the
# UIKit backend give the taps and the text; this script prints the value
# of the field each 200 ms.
ztk::webview .w -width 320 -height 240 -html {<!doctype html><body style="margin:0">
<input id=f style="position:absolute;left:10px;top:10px;width:200px;height:30px">
</body>}
place .w -x 0 -y 0
bind .w <<WebviewLoaded>> {
    puts "webview keys: ready"
    proc show {} {
        catch {puts "webview keys: value [.w eval f.value]"}
        after 200 show
    }
    show
}
