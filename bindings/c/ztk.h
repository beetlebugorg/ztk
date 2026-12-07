/* The native C ABI of ztk. Written by tools/api-gen.zig from src/api/: do not edit.
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * libztk has it beside the C API of Tcl and Tk. A ztk_ui is the app of
 * an interp after Tk_Init; a ztk_widget is a handle of a widget, which
 * gives ZTK_ERR_DESTROYED after the widget is destroyed. 0 is no
 * widget. Each call gives ZTK_OK or a ZTK_ERR_* code, and
 * ztk_last_error gives the name of the last error. */
#ifndef ZTK_H
#define ZTK_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct Tcl_Interp Tcl_Interp;
typedef struct ztk_ui ztk_ui;
typedef uint64_t ztk_widget;

enum {
    ZTK_OK = 0,
    ZTK_ERR_DESTROYED = 1,
    ZTK_ERR_NO_WIDGET = 2,
    ZTK_ERR_NOT_ANOTEBOOK = 3,
    ZTK_ERR_CANNOT_MANAGE = 4,
    ZTK_ERR_NOT_APAGE = 5,
    ZTK_ERR_PAGE_DISABLED = 6,
    ZTK_ERR_OUT_OF_MEMORY = 7,
    ZTK_ERR_BAD_ARGUMENT = 8,
};

/* The ztk_ui of the app of interp, or NULL before Tk_Init. */
ztk_ui *ztk_ui_of(Tcl_Interp *interp);
/* The handle of the widget of a Tk path, such as ".nb". */
int ztk_widget_of(ztk_ui *ui, const char *path, ztk_widget *out);
/* The Tk path of a widget. Valid until the next call. */
int ztk_widget_path(ztk_ui *ui, ztk_widget w, const char **out);
/* The name of the last error, such as "PageDisabled". */
const char *ztk_last_error(ztk_ui *ui);

/* ttk::notebook */

enum {
    ZTK_NOTEBOOK_TAB_STATE_NORMAL = 0,
    ZTK_NOTEBOOK_TAB_STATE_DISABLED = 1,
    ZTK_NOTEBOOK_TAB_STATE_HIDDEN = 2,
};

typedef struct {
    const char *text;
    bool set_state;
    int state;
    bool set_sticky;
    int64_t sticky;
    const char *image;
    const char *compound;
    bool set_underline;
    int64_t underline;
} ztk_notebook_tab_options;

int ztk_notebook_add(ztk_ui *ui, ztk_widget notebook, ztk_widget page, const ztk_notebook_tab_options *opts);

int ztk_notebook_insert(ztk_ui *ui, ztk_widget notebook, size_t at, ztk_widget page, const ztk_notebook_tab_options *opts);

int ztk_notebook_forget(ztk_ui *ui, ztk_widget notebook, ztk_widget page);

int ztk_notebook_hide(ztk_ui *ui, ztk_widget notebook, ztk_widget page);

int ztk_notebook_select(ztk_ui *ui, ztk_widget notebook, ztk_widget page);

int ztk_notebook_selected(ztk_ui *ui, ztk_widget notebook, ztk_widget *out);

int ztk_notebook_count(ztk_ui *ui, ztk_widget notebook, size_t *out);

int ztk_notebook_index(ztk_ui *ui, ztk_widget notebook, ztk_widget page, size_t *out);

int ztk_notebook_page_at(ztk_ui *ui, ztk_widget notebook, size_t at, ztk_widget *out);

int ztk_notebook_set_tab(ztk_ui *ui, ztk_widget notebook, ztk_widget page, const ztk_notebook_tab_options *opts);

int ztk_notebook_tab_text(ztk_ui *ui, ztk_widget notebook, ztk_widget page, const char **out, size_t *out_len);

int ztk_notebook_tab_state(ztk_ui *ui, ztk_widget notebook, ztk_widget page, int *out);

#ifdef __cplusplus
}
#endif
#endif
