// The canvas example of docs/widgets/canvas.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <string.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget c;
// The tag of the note under the pointer, such as "note2", and the last
// place of the pointer.
static char tag[16];
static int last_x, last_y;

static void press(void *data, ztk_widget w, const ztk_event *ev) {
    const char *tags;
    size_t n;
    last_x = ev->x;
    last_y = ev->y;
    // The tags of an item are "note", its own tag, and "current".
    if (ztk_canvas_gettags(ui, c, "current", &tags, &n) != ZTK_OK) return;
    char list[64];
    snprintf(list, sizeof list, "%.*s", (int)n, tags);
    if (sscanf(list, "%*s %15s", tag) != 1) return;
    ztk_canvas_raise(ui, c, tag);
}

static void drag(void *data, ztk_widget w, const ztk_event *ev) {
    ztk_canvas_move(ui, c, tag, ev->x - last_x, ev->y - last_y);
    last_x = ev->x;
    last_y = ev->y;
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
    ztk_wm_set_title(ui, root, "Sprint board");
    ztk_canvas_create(ui, root, &(ztk_canvas_options){.set_highlightthickness = true, .highlightthickness = 0}, &c);
    ztk_pack(ui, c, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true});
    const char *notes[][2] = {{"Fix the login bug", "#fde68a"}, {"Write the release notes", "#bfdbfe"}, {"Ship 1.2", "#bbf7d0"}};
    int x = 16;
    for (int i = 0; i < 3; i++) {
        char tags[32], xy[64], id[16];
        const char *out;
        size_t n;
        snprintf(tags, sizeof tags, "note note%d", i + 1);
        snprintf(xy, sizeof xy, "%d 48 %d 128", x, x + 100);
        ztk_canvas_create_item(ui, c, "rectangle", xy, &(ztk_canvas_item_options){.fill = notes[i][1], .outline = "", .tags = tags}, &out, &n);
        snprintf(xy, sizeof xy, "%d 58", x + 10);
        ztk_canvas_create_item(ui, c, "text", xy, &(ztk_canvas_item_options){.text = notes[i][0], .fill = "#1f2937", .tags = tags}, &out, &n);
        snprintf(id, sizeof id, "%.*s", (int)n, out);
        ztk_canvas_set_item(ui, c, id, "-width", "80");
        ztk_canvas_set_item(ui, c, id, "-anchor", "nw");
        x += 112;
    }
    const char *out;
    size_t n;
    char id[16];
    ztk_canvas_create_item(ui, c, "text", "16 24", &(ztk_canvas_item_options){.text = "Drag a note"}, &out, &n);
    snprintf(id, sizeof id, "%.*s", (int)n, out);
    ztk_canvas_set_item(ui, c, id, "-anchor", "w");
    ztk_canvas_bind(ui, c, "note", "<Button-1>", press, NULL);
    ztk_canvas_bind(ui, c, "note", "<B1-Motion>", drag, NULL);
    Tk_MainLoop();
    return 0;
}
