// The flex-page example of docs/flex.md in C: a header, three columns, and a footer, from the CSS of two frames.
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
    ztk_wm_set_title(ui, root, "Page");
    ztk_style_add(ui,
        "Frame.page { display: flex; flex-direction: column; }\n"
        "Frame.page > Label { padding: 8px; background-color: var(--accent); color: var(--accent-fg); }\n"
        "Frame.middle { display: flex; flex: 1; gap: 8px; padding: 8px; }\n"
        "Frame.middle > Label { width: 80px; border: 1px solid var(--border); border-radius: 6px; }\n"
        "Frame.middle > Label.main { flex: 1; }\n",
        &id, &id_len);
    ztk_widget page, middle;
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &page);
    ztk_class_add(ui, page, "page");
    ztk_pack(ui, page, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    ztk_label_create(ui, page, &(ztk_label_options){.text = "Header"}, &l);
    ztk_frame_create(ui, page, &(ztk_frame_options){0}, &middle);
    ztk_class_add(ui, middle, "middle");
    ztk_label_create(ui, middle, &(ztk_label_options){.text = "Nav"}, &l);
    ztk_label_create(ui, middle, &(ztk_label_options){.text = "Content"}, &l);
    ztk_class_add(ui, l, "main");
    ztk_label_create(ui, middle, &(ztk_label_options){.text = "Side"}, &l);
    ztk_label_create(ui, page, &(ztk_label_options){.text = "Footer"}, &l);
    Tk_MainLoop();
    return 0;
}
