menu .m -tearoff 0; .m add cascade -label x -menu .m.t; catch {.m clone .m.t}; . configure -menu .m; puts returned; flush stdout
