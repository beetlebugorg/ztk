<!-- area: Compatibility -->
- **`grid columnconfigure` in a container of `pack`** (ztk#2504): `grid columnconfigure`, `rowconfigure`, `anchor`, and `propagate` work in a container whose content `pack`, a notebook, or a panedwindow manages, as in Tk. They gave the error "cannot use geometry manager grid inside". The settings stay when `pack` manages the content for a time.
