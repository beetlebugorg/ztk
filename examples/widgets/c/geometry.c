// The geometry example of docs/widgets/geometry.md in C: pack, grid, and
// place in one window.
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
    ztk_widget root, bar, b, status, form, l, e, badge;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Contact");
    ztk_style_add(ui, "Label.badge { background: var(--accent); color: var(--accent-fg); border-radius: 9px; padding: 1px 8px; font-size: 11px; }", &id, &id_len);

    // pack: a toolbar at the top, a status line at the bottom.
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &bar);
    const char *buttons[] = {"New", "Open"};
    for (int i = 0; i < 2; i++) {
        ztk_button_create(ui, bar, &(ztk_button_options){.text = buttons[i]}, &b);
        ztk_pack(ui, b, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_padx = true, .padx = 0,
            .set_padx_right = true, .padx_right = 8});
    }
    ztk_pack(ui, bar, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_TOP, .set_fill = true, .fill = ZTK_FILL_X,
        .set_padx = true, .padx = 16, .set_pady = true, .pady = 16, .set_pady_bottom = true, .pady_bottom = 8});
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Ready", .set_anchor = true, .anchor = ZTK_ANCHOR_W}, &status);
    ztk_pack(ui, status, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_BOTTOM, .set_fill = true, .fill = ZTK_FILL_X,
        .set_padx = true, .padx = 16, .set_pady = true, .pady = 8});

    // grid: a form with a column that grows.
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &form);
    const char *labels[] = {"Name", "Email"};
    for (int row = 0; row < 2; row++) {
        ztk_label_create(ui, form, &(ztk_label_options){.text = labels[row]}, &l);
        ztk_entry_create(ui, form, &(ztk_entry_options){0}, &e);
        ztk_grid(ui, l, &(ztk_grid_options){.set_row = true, .row = row, .set_column = true, .column = 0, .sticky = "e",
            .set_padx = true, .padx = 4, .set_pady = true, .pady = 4});
        ztk_grid(ui, e, &(ztk_grid_options){.set_row = true, .row = row, .set_column = true, .column = 1, .sticky = "ew",
            .set_padx = true, .padx = 4, .set_pady = true, .pady = 4});
    }
    ztk_grid_set_column(ui, form, 1, &(ztk_grid_line_options){.set_weight = true, .weight = 1});
    ztk_pack(ui, form, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true,
        .set_padx = true, .padx = 12});

    // place: a badge in the corner of the form.
    ztk_label_create(ui, root, &(ztk_label_options){.text = "New"}, &badge);
    ztk_class_add(ui, badge, "badge");
    ztk_place(ui, badge, &(ztk_place_options){.in_ = form, .set_relx = true, .relx = 1.0, .set_x = true, .x = 4,
        .set_y = true, .y = -6, .set_anchor = true, .anchor = ZTK_ANCHOR_NE});
    Tk_MainLoop();
    return 0;
}
