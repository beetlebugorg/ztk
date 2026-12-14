// The scrollbar example of docs/widgets/range.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget link, sb, copy;

static void scrolled(void *data, ztk_widget w, double first, double last) {
    ztk_scrollbar_set_view(ui, sb, first, last);
}

static void view(void *data, ztk_widget w, const ztk_view *ev) {
    if (ev->action == ZTK_VIEW_ACTION_MOVETO) ztk_entry_xview_moveto(ui, link, ev->fraction);
    else ztk_entry_xview_scroll(ui, link, ev->number, ev->what);
}

// Copy link puts the link on the clipboard.
static void copied(void *data, ztk_widget w) {
    const char *s;
    size_t n;
    char text[256];
    if (ztk_entry_get(ui, link, &s, &n) != ZTK_OK) return;
    snprintf(text, sizeof text, "%.*s", (int)n, s);
    ztk_clipboard_clear(ui, copy);
    ztk_clipboard_append(ui, copy, text);
    ztk_button_set(ui, copy, &(ztk_button_options){.text = "Copied"});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, l;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Share");
    ztk_toplevel_set(ui, root, &(ztk_toplevel_options){.set_padx = true, .padx = 16, .set_pady = true, .pady = 16});
    ztk_label_create(ui, root, &(ztk_label_options){.text = "Anyone with the link can view the file."}, &l);
    ztk_entry_create(ui, root, &(ztk_entry_options){.xscrollcommand = scrolled}, &link);
    ztk_scrollbar_create(ui, root, &(ztk_scrollbar_options){.orient = "horizontal",
        .command = view}, &sb);
    ztk_entry_insert(ui, link, "0", "https://files.example.com/s/7f3a9c2e/quarterly-report-final-v3.pdf?view=1");
    ztk_entry_xview_moveto(ui, link, 0);
    ztk_button_create(ui, root, &(ztk_button_options){.text = "Copy link", .command = copied}, &copy);
    ztk_class_add(ui, copy, "primary");
    ztk_pack(ui, l, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W});
    ztk_pack_options row = {.set_fill = true, .fill = ZTK_FILL_X, .set_pady = true, .pady = 8,
        .set_pady_bottom = true, .pady_bottom = 0};
    ztk_pack(ui, link, &row);
    ztk_pack(ui, sb, &row);
    ztk_pack(ui, copy, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_E, .set_pady = true, .pady = 8});
    Tk_MainLoop();
    return 0;
}
