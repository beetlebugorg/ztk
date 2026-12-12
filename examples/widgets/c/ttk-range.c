// The ttk-range example of docs/widgets/ttk.md in C: a combobox, a
// spinbox, a scale, and two progress bars, one on the variable of the
// scale.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget quality, busy;

static void selected(void *data, ztk_widget w, const ztk_event *ev) {
    const char *q;
    size_t n;
    if (ztk_entry_get(ui, quality, &q, &n) != ZTK_OK) return;
    printf("quality: %.*s\n", (int)n, q);
    fflush(stdout);
}

static void start(void *data, ztk_widget w) {
    ztk_progressbar_start(ui, busy, 50);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, f, copies, volume, bar, l;
    ztk_var level;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Export video");
    ztk_ttk_frame_create(ui, root, &(ztk_ttk_frame_options){.padding = "16"}, &f);
    // The scale and the bar Level share the variable.
    ztk_var_new(ui, "60", &level);
    ztk_combobox_create(ui, f, &(ztk_combobox_options){.values = "720p 1080p 4K", .state = "readonly",
        .set_width = true, .width = 8}, &quality);
    ztk_combobox_set_current(ui, quality, "1");
    ztk_bind(ui, quality, "<<ComboboxSelected>>", selected, NULL);
    ztk_ttk_spinbox_create(ui, f, &(ztk_ttk_spinbox_options){.set_from = true, .from = 1, .set_to = true, .to = 10,
        .set_width = true, .width = 4}, &copies);
    ztk_entry_set_text(ui, copies, "1");
    ztk_ttk_scale_create(ui, f, &(ztk_ttk_scale_options){.set_from = true, .from = 0, .set_to = true, .to = 100,
        .variable = level}, &volume);
    ztk_progressbar_create(ui, f, &(ztk_progressbar_options){.set_maximum = true, .maximum = 100, .variable = level}, &bar);
    ztk_progressbar_create(ui, f, &(ztk_progressbar_options){.mode = "indeterminate"}, &busy);
    const char *labels[] = {"Quality", "Copies", "Volume", "Level", "Upload"};
    ztk_widget fields[] = {quality, copies, volume, bar, busy};
    const char *sticky[] = {"w", "w", "ew", "ew", "ew"};
    for (int row = 0; row < 5; row++) {
        ztk_ttk_label_create(ui, f, &(ztk_ttk_label_options){.text = labels[row]}, &l);
        ztk_grid(ui, l, &(ztk_grid_options){.set_row = true, .row = row, .set_column = true, .column = 0, .sticky = "w",
            .set_padx = true, .padx = 0, .set_padx_right = true, .padx_right = 12, .set_pady = true, .pady = 4});
        ztk_grid(ui, fields[row], &(ztk_grid_options){.set_row = true, .row = row, .set_column = true, .column = 1,
            .sticky = sticky[row], .set_pady = true, .pady = 4});
    }
    ztk_grid_set_column(ui, f, 1, &(ztk_grid_line_options){.set_weight = true, .weight = 1});
    ztk_pack(ui, f, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    ztk_after(ui, 500, start, NULL, &id, &id_len);
    Tk_MainLoop();
    return 0;
}
