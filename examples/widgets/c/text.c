// The text example of docs/widgets/text.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget t, sb;

static void scrolled(void *data, ztk_widget w, double first, double last) {
    ztk_scrollbar_set_view(ui, sb, first, last);
}

static void view(void *data, ztk_widget w, const ztk_view *ev) {
    if (ev->action == ZTK_VIEW_ACTION_MOVETO) ztk_text_yview_moveto(ui, t, ev->fraction);
    else ztk_text_yview_scroll(ui, t, ev->number, ev->what);
}

static void cursor(void *data, ztk_widget w, const ztk_event *ev) {
    ztk_text_set(ui, t, &(ztk_text_options){.cursor = data});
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
    ztk_wm_set_title(ui, root, "Release notes");
    ztk_text_create(ui, root, &(ztk_text_options){.font = "TkDefaultFont", .set_wrap = true, .wrap = ZTK_WRAP_WORD,
        .set_undo = true, .undo = true, .set_padx = true, .padx = 12, .set_pady = true, .pady = 8,
        .yscrollcommand = scrolled}, &t);
    ztk_scrollbar_create(ui, root, &(ztk_scrollbar_options){.command = view}, &sb);
    ztk_text_set_tag(ui, t, "title", &(ztk_text_tag_options){.font = "TkDefaultFont 14 bold", .set_spacing3 = true, .spacing3 = 6});
    ztk_text_set_tag(ui, t, "link", &(ztk_text_tag_options){.foreground = "#3b82f6", .set_underline = true, .underline = true});
    ztk_text_set_tag(ui, t, "step", &(ztk_text_tag_options){.set_lmargin1 = true, .lmargin1 = 4,
        .set_lmargin2 = true, .lmargin2 = 22, .set_spacing1 = true, .spacing1 = 2});
    ztk_text_insert_tagged(ui, t, "end", "ztk 1.2", "title");
    ztk_text_insert_tagged(ui, t, "end", "\n", "title");
    ztk_text_insert(ui, t, "end", "Text is faster now. ");
    ztk_text_insert_tagged(ui, t, "end", "Read more", "link");
    ztk_text_insert(ui, t, "end", "\n\n");
    const char *lines[] = {"Type here.", "Control-z undoes a change.", "A double click selects a word."};
    for (int i = 0; i < 3; i++) {
        ztk_text_insert_tagged(ui, t, "end", "• ", "step");
        ztk_text_insert_tagged(ui, t, "end", lines[i], "step");
        ztk_text_insert_tagged(ui, t, "end", "\n", "step");
    }
    ztk_text_tag_bind(ui, t, "link", "<Enter>", cursor, "hand2");
    ztk_text_tag_bind(ui, t, "link", "<Leave>", cursor, "xterm");
    ztk_text_tag_add(ui, t, "sel", "link.first", "link.last");
    ztk_pack(ui, sb, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_RIGHT, .set_fill = true, .fill = ZTK_FILL_Y,
        .set_pady = true, .pady = 8});
    ztk_pack(ui, t, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_fill = true, .fill = ZTK_FILL_BOTH,
        .set_expand = true, .expand = true, .set_padx = true, .padx = 8, .set_padx_right = true, .padx_right = 0,
        .set_pady = true, .pady = 8});
    ztk_focus(ui, t);
    Tk_MainLoop();
    return 0;
}
