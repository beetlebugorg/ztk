// The flex-scroll example of docs/flex.md in C: 40 rows in a column that scrolls, from the CSS of a frame.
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
    ztk_widget root, l;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Scroll");
    ztk_style_add(ui,
        "Frame.list { display: flex; flex-direction: column; overflow-y: auto; gap: 4px; padding: 8px; }\n"
        "Frame.list > Label { padding: 10px; border: 1px solid var(--border); border-radius: 6px; }\n",
        &id, &id_len);
    ztk_widget list;
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &list);
    ztk_class_add(ui, list, "list");
    ztk_pack(ui, list, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    for (int i = 1; i <= 40; i++) {
        char text[16];
        snprintf(text, sizeof text, "Row %d", i);
        ztk_label_create(ui, list, &(ztk_label_options){.text = text, .set_anchor = true, .anchor = ZTK_ANCHOR_W}, &l);
    }
    Tk_MainLoop();
    return 0;
}
