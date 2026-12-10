// The panedwindow example of docs/widgets/panes.md in C.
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
    ztk_widget root, p, folders, right, list, body;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Mail");
    ztk_panedwindow_create(ui, root, &(ztk_panedwindow_options){0}, &p);
    ztk_listbox_create(ui, p, &(ztk_listbox_options){.set_width = true, .width = 8, .activestyle = "none"}, &folders);
    const char *names[] = {"Inbox", "Drafts", "Sent", "Archive"};
    for (int i = 0; i < 4; i++) ztk_text_insert(ui, folders, "end", names[i]);
    ztk_listbox_set_selection(ui, folders, "0", "0");
    ztk_class_add(ui, folders, "sidebar");
    ztk_ttk_panedwindow_create(ui, p, &(ztk_ttk_panedwindow_options){.orient = "vertical"}, &right);
    ztk_listbox_create(ui, right, &(ztk_listbox_options){.set_height = true, .height = 3}, &list);
    const char *mails[] = {"Lunch on Friday?", "Your invoice for November", "Build 412 passed"};
    for (int i = 0; i < 3; i++) ztk_text_insert(ui, list, "end", mails[i]);
    ztk_listbox_set_selection(ui, list, "0", "0");
    ztk_message_create(ui, right, &(ztk_message_options){.set_width = true, .width = 220,
        .text = "Lunch on Friday at noon? Drag a sash to resize the panes."}, &body);
    ztk_panedwindow_add(ui, right, list, &(ztk_pane_add_options){.set_weight = true, .weight = 1});
    ztk_panedwindow_add(ui, right, body, &(ztk_pane_add_options){.set_weight = true, .weight = 2});
    ztk_panedwindow_add(ui, p, folders, &(ztk_pane_add_options){.set_stretch = true, .stretch = ZTK_STRETCH_NEVER});
    ztk_panedwindow_add(ui, p, right, &(ztk_pane_add_options){.set_stretch = true, .stretch = ZTK_STRETCH_ALWAYS});
    ztk_pack(ui, p, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true,
        .set_padx = true, .padx = 8, .set_pady = true, .pady = 8});
    Tk_MainLoop();
    return 0;
}
