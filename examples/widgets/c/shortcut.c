// The shortcut example of docs/commands/shortcut.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_var status;

// The data of each action is the text of the status line.
static void edit(void *data, ztk_widget w) {
    ztk_var_set(ui, status, data);
}

// The menu and the button run the action of the table.
static void invoke(void *data, ztk_widget w) {
    const char *out;
    size_t len;
    ztk_shortcut_invoke(ui, data, &out, &len);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    static const char *actions[3] = {"undo", "redo", "delete"};
    static const char *keys[3] = {"Primary+Z", "Shift+Primary+Z Primary+Y", "Delete"};
    static const char *labels[3] = {"Undo", "Redo", "Delete"};
    for (int i = 0; i < 3; i++) {
        ztk_shortcut_add(ui, actions[i], keys[i], &(ztk_shortcut_options){.label = labels[i]});
        ztk_shortcut_command(ui, actions[i], edit, (void *)labels[i]);
    }
    ztk_widget root, bar, menu, undo, label;
    ztk_widget_of(ui, ".", &root);
    ztk_menu_options plain = {.set_tearoff = true, .tearoff = false};
    ztk_menu_create(ui, root, &plain, &bar);
    ztk_menu_create(ui, bar, &plain, &menu);
    const char *path;
    char bar_path[64], menu_path[64];
    // A path stays valid until the next call: each one gets a copy.
    ztk_widget_path(ui, bar, &path);
    snprintf(bar_path, sizeof bar_path, "%s", path);
    ztk_widget_path(ui, menu, &path);
    snprintf(menu_path, sizeof menu_path, "%s", path);
    ztk_menu_add(ui, bar, "cascade", &(ztk_menu_entry_options){.label = "Edit", .menu = menu_path});
    for (int i = 0; i < 3; i++) {
        const char *acc;
        size_t len;
        char text[64];
        ztk_shortcut_accelerator(ui, actions[i], &acc, &len);
        snprintf(text, sizeof text, "%.*s", (int)len, acc);
        ztk_menu_add(ui, menu, "command", &(ztk_menu_entry_options){.label = labels[i], .accelerator = text,
            .command = invoke, .command_data = (void *)actions[i]});
    }
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.menu = bar_path});
    ztk_ttk_button_create(ui, root, &(ztk_ttk_button_options){.text = "Undo", .command = invoke,
        .command_data = "undo"}, &undo);
    const char *tip;
    size_t tip_len;
    char tip_text[128];
    ztk_shortcut_tip(ui, "undo", &tip, &tip_len);
    snprintf(tip_text, sizeof tip_text, "%.*s", (int)tip_len, tip);
    ztk_tooltip(ui, undo, tip_text);
    ztk_var_new(ui, "Press a key", &status);
    ztk_ttk_label_create(ui, root, &(ztk_ttk_label_options){.textvariable = status}, &label);
    ztk_pack_options pad = {.set_padx = true, .padx = 12, .set_pady = true, .pady = 12};
    ztk_pack(ui, undo, &pad);
    ztk_pack(ui, label, &pad);
    ztk_shortcut_bind(ui, root);
    Tk_MainLoop();
    return 0;
}
