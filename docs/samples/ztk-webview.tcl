# The sample of ztk::webview on its reference page and in the search (tools/samples.tcl).
# The headless backend draws a placeholder box with the URL, so the picture is that box.
# size: 300x180
ztk::webview .w -width 280 -height 160 -url https://example.com/
pack .w -padx 10 -pady 10
