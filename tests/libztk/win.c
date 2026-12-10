/* Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 * The parts of libztk that only Windows has (ztk#889): Tk_GetHINSTANCE
 * gives the module of the Tk DLL, as _tkinter gives it to
 * GetModuleFileNameW, and Tk_Init opens a Win32 window. The window stays
 * withdrawn. tests/libztk.sh builds and runs it on Windows. */
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include <windows.h>

typedef struct Tcl_Interp Tcl_Interp;
extern void Tcl_FindExecutable(const char *argv0);
extern Tcl_Interp *Tcl_CreateInterp(void);
extern int Tcl_Eval(Tcl_Interp *in, const char *script);
extern const char *Tcl_GetStringResult(Tcl_Interp *in);
extern void Tcl_DeleteInterp(Tcl_Interp *in);
extern int Tk_Init(Tcl_Interp *in);
extern HINSTANCE Tk_GetHINSTANCE(void);

int main(int argc, char **argv) {
    (void)argc;
    HINSTANCE h = Tk_GetHINSTANCE();
    wchar_t path[MAX_PATH];
    DWORD n = h ? GetModuleFileNameW(h, path, MAX_PATH) : 0;
    const wchar_t *tail = n ? wcsrchr(path, L'\\') : NULL;
    printf("Tk_GetHINSTANCE %ls\n", tail ? tail + 1 : L"(none)");
    printf("same as the module of tk86t.dll %s\n", h && h == GetModuleHandleW(L"tk86t.dll") ? "yes" : "no");
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tk_Init(in) != 0) {
        printf("Tk_Init: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    if (Tcl_Eval(in, "wm withdraw .; update; list [tk windowingsystem] [ztk::platform os] [winfo exists .]") != 0) {
        printf("eval: %s\n", Tcl_GetStringResult(in));
        return 1;
    }
    printf("%s\n", Tcl_GetStringResult(in));
    Tcl_Eval(in, "destroy .");
    Tcl_DeleteInterp(in);
    return 0;
}
