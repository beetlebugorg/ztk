// The flex-toolbar example of docs/flex.md in C: a toolbar with the flex command: a space that grows pushes the search field to the right end.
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
    ztk_widget root, bar, new, open, space, find;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Toolbar");
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &bar);
    ztk_pack(ui, bar, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_X});
    ztk_flex_container(ui, bar, &(ztk_flex_box_options){.gap = "8", .padding = "8", .align_ = "center"});
    ztk_ttk_button_create(ui, bar, &(ztk_ttk_button_options){.text = "New"}, &new);
    ztk_ttk_button_create(ui, bar, &(ztk_ttk_button_options){.text = "Open"}, &open);
    ztk_frame_create(ui, bar, &(ztk_frame_options){0}, &space);
    ztk_ttk_entry_create(ui, bar, &(ztk_ttk_entry_options){.set_width = true, .width = 12}, &find);
    ztk_flex_item(ui, new, &(ztk_flex_item_options){.set_shrink = true, .shrink = 0});
    ztk_flex_item(ui, open, &(ztk_flex_item_options){.set_shrink = true, .shrink = 0});
    ztk_flex_item(ui, space, &(ztk_flex_item_options){.set_grow = true, .grow = 1});
    ztk_flex_item(ui, find, &(ztk_flex_item_options){.basis = "120"});
    Tk_MainLoop();
    return 0;
}
