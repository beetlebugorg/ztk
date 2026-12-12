// The terminal example of docs/widgets/terminal.md in C: the shell of
// ztcl in a terminal widget.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ztk_ui *ui = ztk_ui_of(in);
    ztk_widget root, t;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "ztcl shell");
    ztk_terminal_create(ui, root, &(ztk_terminal_options){.set_shell = true, .shell = true, .set_width = true, .width = 60,
        .set_height = true, .height = 14}, &t);
    ztk_pack(ui, t, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    ztk_focus(ui, t);
    Tk_MainLoop();
    return 0;
}
