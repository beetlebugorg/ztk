/* Copyright (c) 2026 Jeremy Collins
 * SPDX-License-Identifier: BSD-2-Clause
 * The native C ABI of libztk (bindings/c/ztk.h) on a notebook: handles,
 * results, the errors, and a handle after destroy. tests/libztk.sh
 * builds and runs it. */
#include <stdio.h>
#include <string.h>
#include "ztk.h"

extern void Tcl_FindExecutable(const char *argv0);
extern Tcl_Interp *Tcl_CreateInterp(void);
extern int Tcl_Eval(Tcl_Interp *in, const char *script);
extern const char *Tcl_GetStringResult(Tcl_Interp *in);
extern int Tk_Init(Tcl_Interp *in);

static ztk_ui *ui;
static int presses;
static ztk_widget presses_of;

static void pressed(void *data, ztk_widget w) {
    ++*(int *)data;
    presses_of = w;
}

static ztk_widget handle(const char *path) {
    ztk_widget w = 0;
    if (ztk_widget_of(ui, path, &w) != ZTK_OK) printf("no widget %s: %s\n", path, ztk_last_error(ui));
    return w;
}

static void err(const char *what, int code) {
    printf("%s: %d %s\n", what, code, code ? ztk_last_error(ui) : "ok");
}

