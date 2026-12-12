// The ttk example of docs/widgets/ttk.md in C: ttk buttons, an entry, and
// a labelframe, with a style for the main action.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget name, status;

static void apply(void *data, ztk_widget w) {
    const char *who;
    size_t n;
    if (ztk_entry_get(ui, name, &who, &n) != ZTK_OK) return;
    char text[256];
    snprintf(text, sizeof text, "Saved for %.*s", (int)n, who);
    ztk_ttk_label_set(ui, status, &(ztk_ttk_label_options){.text = text});
}

static void grid(ztk_widget w, int row, int column, int span, const char *sticky, int padx_right, int pady, int pady_bottom) {
    ztk_grid(ui, w, &(ztk_grid_options){.set_row = true, .row = row, .set_column = true, .column = column,
        .set_columnspan = true, .columnspan = span, .sticky = sticky, .set_padx = true, .padx = 0,
        .set_padx_right = true, .padx_right = padx_right, .set_pady = true, .pady = pady,
        .set_pady_bottom = true, .pady_bottom = pady_bottom});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, f, lf, n, w, s, m, sep, ok, grip;
    ztk_var notify, wifi, every;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Sync settings");
    ztk_ttk_style_set(ui, "Accent.TButton", "-foreground", "white");
    ztk_ttk_style_set(ui, "Accent.TButton", "-background", "#2563eb");
    ztk_ttk_style_set_map(ui, "Accent.TButton", "-background", "active #1d4ed8");
    ztk_var_new(ui, "0", &notify);
    ztk_var_new(ui, "1", &wifi);
    ztk_var_new(ui, "day", &every);
    ztk_ttk_frame_create(ui, root, &(ztk_ttk_frame_options){.padding = "16"}, &f);
    ztk_ttk_labelframe_create(ui, f, &(ztk_ttk_labelframe_options){.text = "Account", .padding = "12"}, &lf);
    ztk_ttk_entry_create(ui, lf, &(ztk_ttk_entry_options){.set_width = true, .width = 24}, &name);
    ztk_ttk_checkbutton_create(ui, lf, &(ztk_ttk_checkbutton_options){.text = "Email me", .variable = notify}, &n);
    ztk_ttk_checkbutton_create(ui, lf, &(ztk_ttk_checkbutton_options){.text = "Wi-Fi only", .style = "Switch.TCheckbutton",
        .variable = wifi}, &w);
    ztk_ttk_radiobutton_create(ui, lf, &(ztk_ttk_radiobutton_options){.text = "Hourly", .variable = every, .value = "hour"}, &s);
    ztk_ttk_radiobutton_create(ui, lf, &(ztk_ttk_radiobutton_options){.text = "Daily", .variable = every, .value = "day"}, &m);
    ztk_separator_create(ui, lf, &(ztk_separator_options){.orient = "horizontal"}, &sep);
    ztk_ttk_button_create(ui, lf, &(ztk_ttk_button_options){.text = "Apply", .style = "Accent.TButton", .command = apply}, &ok);
    ztk_ttk_label_create(ui, f, &(ztk_ttk_label_options){.text = "Ready"}, &status);
    ztk_sizegrip_create(ui, f, &(ztk_sizegrip_options){0}, &grip);
    ztk_entry_insert(ui, name, "0", "ada@example.com");
    grid(name, 0, 0, 3, "ew", 0, 0, 8);
    grid(n, 1, 0, 1, "w", 12, 0, 0);
    grid(w, 1, 1, 1, "w", 12, 0, 0);
    grid(s, 2, 0, 1, "w", 12, 0, 0);
    grid(m, 2, 1, 1, "w", 12, 0, 0);
    grid(sep, 3, 0, 3, "ew", 0, 8, 8);
    grid(ok, 4, 0, 1, "w", 0, 0, 0);
    ztk_pack(ui, f, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    ztk_pack(ui, lf, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    ztk_pack(ui, status, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_pady = true, .pady = 8,
        .set_pady_bottom = true, .pady_bottom = 0});
    ztk_pack(ui, grip, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_RIGHT, .set_anchor = true, .anchor = ZTK_ANCHOR_SE});
    Tk_MainLoop();
    return 0;
}
