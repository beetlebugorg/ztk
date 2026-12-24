- **A number with a leading 0 is the same in the main script and in a
  callback**: the main script read `010` as eight, and `08` was an error. A
  callback read ten and eight, as Tcl 9.1 does.