int main(int argc, char **argv) {
    (void)argc;
    Tcl_FindExecutable(argv[0]);
    Tcl_Interp *in = Tcl_CreateInterp();
    if (Tk_Init(in) != 0) return 1;
    ui = ztk_ui_of(in);
    Tcl_Eval(in, "ttk::notebook .nb; frame .nb.a; frame .nb.b; frame .nb.c; frame .other");
    ztk_widget nb = handle(".nb"), a = handle(".nb.a"), b = handle(".nb.b"), c = handle(".nb.c");
    ztk_notebook_tab_options one = {.text = "One"};
    ztk_notebook_tab_options two = {.text = "Two", .set_state = true, .state = ZTK_NOTEBOOK_TAB_STATE_DISABLED};
    err("add a", ztk_notebook_add(ui, nb, a, &one));
    err("add b", ztk_notebook_add(ui, nb, b, &two));
    err("select b", ztk_notebook_select(ui, nb, b));
    err("select c", ztk_notebook_select(ui, nb, c));
    err("add nb", ztk_notebook_add(ui, nb, nb, &one));
    size_t n = 0;
    ztk_notebook_count(ui, nb, &n);
    ztk_widget cur = 0;
    ztk_notebook_get_selected(ui, nb, &cur);
    const char *text;
    size_t len;
    ztk_notebook_get_tab_text(ui, nb, a, &text, &len);
    printf("count %zu selected-is-a %d text %.*s\n", n, cur == a, (int)len, text);
    /* The same state by Tcl. */
    Tcl_Eval(in, "list [.nb index end] [.nb select] [.nb tab 0 -text] [.nb tab 1 -state]");
    printf("tcl %s\n", Tcl_GetStringResult(in));
    /* A handle of a destroyed widget, also when a new widget has its path. */
    Tcl_Eval(in, "destroy .nb.a; frame .nb.a");
    err("select old a", ztk_notebook_select(ui, nb, a));
    ztk_notebook_tab_options bad = {.set_state = true, .state = 9};
    err("bad state", ztk_notebook_set_tab(ui, nb, b, &bad));
    /* Widgets of each kind: create, set, get, callbacks, and variables. */
    ztk_widget btn = 0;
    ztk_button_options bo = {.text = "Go", .command = pressed, .command_data = &presses, .set_width = true, .width = 7};
    err("button", ztk_button_create(ui, 0, &bo, &btn));
    const char *path;
    ztk_widget_path(ui, btn, &path);
    char script[64];
    snprintf(script, sizeof script, "%s invoke; %s invoke", path, path);
    Tcl_Eval(in, script);
    int64_t width = 0;
    ztk_button_get_width(ui, btn, &width);
    ztk_button_get_text(ui, btn, &text, &len);
    printf("button %.*s width %lld presses %d same %d\n", (int)len, text, (long long)width, presses, presses_of == btn);
    ztk_button_options dis = {.set_state = true, .state = ZTK_STATE_DISABLED, .text = "Stop"};
    err("button set", ztk_button_set(ui, btn, &dis));
    int st = -1;
    ztk_button_get_state(ui, btn, &st);
    ztk_button_get_text(ui, btn, &text, &len);
    printf("state disabled %d text %.*s\n", st == ZTK_STATE_DISABLED, (int)len, text);
    ztk_button_options badw = {.set_width = true, .width = 0, .set_anchor = true, .anchor = 99};
    err("bad anchor", ztk_button_set(ui, btn, &badw));
    ztk_var name = 0;
    err("var", ztk_var_new(ui, "ada", &name));
    ztk_widget ent = 0;
    ztk_entry_options eo = {.textvariable = name};
    err("entry", ztk_entry_create(ui, 0, &eo, &ent));
    ztk_widget_path(ui, ent, &path);
    snprintf(script, sizeof script, "%s insert end !; %s get", path, path);
    Tcl_Eval(in, script);
    err("var get", ztk_var_get(ui, name, &text, &len));
    printf("entry %s var %.*s\n", Tcl_GetStringResult(in), (int)len, text);
    /* Tk refuses a bad value: its message. */
    ztk_scale_options sc = {.set_from = true, .from = 0, .set_to = true, .to = 10, .set_resolution = true, .resolution = 0.5};
    ztk_widget scl = 0;
    err("scale", ztk_scale_create(ui, 0, &sc, &scl));
    double res = 0;
    ztk_scale_get_resolution(ui, scl, &res);
    printf("resolution %g\n", res);
    ztk_listbox_options lb = {.set_selectmode = true, .selectmode = ZTK_SELECT_MODE_EXTENDED};
    ztk_widget lbx = 0;
    err("listbox", ztk_listbox_create(ui, 0, &lb, &lbx));
    int sm = -1;
    ztk_listbox_get_selectmode(ui, lbx, &sm);
    printf("selectmode extended %d\n", sm == ZTK_SELECT_MODE_EXTENDED);
    /* The listbox calls: insert, get, delete, and yview. */
    err("listbox insert", ztk_listbox_insert(ui, lbx, "end", "one"));
    ztk_listbox_insert(ui, lbx, "end", "two");
    err("listbox delete", ztk_listbox_delete(ui, lbx, "0", "0"));
    const char *item = 0;
    size_t ilen = 0;
    err("listbox get", ztk_listbox_get(ui, lbx, "0", &item, &ilen));
    printf("item %.*s\n", (int)ilen, item);
    err("listbox yview", ztk_listbox_yview_moveto(ui, lbx, 0));
    ztk_checkbutton_options cb = {.text = "c"};
    ztk_widget chk = 0;
    err("checkbutton", ztk_checkbutton_create(ui, 0, &cb, &chk));
    /* The third value of a checkbutton: mixed. */
    err("checkbutton mixed", ztk_checkbutton_set_value(ui, chk, ZTK_CHECKBUTTON_TRISTATE_MIXED));
    int tri = -1;
    ztk_checkbutton_get_value(ui, chk, &tri);
    printf("checkbutton value mixed %d\n", tri == ZTK_CHECKBUTTON_TRISTATE_MIXED);
    ztk_widget menu;
    int picks = 0;
    printf("menu: %d", ztk_menu_create(ui, handle("."), &(ztk_menu_options){.set_tearoff = true, .tearoff = false}, &menu));
    printf(" %d", ztk_menu_add(ui, menu, "command", &(ztk_menu_entry_options){.label = "New", .accelerator = "Ctrl+N",
        .command = pressed, .command_data = &picks}));
    const char *acc;
    size_t acc_len;
    ztk_menu_invoke(ui, menu, "0", &acc, &acc_len);
    ztk_menu_get_entry(ui, menu, "0", "-accelerator", &acc, &acc_len);
    printf(" picks %d accelerator %.*s\n", picks, (int)acc_len, acc);
    ztk_label_options lo = {.text = "x"};
    ztk_widget lab = 0;
    ztk_label_create(ui, 0, &lo, &lab);
    err("destroy", ztk_widget_destroy(ui, lab));
    err("label after destroy", ztk_label_set(ui, lab, &lo));
    return 0;
}
