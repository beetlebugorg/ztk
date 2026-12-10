// The entry example of docs/widgets/entry.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_var email, status;

static void sign_in(void *data, ztk_widget w) {
    const char *who;
    size_t n;
    char text[256];
    if (ztk_var_get(ui, email, &who, &n) != ZTK_OK) return;
    snprintf(text, sizeof text, "Signed in as %.*s", (int)n, who);
    ztk_var_set(ui, status, text);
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
    ztk_widget root, le, e, lp, pw, go, s;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Sign in");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_var_new(ui, "ada@example.com", &email);
    ztk_var_new(ui, "", &status);
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.set_padx = true, .padx = 16, .set_pady = true, .pady = 16});
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Email"}, &le);
    ztk_entry_create(ui, root, &(ztk_entry_options){.textvariable = email, .set_width = true, .width = 24}, &e);
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Password"}, &lp);
    ztk_entry_create(ui, root, &(ztk_entry_options){.show = "•", .set_width = true, .width = 24,
        .placeholder = "8 characters or more"}, &pw);
    ztk_button_create(ui, root, &(ztk_button_options){.text = "Sign in", .command = sign_in}, &go);
    ztk_class_add(ui, go, "primary");
    ztk_label_create(ui, root, &(ztk_label_options){.textvariable = status}, &s);
    ztk_class_add(ui, s, "muted");
    cell(le, 0, 0, "e", 4);
    cell(e, 0, 1, "w", 4);
    cell(lp, 1, 0, "e", 4);
    cell(pw, 1, 1, "w", 4);
    cell(go, 2, 1, "w", 8);
    cell(s, 3, 1, "w", 0);
    Tk_MainLoop();
    return 0;
}
