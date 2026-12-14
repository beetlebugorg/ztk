// The notebook example of docs/widgets/panes.md in C.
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
    ztk_widget root, n, pages[3], w;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Preferences");
    ztk_notebook_create(ui, root, &(ztk_notebook_options){0}, &n);
    const char *titles[] = {"General", "Network", "Advanced"};
    for (int i = 0; i < 3; i++) {
        ztk_frame_create(ui, n, &(ztk_frame_options){.set_padx = true, .padx = 16, .set_pady = true, .pady = 12}, &pages[i]);
        ztk_notebook_add(ui, n, pages[i], &(ztk_notebook_tab_options){.text = titles[i], .set_underline = true, .underline = 0});
    }
    const char *switches[] = {"Open at login", "Show in the menu bar", "Play sounds"};
    for (int i = 0; i < 3; i++) {
        ztk_var v;
        ztk_var_new(ui, i == 0 ? "1" : "0", &v);
        ztk_checkbutton_create(ui, pages[0], &(ztk_checkbutton_options){.text = switches[i], .variable = v}, &w);
        ztk_class_add(ui, w, "switch");
        ztk_pack(ui, w, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_pady = true, .pady = 4});
    }
    ztk_var proxy;
    ztk_var_new(ui, "none", &proxy);
    const char *values[] = {"none", "system"}, *texts[] = {"No proxy", "Use the system proxy"};
    for (int i = 0; i < 2; i++) {
        ztk_radiobutton_create(ui, pages[1], &(ztk_radiobutton_options){.text = texts[i], .variable = proxy,
            .value = values[i]}, &w);
        ztk_pack(ui, w, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_pady = true, .pady = 4});
    }
    ztk_notebook_set_tab(ui, n, pages[2], &(ztk_notebook_tab_options){.set_state = true,
        .state = ZTK_NOTEBOOK_TAB_STATE_DISABLED});
    ztk_pack(ui, n, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true,
        .set_padx = true, .padx = 8, .set_pady = true, .pady = 8});
    Tk_MainLoop();
    return 0;
}
