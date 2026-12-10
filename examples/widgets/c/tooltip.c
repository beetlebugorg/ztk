// The tooltip example of docs/widgets/basic.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_var status;

static const char *tools[][3] = {
    {"Save", "Save the document (Ctrl+S)", "Saved"},
    {"Share", "Copy a link to the document", "Link copied"},
    {"Print", "Print on the default printer", "Sent to the printer"},
};

// The data of the command is the text of its status.
static void done(void *data, ztk_widget w) {
    ztk_var_set(ui, status, data);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, bar, s;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Editor");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_var_new(ui, "Point at a button to see its tip.", &status);
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &bar);
    for (int i = 0; i < 3; i++) {
        ztk_widget b;
        ztk_button_create(ui, bar, &(ztk_button_options){.text = tools[i][0], .command = done,
            .command_data = (void *)tools[i][2]}, &b);
        ztk_tooltip(ui, b, tools[i][1]);
        ztk_pack(ui, b, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_padx = true, .padx = 4});
    }
    ztk_label_create(ui, root, &(ztk_label_options){.textvariable = status}, &s);
    ztk_class_add(ui, s, "muted");
    ztk_pack(ui, bar, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 12,
        .set_pady = true, .pady = 12});
    ztk_pack(ui, s, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16});
    Tk_MainLoop();
    return 0;
}
