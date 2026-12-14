// The checkbutton example of docs/widgets/toggles.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget all;
static ztk_var folders[3];

// All folders turns each folder on or off.
static void set_all(void *data, ztk_widget w) {
    int v;
    if (ztk_checkbutton_get_value(ui, all, &v) != ZTK_OK) return;
    for (int i = 0; i < 3; i++) ztk_var_set(ui, folders[i], v == ZTK_CHECKBUTTON_TRISTATE_ON ? "1" : "0");
}

// All folders shows on, off, or mixed from the count of the folders.
static void count(void *data, ztk_widget w) {
    int n = 0;
    for (int i = 0; i < 3; i++) {
        const char *s;
        size_t len;
        if (ztk_var_get(ui, folders[i], &s, &len) == ZTK_OK && len == 1 && s[0] == '1') n++;
    }
    ztk_checkbutton_set_value(ui, all, n == 0 ? ZTK_CHECKBUTTON_TRISTATE_OFF
        : n == 3 ? ZTK_CHECKBUTTON_TRISTATE_ON : ZTK_CHECKBUTTON_TRISTATE_MIXED);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, nightly, c;
    ztk_var on, all_var;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Backup");
    ztk_var_new(ui, "1", &on);
    ztk_checkbutton_create(ui, root, &(ztk_checkbutton_options){.text = "Back up every night", .variable = on}, &nightly);
    ztk_class_add(ui, nightly, "switch");
    ztk_var_new(ui, "0", &all_var);
    ztk_checkbutton_create(ui, root, &(ztk_checkbutton_options){.text = "All folders", .variable = all_var,
        .command = set_all}, &all);
    ztk_pack_options top = {.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16,
        .set_pady = true, .pady = 16, .set_pady_bottom = true, .pady_bottom = 4};
    ztk_pack(ui, nightly, &top);
    ztk_pack(ui, all, &top);
    const char *names[] = {"Documents", "Photos", "Music"};
    for (int i = 0; i < 3; i++) {
        ztk_var_new(ui, i != 2 ? "1" : "0", &folders[i]);
        ztk_checkbutton_create(ui, root, &(ztk_checkbutton_options){.text = names[i], .variable = folders[i],
            .command = count}, &c);
        ztk_pack(ui, c, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 40,
            .set_padx_right = true, .padx_right = 16});
    }
    count(NULL, root);
    Tk_MainLoop();
    return 0;
}
