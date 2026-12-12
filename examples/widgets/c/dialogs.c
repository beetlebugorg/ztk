// The dialogs example of docs/widgets/dialogs.md in C: a message box and
// a color chooser from the commands of two buttons.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget banner;

static void close_window(void *data, ztk_widget w) {
    const char *r, *out;
    size_t n, out_len;
    if (ztk_message_box(ui, &(ztk_message_box_options){.message = "Save the changes?",
            .detail = "The changes are lost when you close the window.", .type_ = "yesnocancel", .icon = "question"},
            &r, &n) != ZTK_OK) return;
    if (n == 3 && memcmp(r, "yes", 3) == 0) ztk_toast(ui, "Saved", &(ztk_toast_options){0}, &out, &out_len);
    else if (n == 2 && memcmp(r, "no", 2) == 0) ztk_toast(ui, "Not saved", &(ztk_toast_options){0}, &out, &out_len);
}

static void banner_color(void *data, ztk_widget w) {
    const char *c;
    size_t n;
    if (ztk_choose_color(ui, &(ztk_choose_color_options){.initialcolor = "#2563eb"}, &c, &n) != ZTK_OK || n == 0) return;
    char color[32];
    snprintf(color, sizeof color, "%.*s", (int)n, c);
    ztk_frame_set(ui, banner, &(ztk_frame_options){.background = color});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, l, close, color;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Draft.txt");
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.set_padx = true, .padx = 16, .set_pady = true, .pady = 16});
    ztk_frame_create(ui, root, &(ztk_frame_options){.set_padx = true, .padx = 12, .set_pady = true, .pady = 8}, &banner);
    ztk_label_create(ui, banner, &(ztk_label_options){.text = "Your changes are not saved."}, &l);
    ztk_pack(ui, l, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W});
    ztk_class_add(ui, banner, "banner");
    ztk_button_create(ui, root, &(ztk_button_options){.text = "Close…", .command = close_window}, &close);
    ztk_button_create(ui, root, &(ztk_button_options){.text = "Banner color…", .command = banner_color}, &color);
    ztk_class_add(ui, close, "primary");
    ztk_pack(ui, banner, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_X, .set_pady = true, .pady = 0,
        .set_pady_bottom = true, .pady_bottom = 12});
    ztk_widget buttons[] = {close, color};
    for (int i = 0; i < 2; i++)
        ztk_pack(ui, buttons[i], &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_anchor = true,
            .anchor = ZTK_ANCHOR_N, .set_padx = true, .padx = 0, .set_padx_right = true, .padx_right = 8});
    Tk_MainLoop();
    return 0;
}
