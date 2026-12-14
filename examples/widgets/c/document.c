// The document example of docs/commands/document.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <stdlib.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_widget root, title, text;

static void read_file(void *data, ztk_widget w, const char *path, size_t len) {
    char name[4096];
    snprintf(name, sizeof name, "%.*s", (int)len, path);
    FILE *f = fopen(name, "rb");
    if (!f) return;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *buf = malloc(n + 1);
    buf[fread(buf, 1, n, f)] = 0;
    fclose(f);
    ztk_text_replace(ui, text, "1.0", "end", buf);
    free(buf);
    ztk_text_edit_reset(ui, text);
}

static void write_file(void *data, ztk_widget w, const char *path, size_t len) {
    char name[4096];
    snprintf(name, sizeof name, "%.*s", (int)len, path);
    const char *s;
    size_t n;
    if (ztk_text_get(ui, text, "1.0", "end-1c", &s, &n) != ZTK_OK) return;
    FILE *f = fopen(name, "wb");
    if (!f) return;
    fwrite(s, 1, n, f);
    fclose(f);
}

static void clear(void *data, ztk_widget w) {
    ztk_text_delete(ui, text, "1.0", "end");
    ztk_text_edit_reset(ui, text);
}

// The label shows the title of the window, which the document sets.
static void show_title(void *data, ztk_widget w) {
    const char *s;
    size_t n;
    char t[256];
    if (ztk_wm_get_title(ui, root, &s, &n) != ZTK_OK) return;
    snprintf(t, sizeof t, "%.*s", (int)n, s);
    ztk_label_set(ui, title, &(ztk_label_options){.text = t});
}

static void do_new(void *data, ztk_widget w) { bool ok; ztk_document_new(ui, "doc", &ok); }
static void do_open(void *data, ztk_widget w) { bool ok; ztk_document_open(ui, "doc", "", &ok); }
static void do_save(void *data, ztk_widget w) { bool ok; ztk_document_save(ui, "doc", &ok); }

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget bar, b;
    ztk_widget_of(ui, ".", &root);
    ztk_label_create(ui, root, &(ztk_label_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W}, &title);
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &bar);
    const char *labels[3] = {"New", "Open…", "Save"};
    ztk_callback commands[3] = {do_new, do_open, do_save};
    for (int i = 0; i < 3; i++) {
        ztk_button_create(ui, bar, &(ztk_button_options){.text = labels[i], .command = commands[i]}, &b);
        ztk_pack(ui, b, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT, .set_padx = true, .padx = 0, .set_padx_right = true, .padx_right = 6});
    }
    ztk_text_create(ui, root, &(ztk_text_options){.set_width = true, .width = 30, .set_height = true, .height = 5,
        .set_undo = true, .undo = true}, &text);
    ztk_pack_options top = {.set_fill = true, .fill = ZTK_FILL_X, .set_padx = true, .padx = 8, .set_pady = true, .pady = 8, .set_pady_bottom = true, .pady_bottom = 0};
    ztk_pack(ui, title, &top);
    ztk_pack(ui, bar, &top);
    ztk_pack(ui, text, &(ztk_pack_options){.set_fill = true, .fill = ZTK_FILL_BOTH, .set_expand = true, .expand = true,
        .set_padx = true, .padx = 8, .set_pady = true, .pady = 8});
    // history: each edit, undo, and redo of the text sets the modified state.
    const char *name;
    size_t len;
    ztk_document_create(ui, "doc", &(ztk_document_options_options){.app = "Notes", .filetypes = "{Text .txt}",
        .defaultextension = ".txt", .history = text}, &name, &len);
    ztk_document_set_read_command(ui, "doc", read_file, NULL);
    ztk_document_set_write_command(ui, "doc", write_file, NULL);
    ztk_document_set_new_command(ui, "doc", clear, NULL);
    ztk_document_set_changed_command(ui, "doc", show_title, NULL);
    show_title(NULL, root);
    Tk_MainLoop();
    return 0;
}
