# The signs of ztk#630 in Inter and in JetBrains Mono.
# ztk --headless --screenshot OUT.png docs/dev/630/symbols.tcl
label .a -text "Inter: ◐ ❚ ↻ ⌕ ▾ ✕ ⚙ ★ ☰ ✓" -font {Inter 18}
label .b -text "Mono:  ◐ ❚ ↻ ⌕ ▾ ✕ ⚙ ★ ☰ ✓" -font {monospace 18}
pack .a .b -anchor w -padx 12 -pady 6
