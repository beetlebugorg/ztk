// The labelframe example of docs/widgets/basic.md in C.
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget tip;

static void tip_read(void *data, ztk_widget w) {
    ztk_labelframe_set(ui, tip, &(ztk_labelframe_options){.text = "Tip read"});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, m, ok;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Printer tips");
    ztk_labelframe_create(ui, root, &(ztk_labelframe_options){.text = "Before you print", .set_padx = true, .padx = 12,
        .set_pady = true, .pady = 8}, &tip);
    ztk_message_create(ui, tip, &(ztk_message_options){.set_width = true, .width = 280,
        .text = "Clean the bed with alcohol, and check that the filament turns freely on its spool. "
                "A first layer that sticks well saves the whole print."}, &m);
    ztk_button_create(ui, root, &(ztk_button_options){.text = "Got it", .command = tip_read}, &ok);
    ztk_pack(ui, m, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W});
    ztk_pack(ui, tip, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_X, .set_padx = true, .padx = 16,
        .set_pady = true, .pady = 16, .set_pady_bottom = true, .pady_bottom = 8});
    ztk_pack(ui, ok, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_E, .set_padx = true, .padx = 16});
    Tk_MainLoop();
    return 0;
}
