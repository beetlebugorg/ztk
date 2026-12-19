<!-- area: Compatibility -->
- `font configure -size` gives a negative size in pixels as it was set, `font create -size 12.5` is an error in Tcl 8.6 mode, `font c` is an ambiguous option, `clipboard` takes a short form of one letter, and `bell`, `font actual`, and `option readfile` give the error codes of wish 8.6 (#695).
