<!-- area: Tools -->
- **Calls that depend on the host in `tools/tk-fuzz.tcl`** (ztk#2400): `tools/tk-fuzz.tcl` has the state `environment` for a call whose result comes from the host (the display, the window manager, the fonts, the scaling). It is counted apart, and `docs/dev/tk-fuzz-environment.md` records the check of each kind.
