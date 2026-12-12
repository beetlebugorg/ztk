// The flex-cards example of docs/flex.md in C: six cards that wrap, from the CSS of a frame.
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
    ztk_wm_set_title(ui, root, "Cards");
    ztk_style_add(ui,
        "Frame.cards { display: flex; flex-wrap: wrap; align-content: flex-start; gap: 8px; padding: 8px; }\n"
        "Frame.cards > Label { flex: 1 1 100px; padding: 12px; border: 1px solid var(--border); border-radius: 8px; }\n",
        &id, &id_len);
    ztk_widget cards;
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &cards);
    ztk_class_add(ui, cards, "cards");
    ztk_pack(ui, cards, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    const char *planets[] = {"Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn"};
    for (int i = 0; i < 6; i++) ztk_label_create(ui, cards, &(ztk_label_options){.text = planets[i]}, &l);
    Tk_MainLoop();
    return 0;
}
