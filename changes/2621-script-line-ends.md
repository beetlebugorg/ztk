<!-- area: Compatibility -->
- **A script file has the line ends of `source`** (#2621): `ztk script.tcl` reads a CR LF and a CR alone as a newline, as tclsh does, so a line that ends with a backslash goes on in the next one also in a file saved on Windows. A byte order mark at the start is no part of the script, and the ^Z character ends it.
