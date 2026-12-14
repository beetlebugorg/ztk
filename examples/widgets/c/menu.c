// The menu example of docs/widgets/menus.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static Tcl_Interp *in;
static ztk_var status;
static ztk_widget edit;

// The data of each command is the text of the status line.
static void say(void *data, ztk_widget w) {
    ztk_var_set(ui, status, data);
}

static void grid_shown(void *data, ztk_widget w) {
    char text[32];
    snprintf(text, sizeof text, "Grid: %s", Tcl_GetVar(in, "grid", TCL_GLOBAL_ONLY));
    ztk_var_set(ui, status, text);
}

static void sized(void *data, ztk_widget w) {
    char text[32];
    snprintf(text, sizeof text, "Size: %s", Tcl_GetVar(in, "size", TCL_GLOBAL_ONLY));
    ztk_var_set(ui, status, text);
}

// A right click shows the Edit menu at the pointer.
static void popup(void *data, ztk_widget w, const ztk_event *ev) {
    ztk_popup(ui, edit, ev->x_root, ev->y_root);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, bar, file, view, mb, label;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Sketch");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_menu_options plain = {.set_tearoff = true, .tearoff = false};
    ztk_menu_create(ui, root, &plain, &bar);
    ztk_menu_create(ui, bar, &plain, &file);
    ztk_menu_create(ui, bar, &plain, &edit);
    ztk_menu_create(ui, bar, &plain, &view);
    const char *path;
    char paths[3][64], bar_path[64];
    ztk_widget subs[3] = {file, edit, view};
    const char *labels[3] = {"File", "Edit", "View"};
    // A path stays valid until the next call: each one gets a copy.
    ztk_widget_path(ui, bar, &path);
    snprintf(bar_path, sizeof bar_path, "%s", path);
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.menu = bar_path});
    for (int i = 0; i < 3; i++) {
        ztk_widget_path(ui, subs[i], &path);
        snprintf(paths[i], sizeof paths[i], "%s", path);
        ztk_menu_add(ui, bar, "cascade", &(ztk_menu_entry_options){.label = labels[i], .menu = paths[i],
            .set_underline = true, .underline = 0});
    }
    ztk_menu_add(ui, file, "command", &(ztk_menu_entry_options){.label = "New", .accelerator = "Ctrl+N",
        .command = say, .command_data = "New sketch"});
    ztk_menu_add(ui, file, "command", &(ztk_menu_entry_options){.label = "Open...", .accelerator = "Ctrl+O",
        .command = say, .command_data = "Open a sketch"});
    ztk_menu_add(ui, file, "separator", &(ztk_menu_entry_options){0});
    ztk_menu_add(ui, file, "command", &(ztk_menu_entry_options){.label = "Close", .accelerator = "Ctrl+W",
        .command = say, .command_data = "Closed"});
    ztk_menu_add(ui, edit, "command", &(ztk_menu_entry_options){.label = "Undo", .accelerator = "Ctrl+Z",
        .command = say, .command_data = "Undid the last stroke"});
    ztk_menu_add(ui, edit, "command", &(ztk_menu_entry_options){.label = "Redo", .state = "disabled"});
    Tcl_SetVar(in, "grid", "1", TCL_GLOBAL_ONLY);
    Tcl_SetVar(in, "size", "Small", TCL_GLOBAL_ONLY);
    ztk_menu_add(ui, view, "checkbutton", &(ztk_menu_entry_options){.label = "Show grid", .variable = "::grid",
        .command = grid_shown});
    ztk_menu_add(ui, view, "radiobutton", &(ztk_menu_entry_options){.label = "Small", .variable = "::size",
        .value = "Small", .command = sized});
    ztk_menu_add(ui, view, "radiobutton", &(ztk_menu_entry_options){.label = "Large", .variable = "::size",
        .value = "Large", .command = sized});
    ztk_var_new(ui, "Click File, press F10, or right-click", &status);
    ztk_menubutton_create(ui, root, &(ztk_menubutton_options){.text = "Brush size", .menu = paths[2],
        .direction = "below"}, &mb);
    ztk_label_create(ui, root, &(ztk_label_options){.textvariable = status, .set_anchor = true, .anchor = ZTK_ANCHOR_W},
        &label);
    ztk_class_add(ui, label, "muted");
    ztk_pack(ui, label, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_BOTTOM, .set_fill = true,
        .fill = ZTK_FILL_X, .set_padx = true, .padx = 16, .set_pady = true, .pady = 8});
    ztk_pack(ui, mb, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_NW, .set_padx = true, .padx = 16,
        .set_pady = true, .pady = 16});
    ztk_bind(ui, root, "<Button-3>", popup, NULL);
    Tk_MainLoop();
    return 0;
}
