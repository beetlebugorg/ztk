/* SPDX-License-Identifier: BSD-2-Clause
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
    ztk_notebook_selected(ui, nb, &cur);
    const char *text;
    size_t len;
    ztk_notebook_tab_text(ui, nb, a, &text, &len);
    printf("count %zu selected-is-a %d text %.*s\n", n, cur == a, (int)len, text);
    /* The same state by Tcl. */
    Tcl_Eval(in, "list [.nb index end] [.nb select] [.nb tab 0 -text] [.nb tab 1 -state]");
    printf("tcl %s\n", Tcl_GetStringResult(in));
    /* A handle of a destroyed widget, also when a new widget has its path. */
    Tcl_Eval(in, "destroy .nb.a; frame .nb.a");
    err("select old a", ztk_notebook_select(ui, nb, a));
    ztk_notebook_tab_options bad = {.set_state = true, .state = 9};
    err("bad state", ztk_notebook_set_tab(ui, nb, b, &bad));
    return 0;
}
