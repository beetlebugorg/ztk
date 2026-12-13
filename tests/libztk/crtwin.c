/* Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 * A C program that makes windows with Tk_CreateWindow (CrtWindow.3) and
 * a command with Tcl_CreateCommand (CrtCommand.3) on libztk, and runs the
 * file of ZTK_SCRIPT at the first idle time of the loop. tests/libztk.sh
 * builds and runs it with ZTK_SCRIPT set. It declares the functions it
 * calls, from the manual pages of Tcl and Tk, so it needs no header. */
#include <stdio.h>

typedef struct Tcl_Interp Tcl_Interp;
typedef int (Tcl_CmdProc)(void *data, Tcl_Interp *in, int argc, const char *argv[]);
extern void Tcl_FindExecutable(const char *argv0);
extern Tcl_Interp *Tcl_CreateInterp(void);
extern int Tcl_Eval(Tcl_Interp *in, const char *script);
extern const char *Tcl_GetStringResult(Tcl_Interp *in);
extern void Tcl_DeleteInterp(Tcl_Interp *in);
extern void *Tcl_CreateCommand(Tcl_Interp *in, const char *name, Tcl_CmdProc *proc, void *data, void (*del)(void *));
extern int Tk_Init(Tcl_Interp *in);
extern void *Tk_MainWindow(Tcl_Interp *in);
extern void *Tk_CreateWindow(Tcl_Interp *in, void *parent, const char *name, const char *screen);
extern void Tk_MainLoop(void);

static int words(void *data, Tcl_Interp *in, int argc, const char *argv[]) {
    (void)data;
    (void)in;
    printf("words %d %s\n", argc, argc > 1 ? argv[1] : "");
    return 0;
}

int main(int argc, char **argv) {
    (void)argc;
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tk_Init(in) != 0) {
        printf("Tk_Init: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    void *main_win = Tk_MainWindow(in);
    void *f = Tk_CreateWindow(in, main_win, "f", NULL);
    void *t = Tk_CreateWindow(in, main_win, "t", "");
    void *g = f ? Tk_CreateWindow(in, f, "g", NULL) : NULL;
    printf("windows %s %s %s\n", f ? "yes" : "no", t ? "yes" : "no", g ? "yes" : "no");
    void *again = Tk_CreateWindow(in, main_win, "f", NULL);
    printf("again %s: %s\n", again ? "yes" : "no", Tcl_GetStringResult(in));
    Tcl_Eval(in, "list [winfo class .f] [winfo class .t] [winfo class .f.g]");
    printf("%s\n", Tcl_GetStringResult(in));
    Tcl_CreateCommand(in, "words", words, NULL, NULL);
    Tcl_Eval(in, "words hello");
    fflush(stdout);
    Tk_MainLoop();
    Tcl_DeleteInterp(in);
    return 0;
}
