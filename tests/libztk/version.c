/* Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 * The version values of a level of libztk (ztk#883): Tcl_CreateInterp,
 * Tk_Init with the headless backend, then tk_version, tk_patchLevel,
 * package provide Tk, and info patchlevel. tests/libztk.sh builds it
 * against the libraries of each level in the folder and compares the
 * line with the values of that level. Tcl_EvalEx gets a length of -1,
 * which is an int in Tcl 8.6 and a Tcl_Size in Tcl 9, so the program
 * declares it with ptrdiff_t: the low 32 bits of -1 are -1. Tcl 9 has
 * Tcl_GetStringResult only as a macro, so the program reads the result
 * as that macro does, with Tcl_GetObjResult and Tcl_GetStringFromObj. */
#include <stdio.h>
#include <stddef.h>

typedef struct Tcl_Interp Tcl_Interp;
extern void Tcl_FindExecutable(const char *argv0);
extern Tcl_Interp *Tcl_CreateInterp(void);
extern int Tcl_EvalEx(Tcl_Interp *in, const char *script, ptrdiff_t n, int flags);
typedef struct Tcl_Obj Tcl_Obj;
extern Tcl_Obj *Tcl_GetObjResult(Tcl_Interp *in);
extern const char *Tcl_GetStringFromObj(Tcl_Obj *o, void *len);
#define Tcl_GetStringResult(in) Tcl_GetStringFromObj(Tcl_GetObjResult(in), NULL)
extern int Tk_Init(Tcl_Interp *in);

int main(int argc, char **argv) {
    (void)argc;
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tk_Init(in) != 0) {
        printf("Tk_Init: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    if (Tcl_EvalEx(in, "list $tk_version $tk_patchLevel [package provide Tk] [info patchlevel]", -1, 0) != 0) {
        printf("eval: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    printf("%s\n", Tcl_GetStringResult(in));
    return 0;
}
