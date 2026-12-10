// The button example of docs/widgets/basic.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget info, start, stop;

static void set_state(ztk_widget w, int state) {
    ztk_button_set(ui, w, &(ztk_button_options){.set_state = true, .state = state});
}

static void start_print(void *data, ztk_widget w) {
    set_state(start, ZTK_STATE_DISABLED);
    set_state(stop, ZTK_STATE_NORMAL);
    ztk_label_set(ui, info, &(ztk_label_options){.text = "Printing layer 1 of 180"});
}

static void stop_print(void *data, ztk_widget w) {
    set_state(stop, ZTK_STATE_DISABLED);
    set_state(start, ZTK_STATE_NORMAL);
    ztk_label_set(ui, info, &(ztk_label_options){.text = "Stopped · the bed cools down"});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, file, bar;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Print queue");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_label_create(ui, root, &(ztk_label_options){.text = "bracket-v2.gcode", .font = "TkDefaultFont 13 bold"}, &file);
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Ready · 42 minutes · PLA"}, &info);
    ztk_class_add(ui, info, "muted");
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &bar);
    ztk_button_create(ui, bar, &(ztk_button_options){.text = "Start print", .command = start_print}, &start);
    ztk_button_create(ui, bar, &(ztk_button_options){.text = "Stop", .set_state = true, .state = ZTK_STATE_DISABLED,
        .command = stop_print}, &stop);
    ztk_class_add(ui, start, "primary");
    ztk_pack(ui, file, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16,
        .set_pady = true, .pady = 16, .set_pady_bottom = true, .pady_bottom = 0});
    ztk_pack(ui, info, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16});
    ztk_pack(ui, bar, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 12,
        .set_pady = true, .pady = 12});
    ztk_pack(ui, start, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_padx = true, .padx = 4});
    ztk_pack(ui, stop, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_padx = true, .padx = 4});
    Tk_MainLoop();
    return 0;
}
