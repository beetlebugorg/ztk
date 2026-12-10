// The scale example of docs/widgets/range.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_var vol, shown, mute;
static ztk_widget scale;

static void show_volume(void *data, ztk_widget w) {
    const char *v;
    size_t n;
    char text[32];
    if (ztk_var_get(ui, vol, &v, &n) != ZTK_OK) return;
    snprintf(text, sizeof text, "%d", (int)atof(v));
    ztk_var_set(ui, shown, text);
}

static void toggle_mute(void *data, ztk_widget w) {
    const char *v;
    size_t n;
    if (ztk_var_get(ui, mute, &v, &n) != ZTK_OK) return;
    ztk_scale_options o = {.set_state = true, .state = strcmp(v, "1") == 0 ? ZTK_STATE_DISABLED : ZTK_STATE_NORMAL};
    ztk_scale_set(ui, scale, &o);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, l, v, m;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Sound");
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.set_padx = true, .padx = 16, .set_pady = true, .pady = 16});
    ztk_var_new(ui, "40", &vol);
    ztk_var_new(ui, "40", &shown);
    ztk_var_new(ui, "0", &mute);
    const char *watch;
    size_t watch_len;
    ztk_var_watch(ui, vol, show_volume, NULL, &watch, &watch_len);
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Volume"}, &l);
    ztk_label_create(ui, root, &(ztk_label_options){.textvariable = shown}, &v);
    ztk_scale_create(ui, root, &(ztk_scale_options){.set_orient = true, .orient = ZTK_ORIENT_HORIZONTAL,
        .set_from = true, .from = 0, .set_to = true, .to = 100, .variable = vol,
        .set_tickinterval = true, .tickinterval = 25, .set_showvalue = true, .showvalue = false}, &scale);
    ztk_checkbutton_create(ui, root, &(ztk_checkbutton_options){.text = "Mute", .variable = mute, .command = toggle_mute}, &m);
    ztk_class_add(ui, m, "switch");
    ztk_grid(ui, l, &(ztk_grid_options){.set_row = true, .row = 0, .set_column = true, .column = 0, .sticky = "w"});
    ztk_grid(ui, v, &(ztk_grid_options){.set_row = true, .row = 0, .set_column = true, .column = 1, .sticky = "e"});
    ztk_grid(ui, scale, &(ztk_grid_options){.set_row = true, .row = 1, .set_column = true, .column = 0,
        .set_columnspan = true, .columnspan = 2, .sticky = "ew", .set_pady = true, .pady = 8});
    ztk_grid(ui, m, &(ztk_grid_options){.set_row = true, .row = 2, .set_column = true, .column = 0,
        .set_columnspan = true, .columnspan = 2, .sticky = "w"});
    ztk_grid_set_column(ui, root, 0, &(ztk_grid_line_options){.set_weight = true, .weight = 1});
    Tk_MainLoop();
    return 0;
}
