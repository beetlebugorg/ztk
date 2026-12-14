// The listbox example of docs/widgets/listbox.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <stdlib.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget side, mail, sb;
static const char *boxes[] = {"Inbox", "Drafts", "Sent", "Archive"};
static const char *messages[4][4] = {
    {"Lunch on Friday?", "Your invoice for November", "Build 412 passed"},
    {"Re: the new logo"},
    {0},
    {"Trip photos", "Tickets for Lisbon", "Welcome to the team"},
};

// A new box in the side list shows its mail.
static void pick(void *data, ztk_widget w, const ztk_event *ev) {
    const char *s;
    size_t n;
    if (ztk_listbox_get_selection(ui, side, &s, &n) != ZTK_OK || n == 0) return;
    int i = atoi(s);
    ztk_listbox_delete(ui, mail, "0", "end");
    for (int j = 0; messages[i][j]; j++) ztk_listbox_insert(ui, mail, "end", messages[i][j]);
}

static void scrolled(void *data, ztk_widget w, double first, double last) {
    ztk_scrollbar_set_view(ui, sb, first, last);
}

static void view(void *data, ztk_widget w, const ztk_view *ev) {
    if (ev->action == ZTK_VIEW_ACTION_MOVETO) ztk_listbox_yview_moveto(ui, mail, ev->fraction);
    else ztk_listbox_yview_scroll(ui, mail, ev->number, ev->what);
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Mail");
    ztk_listbox_create(ui, root, &(ztk_listbox_options){.set_width = true, .width = 8, .activestyle = "none",
        .set_exportselection = true, .exportselection = false}, &side);
    for (int i = 0; i < 4; i++) ztk_listbox_insert(ui, side, "end", boxes[i]);
    ztk_class_add(ui, side, "sidebar");
    ztk_listbox_create(ui, root, &(ztk_listbox_options){.emptytext = "No messages", .yscrollcommand = scrolled}, &mail);
    ztk_scrollbar_create(ui, root, &(ztk_scrollbar_options){.command = view}, &sb);
    ztk_bind(ui, side, "<<ListboxSelect>>", pick, NULL);
    ztk_listbox_set_selection(ui, side, "0", "0");
    pick(NULL, side, NULL);
    ztk_pack(ui, side, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_fill = true, .fill = ZTK_FILL_Y,
        .set_padx = true, .padx = 8, .set_pady = true, .pady = 8});
    ztk_pack(ui, sb, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_RIGHT, .set_fill = true, .fill = ZTK_FILL_Y,
        .set_pady = true, .pady = 8});
    ztk_pack(ui, mail, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_fill = true, .fill = ZTK_FILL_BOTH,
        .set_expand = true, .expand = true, .set_pady = true, .pady = 8});
    Tk_MainLoop();
    return 0;
}
