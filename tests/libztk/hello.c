/* Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 * A C program that links libtcl8.6 and libtk8.6 by name, as a program
 * built for Tcl and Tk does, and runs a button on libztk.
 * tests/libztk.sh builds and runs it. It declares the few functions it
 * calls, from the manual pages of Tcl and Tk, so it needs no header. */
#include <stdio.h>

typedef struct Tcl_Interp Tcl_Interp;
extern void Tcl_FindExecutable(const char *argv0);
extern Tcl_Interp *Tcl_CreateInterp(void);
extern int Tcl_Eval(Tcl_Interp *in, const char *script);
extern const char *Tcl_GetStringResult(Tcl_Interp *in);
extern void Tcl_DeleteInterp(Tcl_Interp *in);
extern int Tk_Init(Tcl_Interp *in);
extern void *Tk_MainWindow(Tcl_Interp *in);
extern void Tk_MainLoop(void);
extern int Tk_GetNumMainWindows(void);

int main(int argc, char **argv) {
    (void)argc;
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tk_Init(in) != 0) {
        printf("Tk_Init: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    if (Tcl_Eval(in, "button .b -text Hello -command {set ::clicked 1}; pack .b; update;"
                     "set ::clicked 0; .b invoke; list [winfo exists .b] [.b cget -text] $::clicked") != 0) {
        printf("eval: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    printf("%s\n", Tcl_GetStringResult(in));
    printf("main window %s\n", Tk_MainWindow(in) ? "yes" : "no");
    Tcl_Eval(in, "after 100 {destroy .}");
    Tk_MainLoop();
    printf("windows after the loop %d\n", Tk_GetNumMainWindows());
    Tcl_DeleteInterp(in);
    return 0;
}
