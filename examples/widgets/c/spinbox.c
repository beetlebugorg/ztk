// The spinbox example of docs/widgets/entry.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget copies, paper, status;

static void print(void *data, ztk_widget w) {
    const char *n, *p;
    size_t n_len, p_len;
    char text[256];
    if (ztk_entry_get(ui, copies, &n, &n_len) != ZTK_OK) return;
    snprintf(text, sizeof text, "%s × ", n);
    if (ztk_entry_get(ui, paper, &p, &p_len) != ZTK_OK) return;
    snprintf(text + strlen(text), sizeof text - strlen(text), "%s sent to the printer", p);
    ztk_label_set(ui, status, &(ztk_label_options){.text = text});
}

static void cell(ztk_widget w, int row, int column, const char *sticky, int pady) {
    ztk_grid(ui, w, &(ztk_grid_options){.set_row = true, .row = row, .set_column = true, .column = column,
        .sticky = sticky, .set_padx = true, .padx = 8, .set_pady = true, .pady = pady});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, lc, ls, go;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Print");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.set_padx = true, .padx = 16, .set_pady = true, .pady = 16});
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Copies"}, &lc);
    ztk_spinbox_create(ui, root, &(ztk_spinbox_options){.set_from = true, .from = 1, .set_to = true, .to = 99,
        .set_width = true, .width = 6}, &copies);
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Paper"}, &ls);
    ztk_spinbox_create(ui, root, &(ztk_spinbox_options){.values = "A4 A5 Letter Legal",
        .set_state = true, .state = ZTK_ENTRY_STATE_READONLY, .set_width = true, .width = 8}, &paper);
    ztk_label_create(ui, root, &(ztk_label_options){0}, &status);
    ztk_class_add(ui, status, "muted");
    ztk_button_create(ui, root, &(ztk_button_options){.text = "Print", .command = print}, &go);
    ztk_class_add(ui, go, "primary");
    cell(lc, 0, 0, "e", 4);
    cell(copies, 0, 1, "w", 4);
    cell(ls, 1, 0, "e", 4);
    cell(paper, 1, 1, "w", 4);
    cell(go, 2, 1, "w", 8);
    cell(status, 3, 1, "w", 0);
    Tk_MainLoop();
    return 0;
}
