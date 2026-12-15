# The reference of the command tk::pkgconfig. The format is the format
# of ztcl (docs/dev/reference-format.md in the ztcl repository).

command tk::pkgconfig {
    area system
    kind command
    since 1.0.0-beta.19
    tcl 9.1
    synopsis {tk::pkgconfig list}
    synopsis {tk::pkgconfig get KEY}
    summary {Gives the keys of the build of Tk and their values, as Tk 9.1 does.}
    description {
        With Tcl 9, as in Tk 9.1. `list` gives the keys: `fontsystem`, and for each of `libdir`, `bindir`, `scriptdir`, `includedir`, `docdir`, and `demodir` a key with `,runtime` and a key with `,install`. `get KEY` gives the value of a key. A unique start of `get` or `list` works.
    }
    returns {The list of the keys, or the value of a key.}
    difference {The value of `fontsystem` is `ztk`: ztk draws its text itself. Tk 9.1 gives `x11`, `xft`, `gdi`, or `cocoa`. The paths are empty: ztk is one program with its scripts inside. Tk 8.6.16 has no `tk::pkgconfig`.}
    example {tk::pkgconfig get fontsystem} ztk
    example {lsort [tk::pkgconfig list]} {bindir,install bindir,runtime demodir,install demodir,runtime docdir,install docdir,runtime fontsystem includedir,install includedir,runtime libdir,install libdir,runtime scriptdir,install scriptdir,runtime}
    error {tk::pkgconfig get nope} {key not known} {TCL LOOKUP CONFIG nope}
    error {tk::pkgconfig foo} {bad subcommand "foo": must be get or list} NONE
    error {tk::pkgconfig} {wrong # args: should be "::tk::pkgconfig subcommand ?arg?"} {TCL WRONGARGS}
}
