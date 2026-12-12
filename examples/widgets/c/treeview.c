// The treeview example of docs/widgets/tree.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget tree, info;
// The files of the tree: the id of each one in the treeview, its name,
// and its size.
static struct { char id[16]; const char *name, *size; } files[] = {
    {"", "Report.pdf", "1.2 MB"}, {"", "Budget.ods", "88 KB"}, {"", "beach.png", "2.4 MB"}, {"", "notes.txt", "4 KB"},
};

static void selected(void *data, ztk_widget w, const ztk_event *ev) {
    const char *row;
    size_t n;
    char text[64];
    if (ztk_treeview_get_selection(ui, tree, &row, &n) != ZTK_OK) return;
    for (int i = 0; i < 4; i++) {
        if (strlen(files[i].id) != n || strncmp(files[i].id, row, n) != 0) continue;
        snprintf(text, sizeof text, "%s  %s", files[i].name, files[i].size);
        ztk_label_set(ui, info, &(ztk_label_options){.text = text});
    }
}

// Adds the file I under PARENT, with the date of its change.
static void add(const char *parent, int i, const char *date) {
    const char *id;
    size_t n;
    char values[64];
    snprintf(values, sizeof values, "{%s} %s", files[i].size, date);
    ztk_treeview_insert(ui, tree, parent, "end", &(ztk_tree_item_options){.text = files[i].name, .values = values}, &id, &n);
    snprintf(files[i].id, sizeof files[i].id, "%.*s", (int)n, id);
}

// Adds a folder at the top, open or closed, and gives its id in BUF.
static void folder(const char *name, const char *values, bool open, char *buf, size_t size) {
    const char *id;
    size_t n;
    ztk_treeview_insert(ui, tree, "", "end", &(ztk_tree_item_options){.text = name, .values = values, .set_open = true, .open = open}, &id, &n);
    snprintf(buf, size, "%.*s", (int)n, id);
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
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Files");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_treeview_create(ui, root, &(ztk_treeview_options){.columns = "size modified", .set_height = true, .height = 6}, &tree);
    const char *headings[][2] = {{"#0", "Name"}, {"size", "Size"}, {"modified", "Modified"}};
    for (int i = 0; i < 3; i++) {
        ztk_treeview_set_heading(ui, tree, headings[i][0], "-text", headings[i][1]);
        ztk_treeview_set_heading(ui, tree, headings[i][0], "-anchor", "w");
    }
    ztk_treeview_set_column(ui, tree, "#0", "-width", "150");
    ztk_treeview_set_column(ui, tree, "size", "-width", "70");
    ztk_treeview_set_column(ui, tree, "size", "-anchor", "e");
    ztk_treeview_set_column(ui, tree, "modified", "-width", "90");
    char docs[16], pics[16];
    folder("Documents", NULL, true, docs, sizeof docs);
    add(docs, 0, "2026-11-24");
    add(docs, 1, "2026-11-20");
    folder("Pictures", "{} 2026-11-18", false, pics, sizeof pics);
    add(pics, 2, "2026-11-18");
    add("", 3, "Today");
    ztk_label_create(ui, root, &(ztk_label_options){0}, &info);
    ztk_class_add(ui, info, "muted");
    ztk_bind(ui, tree, "<<TreeviewSelect>>", selected, NULL);
    ztk_pack(ui, info, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_BOTTOM, .set_anchor = true, .anchor = ZTK_ANCHOR_W,
        .set_padx = true, .padx = 16, .set_pady = true, .pady = 0, .set_pady_bottom = true, .pady_bottom = 8});
    ztk_pack(ui, tree, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true,
        .set_padx = true, .padx = 8, .set_pady = true, .pady = 8});
    ztk_treeview_set_selection(ui, tree, files[0].id);
    ztk_focus(ui, tree);
    Tk_MainLoop();
    return 0;
}
