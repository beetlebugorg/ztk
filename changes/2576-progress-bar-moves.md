<!-- area: Themes -->
- **A running `ttk::progressbar` moves on when another widget changes** (ztk#2576). An indeterminate bar stood still after the first change of a label next to it.
- **A `ttk::progressbar` glides to a new `-value`** (ztk#2577), as it does for `step` and for a linked variable. A new value in the middle of a glide starts at the place that the bar shows, with no leap.
