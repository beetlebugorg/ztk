// The radiobutton example of docs/widgets/toggles.md in C.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
#include <stdio.h>
#include <tcl.h>
#include <tk.h>
#include <ztk.h>

static ztk_ui *ui;
static ztk_var format, quality;
static ztk_widget sum;

static void show(void *data, ztk_widget w) {
    const char *f, *q;
    size_t n;
    char text[64];
    size_t m;
    // The text of a variable has its length and no NUL at the end, and
    // stays valid until the next call.
    if (ztk_var_get(ui, format, &f, &n) != ZTK_OK) return;
    char fmt[16];
    snprintf(fmt, sizeof fmt, "%.*s", (int)n, f);
    if (ztk_var_get(ui, quality, &q, &m) != ZTK_OK) return;
    snprintf(text, sizeof text, "%s · %.*s", fmt, (int)m, q);
    ztk_label_set(ui, sum, &(ztk_label_options){.text = text});
}

int main(void) {
    Tcl_FindExecutable(NULL);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tcl_Init(in) != TCL_OK || Tk_Init(in) != TCL_OK) {
        fprintf(stderr, "%s\n", Tcl_GetStringResult(in));
        return 1;
    }
    ui = ztk_ui_of(in);
    ztk_widget root, fmt, r;
    const char *id;
    size_t id_len;
    ztk_widget_of(ui, ".", &root);
    ztk_wm_set_title(ui, root, "Export image");
    ztk_style_add(ui, "Label.muted { color: var(--muted); }", &id, &id_len);
    ztk_var_new(ui, "PNG", &format);
    ztk_var_new(ui, "Best", &quality);
    ztk_frame_create(ui, root, &(ztk_frame_options){0}, &fmt);
    const char *formats[] = {"PNG", "JPEG", "WebP"};
    for (int i = 0; i < 3; i++) {
        ztk_radiobutton_create(ui, fmt, &(ztk_radiobutton_options){.text = formats[i], .variable = format,
            .value = formats[i], .set_indicatoron = true, .indicatoron = false, .command = show}, &r);
        ztk_pack(ui, r, &(ztk_pack_options){.set_side = true, .side = ZTK_SIDE_LEFT});
    }
    ztk_pack(ui, fmt, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16,
        .set_pady = true, .pady = 16, .set_pady_bottom = true, .pady_bottom = 8});
    const char *qualities[] = {"Draft", "Normal", "Best"};
    for (int i = 0; i < 3; i++) {
        ztk_radiobutton_create(ui, root, &(ztk_radiobutton_options){.text = qualities[i], .variable = quality,
            .value = qualities[i], .command = show}, &r);
        ztk_pack(ui, r, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16});
    }
    ztk_label_create(ui, root, &(ztk_label_options){0}, &sum);
    ztk_class_add(ui, sum, "muted");
    ztk_pack(ui, sum, &(ztk_pack_options){.set_anchor = true, .anchor = ZTK_ANCHOR_W, .set_padx = true, .padx = 16,
        .set_pady = true, .pady = 8});
    show(NULL, root);
    Tk_MainLoop();
    return 0;
}
